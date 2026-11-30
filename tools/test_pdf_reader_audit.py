import unittest

from pdf_reader_audit import (matches_source, matches_source_without_optional_marks,
                              normalize, reader_passes_screen, validate_manifest, visible_text_trace)


class ArabicPdfAuditTest(unittest.TestCase):
    def test_canonical_equivalence_without_removing_marks(self):
        self.assertEqual(normalize('\u200fا\u0654َ\u200e'), normalize('أَ'))
        self.assertNotEqual(normalize('أَ'), normalize('أ'))
        self.assertNotEqual(normalize('لا'), normalize('ال'))
        self.assertNotEqual(normalize('بَ'), normalize('َب'))

    def test_relaxed_marks_preserve_letters_order_and_script_controls(self):
        match = matches_source_without_optional_marks
        self.assertTrue(match('بِسْمِ اللهِ', 'بسم الله'))
        self.assertTrue(match('أَ', 'ا\u0654'))
        for source, altered in [('أ', 'ا'), ('إ', 'ا'), ('آ', 'ا'),
                                ('ؤ', 'و'), ('ئ', 'ي'), ('لا', 'ال'),
                                ('عربي ABC 123', 'عربي 123 ABC'),
                                ('كلمة كلمة', 'كلمة'),
                                ('س\u2066ABC\u2069', 'سABC'),
                                ('كَتَب', 'ك ت ب')]:
            with self.subTest(source=source, altered=altered):
                self.assertFalse(match(source, altered))
        self.assertFalse(matches_source('بِ', 'ب'))

    def test_relaxed_screen_still_requires_search_and_exact_letters(self):
        reader = {'exact': False, 'search': False, 'match_without_optional_arabic_marks': True,
                  'unvowelled_query_search': True}
        self.assertTrue(reader_passes_screen(reader, True))
        self.assertFalse(reader_passes_screen(reader, False))
        self.assertFalse(reader_passes_screen({**reader, 'unvowelled_query_search': False}, True))
        self.assertFalse(reader_passes_screen({**reader, 'match_without_optional_arabic_marks': False}, True))
        poppler = {'exact': False, 'extracted_query': False, 'match_without_optional_arabic_marks': True,
                   'unvowelled_query_in_extract': True}
        self.assertTrue(reader_passes_screen(poppler, True))  # extracted substring, not GUI search

    def test_source_direction_controls_are_not_discarded(self):
        self.assertTrue(matches_source('أب', '\u200fأب\u200f'))
        self.assertFalse(matches_source('أ\u2066ABC\u2069ب', 'أABCب'))
        self.assertTrue(matches_source('أ\u2066ABC\u2069ب', 'أ\u2066ABC\u2069ب'))

    def test_internal_line_breaks_and_spaces_are_not_erased(self):
        self.assertNotEqual(normalize('إِيمان'), normalize('إِ يمان'))
        self.assertNotEqual(normalize('بِيئَة'), normalize('بِي\nئَة'))

    def test_invisible_or_transparent_text_is_rejected(self):
        self.assertTrue(visible_text_trace({'type': 0, 'opacity': 1}))
        self.assertFalse(visible_text_trace({'type': 3, 'opacity': 1}))
        self.assertFalse(visible_text_trace({'type': 0, 'opacity': 0}))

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
