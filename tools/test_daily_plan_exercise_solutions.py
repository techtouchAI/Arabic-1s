"""Regression tests for the daily-plan exercise answer book and its audit."""
from __future__ import annotations

import copy
import json
import subprocess
import sys
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).parent))

import daily_plan_exercise_solutions as plan_solutions  # noqa: E402


class DailyPlanExerciseSolutionsTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.curriculum, cls.guide_plan, cls.answers = plan_solutions.load_inputs()
        cls.audit = plan_solutions.classify(cls.curriculum, cls.guide_plan, cls.answers)
        cls.entries = plan_solutions.build_entries(cls.audit)
        cls.payload = plan_solutions.build_payload(cls.audit, cls.entries)
        cls.asset = json.loads(plan_solutions.OUTPUT.read_text(encoding='utf8')) \
            if plan_solutions.OUTPUT.exists() else None

    def test_generated_asset_and_audit_are_up_to_date(self) -> None:
        self.assertIsNotNone(self.asset, 'assets/content/daily_plan_exercise_solutions.json missing')
        self.assertEqual(self.asset, self.payload)
        self.assertIn('# بيان تمرينات الخطة اليومية وحلولها',
                      plan_solutions.REPORT.read_text(encoding='utf8'))
        proc = subprocess.run(
            [sys.executable, str(ROOT / 'tools' / 'daily_plan_exercise_solutions.py'), '--check'],
            capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_build_is_deterministic(self) -> None:
        again = plan_solutions.classify(self.curriculum, self.guide_plan, self.answers)
        self.assertEqual(plan_solutions.build_payload(again, plan_solutions.build_entries(again)),
                         self.payload)

    def test_inventory_covers_the_whole_daily_plan(self) -> None:
        counts = self.audit['counts']
        self.assertEqual(counts['sheets'], 118)
        self.assertEqual(counts['exercise_topics'], 55)
        self.assertEqual(counts['exercise_fragments'], 752)
        self.assertEqual(counts['guide_answers'], 446)
        self.assertEqual(counts['open_groups'], 2)
        self.assertEqual(counts['merged_groups'], 13)
        self.assertEqual(counts['option_groups'], 9)
        self.assertEqual(self.payload['schemaVersion'], 1)
        self.assertEqual(self.payload['totals']['insertions'], len(self.entries))

    def test_every_guide_answer_is_installed_verbatim(self) -> None:
        official = self.audit['official']
        inserted = {(e['unitId'], e['topicId'], e['field'], e['bulletIndex']): e
                    for e in self.entries if e['coverage'] == 'guide_answer'}
        self.assertEqual(set(inserted), set(official))
        for key, record in official.items():
            entry = inserted[key]
            self.assertEqual(entry['answer'], record['answer'], key)
            self.assertEqual(entry['prompt'], record['prompt'], key)
            self.assertEqual(entry['citation'], plan_solutions.citation(
                record['guidePart'], record['guidePages']), key)
            self.assertIn(record['answer'].strip(), entry['displayText'], key)
            self.assertTrue(entry['displayText'].startswith('الجواب من دليل المدرس الرسمي'), key)

    def test_insertions_only_target_fragments_printed_in_the_plan(self) -> None:
        fragments = self.audit['fragments']
        seen = set()
        for entry in self.entries:
            key = plan_solutions.fragment_key(
                entry['unitId'], entry['topicId'], entry['field'], entry['bulletIndex'])
            self.assertIn(key, fragments, key)
            self.assertNotIn(key, seen, key)
            seen.add(key)
            self.assertEqual(entry['prompt'], fragments[key]['prompt'], key)
            self.assertTrue(entry['displayText'].strip(), key)
            self.assertNotIn('\ufffd', entry['displayText'], key)

    def test_no_answer_is_invented_for_open_or_merged_exercises(self) -> None:
        official = self.audit['official']
        for entry in self.entries:
            if entry['coverage'] == 'guide_answer':
                continue
            self.assertEqual(entry['answer'], '', entry['coverage'])
            self.assertIn('دليل المدرس', entry['citation'])
            if entry['coverage'] == 'no_guide_answer':
                self.assertEqual(entry['status'], 'insufficient')
                self.assertIn('لا يورد دليل المدرس', entry['reason'])
                self.assertIn('تنبيه:', entry['displayText'])
                self.assertTrue(entry['auditNote'].startswith('docs/teacher-guide/'))
            else:
                self.assertEqual(entry['coverage'], 'merged_guide_answer')
                self.assertEqual(entry['status'], 'reference')
                anchor = (entry['unitId'], entry['topicId'], 'bullets',
                          entry['answerAnchorBulletIndex'])
                self.assertIn(anchor, official)
                self.assertIn('مثبت في هذه الورقة', entry['displayText'])
        # All non-guide insertions are documented in the review table.
        self.assertEqual(sum(e['coverage'] != 'guide_answer' for e in self.entries),
                         len(plan_solutions.CLASSIFICATION) -
                         sum(spec['kind'] in ('heading', 'options')
                             for spec in plan_solutions.CLASSIFICATION.values()))

    def test_unclassified_exercise_group_fails_the_build(self) -> None:
        table = copy.deepcopy(plan_solutions.CLASSIFICATION)
        table.pop(('p1-u1', 't10', 4))
        with patch.object(plan_solutions, 'CLASSIFICATION', table):
            with self.assertRaisesRegex(ValueError, 'unclassified exercise group'):
                plan_solutions.classify(self.curriculum, self.guide_plan, self.answers)

    def test_stale_classification_entry_fails_the_build(self) -> None:
        table = copy.deepcopy(plan_solutions.CLASSIFICATION)
        table[('p9-u9', 't1', 0)] = {'kind': 'open', 'reason': 'x', 'evidence': 'y'}
        with patch.object(plan_solutions, 'CLASSIFICATION', table):
            with self.assertRaisesRegex(ValueError, 'stale classification entries'):
                plan_solutions.classify(self.curriculum, self.guide_plan, self.answers)

    def test_missing_guide_answer_is_detected(self) -> None:
        answers = copy.deepcopy(self.answers)
        answers['entries'] = [e for e in answers['entries']
                             if not (e['unitId'] == 'p1-u6' and e['topicId'] == 't9')]
        with self.assertRaisesRegex(ValueError, 'unclassified exercise group|merged answer anchor'):
            plan_solutions.classify(self.curriculum, self.guide_plan, answers)

    def test_audit_report_states_the_exercises_and_the_search(self) -> None:
        report = plan_solutions.build_report(self.audit, self.payload, self.curriculum)
        self.assertIn('## ملخص الفحص', report)
        self.assertIn('## التمارين التي لا يورد الدليل لها حلاً', report)
        self.assertIn('### نتيجة البحث عن حلول لها في بقية مصادر المستودع', report)
        self.assertIn('## التمارين التي يثبت جوابها مدمجاً في مستهل القسم', report)
        self.assertIn('## بيان التمارين حسب الوحدة', report)
        self.assertIn('صِلِ الكَلِمةَ بِالمَعْنَى المُنَاسِبِ لَهَا', report)
        self.assertIn('السَّامِية', report)
        self.assertIn('| 0 | 0 | 0 | 0 |', report)  # no answer in any other source
        self.assertEqual(report, plan_solutions.REPORT.read_text(encoding='utf8'))


if __name__ == '__main__':
    unittest.main()
