#!/usr/bin/env python3
"""Inventory textbook exercise *fragments*, without pretending each is a question.

An exercise may span several fragments or contain subquestions. The conservative
inventory marks every unreviewed fragment as pending, including headings and
continuations, until a human classifies it. A green structural test is NOT a
claim that the book has been solved. --require-complete fails while any fragment
is unreviewed; it is deliberately separate from the existing build gate.
"""
import argparse
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def audit(curriculum, records):
    units = {u['id']: u for u in curriculum['units']}
    fragments = {(u['id'], t['id'], i): text
                 for u in curriculum['units'] for t in u['topics']
                 if t['kind'] == 'exercises'
                 for i, text in enumerate(t['bullets'])}
    errors, covered = [], set()
    for record in records:
        key = (record.get('unitId'), record.get('topicId'), record.get('bulletIndex'))
        if key in covered:
            errors.append(f'duplicate: {key}')
        covered.add(key)
        if key not in fragments or fragments.get(key) != record.get('prompt'):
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
    pending = sorted(set(fragments) - covered)
    return {'exercise_topics': len({key[:2] for key in fragments}),
            'exercise_fragments': len(fragments), 'reviewed_fragments': len(covered & set(fragments)),
            'pending_fragments': len(pending), 'status_counts': dict(Counter(r.get('status') for r in records)),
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
    return int(bool(result['errors']) or (args.require_complete and result['pending_fragments'] > 0))


if __name__ == '__main__':
    raise SystemExit(main())
