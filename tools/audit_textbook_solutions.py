#!/usr/bin/env python3
"""Inventory textbook exercise *fragments*, without pretending each is a question.

An exercise may span several fragments or contain subquestions. The conservative
inventory marks every unreviewed fragment as pending, including headings and
continuations, until a human classifies it. A green structural test is NOT a
claim that the book has been solved. --require-complete fails while any fragment
is unreviewed; it is deliberately separate from the existing build gate.
"""
import argparse
import hashlib
import json
from collections import Counter
from datetime import date
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def review_digest(record):
    """Bind the review to the actual claim and cited evidence, not a mutable ID."""
    payload = {key: record.get(key) for key in (
        'unitId', 'topicId', 'field', 'bulletIndex', 'prompt', 'status',
        'answer', 'reason', 'sourceTopicIds', 'evidence')}
    encoded = json.dumps(payload, ensure_ascii=False, sort_keys=True,
                         separators=(',', ':')).encode('utf8')
    return hashlib.sha256(encoded).hexdigest()


def review_problems(record, fragments):
    """Check traceability and documented review; neither proves entailment.

    An actual educator must independently decide whether evidence supports the
    answer. A quote match, digest or purported reviewer is not that decision and
    does not authenticate the reviewer's identity.
    """
    issues = []
    status = record.get('status')
    evidence = record.get('evidence')
    references = record.get('sourceTopicIds', [])
    if status in ('answered', 'insufficient'):
        if not isinstance(evidence, list) or not evidence:
            issues.append('no quoted source evidence')
        else:
            evidenced = set()
            for item in evidence:
                if not isinstance(item, dict):
                    issues.append('invalid evidence entry')
                    continue
                topic = item.get('topicId')
                key = (record.get('unitId'), topic, item.get('field', 'bullets'), item.get('index'))
                text = fragments.get(key)
                quote = item.get('quote')
                if topic not in references:
                    issues.append(f'evidence topic not cited: {topic}')
                elif not isinstance(quote, str) or len(quote.strip()) < 8 or not isinstance(text, str) or quote not in text:
                    issues.append(f'quote absent or too short in cited fragment: {key}')
                else:
                    evidenced.add(topic)
                if not isinstance(item.get('supports'), str) or len(item['supports'].strip()) < 10:
                    issues.append(f'missing explanation of support: {key}')
            for topic in references:
                if topic not in evidenced:
                    issues.append(f'cited topic lacks valid evidence: {topic}')
    review = record.get('review')
    if not isinstance(review, dict):
        issues.append('independent educational review missing')
    else:
        if not isinstance(review.get('reviewer'), str) or not review['reviewer'].strip():
            issues.append('reviewer missing')
        if not isinstance(review.get('independence'), str) or len(review['independence'].strip()) < 10:
            issues.append('reviewer independence not documented')
        if review.get('verdict') != 'approved':
            issues.append('review verdict is not approved')
        try:
            date.fromisoformat(review.get('date', ''))
        except (ValueError, TypeError):
            issues.append('review date invalid')
        if review.get('digest') != review_digest(record):
            issues.append('review digest missing or stale')
    return issues


def audit(curriculum, records):
    units = {u['id']: u for u in curriculum['units']}
    # Questions also occur in prose and sidebar lists. Inventory everything;
    # a question mark alone cannot distinguish an exercise from quoted prose.
    all_fragments = {(u['id'], t['id'], field, i): text
                     for u in curriculum['units'] for t in u['topics']
                     for field in ('bullets', 'listItems')
                     for i, text in enumerate(t.get(field, []))}
    for u in curriculum['units']:
        for t in u['topics']:
            for i, pair in enumerate(t.get('taqwim', [])):
                for field in ('say', 'dontSay'):
                    if field in pair:
                        all_fragments[(u['id'], t['id'], f'taqwim.{field}', i)] = pair[field]
    exercise_keys = {(u['id'], t['id'], 'bullets', i)
                     for u in curriculum['units'] for t in u['topics']
                     if t['kind'] == 'exercises' for i, _ in enumerate(t['bullets'])}
    errors, covered, unverified = [], set(), []
    for record in records:
        key = (record.get('unitId'), record.get('topicId'),
               record.get('field', 'bullets'), record.get('bulletIndex'))
        if key in covered:
            errors.append(f'duplicate: {key}')
        covered.add(key)
        if key not in all_fragments or all_fragments.get(key) != record.get('prompt'):
            errors.append(f'missing or changed fragment: {key}')
        status = record.get('status')
        if status not in ('answered', 'insufficient', 'not_question'):
            errors.append(f'invalid status: {key}')
        if status == 'answered' and not record.get('answer', '').strip():
            errors.append(f'empty answer: {key}')
        if status != 'answered' and not record.get('reason', '').strip():
            errors.append(f'missing reason: {key}')
        references = record.get('sourceTopicIds', [])
        unit = units.get(key[0], {})
        topic_ids = {t['id'] for t in unit.get('topics', [])}
        if status in ('answered', 'insufficient') and (not references or not set(references) <= topic_ids):
            errors.append(f'missing or invalid source topics: {key}')
        problems = review_problems(record, all_fragments)
        if problems:
            unverified.append({'location': key, 'problems': problems})
    pending = sorted(exercise_keys - covered)
    all_pending = sorted(set(all_fragments) - covered)
    question_mark_candidates = [key for key in all_pending
                                if key not in exercise_keys and
                                any(mark in all_fragments[key] for mark in ('؟', '?'))]
    return {'exercise_topics': len({key[:2] for key in exercise_keys}),
            'exercise_fragments': len(exercise_keys), 'reviewed_fragments': len(covered & exercise_keys),
            'pending_fragments': len(pending), 'status_counts': dict(Counter(r.get('status') for r in records)),
            'all_topic_fragments': len(all_fragments), 'all_topic_pending': len(all_pending),
            'records_without_documented_review': len(unverified),
            'review_issues': unverified,
            'outside_exercise_question_mark_candidates': len(question_mark_candidates),
            'pending_by_topic': {f'{u}/{t}': sum(1 for x in pending if x[:2] == (u, t))
                                 for u, t in sorted({x[:2] for x in pending})},
            'errors': errors}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--require-complete', action='store_true')
    args = parser.parse_args()
    curriculum = json.loads((ROOT / 'assets/content/curriculum.json').read_text(encoding='utf8'))
    records = json.loads((ROOT / 'assets/content/textbook_exercise_solutions.json').read_text(encoding='utf8'))['entries']
    result = audit(curriculum, records)
    print(json.dumps(result, ensure_ascii=False, indent=2))
    return int(bool(result['errors']) or (args.require_complete and
               (result['all_topic_pending'] > 0 or result['records_without_documented_review'] > 0)))


if __name__ == '__main__':
    raise SystemExit(main())
