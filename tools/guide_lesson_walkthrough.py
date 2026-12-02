"""Per-unit lesson walkthroughs of the official teacher's guide.

Every unit of the guide walks the teacher through each lesson after the
unit's «التمهيد»: the lesson's own warm-up, its presentation (العرض / سير العرض),
the vocabulary, the analysis, the rule summary, تقويم اللسان, the handwriting
steps, the oral and written expression steps and the evaluative text. This
module splits those walkthroughs (``docs/teacher-guide/p[12]-u*.md``) into
blocks and assigns each block to the step of the guide's teaching plan
(``guide_teaching_plans.TEACHING_PLANS``) that it describes, so the daily
sheet of a lesson carries the guide's own words under the right step.

Sections that hold exercise or activity answers (حلول الدليل / إجابات الدليل),
the behavioural objectives and the enrichment questions are not walkthrough
text: the app shows them elsewhere (the solutions and the objectives).
"""
from __future__ import annotations

import re
from dataclasses import dataclass, field
from pathlib import Path

HARAKAT_RE = re.compile(r'[\u064B-\u0652\u0640]')
HEADING_RE = re.compile(r'^(#{2,4})\s+(.*)$')
ITEM_RE = re.compile(r'^(?:[-*]\s+|\d+\.\s+)')
BOLD_LABEL_RE = re.compile(r'^\*\*(.+?)\*\*\s*[:：]?\s*')
PAGE_RE = re.compile(r'\(ص\s*([^)]*)\)')

# Level-2 headings that end the last lesson of a unit.
END_RE = re.compile(r'التمرينات الإثرائية|أسئلة (?:للمراجعة|إثرائية)')
# Sub-sections that are answers or objectives, not lesson walkthrough.
EXCLUDED_RE = re.compile(r'تمرين|التمرينات|الأنشطة|نشاط الفهم|حلول|إجابات|الأهداف السلوكية')


def strip(text: str) -> str:
    return HARAKAT_RE.sub('', text)


@dataclass
class Block:
    """One walkthrough paragraph or list item."""
    heading: str
    label: str
    text: str
    part: str  # orthography | handwriting | oral | written | '' (whole lesson)


@dataclass
class LessonWalkthrough:
    kind: str
    pages: str
    blocks: list[Block] = field(default_factory=list)


def _lesson_kind(heading: str) -> str | None:
    h = strip(heading)
    if h.startswith('النص التقويمي'):
        return 'evaluative'
    if not h.startswith('الدرس'):
        return None
    if 'التقويمي' in h:
        return 'evaluative'
    if 'المطالعة' in h:
        return 'reading'
    if 'قواعد' in h:
        return 'grammar'
    if 'الإملاء' in h or 'الاملاء' in h:
        return 'orthography'
    if 'التعبير' in h:
        return 'expression'
    return None


def _part_of(heading: str, current: str) -> str:
    h = strip(heading)
    if re.match(r'^(?:ب\s*[-/]\s*)?الخط\b', h):
        return 'handwriting'
    if re.match(r'^(?:أ\s*[-/]\s*)?الإملاء', h):
        return 'orthography'
    if 'التعبير الشفهي' in h:
        return 'oral'
    if 'التعبير التحريري' in h:
        return 'written'
    return current


SUB_ITEM_RE = re.compile(r'^\s+(?:\d+\.|[-*]|[٠-٩]+\s*-|[أ-ي]\s*-)\s')


def _clean(text: str) -> str:
    text = text.replace('**', '')
    lines = [re.sub(r'[ \t]+', ' ', line).strip() for line in text.split('\n')]
    return '\n'.join(line for line in lines if line)


def _make_block(lines: list[str], heading: str, part: str) -> Block | None:
    raw = ITEM_RE.sub('', lines[0].strip(), count=1)
    body = raw
    for line in lines[1:]:
        # Nested list items stay on their own line; wrapped lines are joined.
        body += ('\n' if SUB_ITEM_RE.match(line) else ' ') + line.strip()
    label = ''
    match = BOLD_LABEL_RE.match(body)
    if match:
        label = _clean(match.group(1)).rstrip(':： ')
        # «أ- التمهيد»، «ب. العرض»، «١- التمهيد» → the step name alone.
        label = re.sub(r'^(?:[أ-ي]|[٠-٩]+|\d+)\s*[-.]\s+', '', label)
        body = body[match.end():]
    text = _clean(body)
    if not text and not label:
        return None
    return Block(heading=heading, label=label, text=text, part=part)


def parse_unit(md_path: Path) -> list[LessonWalkthrough]:
    lines = md_path.read_text(encoding='utf8').split('\n')
    try:
        start = next(i for i, line in enumerate(lines) if re.match(r'^## التمهيد', line))
    except StopIteration:
        return []
    lessons: list[LessonWalkthrough] = []
    current: LessonWalkthrough | None = None
    heading, part, excluded = '', '', False
    pending: list[str] = []

    def flush() -> None:
        nonlocal pending
        if pending and current is not None and not excluded:
            block = _make_block(pending, heading, part)
            if block is not None:
                current.blocks.append(block)
        pending = []

    for line in lines[start + 1:]:
        match = HEADING_RE.match(line)
        if match:
            flush()
            level, title = len(match.group(1)), match.group(2).strip()
            kind = _lesson_kind(title) if level == 2 else None
            if kind:
                pages = PAGE_RE.search(title)
                current = LessonWalkthrough(kind=kind, pages=pages.group(1).strip() if pages else '')
                lessons.append(current)
                heading, excluded = '', False
                part = {'orthography': 'orthography', 'expression': 'oral'}.get(kind, '')
                continue
            if level == 2 and (END_RE.search(title) or current is None):
                if END_RE.search(title):
                    current = None
                continue
            title_clean = PAGE_RE.sub('', title).strip(' —')
            part = _part_of(title_clean, part)
            excluded = bool(EXCLUDED_RE.search(strip(title_clean)))
            heading = title_clean
            continue
        if current is None:
            continue
        stripped = line.strip()
        if not stripped:
            flush()
            continue
        if stripped.startswith('>'):
            # Reviewer blockquotes («ملاحظة تدقيق») are not the guide's words.
            flush()
            continue
        top_level = not line.startswith((' ', '\t'))
        if top_level and (ITEM_RE.match(stripped) or stripped.startswith('**')):
            flush()
        pending.append(line)
    flush()
    return lessons


# Step of each teaching plan that a walkthrough block describes, chosen from its
# bold label (or, for unlabelled paragraphs, its sub-section heading). Patterns
# are tried in order on the diacritic-free label; ``None`` keeps the step of the
# preceding block (the guide's paragraphs continue the step they follow).
STEP_RULES: dict[str, list[tuple[str, str]]] = {
    'reading': [
        (r'الأنموذجية|مدرس', 'model'), (r'الصامتة', 'silent'), (r'الجهرية', 'loud'),
        (r'المفردات|ما بعد النص|في أثناء النص', 'vocab'),
        (r'تحليل|استخلاص|العبر|الشرح', 'analysis'), (r'العرض', 'model'),
    ],
    'grammar-inductive': [
        (r'سير العرض|العرض', 'present'), (r'الربط|الموازنة|المقارنة', 'link'),
        (r'خلاصة|القاعدة|التعميم|تقويم اللسان', 'generalize'), (r'التطبيق', 'apply'),
    ],
    'grammar-deductive': [
        (r'خلاصة|القاعدة|تقويم اللسان', 'rule'), (r'سير العرض|العرض|تفصيل', 'detail'), (r'التطبيق', 'apply'),
    ],
    'grammar-text': [
        (r'سير العرض|العرض|تحليل', 'analyze'), (r'خلاصة|القاعدة|تقويم اللسان', 'rule'), (r'التطبيق', 'apply'),
    ],
    'orthography': [(r'العرض|القاعدة', 'present'), (r'التطبيق', 'apply')],
    'handwriting': [(r'العرض|خطوات', 'present'), (r'المحاكاة', 'imitate'), (r'التقويم', 'assess')],
    'oral-expression': [(r'العرض', 'present'), (r'الأسئلة|حديث', 'talk')],
    'written-expression': [
        (r'اكتب الموضوع|دفتر|كتابة الموضوع|البدء بكتابة', 'write'), (r'العرض|دون|اكتب جمل', 'present'),
    ],
    'evaluative': [
        (r'الأنموذجية|مدرس', 'model'), (r'حياة|إضاءة|ترجمة', 'warmup'), (r'الصامتة', 'silent'), (r'بعد الشرح', 'loud2'), (r'الجهرية', 'loud'),
        (r'شرح|المفردات|حياة|الشاعر|الكاتب|في أثناء النص|ما بعد النص', 'explain'),
        (r'الحفظ|احفظ', 'homework'),
    ],
}

TAMHID_RE = re.compile(r'التمهيد$|^تمهيد$|^المقدمة')
AIDS_RE = re.compile(r'^الوسائل')
METHOD_NOTE_RE = re.compile(r'^تنبيه: اتبع إحدى الخطط')
# Unlabelled paragraphs are classified by their opening words only in plans whose
# guide steps are written as plain numbered sentences.
TEXT_PROBE_PLANS = {'written-expression', 'evaluative'}
STRUCTURAL_RE = re.compile(r'^(?:الوسائل التعليمية\s*[/–-]\s*)?خطوات الدرس$')


# Step that receives a block nothing else claims: the plan's presentation step.
TEACHING_STEP_ORDER = {
    'reading': 'model', 'grammar-inductive': 'present', 'grammar-deductive': 'detail', 'grammar-text': 'analyze',
    'orthography': 'present', 'handwriting': 'present', 'oral-expression': 'present',
    'written-expression': 'present', 'evaluative': 'model',
}


def plan_of(kind: str, part: str, method: str) -> str:
    if kind == 'grammar':
        return f'grammar-{method}'
    if kind == 'orthography':
        return 'handwriting' if part == 'handwriting' else 'orthography'
    if kind == 'expression':
        return 'written-expression' if part == 'written' else 'oral-expression'
    return kind


def classify_block(block: Block, plan_id: str, previous: str | None) -> str:
    """Step id of a walkthrough block, or ``warmup`` / ``aids`` / ``note``."""
    label = strip(block.label)
    text = strip(block.text)
    if AIDS_RE.match(label):
        return 'aids'
    if METHOD_NOTE_RE.match(text) and (not label or 'خطوات' in label):
        return 'note'
    if TAMHID_RE.search(label):
        return 'warmup'
    if re.match(r'^تنبيه', strip(block.heading)) and not label:
        # «تنبيه الدليل» / «تنبيه — مراجعة أهداف الوحدة»: remediation after the lesson.
        return 'note'
    probes = [label] if label else []
    if not label and plan_id in TEXT_PROBE_PLANS:
        if plan_id == 'written-expression' and re.match(r'^مه\S*\s+تمهيد', text):
            return 'warmup'
        probes.append(text[:40])
    if not label:
        probes.append(strip(block.heading))
    for probe in filter(None, probes):
        for pattern, step in STEP_RULES[plan_id]:
            if re.search(pattern, probe):
                return step
    if previous and previous not in ('warmup', 'aids', 'note'):
        return previous
    first = TEACHING_STEP_ORDER[plan_id]
    return first


def split_aids(text: str) -> tuple[str, str]:
    """«السبورة والأقلام الملونة. (تنبيه: اتبع …)» → (aids, note)."""
    match = re.search(r'\s*\((تنبيه:[^)]*)\)\s*$', text)
    if not match:
        return text, ''
    return text[:match.start()].strip(), match.group(1).strip()


def is_structural(block: Block) -> bool:
    """Bare «خطوات الدرس» lines that only announce the steps that follow."""
    return not block.text and bool(STRUCTURAL_RE.match(strip(block.label)))


def block_text(block: Block) -> str:
    if block.label and block.text:
        return f'{block.label}: {block.text}'
    return block.label or block.text


def assign(walk: LessonWalkthrough | None, kind: str, method: str) -> dict[str, dict]:
    """Walkthrough blocks of one lesson grouped per plan: warm-up, aids, notes and steps."""
    plans: dict[str, dict] = {}
    if walk is None:
        return plans
    previous, last_plan = None, None
    for block in walk.blocks:
        plan_id = plan_of(kind, block.part, method)
        if plan_id != last_plan:
            previous, last_plan = None, plan_id
        if is_structural(block):
            continue
        target = classify_block(block, plan_id, previous)
        previous = target
        bucket = plans.setdefault(plan_id, {'warmup': [], 'aids': [], 'notes': [], 'steps': {}, 'aidsNotes': 0})
        if target == 'aids':
            aids, note = split_aids(block.text)
            bucket['aids'].append(aids)
            if note:  # the reminder printed next to the aids becomes a note
                bucket['notes'].append(note)
                bucket['aidsNotes'] += 1
        elif target == 'note':
            bucket['notes'].append(block_text(block) if block.label and 'خطوات' not in block.label else block.text)
        elif target == 'warmup':
            bucket['warmup'].append(block.text if TAMHID_RE.search(strip(block.label)) else block_text(block))
        else:
            bucket['steps'].setdefault(target, []).append(block_text(block))
    return plans
