import copy
import json
import unittest
from pathlib import Path

import subprocess
import sys

from audit_textbook_solutions import audit, review_digest

ROOT = Path(__file__).resolve().parents[1]


class TextbookSolutionsAuditTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.curriculum = json.loads((ROOT / 'assets/content/curriculum.json').read_text(encoding='utf8'))
        cls.records = json.loads((ROOT / 'assets/content/textbook_exercise_solutions.json').read_text(encoding='utf8'))['entries']

    def test_book_is_inventoried_and_solutions_come_from_teacher_guide(self):
        result = audit(self.curriculum, self.records)
        self.assertEqual(result['errors'], [])
        self.assertEqual(result['exercise_topics'], 55)
        self.assertEqual(result['exercise_fragments'], 752)
        self.assertEqual(result['pending_fragments'], 752 - result['reviewed_fragments'])
        self.assertEqual(result['all_topic_fragments'], 2276)
        self.assertEqual(result['all_topic_pending'], 2276 - len(self.records))
        # Every record is copied from the official guide and cites part/pages.
        self.assertEqual(result['records_from_teacher_guide'], len(self.records))
        self.assertEqual(result['records_without_documented_review'], 0)
        self.assertGreater(result['records_with_audit_note'], 0)
        self.assertGreater(result['outside_exercise_question_mark_candidates'], 0)
        # Headings/sub-items answered under their parent stay uncovered on purpose.
        self.assertGreater(result['pending_fragments'], 0)
        self.assertEqual(result['status_counts'].get('answered'), len(self.records))

    def test_every_unit_has_guide_solutions_with_provenance(self):
        unit_ids = {u['id'] for u in self.curriculum['units'] if u['id'].startswith(('p1-u', 'p2-u'))}
        covered = {r['unitId'] for r in self.records}
        self.assertEqual(unit_ids, covered)
        for record in self.records:
            self.assertEqual(record['source'], 'teacher_guide')
            self.assertEqual(record['guidePart'], 1 if record['unitId'].startswith('p1-') else 2)
            self.assertTrue(record['guidePages'].strip())
            self.assertNotIn('**', record['answer'])

    def test_known_guide_answers(self):
        def find(unit, topic, index, field='bullets'):
            return next(r for r in self.records if (r['unitId'], r['topicId'], r['field'],
                                                    r['bulletIndex']) == (unit, topic, field, index))
        self.assertEqual(find('p1-u1', 't7', 1)['answer'],
                         'بإدخال تاء الفاعل أو تاء التأنيث الساكنة: جئتُ أو جاءتْ.')
        self.assertIn('الخوارزمي', find('p2-u3', 't9', 3)['answer'])
        self.assertIn('حفظا القصيدة', find('p1-u5', 't7', 22)['auditNote'])

    def test_generated_file_is_up_to_date(self):
        proc = subprocess.run([sys.executable, str(ROOT / 'tools/teacher_guide_solutions.py'), '--check'],
                              capture_output=True, text=True)
        self.assertEqual(proc.returncode, 0, proc.stderr)

    def test_unknown_source_and_missing_guide_pages_are_rejected(self):
        modified = copy.deepcopy(self.records[:2])
        modified[0]['source'] = 'somewhere'
        modified[1]['guidePages'] = ''
        errors = audit(self.curriculum, modified)['errors']
        self.assertTrue(any('unknown source' in e for e in errors))
        self.assertTrue(any('guidePages missing' in e for e in errors))

    def test_stale_question_duplicate_and_wrong_source_are_rejected(self):
        modified = copy.deepcopy(self.records)
        modified[0]['prompt'] += 'x'
        modified[1]['sourceTopicIds'] = ['unknown']
        modified.append(copy.deepcopy(modified[2]))
        errors = audit(self.curriculum, modified)['errors']
        self.assertTrue(any('changed fragment' in e for e in errors))
        self.assertTrue(any('invalid source' in e for e in errors))
        self.assertTrue(any('duplicate' in e for e in errors))

    def test_quoted_evidence_cannot_point_to_unrelated_source_or_be_changed(self):
        record = copy.deepcopy(next(r for r in self.records
                                    if r['unitId'] == 'p1-u1' and r['topicId'] == 't7' and r['bulletIndex'] == 4))
        self.assertIn('t7', record['sourceTopicIds'])
        record.pop('source')  # exercise the non-guide (evidence + review) path
        self.assertNotIn('t2', record['sourceTopicIds'])
        # Synthetic review only: it is not a review of the real book.
        record['sourceTopicIds'] = ['t7']
        record['evidence'] = [{'topicId': 't7', 'field': 'bullets', 'index': 0,
                               'quote': 'فِي دِينِ اللهِ أَفْوَاجًا',
                               'supports': 'حرف الجر في يسبق الاسم دين في النص.'}]
        record['review'] = {'reviewer': 'synthetic test reviewer', 'date': '2026-01-01',
                            'independence': 'synthetic independent test', 'verdict': 'approved',
                            'digest': review_digest(record)}
        self.assertEqual(audit(self.curriculum, [record])['records_without_documented_review'], 0)
        unrelated = copy.deepcopy(record)
        unrelated['sourceTopicIds'] = ['t2']
        unrelated['evidence'][0]['topicId'] = 't2'
        unrelated['review']['digest'] = review_digest(unrelated)
        problems = audit(self.curriculum, [unrelated])['review_issues'][0]['problems']
        self.assertTrue(any('quote absent' in p for p in problems))
        modified = copy.deepcopy(record)
        modified['answer'] = 'إجابة لا علاقة لها بالسؤال'
        self.assertTrue(any('stale' in p for p in audit(self.curriculum, [modified])['review_issues'][0]['problems']))

    def test_review_does_not_follow_changed_evidence_or_missing_attestation(self):
        record = copy.deepcopy(self.records[0])
        record.pop('source')
        result = audit(self.curriculum, [record])
        self.assertEqual(result['records_without_documented_review'], 1)
        self.assertIn('independent educational review missing', result['review_issues'][0]['problems'])
        self.assertIn('no quoted source evidence', result['review_issues'][0]['problems'])


if __name__ == '__main__':
    unittest.main()
