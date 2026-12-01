import unittest

from inspect_daily_pdf import EXPECTED, text_errors


def fixture():
    return '\n'.join(f'L{i:03d} {EXPECTED}' for i in range(100))


class DailyFixtureTextTest(unittest.TestCase):
    def test_complete_single_and_full(self):
        self.assertEqual(text_errors('reader', fixture(), 'single'), [])
        self.assertEqual(text_errors('reader', fixture() + '\nLASTTOPIC', 'full'), [])

    def test_optional_marks_may_be_omitted_but_letters_must_survive(self):
        text = fixture().replace(EXPECTED, '\u202b' + EXPECTED + '\u202c')
        self.assertEqual(text_errors('reader', text, 'single'), [])
        self.assertEqual(text_errors('reader', fixture().replace('َ', ''), 'single'), [])
        for bad in [fixture().replace('أ', 'ا'), fixture().replace('ؤ', 'و'),
                    fixture().replace('الكَلام', 'الكَالم'), fixture().replace('إِيمان', 'إِ يمان')]:
            self.assertTrue(any('Arabic sentence' in error for error in text_errors('reader', bad, 'single')))

    def test_lost_or_duplicated_content_is_rejected(self):
        text = fixture().replace('L000', 'L001') + '\nHIDDENHOMEWORK\nLASTTOPIC'
        errors = text_errors('reader', text, 'single')
        self.assertTrue(any('L000 appears 0' in error for error in errors))
        self.assertTrue(any('L001 appears 2' in error for error in errors))
        self.assertTrue(any('hidden homework' in error for error in errors))
        self.assertTrue(any('LASTTOPIC appears 1' in error for error in errors))


if __name__ == '__main__':
    unittest.main()
