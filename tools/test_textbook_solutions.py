import copy
import json
import unittest
from pathlib import Path

from audit_textbook_solutions import audit, review_digest

ROOT = Path(__file__).resolve().parents[1]


class TextbookSolutionsAuditTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.curriculum = json.loads((ROOT / 'assets/content/curriculum.json').read_text(encoding='utf8'))
        cls.records = json.loads((ROOT / 'assets/content/textbook_exercise_solutions.json').read_text(encoding='utf8'))['entries']

    def test_book_is_inventoried_but_not_reported_complete(self):
        result = audit(self.curriculum, self.records)
        self.assertEqual(result['errors'], [])
        self.assertEqual(result['exercise_topics'], 55)
        self.assertEqual(result['exercise_fragments'], 752)
        self.assertEqual(result['pending_fragments'], 752 - result['reviewed_fragments'])
        self.assertEqual(result['all_topic_fragments'], 2276)
        self.assertEqual(result['all_topic_pending'], 2276 - len(self.records))
        self.assertEqual(result['records_without_documented_review'], len(self.records))
        self.assertGreater(result['outside_exercise_question_mark_candidates'], 0)
        self.assertGreater(result['all_topic_pending'], 0)
        self.assertGreater(result['pending_fragments'], 0)
        self.assertGreaterEqual(result['status_counts'].get('insufficient', 0), 1)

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
                                    if r['topicId'] == 't7' and r['bulletIndex'] == 4))
        self.assertIn('t7', record['sourceTopicIds'])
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
        result = audit(self.curriculum, [record])
        self.assertEqual(result['records_without_documented_review'], 1)
        self.assertIn('independent educational review missing', result['review_issues'][0]['problems'])
        self.assertIn('no quoted source evidence', result['review_issues'][0]['problems'])


if __name__ == '__main__':
    unittest.main()
