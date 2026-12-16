#!/usr/bin/env python3
"""Build and audit the exercise-answer book of the daily plan (الخطة اليومية).

The daily plan prints textbook exercise fragments in «العرض» / «الواجب البيتي»
of its 118 guide-session sheets. The app already owns 446 answers copied from
the official, approved teacher's guide (``textbook_exercise_solutions.json``),
but before this module those answers never reached the plan sheets.

This module is the single, deterministic source of the plan's answers:

* it inventories every textbook fragment printed in any daily sheet (all
  grammar teaching methods included),
* it groups exercise fragments into logical exercises with the same parser
  used by ``teacher_guide_solutions.py``,
* it binds each exercise to an official guide answer, to a documented pointer
  to a merged section answer, or to an explicit, evidenced note that the guide
  gives no answer at all — no answer is ever invented,
* it writes ``assets/content/daily_plan_exercise_solutions.json`` (the answer
  book consumed by the app) and ``docs/daily-plan-exercise-audit.md`` (بيان
  التمارين: the complete, reviewable statement of exercises),
* ``--check`` fails when either artifact is stale, when an exercise group is
  unclassified, or when an answer no longer matches the guide verbatim.

Usage::

    python3 tools/daily_plan_exercise_solutions.py            # rebuild
    python3 tools/daily_plan_exercise_solutions.py --check   # CI gate
    python3 tools/daily_plan_exercise_solutions.py --report   # print summary
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))

import teacher_guide_solutions as guide_solutions  # noqa: E402

CONTENT = ROOT / 'assets' / 'content'
CURRICULUM = CONTENT / 'curriculum.json'
GUIDE_PLAN = CONTENT / 'teacher_guide_plan.json'
GUIDE_ANSWERS = CONTENT / 'textbook_exercise_solutions.json'
OUTPUT = CONTENT / 'daily_plan_exercise_solutions.json'
REPORT = ROOT / 'docs' / 'daily-plan-exercise-audit.md'

SOURCE = ('دليل مدرس اللغة العربية للصف الأول المتوسط (الجزءان الأول والثاني) '
          '– الطبعة الرسمية المعتمدة')
NOTE = ('حلول تمرينات الخطة اليومية منقولة حرفياً من دليل المدرس الرسمي كما وردت؛ '
        'ما لا يورد الدليل له حلاً يُبيّن في موضعه بملاحظة موثّقة، ولا يُضاف جواب من خارج الدليل.')
SCHEMA_VERSION = 1

# «أولاً / أولاً / ثانياً / ثالثاً …» بعد تجريد الحركات (plain()). Some unit
# files write «أَوَّلًَ» without the final ا, which reduces to «أول».
SECTION_HEADING_RE = re.compile(r'^(?:أولا?|ثانيا|ثالثا|رابعا)[\s:：.]*$')
ARABIC_DIGITS = str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')

# ---------------------------------------------------------------------------
# Documented exceptions: exercise groups with no answer attached to any of
# their own fragments. Every entry is reviewed against docs/teacher-guide/
# and the textbook. Keep this table small and explicit: a new unclassified
# group fails --check instead of silently producing another unsolved exercise.
#
# kind:
#   'open'    — the guide prints no answer; a note is shown on the sheet.
#   'merged'  — the guide gives one combined answer for the whole section,
#               attached to the section's anchor fragment; a pointer is shown.
#   'heading' — a title/section label, not a question; no insertion.
#   'options' — a multiple-choice option of an already answered question.
# ---------------------------------------------------------------------------
OPEN_NOTE = ('لا يورد دليل المدرس حلاً لهذا التمرين؛ يُترك لتقدير المدرس، '
             'ولا يُضاف إليه جواب من خارج الدليل.')

CLASSIFICATION: dict[tuple[str, str, int], dict[str, object]] = {
    ('p1-u1', 't10', 4): {
        'kind': 'open',
        'reason': OPEN_NOTE,
        'evidence': ('docs/teacher-guide/p1-u1.md — «تمرينات النص التقويمي — حلول الدليل» '
                     '(ص ٤٦): يورد حلاً لـ(١) و(٢) في «أولاً» فقط، ولا يورد حلاً لـ(٣).'),
    },
    ('p1-u4', 't4', 0): {
        'kind': 'heading',
        'reason': 'عنوان لمجموعة التمرينات، وليس سؤالاً.',
        'evidence': 'نص الكتاب المدرسي: «مَكْتَبَةُ المَلِكِ الآشُوْرِيِّ».',
    },
    ('p1-u5', 't4', 3): {
        'kind': 'merged', 'anchor': 1, 'label': 'التمرين (١)',
        'evidence': ('docs/teacher-guide/p1-u5.md — «التمرينات — حلول الدليل (ص ١٠٧)»: '
                     '«1. رفيع: عالي الشأن. 2. قصوى: … 3. جرّد: … 4. عزم: …».'),
    },
    ('p1-u5', 't4', 5): {
        'kind': 'merged', 'anchor': 1, 'label': 'التمرين (١)',
        'evidence': 'docs/teacher-guide/p1-u5.md — حلول الدليل (ص ١٠٧)، الفقرة الجامعة نفسها.',
    },
    ('p1-u5', 't4', 7): {
        'kind': 'merged', 'anchor': 1, 'label': 'التمرين (١)',
        'evidence': 'docs/teacher-guide/p1-u5.md — حلول الدليل (ص ١٠٧)، الفقرة الجامعة نفسها.',
    },
    ('p1-u6', 't9', 6): {
        'kind': 'merged', 'anchor': 5, 'label': 'ثانياً',
        'evidence': ('docs/teacher-guide/p1-u6.md — «التمرينات — حلول الدليل» (ص ١٣٠): '
                     '«ثانياً — (١)» … «ثانياً — (٤)» أجوبة مجتمعة عند عنوان القسم.'),
    },
    ('p1-u6', 't9', 7): {
        'kind': 'merged', 'anchor': 5, 'label': 'ثانياً',
        'evidence': 'docs/teacher-guide/p1-u6.md — «ثانياً — (٢)» (ص ١٣٠).',
    },
    ('p1-u6', 't9', 9): {
        'kind': 'merged', 'anchor': 5, 'label': 'ثانياً',
        'evidence': 'docs/teacher-guide/p1-u6.md — «ثانياً — (٣)» (ص ١٣٠).',
    },
    ('p1-u6', 't9', 11): {
        'kind': 'merged', 'anchor': 5, 'label': 'ثانياً',
        'evidence': 'docs/teacher-guide/p1-u6.md — «ثانياً — (٤)» (ص ١٣٠).',
    },
    ('p1-u8', 't8', 14): {
        'kind': 'merged', 'anchor': 13, 'label': 'ثانياً',
        'evidence': ('docs/teacher-guide/p1-u8.md — «التمرينات — حلول الدليل (ص ١٦٠–١٦١)»: '
                     '«ثانياً — (١)» عند عنوان القسم.'),
    },
    ('p1-u8', 't8', 19): {
        'kind': 'merged', 'anchor': 13, 'label': 'ثانياً',
        'evidence': 'docs/teacher-guide/p1-u8.md — «ثانياً — (٢)» (ص ١٦٠–١٦١).',
    },
    ('p1-u8', 't8', 24): {
        'kind': 'merged', 'anchor': 13, 'label': 'ثانياً',
        'evidence': 'docs/teacher-guide/p1-u8.md — «ثانياً — (٣)» (ص ١٦٠–١٦١).',
    },
    ('p2-u3', 't9', 7): {
        'kind': 'open',
        'reason': ('لا يورد دليل المدرس حلاً لهذا السؤال؛ أحاله الكتاب إلى شبكة المعلومات '
                   'الدولية، فيُنجزه الطالب بإشراف المدرس.'),
        'evidence': ('docs/teacher-guide/p2-u3.md — «ملاحظة: لا يورد الدليل حلاً للسؤال (أولاً/٥) '
                     'عن معنى كلمة (السامية) — يُحال إلى شبكة المعلومات» (ص ٢٣٨).'),
    },
    ('p2-u6', 't10', 11): {
        'kind': 'merged', 'anchor': 8, 'label': 'ثانياً / (١)',
        'evidence': ('docs/teacher-guide/p2-u6.md — «التمرينات — حلول الدليل» (ص ٢٩٠): '
                     'جدول «نوع المفعول به» يغطي الأمثلة (١)–(٤) من التمرين (١).'),
    },
    ('p2-u6', 't10', 12): {
        'kind': 'merged', 'anchor': 8, 'label': 'ثانياً / (١)',
        'evidence': 'docs/teacher-guide/p2-u6.md — جدول «نوع المفعول به» (ص ٢٩٠).',
    },
    ('p2-u6', 't10', 13): {
        'kind': 'merged', 'anchor': 10, 'label': 'ثانياً / (٢)',
        'evidence': ('docs/teacher-guide/p2-u6.md — «2. أ- اسم موصول. ب- المفعول هو (ها) … '
                     'ج- يعملان …» (ص ٢٩٠): جواب السؤال (٢) من «ثانياً»، ويقابله في الكتاب '
                     'اختلاف ترقيم موثّق بملاحظة تدقيق.'),
    },
}

# The multiple-choice options of «أولاً / ٤» in p1-u3 are separate short
# fragments in the extracted textbook; their answer is the single guide line
# attached to the question's heading (bullet 7). They are choices, not
# exercises, so the sheet shows the answer once, after the question.
for _option in (8, 9, 10, 12, 13, 14, 16, 17, 18):
    CLASSIFICATION[('p1-u3', 't9', _option)] = {
        'kind': 'options',
        'reason': 'خيار من خيارات السؤال (٤) في «أولاً»؛ جوابه مثبت بعد السؤال نفسه.',
        'evidence': ('docs/teacher-guide/p1-u3.md — «التمرينات — حلول الدليل»: '
                     '«4. (أ) عيدان العود. (ب) ٢- عزف. (ت) ١- وسادة.»'),
    }

ANSWER_PREFIX = 'الجواب من {citation}:'
AUDIT_PREFIX = 'ملاحظة تدقيق:'


def citation(part: int, pages: str) -> str:
    label = 'ج١' if part == 1 else ('ج٢' if part == 2 else '')
    inner = ' '.join(p for p in (label, f'ص {pages}' if pages else '') if p)
    return f'دليل المدرس الرسمي ({inner})' if inner else 'دليل المدرس الرسمي'


def fragment_key(unit_id: str, topic_id: str, field: str, index: int) -> str:
    return f'{unit_id}/{topic_id}/{field}/{index}'


def load_inputs() -> tuple[dict, dict, dict]:
    curriculum = json.loads(CURRICULUM.read_text(encoding='utf8'))
    guide_plan = json.loads(GUIDE_PLAN.read_text(encoding='utf8'))
    answers = json.loads(GUIDE_ANSWERS.read_text(encoding='utf8'))
    return curriculum, guide_plan, answers


def topic_index(curriculum: dict) -> dict[tuple[str, str], dict]:
    return {(unit['id'], topic['id']): topic for unit in curriculum['units']
            for topic in unit['topics']}


def session_lists(lesson: dict) -> list[tuple[str, list[dict]]]:
    """The sessions of a lesson for every grammar teaching method."""
    lists: list[tuple[str, list[dict]]] = [('inductive', lesson.get('sessions', []))]
    lists.extend(lesson.get('methods', {}).items())
    return lists


def daily_fragments(guide_plan: dict, topics: dict[tuple[str, str], dict]) -> dict[str, dict]:
    """Every textbook fragment printed anywhere in the daily plan, with provenance."""
    fragments: dict[str, dict] = {}

    def add(unit_id: str, ref: dict, field: str, index: int, text: str,
            sheet_id: str, step_label: str) -> None:
        key = fragment_key(unit_id, ref['topicId'], field, index)
        item = fragments.get(key)
        if item is None:
            item = {'unitId': unit_id, 'topicId': ref['topicId'], 'field': field,
                    'bulletIndex': index, 'prompt': text, 'sheets': set(), 'steps': set()}
            fragments[key] = item
        item['sheets'].add(sheet_id)
        if step_label:
            item['steps'].add(step_label)

    for unit in guide_plan['units']:
        unit_id = unit['unitId']
        for lesson in unit['lessons']:
            for _method, sessions in session_lists(lesson):
                for session_index, session in enumerate(sessions):
                    sheet_id = f'daily-{unit_id}-{lesson["kind"]}-{session_index + 1}'
                    refs = [(r, '') for r in session.get('warmupContent', [])]
                    refs += [(r, step.get('label', '')) for step in session.get('steps', [])
                            for r in step.get('content', [])]
                    for ref, step_label in refs:
                        topic = topics.get((unit_id, ref['topicId']))
                        if topic is None:
                            raise ValueError(f'unknown topic {unit_id}/{ref["topicId"]} in {sheet_id}')
                        bullets = topic.get('bullets', [])
                        start = max(0, ref['bulletStart'])
                        end = min(ref['bulletEnd'], len(bullets))
                        for i in range(start, end):
                            add(unit_id, ref, 'bullets', i, bullets[i], sheet_id, step_label)
                        if ref.get('listItems'):
                            for i, text in enumerate(topic.get('listItems', [])):
                                add(unit_id, ref, 'listItems', i, text, sheet_id, step_label)
    return fragments


def exercise_groups(topics: dict[tuple[str, str], dict],
                    fragments: dict[str, dict]) -> list[dict]:
    """Logical exercise groups of every exercise topic printed in the plan."""
    by_topic: dict[tuple[str, str], set[int]] = defaultdict(set)
    for item in fragments.values():
        topic = topics.get((item['unitId'], item['topicId']))
        if topic is not None and topic['kind'] == 'exercises' and item['field'] == 'bullets':
            by_topic[(item['unitId'], item['topicId'])].add(item['bulletIndex'])

    groups: list[dict] = []
    for (unit_id, topic_id), indices in sorted(by_topic.items()):
        bullets = topics[(unit_id, topic_id)].get('bullets', [])
        keys = guide_solutions.bullet_keys(bullets)
        current: tuple[int | None, int | None] | None = None
        last: dict | None = None
        for i in sorted(indices):
            section, exercise, _sub = keys[i]
            if section is not None or exercise is not None:
                current = (section, exercise)
            if last is None or last['key'] != current:
                last = {'unitId': unit_id, 'topicId': topic_id, 'key': current,
                        'indices': [i], 'prompt': bullets[i]}
                groups.append(last)
            else:
                last['indices'].append(i)
    return groups


def classify(curriculum: dict, guide_plan: dict, answers: dict) -> dict:
    topics = topic_index(curriculum)
    fragments = daily_fragments(guide_plan, topics)
    official = {(e['unitId'], e['topicId'], e.get('field', 'bullets'), e['bulletIndex']): e
                for e in answers['entries']}
    groups = exercise_groups(topics, fragments)

    # Every official answer must belong to a fragment printed in the plan.
    plan_keys = {(v['unitId'], v['topicId'], v['field'], v['bulletIndex'])
                 for v in fragments.values()}
    missing = sorted(set(official) - plan_keys)
    if missing:
        raise ValueError(f'guide answers missing from the daily plan: {missing[:5]}')

    counts: Counter = Counter()
    classified: list[dict] = []
    used_classification: set[tuple[str, str, int]] = set()
    errors: list[str] = []
    anchors_in_groups = 0

    for group in groups:
        unit_id, topic_id = group['unitId'], group['topicId']
        first = group['indices'][0]
        anchors = [i for i in group['indices']
                  if (unit_id, topic_id, 'bullets', i) in official]
        bullets = topics[(unit_id, topic_id)]['bullets']
        if anchors:
            counts['answered_groups'] += 1
            counts['answered_fragments'] += len(group['indices'])
            anchors_in_groups += len(anchors)
            continue
        prompt = guide_solutions.plain(bullets[first])
        key = (unit_id, topic_id, first)
        if SECTION_HEADING_RE.match(prompt):
            counts['section_headings'] += 1
            counts['heading_fragments'] += len(group['indices'])
            classified.append({'kind': 'section_heading', 'group': group,
                               'reason': 'عنوان قسم، وليس تمريناً.',
                               'evidence': 'ترقيم الكتاب المدرسي: ' + bullets[first].strip()})
            continue
        spec = CLASSIFICATION.get(key)
        if spec is None:
            errors.append(f'unclassified exercise group {unit_id}/{topic_id}/{first}: '
                         f'{bullets[first][:70]}')
            continue
        used_classification.add(key)
        if spec['kind'] in ('heading', 'options'):
            counts['section_headings' if spec['kind'] == 'heading' else 'option_groups'] += 1
            counts['heading_fragments'] += len(group['indices'])
        elif spec['kind'] == 'merged':
            anchor = (unit_id, topic_id, 'bullets', spec['anchor'])
            if anchor not in official:
                errors.append(f'merged answer anchor missing: {anchor}')
            counts['merged_groups'] += 1
            counts['merged_fragments'] += len(group['indices'])
        elif spec['kind'] == 'open':
            counts['open_groups'] += 1
            counts['open_fragments'] += len(group['indices'])
        else:
            errors.append(f'unknown classification kind {spec["kind"]}: {key}')
        classified.append({'kind': spec['kind'], 'group': group, 'spec': spec})

    stale = sorted(set(CLASSIFICATION) - used_classification)
    if stale:
        errors.append(f'stale classification entries: {stale}')
    if errors:
        raise ValueError('; '.join(errors))

    # Continuation fragments: not an anchor, but inside an answered group.
    exercise_fragments = sum(len(g['indices']) for g in groups)
    counts['exercise_fragments'] = exercise_fragments
    counts['continuation_fragments'] = counts['answered_fragments'] - anchors_in_groups
    counts.setdefault('option_groups', 0)
    counts['groups'] = len(groups)
    counts['guide_answers'] = len(official)
    counts['plan_fragments'] = len(fragments)
    counts['sheets'] = len({sheet for item in fragments.values() for sheet in item['sheets']})
    counts['exercise_topics'] = len({(g['unitId'], g['topicId']) for g in groups})
    return {'topics': topics, 'fragments': fragments, 'official': official,
            'groups': groups, 'classified': classified, 'counts': counts}


def build_entries(audit: dict) -> list[dict]:
    """Answer-book records: one per insertion on a daily-plan sheet."""
    topics, official = audit['topics'], audit['official']
    pages_by_topic: dict[tuple[str, str], tuple[int, str]] = {}
    for record in official.values():
        pages_by_topic.setdefault((record['unitId'], record['topicId']),
                                  (record['guidePart'], record['guidePages']))

    entries: list[dict] = []
    for key, record in sorted(official.items()):
        unit_id, topic_id, field, index = key
        part, pages = record['guidePart'], record['guidePages']
        cite = citation(part, pages)
        lines = [ANSWER_PREFIX.format(citation=cite), record['answer'].strip()]
        if record.get('auditNote'):
            lines.append(f"{AUDIT_PREFIX} {record['auditNote'].strip()}")
        item = audit['fragments'].get(fragment_key(unit_id, topic_id, field, index))
        if item is None:
            raise ValueError(f'answer without a daily-plan fragment: {key}')
        entries.append({
            'unitId': unit_id, 'topicId': topic_id, 'field': field,
            'bulletIndex': index, 'prompt': item['prompt'],
            'status': 'answered', 'coverage': 'guide_answer',
            'answer': record['answer'], 'reason': '', 'auditNote': record.get('auditNote', ''),
            'citation': cite, 'guidePart': part, 'guidePages': pages,
            'source': 'teacher_guide', 'sourceTopicIds': record.get('sourceTopicIds', [topic_id]),
            'displayText': '\n'.join(lines),
        })

    for classified in audit['classified']:
        kind, group = classified['kind'], classified['group']
        if kind in ('section_heading', 'heading', 'options'):
            continue
        spec = classified['spec']
        unit_id, topic_id = group['unitId'], group['topicId']
        first = group['indices'][0]
        part, pages = pages_by_topic.get((unit_id, topic_id), (1 if unit_id.startswith('p1-') else 2, ''))
        cite = citation(part, pages)
        if kind == 'open':
            reason = str(spec['reason'])
            display = f'تنبيه: {reason}\nالمرجع: {cite} لا يورد حلاً لهذا التمرين.'
            entries.append({
                'unitId': unit_id, 'topicId': topic_id, 'field': 'bullets',
                'bulletIndex': first, 'prompt': group['prompt'],
                'status': 'insufficient', 'coverage': 'no_guide_answer',
                'answer': '', 'reason': reason, 'auditNote': str(spec['evidence']),
                'citation': cite, 'guidePart': part, 'guidePages': pages,
                'source': 'teacher_guide_audit', 'sourceTopicIds': [topic_id],
                'displayText': display,
            })
        elif kind == 'merged':
            anchor = int(spec['anchor'])
            anchor_record = official[(unit_id, topic_id, 'bullets', anchor)]
            anchor_cite = citation(anchor_record['guidePart'], anchor_record['guidePages'])
            label = str(spec['label'])
            display = (f'الجواب من {anchor_cite} مثبت في هذه الورقة عند «{label}»؛ '
                       f'وهو يغطي هذا التمرين أيضاً.')
            entries.append({
                'unitId': unit_id, 'topicId': topic_id, 'field': 'bullets',
                'bulletIndex': first, 'prompt': group['prompt'],
                'status': 'reference', 'coverage': 'merged_guide_answer',
                'answer': '', 'reason': '', 'auditNote': str(spec['evidence']),
                'citation': anchor_cite, 'guidePart': anchor_record['guidePart'],
                'guidePages': anchor_record['guidePages'],
                'source': 'teacher_guide', 'sourceTopicIds': [topic_id],
                'answerAnchorBulletIndex': anchor,
                'displayText': display,
            })

    entries.sort(key=lambda e: (e['unitId'][:2], int(e['unitId'].split('-u')[1]),
                                int(e['topicId'][1:]), e['field'], e['bulletIndex']))
    keys = [fragment_key(e['unitId'], e['topicId'], e['field'], e['bulletIndex']) for e in entries]
    if len(keys) != len(set(keys)):
        raise ValueError('duplicate answer-book insertions')
    return entries


def search_for_solutions(prompt: str, curriculum: dict) -> dict[str, int]:
    """Documented search for an existing answer in the app's other sources.

    The distinctive opening of an unanswered exercise is looked up in the
    guide's answer corpus, the curriculum's answered questions, the grammar
    summaries, and the exam bank. A hit means an answer may already exist and
    must be reviewed before the exercise is declared open; no hit means the
    guide's silence is all the repository has to offer. Nothing is inferred
    or generated from the textbook prose.
    """
    needle = guide_solutions.plain(prompt)[:32]
    if len(needle) < 12:
        needle = guide_solutions.plain(prompt)
    sources: dict[str, list[str]] = {
        'حلول دليل المدرس': [],
        'أجوبة أسئلة المنهج': [],
        'ملخصات القواعد': [],
        'بنك الأسئلة': [],
    }
    guide_answers = json.loads(GUIDE_ANSWERS.read_text(encoding='utf8'))
    sources['حلول دليل المدرس'] = [e.get('answer', '') for e in guide_answers['entries']]
    for unit in curriculum['units']:
        for question in unit.get('questions', []):
            sources['أجوبة أسئلة المنهج'].append(str(question.get('answer', '')))
    lessons = json.loads((CONTENT / 'lessons.json').read_text(encoding='utf8'))
    for lesson in lessons['lessons']:
        sources['ملخصات القواعد'].append(json.dumps(lesson, ensure_ascii=False))
    bank = json.loads((CONTENT / 'exam_bank.json').read_text(encoding='utf8'))
    sources['بنك الأسئلة'] = [json.dumps(bank, ensure_ascii=False)]
    return {name: sum(needle in guide_solutions.plain(text) for text in texts)
            for name, texts in sources.items()}


def build_payload(audit: dict, entries: list[dict]) -> dict:
    counts = audit['counts']
    totals = {
        'dailySheets': counts['sheets'],
        'exerciseTopics': counts['exercise_topics'],
        'exerciseFragments': counts['exercise_fragments'],
        'exerciseGroups': counts['groups'],
        'planFragments': counts['plan_fragments'],
        'guideAnswers': counts['guide_answers'],
        'answeredGroups': counts['answered_groups'],
        'continuationFragments': counts['continuation_fragments'],
        'sectionHeadings': counts['section_headings'],
        'optionGroups': counts['option_groups'],
        'mergedAnswerGroups': counts['merged_groups'],
        'openExercises': counts['open_groups'],
        'insertions': len(entries),
    }
    return {
        'schemaVersion': SCHEMA_VERSION,
        'source': SOURCE,
        'note': NOTE,
        'totals': totals,
        'entries': entries,
    }


def build_report(audit: dict, payload: dict, curriculum: dict) -> str:
    t = payload['totals']
    topics = audit['topics']
    entries = payload['entries']
    lines: list[str] = [
        '# بيان تمرينات الخطة اليومية وحلولها',
        '',
        '> يُولَّد هذا الملف حتمياً من `tools/daily_plan_exercise_solutions.py`؛ '
        'لا تُحرِّره يدوياً. أعد توليده بأداة البناء نفسها، '
        'ويتحقق `--check` في CI من مطابقته للمحتوى.',
        '',
        '## لماذا هذا البيان',
        '',
        'تطبع الخطة اليومية فقرات تمرينات الكتاب المدرسي ضمن «العرض» و«الواجب البيتي» '
        'لأوراق الحصص. كان الجواب الرسمي موجوداً في '
        '`assets/content/textbook_exercise_solutions.json` لكنه لا يصل إلى الورقة. '
        'يربط هذا النظام كل تمرين بجوابه من **دليل المدرس الرسمي المعتمد**، '
        'ويُثبت الجواب (أو مرجعه، أو تنبيهاً موثّقاً بعدم ورود حل) في '
        '`assets/content/daily_plan_exercise_solutions.json` ليظهر في الورقة نفسها. '
        '**لا يُبتكر أي جواب من خارج الدليل.**',
        '',
        '## ملخص الفحص',
        '',
        '| البند | العدد |',
        '| --- | ---: |',
        f"| أوراق الخطة اليومية (حصص الدليل) | {t['dailySheets']} |",
        f"| فقرات الكتاب المطبوعة في الأوراق | {t['planFragments']} |",
        f"| مواضيع التمرينات | {t['exerciseTopics']} |",
        f"| فقرات التمرينات | {t['exerciseFragments']} |",
        f"| مجموعات التمرينات المنطقية | {t['exerciseGroups']} |",
        f"| أجوبة دليل المدرس المثبتة في الخطة | {t['guideAnswers']} |",
        f"| مجموعات مجابة بجواب مباشر | {t['answeredGroups']} |",
        f"| فقرات تابعة لتمرين مجاب (تكملة/خيارات) | {t['continuationFragments']} |",
        f"| عناوين أقسام (ليست أسئلة) | {t['sectionHeadings']} |",
        f"| خيارات لأسئلة مجابة | {t['optionGroups']} |",
        f"| تمارين جوابها مدمج عند عنوان القسم | {t['mergedAnswerGroups']} |",
        f"| تمارين لا يورد الدليل لها حلاً | {t['openExercises']} |",
        f"| إجمالي الإدراجات في الأوراق | {t['insertions']} |",
        '',
        '## التمارين التي لا يورد الدليل لها حلاً',
        '',
        'هذه ليست أجوبة، بل تنبيهات موثّقة تُطبع في موضع التمرين حتى لا يبقى تمرين '
        'بلا بيان. لم يُعثر على جواب لها في دليل المدرس، ولا في بنك الأسئلة، '
        'ولا في ملخصات القواعد، ولا في نصوص الكتاب؛ لذلك لم يُضف لها جواب من خارج المصدر الرسمي.',
        '',
        '| الوحدة / الموضوع | التمرين | السبب المثبت في الورقة | الدليل |',
        '| --- | --- | --- | --- |',
    ]
    for item in audit['classified']:
        if item['kind'] != 'open':
            continue
        group, spec = item['group'], item['spec']
        lines.append(f"| `{group['unitId']}/{group['topicId']}` | "
                     f"{_cell(group['prompt'])} | {_cell(str(spec['reason']))} | "
                     f"{_cell(str(spec['evidence']))} |")
    lines += [
        '',
        '### نتيجة البحث عن حلول لها في بقية مصادر المستودع',
        '',
        'بُحث عن عبارة كل تمرين مميّزة في أجوبة دليل المدرس، وأجوبة أسئلة المنهج، '
        'وملخصات القواعد، وبنك الأسئلة الرسمي. الأعداد مواضع ورود النص في مصادر الأجوبة؛ '
        'ولم يُعتمد أي نص بوصفه جواباً إلا إذا كان منقولاً عن دليل المدرس.',
        '',
        '| التمرين | حلول الدليل | أسئلة المنهج | ملخصات القواعد | بنك الأسئلة |',
        '| --- | ---: | ---: | ---: | ---: |',
    ]
    for item in audit['classified']:
        if item['kind'] != 'open':
            continue
        hits = search_for_solutions(item['group']['prompt'], curriculum)
        lines.append(f"| `{item['group']['unitId']}/{item['group']['topicId']}` "
                     f"{_cell(item['group']['prompt'][:60])} | "
                     f"{hits['حلول دليل المدرس']} | {hits['أجوبة أسئلة المنهج']} | "
                     f"{hits['ملخصات القواعد']} | {hits['بنك الأسئلة']} |")
    lines += [
        '',
        '## التمارين التي يثبت جوابها مدمجاً في مستهل القسم',
        '',
        'يورد الدليل أحياناً أجوبة عدة تمارين في فقرة واحدة عند عنوان القسم أو '
        'التمرين الأول. يُثبت الجواب كما ورد، ويُضاف بعد كل تمرين مرجعٌ إلى موضعه '
        'من الورقة نفسها، دون اجتزاء نص الدليل أو إعادة ترقيمه.',
        '',
        '| الوحدة / الموضوع | التمرين | موضع الجواب | المستند |',
        '| --- | --- | --- | --- |',
    ]
    for item in audit['classified']:
        if item['kind'] != 'merged':
            continue
        group, spec = item['group'], item['spec']
        lines.append(f"| `{group['unitId']}/{group['topicId']}` | "
                     f"{_cell(group['prompt'])} | {_cell(str(spec['label']))} "
                     f"(الفقرة {str(spec['anchor']).translate(ARABIC_DIGITS)}) | "
                     f"{_cell(str(spec['evidence']))} |")
    lines += [
        '',
        '## بيان التمارين حسب الوحدة',
        '',
        '| الوحدة | الموضوع | فقرات الموضوع المطبوعة في الخطة | أجوبة مباشرة | مراجع أجوبة مدمجة | تنبيهات عدم ورود حل |',
        '| --- | --- | ---: | ---: | ---: | ---: |',
    ]
    per_topic: dict[tuple[str, str], Counter] = defaultdict(Counter)
    for item in audit['fragments'].values():
        per_topic[(item['unitId'], item['topicId'])]['fragments'] += 1
    for entry in entries:
        key = (entry['unitId'], entry['topicId'])
        per_topic[key][entry['coverage']] += 1
    for (unit_id, topic_id), counts in sorted(
            per_topic.items(),
            key=lambda item: (item[0][0][:2], int(item[0][0].split('-u')[1]),
                              int(item[0][1][1:]))):
        title = topics[(unit_id, topic_id)].get('title', '')
        lines.append(f"| `{unit_id}` | {_cell(title)} | {counts['fragments']} | "
                     f"{counts['guide_answer']} | {counts['merged_guide_answer']} | "
                     f"{counts['no_guide_answer']} |")
    lines += [
        '',
        '## كيف تُثبَّت الحلول في الخطة',
        '',
        '- `tools/daily_plan_exercise_solutions.py` يبني كتاب الحلول وهذا البيان من '
        '`curriculum.json` و`teacher_guide_plan.json` و`textbook_exercise_solutions.json`، '
        'ويقابل الاستثناءات بـ`docs/teacher-guide/`.',
        '- `lib/domain/models/daily_plan_exercise_solutions.dart` يقرأ الكتاب، '
        'و`composeTopicFragment` في `lib/domain/models/study_plan.dart` يُدرج نص الجواب '
        'بعد فقرة التمرين نفسها في «العرض» و«التمهيد»، فيظهر في المعاينة وفي PDF وWord.',
        '- الخطط المحفوظة قبل هذا التحديث لا تُغيَّر تلقائياً: تظهر لافتة تعرض '
        'تثبيت الحلول على الأوراق غير المعدّلة فقط، وتبقى تعديلات المدرس كما هي.',
        '- أي تمرين جديد بلا تصنيف يُفشل `--check` بدل أن يمرّ بلا حل.',
        '',
    ]
    return '\n'.join(lines)


def _cell(text: str) -> str:
    """Keep Markdown table cells on one line."""
    return text.replace('|', '\\|').replace('\n', ' ').strip()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='fail if generated files are stale')
    parser.add_argument('--report', action='store_true', help='print the audit summary as JSON')
    args = parser.parse_args()

    curriculum, guide_plan, answers = load_inputs()
    audit = classify(curriculum, guide_plan, answers)
    payload = build_payload(audit, build_entries(audit))
    text = json.dumps(payload, ensure_ascii=False, indent=2) + '\n'
    report = build_report(audit, payload, curriculum)

    if args.report:
        print(json.dumps(payload['totals'], ensure_ascii=False, indent=2))
    if args.check:
        current = OUTPUT.read_text(encoding='utf8') if OUTPUT.exists() else ''
        current_report = REPORT.read_text(encoding='utf8') if REPORT.exists() else ''
        if current != text or current_report != report:
            print('daily plan exercise solutions are stale; '
                  'run tools/daily_plan_exercise_solutions.py', file=sys.stderr)
            return 1
        return 0
    OUTPUT.write_text(text, encoding='utf8')
    REPORT.write_text(report, encoding='utf8')
    print(f'wrote {len(payload["entries"])} plan solution insertions and the exercise audit')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
