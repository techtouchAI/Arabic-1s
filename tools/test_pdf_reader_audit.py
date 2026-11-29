import unittest

from pdf_reader_audit import normalize, validate_manifest


class ArabicPdfAuditTest(unittest.TestCase):
    def test_canonical_equivalence_without_removing_marks(self):
        self.assertEqual(normalize('\u200fا\u0654َ\u200e'), normalize('أَ'))
        self.assertNotEqual(normalize('أَ'), normalize('أ'))
        self.assertNotEqual(normalize('لا'), normalize('ال'))
        self.assertNotEqual(normalize('بَ'), normalize('َب'))

    def test_internal_line_breaks_and_spaces_are_not_erased(self):
        self.assertNotEqual(normalize('إِيمان'), normalize('إِ يمان'))
        self.assertNotEqual(normalize('بِيئَة'), normalize('بِي\nئَة'))

    def test_manifest_rejects_invalid_cases_and_markers(self):
        valid = {'cases': [{'page': 1, 'source': 'العربية 123', 'query': '123'}], 'markers': ['L000']}
        validate_manifest(valid)
        for bad in [
            {'cases': []},
            {'cases': [{'page': 1, 'source': 'أ', 'query': 'ب'}]},
            {'cases': [{'page': 0, 'source': 'أ', 'query': 'أ'}]},
            {'cases': [{'page': 1, 'source': 'أ\nب', 'query': 'أ'}]},
            {'cases': valid['cases'] * 2},
            {'cases': valid['cases'], 'markers': ['L000', 'L000']},
        ]:
            with self.subTest(manifest=bad), self.assertRaises(ValueError):
                validate_manifest(bad)


if __name__ == '__main__':
    unittest.main()
