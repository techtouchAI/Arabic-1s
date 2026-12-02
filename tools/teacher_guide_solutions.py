#!/usr/bin/env python3
"""Attach the official teacher's-guide answers to textbook exercise fragments.

Source of truth: ``docs/teacher-guide/*.md`` — a faithful transcription of the
official, approved teacher's guide (دليل مدرس اللغة العربية للصف الأول المتوسط،
الجزءان الأول والثاني) extracted from ``دليل اللغة العربية/``.

Every guide solution block (headings containing «حلول الدليل» or «إجابات
الدليل») is split into exercises / sub-items and matched to the corresponding
bullet of the unit's exercises topic in ``assets/content/curriculum.json`` by
its section (أولاً/ثانياً…), exercise number and sub-letter. Reviewer remarks
written in the transcription as «ملاحظة تدقيق» are kept apart in
``auditNote`` so they are never confused with the guide's own wording.

Usage::

    python3 tools/teacher_guide_solutions.py          # rewrite the JSON
    python3 tools/teacher_guide_solutions.py --check  # fail if JSON is stale
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
GUIDE_DIR = ROOT / 'docs' / 'teacher-guide'
CURRICULUM = ROOT / 'assets' / 'content' / 'curriculum.json'
OUTPUT = ROOT / 'assets' / 'content' / 'textbook_exercise_solutions.json'

HARAKAT = re.compile(r'[\u064B-\u0652\u0640\u200c\u200f\u200e]')
AR_DIGITS = str.maketrans('٠١٢٣٤٥٦٧٨٩', '0123456789')
SECTIONS = {'أولا': 1, 'ثانيا': 2, 'ثالثا': 3, 'رابعا': 4}
SUB_SEQ = ['أ', 'ب', 'ج', 'د', 'ه', 'و', 'ز']

GUIDE_PART_LABEL = {1: 'دليل المدرس – الجزء الأول', 2: 'دليل المدرس – الجزء الثاني'}


def plain(text: str) -> str:
    return HARAKAT.sub('', text).translate(AR_DIGITS).strip()


def norm_letter(ch: str) -> str:
    return 'ه' if ch.startswith('ه') else ch


# ---------------------------------------------------------------------------
# Guide (markdown) side
# ---------------------------------------------------------------------------

SEC_RE = re.compile(r'^\*\*(أولاً|ثانياً|ثالثاً|رابعاً)')
EX_BOLD_RE = re.compile(r'^\*\*(?:التمرين\s*)?\(([0-9٠-٩]+)\)[^*]*\*\*\s*(.*)$')
EX_LIST_RE = re.compile(r'^(?:-\s*)?\(?([0-9٠-٩]{1,2})\)?\s*[.\-–)]\s*(.*)$')
SUB_RE = re.compile(r'^\s*-\s*(هـ|[أبتثجحدهو])\s*[-–]\s*(.*)$')
PAGE_RE = re.compile(r'ص\s*([0-9٠-٩]{1,3})')


class Chunk:
    def __init__(self, sec, ex, sub):
        self.sec, self.ex, self.sub = sec, ex, sub
        self.lines: list[str] = []
        self.notes: list[str] = []

    def text(self) -> str:
        out = []
        for ln in self.lines:
            s = ln.rstrip()
            if '---' in s and re.fullmatch(r'[\s|:\-]+', s):
                continue  # markdown table separator
            out.append(s)
        txt = '\n'.join(out).strip()
        txt = re.sub(r'\*\*', '', txt)
        txt = re.sub(r'\n{3,}', '\n\n', txt)
        return txt


def split_block(lines: list[str]):
    """Return ordered chunks keyed by (section, exercise, sub)."""
    chunks: dict[tuple, Chunk] = {}
    order: list[tuple] = []
    sec = ex = sub = None
    in_bold = False
    in_note = False

    def get(key):
        if key not in chunks:
            chunks[key] = Chunk(*key)
            order.append(key)
        return chunks[key]

    for raw in lines:
        line = raw.rstrip()
        stripped = line.strip()
        if not stripped:
            in_note = False
            continue
        if stripped.startswith('>'):
            body = stripped.lstrip('>').strip()
            target = chunks[(sec, ex, sub)] if (sec, ex, sub) in chunks else get((sec, ex, None))
            if body.startswith('ملاحظة تدقيق') or not in_note:
                target.notes.append(body)
            else:
                target.notes[-1] += ' ' + body
            in_note = True
            continue
        in_note = False
        m = SEC_RE.match(stripped)
        if m:
            sec = SECTIONS.get(plain(m.group(1)))
            ex = sub = None
            in_bold = False
            rest = re.sub(r'^\*\*[^*]*\*\*', '', stripped).strip()
            if rest:
                get((sec, ex, None)).lines.append(rest)
            continue
        m = EX_BOLD_RE.match(stripped)
        if m and not line.startswith(' '):
            ex = int(m.group(1).translate(AR_DIGITS))
            sub = None
            in_bold = True
            if m.group(2).strip():
                get((sec, ex, None)).lines.append(m.group(2).strip())
            else:
                get((sec, ex, None))
            continue
        m = EX_LIST_RE.match(stripped)
        if m and not line.startswith(' ') and not stripped.startswith('|') and in_bold and ex is not None:
            n = int(m.group(1).translate(AR_DIGITS))
            sub = SUB_SEQ[n - 1] if 0 < n <= len(SUB_SEQ) else None
            get((sec, ex, sub)).lines.append(m.group(2).strip())
            continue
        if m and not line.startswith(' ') and not stripped.startswith('|'):
            ex = int(m.group(1).translate(AR_DIGITS))
            sub = None
            get((sec, ex, None)).lines.append(m.group(2).strip())
            continue
        m = SUB_RE.match(line)
        if m and ex is not None:
            sub = norm_letter(m.group(1))
            get((sec, ex, sub)).lines.append(m.group(2).strip())
            continue
        if line.startswith('  ') and (sec, ex, sub) in chunks:
            chunks[(sec, ex, sub)].lines.append(stripped)
        elif stripped.startswith('|') and sub is not None and (sec, ex, sub) in chunks \
                and chunks[(sec, ex, sub)].lines \
                and (chunks[(sec, ex, sub)].lines[-1].endswith(':') or chunks[(sec, ex, sub)].lines[-1].startswith('|')):
            chunks[(sec, ex, sub)].lines.append(stripped)  # table introduced by this sub-item
        else:
            get((sec, ex, sub if line.startswith(' ') else (None if stripped.startswith('|') else sub))).lines.append(stripped)
    return [chunks[k] for k in order]


def guide_blocks(md_path: Path):
    """Yield (kind, page_label, lines) for each solution block in a unit file."""
    lines = md_path.read_text(encoding='utf8').split('\n')
    seen_grammar = False
    last_page = ''
    i = 0
    while i < len(lines):
        ln = lines[i]
        for pm in PAGE_RE.finditer(ln):
            last_page = pm.group(1)
        if ln.startswith('## ') and 'النص التقويمي' in ln and 'السقف' not in ln and 'حلول' not in ln:
            seen_grammar = True
        if ln.startswith('#') and ('حلول الدليل' in ln or 'إجابات الدليل' in ln) and 'الأنشطة' not in ln:
            level = len(ln) - len(ln.lstrip('#'))
            pages = PAGE_RE.findall(ln)
            if 'القواعد' in ln:
                kind = 'grammar'
            elif 'الإملاء' in ln:
                kind = 'imla'
            elif 'المطالعة' in ln:
                kind = 'reading'
            elif 'التقويمي' in ln:
                kind = 'evaluative'
            else:
                kind = 'evaluative' if seen_grammar else 'reading'
            body = []
            j = i + 1
            while j < len(lines):
                nxt = lines[j]
                if nxt.startswith('#') and (len(nxt) - len(nxt.lstrip('#'))) <= max(level, 3):
                    break
                body.append(nxt)
                j += 1
            page = '–'.join(dict.fromkeys(pages)) if pages else last_page
            yield kind, page, body
            i = j
            continue
        i += 1


# ---------------------------------------------------------------------------
# App (curriculum) side
# ---------------------------------------------------------------------------

B_SEC_RE = re.compile(r'^(أولا|ثانيا|ثالثا|رابعا)[ًَ]*\s*[:：]?\s*(.*)$')
B_EX_RE = re.compile(r'^(?:التمرين\s*\((\d+)\)|\((\d+)\)|(\d{1,2})\s*[-.)\]:]|(\d{1,2})\s|ت\s*(\d)\s*[-:])')
B_SUB_RE = re.compile(r'^(ه|[أبتثجحدو])\s*[-/)]')


def bullet_keys(bullets: list[str]):
    sec = ex = None
    strong = False  # inside an exercise introduced by «التمرين (N)» / «(N)» / «ت N»
    keys = []
    for b in bullets:
        p = plain(b)
        sub = None
        m = B_SEC_RE.match(p)
        if m:
            sec = SECTIONS[m.group(1)]
            ex = None
            strong = False
            p = m.group(2).strip()
        m = B_EX_RE.match(p)
        if m:
            g = m.groups()
            n = int(next(x for x in g if x))
            if g[0] or g[1] or g[4]:
                ex, strong = n, True
            elif strong and ex is not None:
                sub = SUB_SEQ[n - 1] if 0 < n <= len(SUB_SEQ) else None
            else:
                ex = n
        else:
            m = B_SUB_RE.match(p)
            if m and ex is not None:
                sub = norm_letter(m.group(1))
        keys.append((sec, ex, sub))
    return keys


def pick_topic(unit: dict, kind: str):
    words = {'reading': 'المطالعة', 'grammar': 'القواعد', 'imla': 'الإملاء', 'evaluative': 'التقويمي'}[kind]
    cands = [t for t in unit['topics'] if words in t['title'] and t['kind'] == 'exercises']
    if not cands and kind == 'imla':
        cands = [t for t in unit['topics'] if 'الإملاء' in t['title']]
    if not cands and kind == 'reading':
        cands = [t for t in unit['topics'] if 'التحليل' in t['title']]
    if not cands and kind == 'grammar':
        cands = [t for t in unit['topics'] if 'خلاصة القواعد' in t['title']
                 and any(plain(b).startswith('التمرين') for b in t['bullets'])]
    return cands[0] if cands else None


def exercise_start(topic: dict) -> int:
    """In prose/rules topics, exercises follow the lesson text and rule list."""
    if topic['kind'] == 'exercises':
        return 0
    bullets = [plain(b) for b in topic['bullets']]
    for i, b in enumerate(bullets):
        if b.startswith('التمرين') or re.match(r'^ت\s*1', b) or 'تقويم اللسانالتمرينات' in b:
            return i
    if 'الإملاء' in topic['title']:
        # Spelling exercises follow the numbered rule list: the last «1-» before «ب / الخط».
        ones = [i for i, b in enumerate(bullets[:exercise_end(topic)]) if re.match(r'^1\s*[-.]', b)]
        if ones:
            return ones[-1]
    stars = [i for i, b in enumerate(bullets) if b.startswith('*')]
    if stars:
        return stars[-1] + 1
    for i, b in enumerate(bullets):
        if 'نشاط الفهم' in b:
            return i + 1
    return 0


def exercise_end(topic: dict) -> int:
    for i, b in enumerate(topic['bullets']):
        if plain(b).startswith('ب / الخط'):
            return i
    return len(topic['bullets'])


# Manual mapping where the app's extracted text lost an exercise number or the
# guide numbers an item differently from the textbook (each documented in the
# unit's «ملاحظة تدقيق»). Key: (unit, topic, section, exercise, sub) -> bullet.
OVERRIDES = {
    ('p1-u4', 't7', None, 1, None): 1,
    ('p1-u4', 't10', 2, 3, None): 9,
    ('p1-u4', 't10', 3, 2, None): 11,
    ('p2-u4', 't9', 2, 3, None): 13,
    ('p2-u4', 't9', 2, 4, None): 15,
    ('p1-u7', 't7', None, 3, 'أ'): 8,
    # p2-u7 ex.6: the guide numbers the solved example as (1); keep the whole
    # exercise on its heading (the app merges two items per line).
    **{('p2-u7', 't7', None, 6, sub): 26 for sub in ('أ', 'ب', 'ج', 'د', 'ه')},
    ('p2-u6', 't4', None, 3, None): 2,
    ('p2-u6', 't4', None, 4, None): 3,
}


def unit_part(unit_id: str) -> int:
    return 1 if unit_id.startswith('p1-') else 2


def build(curriculum: dict):
    units = {u['id']: u for u in curriculum['units']}
    entries, report = [], []
    for md in sorted(GUIDE_DIR.glob('p[12]-u*.md'), key=lambda p: (p.stem[:2], int(p.stem.split('-u')[1]))):
        unit = units[md.stem]
        part = unit_part(unit['id'])
        for kind, page, body in guide_blocks(md):
            topic = pick_topic(unit, kind)
            if topic is None:
                report.append(f'{unit["id"]}: no topic for {kind} block')
                continue
            chunks = split_block(body)
            start, end = exercise_start(topic), exercise_end(topic)
            keys = [(None, None, None)] * start + bullet_keys(topic['bullets'][start:end]) \
                + [(None, None, None)] * (len(topic['bullets']) - end)
            assigned: dict[int, list[Chunk]] = {}
            for ch in chunks:
                idx = OVERRIDES.get((unit['id'], topic['id'], ch.sec, ch.ex, ch.sub))
                app_secs = {key[0] for key in keys if key[0] is not None}

                def sec_ok(key_sec, ch=ch, app_secs=app_secs):
                    if ch.sec is None or ch.sec not in app_secs:
                        return True
                    return key_sec == ch.sec or (ch.sec == 1 and key_sec is None)

                if idx is None and ch.sub is not None:
                    for cand in ((ch.sec, ch.ex, ch.sub), (None, ch.ex, ch.sub)):
                        if cand in keys and sec_ok(cand[0]):
                            idx = keys.index(cand)
                            break
                if idx is None:
                    for cand in ((ch.sec, ch.ex, None), (None, ch.ex, None)):
                        if cand in keys and sec_ok(cand[0]):
                            idx = keys.index(cand)
                            break
                if idx is None and ch.ex is not None:
                    pat = re.compile(rf'(?:ت\s*{ch.ex}\s*[-:]|التمرين\s*\({ch.ex}\)|(?:^|\s){ch.ex}\s*:)')
                    hits = [k for k in range(start, end) if sec_ok(keys[k][0]) and pat.search(plain(topic['bullets'][k]))]
                    idx = hits[0] if hits else None
                if idx is None and ch.ex is not None:
                    hits = [k for k, key in enumerate(keys) if key[1] == ch.ex and key[2] is None and sec_ok(key[0])]
                    idx = hits[0] if hits else None
                if idx is None and ch.ex is None:
                    idx = start
                if idx is None:
                    report.append(f'{unit["id"]}/{topic["id"]}: unmatched chunk sec={ch.sec} ex={ch.ex} sub={ch.sub}: {ch.text()[:60]}')
                    idx = start
                assigned.setdefault(idx, []).append(ch)
            for idx in sorted(assigned):
                parts, notes = [], []
                for ch in assigned[idx]:
                    t = ch.text()
                    label = ''
                    if len(assigned[idx]) > 1 or keys[idx][1] != ch.ex or (ch.sub and keys[idx][2] != ch.sub):
                        bits = []
                        if ch.sec:
                            bits.append(['', 'أولاً', 'ثانياً', 'ثالثاً', 'رابعاً'][ch.sec])
                        if ch.ex is not None:
                            bits.append(f'({ch.ex})'.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')))
                        if ch.sub:
                            bits.append(ch.sub + '-')
                        label = ' '.join(bits)
                    if t:
                        parts.append(f'{label}: {t}' if label else t)
                    notes.extend(ch.notes)
                answer = '\n'.join(parts).strip()
                if not answer and not notes:
                    continue
                entry = {
                    'unitId': unit['id'],
                    'topicId': topic['id'],
                    'bulletIndex': idx,
                    'prompt': topic['bullets'][idx],
                    'status': 'answered' if answer else 'insufficient',
                    'answer': answer,
                    'sourceTopicIds': [topic['id']],
                    'source': 'teacher_guide',
                    'guidePart': part,
                    'guidePages': page.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')),
                }
                if not answer:
                    entry['reason'] = 'لا يورد دليل المدرس حلاً لهذه الفقرة.'
                if notes:
                    entry['auditNote'] = '\n'.join(notes)
                entries.append(entry)
    return entries, report


ACT_ITEM_RE = re.compile(r'^-\s*\*\*(نشاط[^*]*)\*\*\s*(.*)$')


def activity_blocks(md_path: Path):
    """Yield (label, page, text) for «ما قبل النص» and activity answers."""
    lines = md_path.read_text(encoding='utf8').split('\n')
    last_page = ''
    i = 0
    while i < len(lines):
        ln = lines[i]
        for pm in PAGE_RE.finditer(ln):
            last_page = pm.group(1)
        if not ln.startswith('#'):
            i += 1
            continue
        level = len(ln) - len(ln.lstrip('#'))
        j = i + 1
        body = []
        while j < len(lines) and not (lines[j].startswith('#') and len(lines[j]) - len(lines[j].lstrip('#')) <= level):
            body.append(lines[j])
            j += 1
        pages = PAGE_RE.findall(ln)
        page = '–'.join(dict.fromkeys(pages)) if pages else last_page
        title = ln.lstrip('#').strip()
        if title.startswith('ما قبل النص'):
            text = '\n'.join(b.rstrip() for b in body).strip()
            if text:
                yield 'pre', page, text
        elif title.startswith('نشاط الفهم'):
            text = '\n'.join(b.rstrip() for b in body).strip()
            if text:
                yield 'fahm', page, text
        elif title.startswith('الأنشطة'):
            cur, buf = None, []
            for b in body + ['- **نشاط_END**']:
                m = ACT_ITEM_RE.match(b.strip()) if not b.startswith('  ') else None
                if m:
                    if cur and buf:
                        yield cur, page, '\n'.join(buf).strip()
                    lab = plain(m.group(1))
                    has1, has2 = '1' in lab, '2' in lab
                    cur = 'fahm' if 'الفهم' in lab else ('n12' if has1 and has2 else ('n2' if has2 else 'n1'))
                    buf = [m.group(2).strip()] if m.group(2).strip() else []
                    if cur == 'n12':
                        buf.insert(0, 'نشاط (١) و(٢):')
                    if lab == 'نشاط_END':
                        break
                elif cur and b.strip():
                    buf.append(b.strip())
        i += 1


EXPR_ITEM_RE = re.compile(r'^\s{2,}([0-9٠-٩]{1,2})\.\s+(.*)$')


def expression_answers(md_path: Path):
    """Yield (number, page, text, notes) for the guide's oral-expression answers."""
    lines = md_path.read_text(encoding='utf8').split('\n')
    page = ''
    in_lesson = in_oral = in_answers = False
    items: list[list] = []
    for ln in lines:
        if ln.startswith('## '):
            in_lesson = ln.startswith('## الدرس الثالث: التعبير')
            in_oral = in_answers = False
            if in_lesson:
                pages = PAGE_RE.findall(ln)
                page = pages[0] if pages else ''
            continue
        if not in_lesson:
            continue
        if ln.startswith('### '):
            in_oral = 'التعبير الشفهي' in ln
            in_answers = False
            continue
        if not in_oral:
            continue
        if ln.startswith('- **') and 'الأسئلة:**' in ln and ('إجابة' in ln or 'الإجابة' in ln):
            in_answers = True
            continue
        if not in_answers:
            continue
        if ln.startswith('- '):
            in_answers = False
            continue
        if ln.strip().startswith('>'):
            if items:
                items[-1][3].append(ln.strip().lstrip('>').strip())
            continue
        m = EXPR_ITEM_RE.match(ln)
        if m:
            items.append([int(m.group(1).translate(AR_DIGITS)), page, [m.group(2).strip()], []])
        elif items and ln.strip() and ln.startswith('     '):
            items[-1][2].append(ln.strip())
        elif items and ln.strip().startswith('('):
            items[-1][3].append(ln.strip().strip('()'))
    for n, pg, text, notes in items:
        yield n, pg, '\n'.join(text), notes


def build_expression(curriculum: dict):
    units = {u['id']: u for u in curriculum['units']}
    entries, report = [], []
    for md in sorted(GUIDE_DIR.glob('p[12]-u*.md'), key=lambda p: (p.stem[:2], int(p.stem.split('-u')[1]))):
        unit = units[md.stem]
        answers = list(expression_answers(md))
        if not answers:
            continue
        topic = next((t for t in unit['topics'] if t['title'].startswith('التعبير')), None)
        if topic is None:
            report.append(f'{unit["id"]}: no expression topic for guide answers')
            continue
        bullets = [plain(b) for b in topic['bullets']]
        oral_end = next((i for i, b in enumerate(bullets) if b.startswith('ثانيا')), len(bullets))
        numbered = {}
        for i, b in enumerate(bullets[:oral_end]):
            m = re.match(r'^(\d{1,2})\s*[-.]', b)
            if m and int(m.group(1)) not in numbered:
                numbered[int(m.group(1))] = i
        for n, page, text, notes in answers:
            idx = numbered.get(n)
            if idx is None:
                report.append(f'{unit["id"]}/{topic["id"]}: no oral-expression question {n}')
                continue
            entry = {
                'unitId': unit['id'], 'topicId': topic['id'], 'field': 'bullets', 'bulletIndex': idx,
                'prompt': topic['bullets'][idx], 'status': 'answered', 'answer': text,
                'sourceTopicIds': [topic['id']], 'source': 'teacher_guide',
                'guidePart': unit_part(unit['id']),
                'guidePages': page.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')),
            }
            if notes:
                entry['auditNote'] = '\n'.join(notes)
            entries.append(entry)
    return entries, report


def activity_target(unit: dict, label: str):
    tests = {
        'n1': lambda p: 'نشاط 1' in p or re.match(r'^نشاط\s*1', p),
        'n2': lambda p: 'نشاط 2' in p or re.match(r'^نشاط\s*2', p),
        'fahm': lambda p: 'نشاط الفهم' in p,
        'pre': lambda p: 'ما قبل النص' in p,
    }
    starts = {
        'n1': lambda p: re.match(r'^نشاط\s*1', p),
        'n2': lambda p: re.match(r'^نشاط\s*2', p),
        'fahm': lambda p: p.startswith('نشاط الفهم'),
        'pre': lambda p: p.startswith('ما قبل النص'),
    }
    order = ['n1', 'n2'] if label == 'n12' else [label]
    frags = [(t, field, k, plain(frag)) for t in unit['topics']
             for field in ('bullets', 'listItems') for k, frag in enumerate(t.get(field, []))]
    for table in (starts, tests):
        for lab in order:
            for t, field, k, p in frags:
                if table[lab](p):
                    return t, field, k
    return None


def build_activities(curriculum: dict, taken: set):
    units = {u['id']: u for u in curriculum['units']}
    entries, report = [], []
    for md in sorted(GUIDE_DIR.glob('p[12]-u*.md'), key=lambda p: (p.stem[:2], int(p.stem.split('-u')[1]))):
        unit = units[md.stem]
        merged: dict[tuple, list] = {}
        for label, page, text in activity_blocks(md):
            tgt = activity_target(unit, label)
            if tgt is None:
                report.append(f'{unit["id"]}: no app fragment for activity {label}')
                continue
            t, field, k = tgt
            key = (t['id'], field, k)
            if key in taken:
                continue
            merged.setdefault(key, [t, field, k, page, []])[4].append(text)
        for (tid, field, k), (t, _, _, page, texts) in merged.items():
            notes = []
            body = []
            for txt in texts:
                for ln in txt.split('\n'):
                    if ln.strip().startswith('>'):
                        notes.append(ln.strip().lstrip('>').strip())
                    else:
                        body.append(ln)
            answer = re.sub(r'\*\*', '', '\n'.join(body)).strip()
            entry = {
                'unitId': unit['id'], 'topicId': tid, 'field': field, 'bulletIndex': k,
                'prompt': t[field][k], 'status': 'answered', 'answer': answer,
                'sourceTopicIds': [tid], 'source': 'teacher_guide', 'guidePart': unit_part(unit['id']),
                'guidePages': page.translate(str.maketrans('0123456789', '٠١٢٣٤٥٦٧٨٩')),
            }
            if notes:
                entry['auditNote'] = '\n'.join(notes)
            entries.append(entry)
    return entries, report


BREAK_RE = re.compile(r'^(?:[-–•|>]|\*\*|[0-9٠-٩]{1,2}\s*[-.)]|\([0-9٠-٩]{1,2}\)|(?:ه|هـ|[أبتثجحدو])\s*[-/)]|نشاط|(?:أولاً|ثانياً|ثالثاً|رابعاً)|الشمسية|القمرية)')


def unwrap(text: str) -> str:
    """Join hard-wrapped guide lines; keep breaks before list items, labels and table rows."""
    out: list[str] = []
    for raw in text.split('\n'):
        line = raw.strip()
        if not line:
            continue
        if out and not BREAK_RE.match(line) and not out[-1].startswith('|'):
            out[-1] = out[-1] + ' ' + line
        else:
            out.append(line)
    return '\n'.join(out)


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('--check', action='store_true')
    ap.add_argument('--report', action='store_true')
    args = ap.parse_args()
    curriculum = json.loads(CURRICULUM.read_text(encoding='utf8'))
    entries, report = build(curriculum)
    taken = {(e['topicId'], e.get('field', 'bullets'), e['bulletIndex']) for e in entries}
    taken_by_unit = {(e['unitId'], e['topicId'], e.get('field', 'bullets'), e['bulletIndex']) for e in entries}
    act_entries, act_report = build_activities(curriculum, set())
    act_entries = [e for e in act_entries
                   if (e['unitId'], e['topicId'], e['field'], e['bulletIndex']) not in taken_by_unit]
    entries += act_entries
    report += act_report
    expr_entries, expr_report = build_expression(curriculum)
    known = {(e['unitId'], e['topicId'], e.get('field', 'bullets'), e['bulletIndex']) for e in entries}
    entries += [e for e in expr_entries if (e['unitId'], e['topicId'], e['field'], e['bulletIndex']) not in known]
    report += expr_report
    for e in entries:
        e.setdefault('field', 'bullets')
        e['answer'] = re.sub(r'^\(ص\s*[0-9٠-٩]+\)\s*', '', unwrap(e['answer']))
        if e.get('auditNote'):
            e['auditNote'] = unwrap(e['auditNote']).replace('**', '')
    order = ['unitId', 'topicId', 'field', 'bulletIndex', 'prompt', 'status', 'answer', 'reason',
             'sourceTopicIds', 'source', 'guidePart', 'guidePages', 'auditNote']
    entries = [{k: e[k] for k in order if k in e} for e in entries]
    entries.sort(key=lambda e: (e['unitId'][:2], int(e['unitId'].split('-u')[1]),
                                int(e['topicId'][1:]), e.get('field', 'bullets'), e['bulletIndex']))
    payload = {
        'schemaVersion': 2,
        'source': 'دليل مدرس اللغة العربية للصف الأول المتوسط (الجزءان الأول والثاني) – الطبعة الرسمية المعتمدة',
        'note': 'الإجابات منقولة من دليل المدرس الرسمي كما وردت؛ وملاحظات التدقيق (auditNote) إضافة توضيحية لا تغيّر نص الدليل.',
        'entries': entries,
    }
    text = json.dumps(payload, ensure_ascii=False, indent=2) + '\n'
    if args.report or report:
        for r in report:
            print(r, file=sys.stderr)
    if args.check:
        current = OUTPUT.read_text(encoding='utf8') if OUTPUT.exists() else ''
        if current != text:
            print('textbook_exercise_solutions.json is stale; run tools/teacher_guide_solutions.py', file=sys.stderr)
            return 1
        return 0
    OUTPUT.write_text(text, encoding='utf8')
    print(f'wrote {len(entries)} guide solution entries ({len(report)} report lines)')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
