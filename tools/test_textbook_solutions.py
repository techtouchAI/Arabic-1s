import copy
import json
import unittest
from pathlib import Path

from audit_textbook_solutions import audit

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
        self.assertEqual(result['all_topic_fragments'], 2200)
        self.assertEqual(result['all_topic_pending'], 2200 - len(self.records))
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


if __name__ == '__main__':
    unittest.main()
