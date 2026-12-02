import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PLAN = ROOT / 'assets' / 'content' / 'teacher_guide_plan.json'
CURRICULUM = ROOT / 'assets' / 'content' / 'curriculum.json'

# Lesson totals of the guide's semester plan table (الخطة الفصلية، ص ١٨–٢٢).
GUIDE_TOTALS = {
    'p1-u1': 8, 'p1-u2': 6, 'p1-u3': 5, 'p1-u4': 7, 'p1-u5': 7,
    'p1-u6': 5, 'p1-u7': 8, 'p1-u8': 5, 'p1-u9': 4, 'p1-u10': 7,
    'p2-u1': 7, 'p2-u2': 7, 'p2-u3': 7, 'p2-u4': 5, 'p2-u5': 7,
    'p2-u6': 6, 'p2-u7': 5, 'p2-u8': 7, 'p2-u9': 5,
}


class TeacherGuidePlanTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.plan = json.loads(PLAN.read_text(encoding='utf8'))
        cls.units = {u['unitId']: u for u in cls.plan['units']}
        curriculum = json.loads(CURRICULUM.read_text(encoding='utf8'))
        cls.curriculum = {u['id']: u for u in curriculum['units']}

    def test_generated_file_is_up_to_date(self):
        result = subprocess.run([sys.executable, str(ROOT / 'tools' / 'teacher_guide_plan.py'), '--check'],
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

    def test_lesson_totals_match_the_guide_semester_table(self):
        self.assertEqual({k: v['totalLessons'] for k, v in self.units.items()}, GUIDE_TOTALS)
        self.assertEqual(self.plan['totals'], {'part1': 62, 'part2': 56})
        for unit in self.units.values():
            self.assertEqual(unit['totalLessons'], sum(l['lessons'] for l in unit['lessons']))

    def test_lessons_match_the_curriculum_structure(self):
        for unit_id, unit in self.units.items():
            categories = {t['category'] for t in self.curriculum[unit_id]['topics']}
            kinds = {l['kind'] for l in unit['lessons']}
            self.assertIn('reading', kinds, unit_id)
            self.assertIn('grammar', kinds, unit_id)
            self.assertIn('evaluative', kinds, unit_id)
            self.assertEqual('expression' in kinds, 'expression' in categories, unit_id)
            self.assertEqual('orthography' in kinds, 'orthography' in categories, unit_id)

    def test_every_lesson_has_guide_objectives(self):
        for unit_id, unit in self.units.items():
            for lesson in unit['lessons']:
                self.assertTrue(lesson['objectives'], f'{unit_id} {lesson["kind"]}')
                self.assertTrue(lesson['guidePages'], f'{unit_id} {lesson["kind"]}')
        self.assertIn('يعرّف المعرب والمبني.', self.units['p1-u2']['lessons'][1]['objectives'])

    def test_known_guide_ceilings_and_corrections(self):
        u7 = {l['kind']: l['lessons'] for l in self.units['p1-u7']['lessons']}
        self.assertEqual(u7, {'reading': 2, 'grammar': 3, 'expression': 2, 'evaluative': 1})
        p1u1 = {l['kind']: l['lessons'] for l in self.units['p1-u1']['lessons']}
        self.assertEqual(p1u1['evaluative'], 2)
        # The table mislabels P2-U6's third lesson «الإملاء والخط»; it is an expression lesson.
        third = self.units['p2-u6']['lessons'][2]
        self.assertEqual(third['kind'], 'expression')
        self.assertIn('ملاحظة تدقيق', third['auditNote'])


    def test_teaching_plans_are_verbatim_from_the_guide(self):
        intro = (ROOT / 'docs' / 'teacher-guide' / '00-intro.md').read_text(encoding='utf8')
        flat = re.sub(r'\s+', ' ', re.sub(r'\n\s*>?\s*', ' ', intro))
        plans = self.plan['teachingPlans']
        self.assertEqual(set(plans), {'reading', 'grammar-inductive', 'grammar-deductive', 'grammar-text',
                                      'orthography', 'handwriting', 'oral-expression', 'written-expression',
                                      'evaluative'})
        for plan_id, plan in plans.items():
            strings = [plan['generalGoals'], plan['specificGoals'], plan['specificGoalsRule']]
            if plan['aidsSource'] == 'unit-pages':
                units = ''.join(p.read_text(encoding='utf8') for p in (ROOT / 'docs' / 'teacher-guide').glob('p*.md'))
                self.assertIn(f'**الوسائل التعليمية:** {plan["aids"]}', units, plan_id)
            elif plan['aidsSource'] == 'reading-plan':
                self.assertEqual(plan['aids'], plans['reading']['aids'])
            else:
                strings.append(plan['aids'])
            for step in plan['steps']:
                strings += [step['label'], step['text']]
            for text in filter(None, strings):
                self.assertIn(text.rstrip('.'), flat, f'{plan_id}: {text}')

    def test_grammar_methods(self):
        intro = (ROOT / 'docs' / 'teacher-guide' / '00-intro.md').read_text(encoding='utf8')
        self.assertEqual(self.plan['grammarMethods'], ['inductive', 'deductive', 'text'])
        self.assertEqual(self.plan['defaultGrammarMethod'], 'inductive')
        self.assertIn('«طريقة النص هي المثلى هنا؛ لأنها تحقق غايات هذا المنهج أكثر من سواها»',
                      self.plan['grammarMethodNote'])
        self.assertIn('طرائق تدريس القواعد', intro)
        for unit in self.units.values():
            grammar = next(l for l in unit['lessons'] if l['kind'] == 'grammar')
            self.assertEqual(grammar['sessions'], grammar['methods']['inductive'])

    def test_daily_sessions_follow_the_lesson_counts(self):
        for unit_id, unit in self.units.items():
            sessions = sum(len(l['sessions']) for l in unit['lessons'])
            self.assertEqual(sessions, GUIDE_TOTALS[unit_id], unit_id)
            for lesson in unit['lessons']:
                self.assertEqual(len(lesson['sessions']), lesson['lessons'], f'{unit_id} {lesson["kind"]}')
                for method, method_sessions in lesson.get('methods', {}).items():
                    self.assertEqual(len(method_sessions), lesson['lessons'], f'{unit_id} {method}')

    def test_presentation_starts_at_step_two_on_every_sheet(self):
        # «التمهيد» has its own sheet field, so no sheet repeats it in «العرض»;
        # the unit opener of the textbook joins the first reading warm-up.
        for unit_id, unit in self.units.items():
            for lesson in unit['lessons']:
                for sessions in [lesson['sessions'], *lesson.get('methods', {}).values()]:
                    for index, session in enumerate(sessions):
                        self.assertTrue(session['steps'], f'{unit_id} {lesson["kind"]}')
                        self.assertGreaterEqual(min(s['number'] for s in session['steps']), 2,
                                                f'{unit_id} {lesson["kind"]} {index}')
                        if session['warmupContent']:
                            self.assertEqual((lesson['kind'], index), ('reading', 0), unit_id)
            reading = next(l for l in unit['lessons'] if l['kind'] == 'reading')
            opener = [t['id'] for t in self.curriculum[unit_id]['topics'] if t['category'] == 'opener']
            self.assertEqual([r['topicId'] for r in reading['sessions'][0]['warmupContent']], opener, unit_id)

    def test_every_textbook_fragment_is_placed_exactly_once(self):
        kinds = {'opener': 'reading', 'reading': 'reading', 'grammar': 'grammar', 'orthography': 'orthography',
                 'expression': 'expression', 'evaluative': 'evaluative'}
        for method in self.plan['grammarMethods']:
            for unit_id, unit in self.units.items():
                seen: dict[tuple, int] = {}
                for lesson in unit['lessons']:
                    sessions = lesson['methods'][method] if lesson['kind'] == 'grammar' else lesson['sessions']
                    for session in sessions:
                        refs = list(session['warmupContent'])
                        refs += [ref for step in session['steps'] for ref in step['content']]
                        for ref in refs:
                            for i in range(ref['bulletStart'], ref['bulletEnd']):
                                key = (ref['topicId'], 'b', i)
                                seen[key] = seen.get(key, 0) + 1
                            if ref['listItems']:
                                seen[(ref['topicId'], 'list')] = seen.get((ref['topicId'], 'list'), 0) + 1
                            if ref['taqwim']:
                                seen[(ref['topicId'], 'taqwim')] = seen.get((ref['topicId'], 'taqwim'), 0) + 1
                expected = set()
                for topic in self.curriculum[unit_id]['topics']:
                    if topic['category'] not in kinds:
                        continue
                    expected |= {(topic['id'], 'b', i) for i in range(len(topic['bullets']))}
                    if topic.get('listItems') or topic.get('listTitle'):
                        expected.add((topic['id'], 'list'))
                    if topic.get('taqwim'):
                        expected.add((topic['id'], 'taqwim'))
                self.assertEqual(set(seen), expected, f'{unit_id} {method}')
                self.assertEqual({k for k, v in seen.items() if v != 1}, set(), f'{unit_id} {method}')

    def test_every_walkthrough_block_reaches_a_sheet(self):
        from guide_lesson_walkthrough import assign, is_structural, parse_unit
        from guide_teaching_plans import build_sessions
        for unit_id, unit in self.units.items():
            walks = {w.kind: w for w in reversed(parse_unit(ROOT / 'docs' / 'teacher-guide' / f'{unit_id}.md'))}
            self.assertEqual({l['kind'] for l in unit['lessons']}, set(walks), unit_id)
            for lesson in unit['lessons']:
                walk = walks[lesson['kind']]
                for method in self.plan['grammarMethods']:
                    buckets = assign(walk, lesson['kind'], method)
                    placed = sum(len(b['warmup']) + len(b['aids']) + len(b['notes']) - b['aidsNotes']
                                 + sum(len(v) for v in b['steps'].values()) for b in buckets.values())
                    self.assertEqual(placed, len([b for b in walk.blocks if not is_structural(b)]),
                                     f'{unit_id} {lesson["kind"]}')
                    sessions = build_sessions(self.curriculum[unit_id], lesson['kind'], lesson['lessons'],
                                              method=method, walkthrough=walk)
                    shown = sum(len(step['guide']) for s in sessions for step in s['steps'])
                    self.assertEqual(shown, sum(len(v) for b in buckets.values() for v in b['steps'].values()),
                                     f'{unit_id} {lesson["kind"]} {method}')
                    if lesson['kind'] != 'grammar':
                        break

    def test_sheets_open_with_the_units_own_warmup(self):
        missing = {(unit_id, lesson['kind'], s['plan'])
                   for unit_id, unit in self.units.items() for lesson in unit['lessons']
                   for s in lesson['sessions'][:1] + [x for x in lesson['sessions'][1:]
                                                       if x['plan'] != lesson['sessions'][0]['plan']]
                   if s['warmupSource'] != 'unit'}
        # Where the guide gives no lesson warm-up the sheet opens with the plan's
        # first step: the p1-u8 reading lesson (p. 150, which also gets the unit's
        # «التمهيد») and the written-expression lessons whose only instruction is
        # «اكتب الموضوع في دفترك …».
        written_only = {(u, 'expression', 'written-expression')
                        for u in ('p1-u5', 'p1-u7', 'p1-u10', 'p2-u1', 'p2-u6', 'p2-u8')}
        self.assertEqual(missing, {('p1-u8', 'reading', 'reading')} | written_only)
        p1u8 = self.units['p1-u8']['lessons'][0]['sessions'][0]
        self.assertTrue(p1u8['unitWarmup'])

    def test_session_structure_matches_the_guide_plans(self):
        p1u1 = {l['kind']: l for l in self.units['p1-u1']['lessons']}
        reading = p1u1['reading']['sessions']
        self.assertEqual([s['number'] for s in reading[0]['steps']], [2, 3, 4])
        self.assertEqual(reading[0]['warmupContent'][0]['topicId'], 't1')
        self.assertEqual([s['number'] for s in reading[1]['steps']], [5, 6, 7])
        self.assertIn('مهّد للفكرة الرئيسة', reading[0]['unitWarmup'][0])
        self.assertEqual(reading[1]['homework'], 'يطلب المدرس إلى طلبته حل التمرينات الخاصة بالموضوع')
        self.assertEqual(reading[0]['homework'], '')
        spelling, writing = p1u1['orthography']['sessions']
        self.assertEqual((spelling['plan'], writing['plan']), ('orthography', 'handwriting'))
        self.assertEqual(writing['steps'][0]['content'][0]['bulletStart'], 25)
        expression = {l['kind']: l for l in self.units['p1-u2']['lessons']}['expression']['sessions']
        self.assertEqual([s['plan'] for s in expression], ['oral-expression', 'written-expression'])
        self.assertEqual(expression[1]['steps'][0]['content'][0]['bulletStart'], 6)
        grammar = {l['kind']: l for l in self.units['p1-u7']['lessons']}['grammar']
        self.assertEqual([[s['label'] for s in x['steps']] for x in grammar['methods']['inductive']],
                         [['العرض', 'الربط أو التداعي أو المقارنة أو الموازنة'], ['التعميم'],
                          ['التطبيق', 'الواجب البيتي']])
        self.assertEqual([[s['label'] for s in x['steps']] for x in grammar['methods']['deductive']],
                         [['عرض القاعدة'], ['تفصيل القاعدة'], ['التطبيق']])


if __name__ == '__main__':
    unittest.main()
