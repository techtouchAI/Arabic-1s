import json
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


if __name__ == '__main__':
    unittest.main()
