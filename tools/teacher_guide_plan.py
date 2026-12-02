#!/usr/bin/env python3
"""Build assets/content/teacher_guide_plan.json from the official teacher's guide.

Sources (transcribed from the scanned guide in «دليل اللغة العربية/»):
  * docs/teacher-guide/00-intro.md — «جدول عدد الدروس لكل وحدة — الخطة الفصلية»
    (guide pp. 18–22): the authoritative lesson count of every lesson in every unit.
  * docs/teacher-guide/p[12]-u*.md — «الأهداف السلوكية والسقف الزمني»: the
    behavioural objectives of each lesson.

The app uses the totals for the annual plan and the objectives for the daily
sheets. Run with --check in CI to make sure the asset is up to date.
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GUIDE_DIR = ROOT / 'docs' / 'teacher-guide'
OUTPUT = ROOT / 'assets' / 'content' / 'teacher_guide_plan.json'
AR_DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789')
TO_AR = str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')
PAGE_RE = re.compile(r'ص\s*([0-9٠-٩]{1,3}(?:\s*[–-]\s*[0-9٠-٩]{0,3})?)')

ORDINALS = {'الأولى': 1, 'الثانية': 2, 'الثالثة': 3, 'الرابعة': 4, 'الخامسة': 5,
            'السادسة': 6, 'السابعة': 7, 'الثامنة': 8, 'التاسعة': 9, 'العاشرة': 10}
KIND_LABELS = {
    'reading': 'المطالعة والنصوص',
    'grammar': 'قواعد اللغة العربية',
    'orthography': 'الإملاء والخط',
    'expression': 'التعبير',
    'evaluative': 'النص التقويمي',
}


def lesson_count(text: str) -> int:
    t = text.translate(AR_DIGITS)
    if 'درس واحد' in t:
        return 1
    if 'درسان' in t or 'درسا' in t:
        return 2
    m = re.search(r'(\d+)\s*دروس', t)
    if m:
        return int(m.group(1))
    if 'ثلاثة دروس' in t:
        return 3
    raise ValueError(f'unknown lesson count: {text!r}')


def kind_of(lesson: str, topic: str = '') -> str:
    if 'التقويمي' in lesson:
        return 'evaluative'
    if 'المطالعة' in lesson:
        return 'reading'
    if 'قواعد' in lesson:
        return 'grammar'
    if 'التعبير' in lesson:
        return 'expression'
    if 'الإملاء' in lesson:
        # The P2-U6 row says «الإملاء والخط» but the lesson is an expression topic
        # (the transcription marks it «[كذا في الجدول؛ والموضوع تعبير]»).
        return 'expression' if 'والموضوع تعبير' in lesson else 'orthography'
    raise ValueError(f'unknown lesson kind: {lesson!r}')


def parse_semester_table():
    """Return {unitId: [lesson dict, ...]} from the guide's semester plan table."""
    text = (GUIDE_DIR / '00-intro.md').read_text(encoding='utf8')
    start = text.index('## جدول عدد الدروس لكل وحدة')
    end = text.index('\n## ', start + 5)
    section = text[start:end]
    note = re.search(r'\*\*تنبيه \(نص الدليل\):\*\*\s*(.*?)\n\n', section, re.S)
    note_text = re.sub(r'\s*\n>\s*', ' ', note.group(1)).strip() if note else ''
    pages = PAGE_RE.search(section.split('\n', 1)[0])
    plans: dict[str, list[dict]] = {}
    part = 0
    unit_id = None
    for line in section.split('\n'):
        if line.startswith('### الجزء الأول'):
            part = 1
        elif line.startswith('### الجزء الثاني'):
            part = 2
        if not line.startswith('|') or line.startswith('|---') or 'الوحدة | الدرس' in line:
            continue
        cells = [c.strip() for c in line.strip().strip('|').split('|')]
        if len(cells) < 4:
            continue
        unit_cell, lesson_cell, topic_cell, count_cell = cells[:4]
        if unit_cell:
            ordinal = unit_cell.split(':')[0].strip()
            unit_id = f'p{part}-u{ORDINALS[ordinal]}'
            plans[unit_id] = []
        if not lesson_cell or unit_id is None:
            continue
        kind = kind_of(lesson_cell)
        entry = {
            'kind': kind,
            'lesson': re.sub(r'\s*\[.*?\]', '', lesson_cell).strip(),
            'topic': topic_cell,
            'count': lesson_count(count_cell),
        }
        if kind == 'expression' and 'الإملاء' in lesson_cell:
            entry['lesson'] = 'الثالث: التعبير'
            entry['note'] = ('في جدول الدليل كُتب «الإملاء والخط» [كذا]، والموضوع درس تعبير '
                             'كما في صفحة الوحدة وكتاب الطالب.')
        plans[unit_id].append(entry)
    return plans, note_text, (pages.group(1) if pages else '١٨–٢٢')


def parse_objectives(md_path: Path):
    """Return ([(kind, count, objectives, page)], [notes]) from a unit file."""
    lines = md_path.read_text(encoding='utf8').split('\n')
    lessons, page = [], ''
    current = None
    in_section = False
    for line in lines:
        if line.startswith('## الأهداف السلوكية والسقف الزمني'):
            in_section = True
            m = PAGE_RE.search(line)
            page = m.group(1) if m else ''
            continue
        is_ceiling = line.startswith('#') and 'السقف الزمني' in line
        if line.startswith('## ') and not is_ceiling and in_section:
            in_section = False
            current = None
        if is_ceiling:
            in_section = True
            title = line.lstrip('#').strip()
            head, _, ceiling = title.partition('السقف الزمني')
            m = PAGE_RE.search(ceiling)
            try:
                count = lesson_count(ceiling)
            except ValueError:
                count = None  # cut off in the scan (documented in the unit file)
            current = {'kind': kind_of(head), 'count': count, 'objectives': [],
                       'page': m.group(1) if m else page}
            lessons.append(current)
            continue
        if current is None or not in_section:
            continue
        stripped = line.strip()
        m = re.match(r'^(?:[0-9٠-٩]{1,2}[.\-]|-)\s+(.*)$', stripped)
        if m and not line.startswith('   '):
            current['objectives'].append(m.group(1).strip())
        elif stripped and not stripped.startswith('>') and current['objectives'] and line.startswith(' '):
            current['objectives'][-1] += ' ' + stripped
    return lessons


def build():
    table, note, table_pages = parse_semester_table()
    units, report = [], []
    for unit_id, rows in table.items():
        md = GUIDE_DIR / f'{unit_id}.md'
        objectives = parse_objectives(md)
        by_kind: dict[str, list[dict]] = {}
        for item in objectives:
            by_kind.setdefault(item['kind'], []).append(item)
        lessons = []
        for order, row in enumerate(rows, start=1):
            found = by_kind.get(row['kind'], [])
            obj = found.pop(0) if found else None
            if obj is None:
                report.append(f'{unit_id}: no objectives for {row["kind"]}')
            elif obj['count'] is not None and obj['count'] != row['count']:
                report.append(f'{unit_id}: {row["kind"]} ceiling {obj["count"]} on the unit page, '
                              f'{row["count"]} in the semester table (table adopted)')
            lessons.append({
                'order': order,
                'kind': row['kind'],
                'kindLabel': KIND_LABELS[row['kind']],
                'lesson': row['lesson'],
                'topic': row['topic'],
                'lessons': row['count'],
                'objectives': obj['objectives'] if obj else [],
                'guidePages': re.sub(r'\s*[–-]$', '', obj['page'] if obj else '').translate(TO_AR),
                **({'auditNote': 'ملاحظة تدقيق: ' + row['note']} if row.get('note') else {}),
            })
        units.append({
            'unitId': unit_id,
            'guidePart': 1 if unit_id.startswith('p1-') else 2,
            'totalLessons': sum(item['lessons'] for item in lessons),
            'lessons': lessons,
        })
    totals = {f'part{p}': sum(u['totalLessons'] for u in units if u['guidePart'] == p) for p in (1, 2)}
    payload = {
        'schemaVersion': 1,
        'source': 'دليل مدرس اللغة العربية للصف الأول المتوسط (الجزءان الأول والثاني) – الطبعة الرسمية المعتمدة',
        'semesterPlanPages': table_pages.translate(TO_AR),
        'note': note,
        'totals': totals,
        'discrepancies': report,
        'units': units,
    }
    return payload, report


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--check', action='store_true')
    args = ap.parse_args()
    payload, report = build()
    text = json.dumps(payload, ensure_ascii=False, indent=2) + '\n'
    if args.check:
        current = OUTPUT.read_text(encoding='utf8') if OUTPUT.exists() else ''
        if current != text:
            print('teacher_guide_plan.json is stale; run tools/teacher_guide_plan.py', file=sys.stderr)
            return 1
        return 0
    OUTPUT.write_text(text, encoding='utf8')
    for line in report:
        print(line, file=sys.stderr)
    print(f'wrote {len(payload["units"])} unit plans; totals {payload["totals"]}')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
