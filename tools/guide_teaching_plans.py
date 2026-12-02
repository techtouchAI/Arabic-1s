"""Teaching plans of the official teacher's guide and the daily sessions built from them.

The guide (دليل المدرس، «خامساً: خطط تدريسية»، ص ٢٣–٢٨) prescribes a separate
plan for every lesson type: reading, grammar (three methods the teacher chooses
from), orthography, handwriting, oral and written expression and the evaluative
text. ``TEACHING_PLANS`` reproduces those plans verbatim from
``docs/teacher-guide/00-intro.md``; ``tools/test_teacher_guide_plan.py`` checks
every string against the transcription so nothing here can drift from the guide.

``build_sessions`` turns one guide lesson of a unit (its kind and its lesson
count from the semester table) into the daily sessions of that lesson: each
session lists the guide steps taught in it, and each step names the exact
textbook fragments (topic, bullet range, side-notes, تقويم اللسان) that belong
to it. Every fragment of the unit's guide lessons is placed exactly once.
"""
from __future__ import annotations

import re

HARAKAT_RE = re.compile(r'[\u064B-\u0652\u0640]')


def _strip(text: str) -> str:
    return HARAKAT_RE.sub('', text)


def _step(step_id: str, label: str, text: str = '') -> dict:
    return {'id': step_id, 'label': label, 'text': text}


# Verbatim from «خامساً: خطط تدريسية» (00-intro.md). ``pages`` are guide pages.
TEACHING_PLANS: dict[str, dict] = {
    'reading': {
        'title': 'خطة لتدريس المطالعة بالأسلوب التكاملي',
        'subject': 'المطالعة والنصوص',
        'pages': '٢٣',
        'generalGoals': ('زيادة القدرة على القراءة الصحيحة السريعة الواعية وتنمية المهارات اللازمة لأنواع '
                         'القراءة الصامتة والجهرية، بمراعاة الدقة في فهم المعاني وتتبعها واستيعاب الأفكار وصحة النطق '
                         'وجودة الإلقاء والسلامة من أخطاء الضبط.'),
        'specificGoalsRule': 'تحدد من ضمن النص.',
        'aids': 'يستعمل المدرس ما تيسر له من الوسائل من سبورة وأقلام ملونة وغيرها.',
        'steps': [
            _step('tamhid', 'التمهيد', 'يعتمد المدرس على التمهيد الموجود في بداية الوحدة ويمكنه صياغته على شكل أسئلة'),
            _step('model', 'قراءة المدرس الأنموذجية',
                  'قراءة جهرية بصوت واضح يسمعه الجميع مراعياً تقطيع العبارات وبصورة معبرة عن المعنى'),
            _step('silent', 'القراءة الصامتة للطلبة',
                  'بالعين من غير همس أو تحريك الشفة؛ ووقتها يحدده طول الموضوع وطبيعته ونوعية مفرداته'),
            _step('vocab', 'شرح المفردات اللغوية', 'يثبت المدرس المفردات الصعبة ويوضح معناها بشكل مبسط'),
            _step('loud', 'القراءة الجهرية للطلبة', 'تأخذ معظم وقت الدرس؛ يقرأ أولاً أقدر الطلبة'),
            _step('analysis', 'استخلاص الدروس والعبر وتحليل النص', 'يوجه المدرس بعض الأسئلة إلى طلبته ليحلل النص'),
            _step('homework', 'الواجب البيتي', 'يطلب المدرس إلى طلبته حل التمرينات الخاصة بالموضوع'),
        ],
    },
    'grammar-inductive': {
        'title': 'الطريقة الاستقرائية',
        'subject': 'قواعد اللغة العربية',
        'pages': '٢٤',
        'generalGoals': 'ضبط حركات ما يكتب وما يلفظ، وتفهم صيغ اللغة العربية.',
        'aids': 'السبورة والأقلام الملونة.',
        'steps': [
            _step('tamhid', 'التمهيد', 'مراجعة الدرس السابق أو معلومات درس القراءة على شكل أسئلة تكتب أجوبتها على السبورة'),
            _step('present', 'العرض', 'تؤخذ الأمثلة من نص المطالعة الموجود في بداية الوحدة وتثبت على السبورة'),
            _step('link', 'الربط أو التداعي أو المقارنة أو الموازنة'),
            _step('generalize', 'التعميم', 'استنتاج القاعدة وتفصيلها وكتابتها على السبورة بخط واضح وجميل ومفصل'),
            _step('apply', 'التطبيق', 'يكتب المدرس عدة أمثلة ويختبر طلبته'),
            _step('homework', 'الواجب البيتي', 'حل التمرينات'),
        ],
    },
    'grammar-deductive': {
        'title': 'الطريقة القياسية (الاستنتاجية)',
        'subject': 'قواعد اللغة العربية',
        'pages': '٢٤–٢٥',
        'generalGoals': 'ضبط حركات ما يكتب وما يلفظ، وتفهم صيغ اللغة العربية.',
        'aids': 'السبورة والأقلام الملونة.',
        'steps': [
            _step('tamhid', 'التمهيد'),
            _step('rule', 'عرض القاعدة'),
            _step('detail', 'تفصيل القاعدة'),
            _step('apply', 'التطبيق'),
        ],
    },
    'grammar-text': {
        'title': 'طريقة النص',
        'subject': 'قواعد اللغة العربية',
        'pages': '٢٥',
        'generalGoals': 'ضبط حركات ما يكتب وما يلفظ، وتفهم صيغ اللغة العربية.',
        'aids': 'السبورة والأقلام الملونة.',
        'steps': [
            _step('tamhid', 'التمهيد'),
            _step('write', 'كتابة النص على السبورة وقراءته',
                  'وتكتب المفردات أو الجمل موضوع الدرس بالأقلام الملونة'),
            _step('analyze', 'تحليل النص', 'توضيح ما يتضمنه من قيم وتوجيهات، والنفاذ إلى القاعدة'),
            _step('rule', 'القاعدة والتعميم'),
            _step('apply', 'التطبيق', 'على أمثلة إضافية، أو تأليف جمل حول القاعدة'),
        ],
    },
    'orthography': {
        'title': 'خطة تدريس الإملاء',
        'subject': 'الإملاء',
        'pages': '٢٦',
        'generalGoals': ('تدريب الطلبة على الصواب في الكتابة، وتعويدهم دقة الملاحظة وقوة الانتباه وأدب الاستماع لما '
                         'يقرأ عليهم، واختبار معلوماتهم الكتابية واكتشاف مواطن الضعف ومعالجتها، وتمرينهم على حب النظام '
                         'والترتيب والنظافة وإنماء الثروة اللفظية، وتحسين الأساليب الكتابية.'),
        'aids': 'السبورة والأقلام الملونة.',
        'steps': [
            _step('tamhid', 'التمهيد', 'أسئلة عن المادة السابقة، وتؤخذ مادة الإملاء من النص الرئيس'),
            _step('present', 'عرض القاعدة وتفصيلها', 'بضرب الأمثلة المهمة'),
            _step('apply', 'التطبيق', 'يكتب المدرس نصاً ويطلب إلى طلبته استخراج القاعدة الإملائية'),
            _step('homework', 'الواجب البيتي', 'حل التمرينات الخاصة بالموضوع'),
        ],
    },
    'handwriting': {
        'title': 'خطة تدريس الخط',
        'subject': 'الخط',
        'pages': '٢٧',
        # The handwriting plan has no goals of its own; it is the second part of the
        # «الإملاء والخط» lesson, whose general goals include «تحسين الأساليب الكتابية».
        'generalGoalsFrom': 'orthography',
        'aids': 'الأقلام الملونة والدفتر.',
        'steps': [
            _step('tamhid', 'التمهيد', 'تهيئة أدوات الكتابة: الأقلام الملونة والدفتر'),
            _step('present', 'العرض', 'كتابة الأنموذج على السبورة بخط واضح وجميل، وتقسيم السبورة قسمين: للأنموذج '
                                      'وللحروف التي تحتاج إلى توضيح'),
            _step('imitate', 'المحاكاة وكتابة الخط', 'يدرس الخط بوصفه مهارة لا فناً؛ فلا يُعرّج على أنواع الخط'),
            _step('assess', 'التقويم', 'يمر المدرس بين صفوف الطلبة ليرشد كل طالب إلى مواطن الخطأ ومعالجة أبرز الأخطاء'),
        ],
    },
    'oral-expression': {
        'title': 'خطة تدريس التعبير الشفهي',
        'subject': 'التعبير الشفهي',
        'pages': '٢٦',
        'generalGoals': ('الإحاطة بالفهم السليم للحياة، وفصاحة الأسلوب في التعبير، وحسن الاستشهاد بالنصوص، والتدرج في '
                         'عرض الفكرة ابتداء بالمقدمة وانتهاء بالخاتمة، وإرهاف الحس الفني، وإنماء الثروة اللفظية.'),
        'specificGoalsRule': 'تشتق من الموضوع.',
        'aids': 'السبورة.',  # «عرض المادة: الموضوع مع عناصره الأساسية على السبورة»
        'steps': [
            _step('tamhid', 'المقدمة أو التمهيد'),
            _step('present', 'عرض المادة', 'الموضوع مع عناصره الأساسية على السبورة'),
            _step('talk', 'حديث الطلبة', 'المرحلة الأساسية من التعبير الشفهي'),
        ],
    },
    'written-expression': {
        'title': 'خطة تدريس التعبير التحريري',
        'subject': 'التعبير التحريري',
        'pages': '٢٧',
        # The written-expression plan lists steps only; the guide states the
        # expression goals once, under the oral-expression plan.
        'generalGoalsFrom': 'oral-expression',
        'aids': 'دفتر التعبير.',  # «كتابة الموضوع تحريرياً في دفتر التعبير»
        'steps': [
            _step('tamhid', 'المقدمة أو التمهيد'),
            _step('present', 'عرض المادة', 'مع التنبيه على العناية بالفكرة من حيث تسلسلها وترابط أجزائها وتدرجها، '
                                            'والانسجام التام بين العبارات من غير اضطراب ولا تناقض ولا حشو ولا تكرار'),
            _step('write', 'كتابة الموضوع تحريرياً في دفتر التعبير'),
        ],
    },
    'evaluative': {
        'title': 'خطة تدريس النص التقويمي',
        'subject': 'النص التقويمي',
        'pages': '٢٨',
        'generalGoals': 'تذوق الجمال، وعمق الفكرة، وخصب الخيال، وزيادة الثروة اللغوية والمتعة النفسية.',
        'specificGoals': 'سلامة النطق وضبط الحركات، والقراءة المصورة للمعنى، وفهم المعنى.',
        'aids': 'يستعمل المدرس ما تيسر له من الوسائل من سبورة وأقلام ملونة وغيرها.',
        'steps': [
            _step('tamhid', 'التمهيد', 'ترجمة لحياة كاتب النص، أو مراجعة الأفكار الموجودة بالنص الرئيس'),
            _step('model', 'قراءة المدرس الأنموذجية'),
            _step('silent', 'القراءة الصامتة للطلبة'),
            _step('loud', 'القراءة الجهرية للطلبة', 'يقرأ الطالب الواحد عدداً من الأبيات لا يتجاوز ثلاثة أو أربعة '
                                                     'أبيات إن كان النص شعرياً، أو بعض الأسطر إن كان نثرياً'),
            _step('explain', 'شرح المعنى', 'الشرح التفصيلي: تثبيت المفردات الصعبة، وتقسيم المقطوعة أو النص على وحدات '
                                          'تبعاً للمعنى، ثم شرح المعنى العام، واستخلاص الفوائد'),
            _step('loud2', 'القراءة الجهرية للطلبة', 'بعد الشرح، من غير مقاطعة'),
            _step('homework', 'الواجب البيتي', 'يحدد المدرس الأبيات المطلوبة للحفظ إن كان نصاً شعرياً، ويطلب حل '
                                              'التمرينات الخاصة بالنص التقويمي'),
        ],
    },
}

# Where the aids come from when the plan has no «الوسائل التعليمية» line of its own:
#   unit-pages   — every grammar and orthography lesson page says «السبورة والأقلام الملونة.»
#   plan-steps   — the tools named in the plan's own steps (expression, handwriting)
#   reading-plan — the evaluative text is taught with the reading plan's steps and aids
AIDS_SOURCES = {
    'grammar-inductive': 'unit-pages', 'grammar-deductive': 'unit-pages', 'grammar-text': 'unit-pages',
    'orthography': 'unit-pages', 'handwriting': 'plan-steps', 'oral-expression': 'plan-steps',
    'written-expression': 'plan-steps', 'evaluative': 'reading-plan',
}

# The three grammar methods of the guide (ص ٢٤–٢٥). The default is the inductive
# method — the only one the guide details completely (warm-up source, examples from
# the reading text, homework) — and the teacher can switch to the others in the
# app. The guide's own remark (ص ٥) is shown next to the choice:
# «طريقة النص هي المثلى هنا؛ لأنها تحقق غايات هذا المنهج أكثر من سواها».
GRAMMAR_METHODS = ('inductive', 'deductive', 'text')
DEFAULT_GRAMMAR_METHOD = 'inductive'

# Which guide step receives each kind of textbook fragment, per plan. The guide
# makes the exercises the homework («الواجب البيتي: حل التمرينات») wherever the
# plan has that step; plans without it apply them in «التطبيق».
CONTENT_STEP = {
    'reading': {'opener': 'tamhid', 'text': 'model', 'analysis': 'analysis', 'exercises': 'homework'},
    'grammar-inductive': {'explanation': 'present', 'rules': 'generalize', 'exercises': 'homework'},
    'grammar-deductive': {'rules': 'rule', 'explanation': 'detail', 'exercises': 'apply'},
    'grammar-text': {'explanation': 'analyze', 'rules': 'rule', 'exercises': 'apply'},
    'orthography': {'rule': 'present', 'exercises': 'homework'},
    'handwriting': {'handwriting': 'present'},
    'oral-expression': {'oral': 'present'},
    'written-expression': {'written': 'present'},
    'evaluative': {'text': 'model', 'exercises': 'homework'},
}

# Steps taught in each session when a plan spans ``n`` lessons (السقف الزمني).
# Step «التمهيد» always opens a session in its own sheet field (``warmup``), so
# «العرض» of every sheet starts at step ٢. It is listed for reading only so the
# unit opener of the textbook joins the warm-up of the lesson's first session.
SESSION_STEPS = {
    'reading': {
        1: [['tamhid', 'model', 'silent', 'vocab', 'loud', 'analysis', 'homework']],
        2: [['tamhid', 'model', 'silent', 'vocab'], ['loud', 'analysis', 'homework']],
    },
    'grammar-inductive': {
        1: [['present', 'link', 'generalize', 'apply', 'homework']],
        2: [['present', 'link', 'generalize'], ['apply', 'homework']],
        3: [['present', 'link'], ['generalize'], ['apply', 'homework']],
    },
    'grammar-deductive': {
        1: [['rule', 'detail', 'apply']],
        2: [['rule', 'detail'], ['apply']],
        3: [['rule'], ['detail'], ['apply']],
    },
    'grammar-text': {
        1: [['write', 'analyze', 'rule', 'apply']],
        2: [['write', 'analyze'], ['rule', 'apply']],
        3: [['write', 'analyze'], ['rule'], ['apply']],
    },
    'evaluative': {
        1: [['model', 'silent', 'loud', 'explain', 'loud2', 'homework']],
        2: [['model', 'silent', 'loud'], ['explain', 'loud2', 'homework']],
    },
}


def plan_general_goals(plan_id: str) -> str:
    plan = TEACHING_PLANS[plan_id]
    return plan.get('generalGoals') or TEACHING_PLANS[plan['generalGoalsFrom']]['generalGoals']


def _ref(topic: dict, start: int, end: int, *, side_notes: bool, taqwim: bool) -> dict:
    return {
        'topicId': topic['id'],
        'bulletStart': start,
        'bulletEnd': end,
        'listItems': side_notes and bool(topic.get('listItems') or topic.get('listTitle')),
        'taqwim': taqwim and bool(topic.get('taqwim')),
    }


def _whole(topic: dict) -> dict:
    return _ref(topic, 0, len(topic.get('bullets') or []), side_notes=True, taqwim=True)


def _first(bullets: list[str], predicate, start: int = 0, end: int | None = None) -> int | None:
    end = len(bullets) if end is None else end
    for index in range(start, end):
        if predicate(_strip(bullets[index]).strip()):
            return index
    return None


def classify(unit: dict, kind: str) -> dict[str, list[dict]]:
    """Textbook fragments of one guide lesson, grouped by their role in the plans."""
    roles: dict[str, list[dict]] = {}

    def add(role: str, ref: dict) -> None:
        if ref['bulletEnd'] > ref['bulletStart'] or ref['listItems'] or ref['taqwim']:
            roles.setdefault(role, []).append(ref)

    for topic in unit['topics']:
        category, topic_kind = topic['category'], topic['kind']
        bullets = topic.get('bullets') or []
        if kind == 'reading' and category in ('opener', 'reading'):
            if category == 'opener':
                add('opener', _whole(topic))
            elif topic_kind == 'exercises':
                add('exercises', _whole(topic))
            elif 'التحليل' in topic['title']:
                add('analysis', _whole(topic))
            else:
                add('text', _whole(topic))
        elif kind == 'grammar' and category == 'grammar':
            if topic_kind == 'exercises':
                add('exercises', _whole(topic))
            elif topic_kind == 'rules':
                has_exercise_topic = any(t['category'] == 'grammar' and t['kind'] == 'exercises'
                                         for t in unit['topics'])
                split = None if has_exercise_topic else _first(bullets, lambda s: s.startswith('التمرين'))
                if split is None:
                    add('rules', _whole(topic))
                else:  # the summary topic also carries the exercises (p1-u8)
                    add('rules', _ref(topic, 0, split, side_notes=True, taqwim=True))
                    add('exercises', _ref(topic, split, len(bullets), side_notes=False, taqwim=False))
            else:
                add('explanation', _whole(topic))
        elif kind == 'orthography' and category == 'orthography':
            khatt = _first(bullets, lambda s: re.match(r'^ب\s*/\s*الخ', s) is not None)
            khatt = len(bullets) if khatt is None else khatt
            starts = [i for i in range(khatt)
                      if re.match(r'^(ت\s*1|1\s*-)', _strip(bullets[i]).strip())]
            exercises = starts[-1] if starts else khatt
            add('rule', _ref(topic, 0, exercises, side_notes=True, taqwim=True))
            add('exercises', _ref(topic, exercises, khatt, side_notes=False, taqwim=False))
            add('handwriting', _ref(topic, khatt, len(bullets), side_notes=False, taqwim=False))
        elif kind == 'expression' and category == 'expression':
            written = _first(bullets, lambda s: 'التحريري' in s and s.startswith('ثاني'))
            written = len(bullets) if written is None else written
            add('oral', _ref(topic, 0, written, side_notes=True, taqwim=True))
            add('written', _ref(topic, written, len(bullets), side_notes=False, taqwim=False))
        elif kind == 'evaluative' and category == 'evaluative':
            add('exercises' if topic_kind == 'exercises' else 'text', _whole(topic))
    return roles


def _session(plan_id: str, step_ids: list[str], roles: dict[str, list[dict]], walk: dict | None = None,
             *, first: bool = True, last: bool = True) -> dict:
    """One daily session: the plan steps it covers, with the textbook fragments
    and the unit's own guide walkthrough (``walk``) placed under each step."""
    plan = TEACHING_PLANS[plan_id]
    walk = walk or {}
    guide_steps = walk.get('steps', {})
    mapping = CONTENT_STEP[plan_id]
    position = {step['id']: index + 1 for index, step in enumerate(plan['steps'])}
    steps = []
    warmup_content: list[dict] = []
    for step_id in step_ids:
        step = next(s for s in plan['steps'] if s['id'] == step_id)
        content = [ref for role, target in mapping.items() if target == step_id for ref in roles.get(role, [])]
        if step_id == 'tamhid':
            # The warm-up has its own sheet field; its textbook text goes there.
            warmup_content.extend(content)
            continue
        steps.append({
            'plan': plan_id,
            'number': position[step_id],
            'label': step['label'],
            'text': '' if step_id == 'tamhid' else step['text'],
            'content': content,
            'guide': list(guide_steps.get(step_id, [])),
        })
    homework = next((s for s in plan['steps'] if s['id'] == 'homework'), None)
    tamhid = plan['steps'][0]
    unit_warmup = walk.get('warmup') or []
    notes = walk.get('notes') or []
    return {
        'plan': plan_id,
        # The first session opens with the unit's own warm-up from the guide; a
        # follow-up session opens with the plan's first step.
        'warmup': ' '.join(unit_warmup) if first and unit_warmup else tamhid['text'] or tamhid['label'],
        'warmupSource': 'unit' if first and unit_warmup else 'plan',
        'warmupContent': warmup_content,
        'aids': ' '.join(walk.get('aids') or []) or plan['aids'],
        'aidsSource': 'unit' if walk.get('aids') else 'plan',
        'steps': steps,
        'homework': homework['text'] if homework and 'homework' in step_ids else '',
        'notes': list(notes) if last else [],
    }


def _split(plan_id: str, lessons: int, roles: dict[str, list[dict]], walk: dict | None) -> list[dict]:
    table = SESSION_STEPS[plan_id]
    layout = table.get(lessons) or table[max(table)]
    # Notes (method reminder, remediation) close the lesson; a method reminder
    # that precedes the steps belongs to the first session.
    return [_session(plan_id, steps, roles, walk, first=i == 0, last=i == len(layout) - 1)
            for i, steps in enumerate(layout)]


def build_sessions(unit: dict, kind: str, lessons: int, *, method: str = DEFAULT_GRAMMAR_METHOD,
                   walkthrough=None) -> list[dict]:
    """Daily sessions of one guide lesson, in teaching order.

    ``walkthrough`` is the unit's ``guide_lesson_walkthrough.LessonWalkthrough``
    for this lesson; its blocks are placed under the matching steps.
    """
    from guide_lesson_walkthrough import assign  # local import keeps the modules acyclic
    roles = classify(unit, kind)
    walk = assign(walkthrough, kind, method)
    if kind == 'reading':
        return _split('reading', lessons, roles, walk.get('reading'))
    if kind == 'grammar':
        plan_id = f'grammar-{method}'
        return _split(plan_id, lessons, roles, walk.get(plan_id))
    if kind == 'evaluative':
        return _split('evaluative', lessons, roles, walk.get('evaluative'))
    if kind == 'orthography':
        spelling = _session('orthography', ['present', 'apply', 'homework'], roles, walk.get('orthography'))
        writing = _session('handwriting', ['present', 'imitate', 'assess'], roles, walk.get('handwriting'))
        return [spelling, writing] if lessons >= 2 else [_merge(spelling, writing)]
    if kind == 'expression':
        oral = _session('oral-expression', ['present', 'talk'], roles, walk.get('oral-expression'))
        written = _session('written-expression', ['present', 'write'], roles, walk.get('written-expression'))
        return [oral, written] if lessons >= 2 else [_merge(oral, written)]
    raise ValueError(kind)


def _merge(first: dict, second: dict) -> dict:
    return {
        'plan': first['plan'],
        'secondaryPlan': second['plan'],
        'warmup': first['warmup'],
        'warmupSource': first['warmupSource'],
        'warmupContent': first['warmupContent'] + second['warmupContent'],
        'aids': first['aids'],
        'aidsSource': first['aidsSource'],
        'steps': first['steps'] + second['steps'],
        'homework': first['homework'] or second['homework'],
        'notes': first['notes'] + second['notes'],
    }
