"""Guard the GUI lab's comparison and coordinate helpers; no simulated GUI pass."""
import importlib.util
import unittest


HAVE_PIL = importlib.util.find_spec('PIL') is not None
if HAVE_PIL:
    from PIL import Image, ImageDraw
    from pdf_interactive_lab import clipboard_result, normal, page_box, point


@unittest.skipUnless(HAVE_PIL, 'install Pillow for GUI lab helper tests')
class InteractiveLabTest(unittest.TestCase):
    def test_line_endings_may_differ_but_diacritics_and_words_may_not(self):
        source = 'بَ أ\nكتب'
        self.assertEqual(normal('\u202bبَ أ\u202c\r\nكتب\n', source), normal(source, source))
        self.assertNotEqual(normal('ب أ\nكتب', source), normal(source, source))
        self.assertNotEqual(normal('بَ أ\nبتك', source), normal(source, source))

    def test_raw_clipboard_comparison_never_hides_controls_or_normalization(self):
        output = clipboard_result('\u202bكتب\u202c', 'كتب')
        self.assertFalse(output['exact'])
        self.assertTrue(output['canonical_exact_without_reader_controls_and_edge_whitespace'])
        output = clipboard_result('كَّد', 'كَّد')
        self.assertFalse(output['exact'])
        self.assertTrue(output['canonical_exact_without_reader_controls_and_edge_whitespace'])

    def test_unchanged_clipboard_is_inconclusive_not_reader_failure(self):
        output = clipboard_result('PDF_LAB_SENTINEL', 'كتب')
        self.assertFalse(output['clipboard_updated'])
        self.assertEqual(output['status'], 'inconclusive_clipboard_not_updated')
        self.assertEqual(clipboard_result('بتك', 'كتب')['status'], 'observed')

    def test_source_direction_controls_are_not_removed(self):
        source = 'مثال \u2066ABC\u2069'
        self.assertNotEqual(normal('مثال ABC', source), normal(source, source))

    def test_page_coordinates_are_derived_from_the_screenshot(self):
        image = Image.new('RGB', (1600, 1200), (82, 86, 89))
        ImageDraw.Draw(image).rectangle((425, 100, 1174, 1161), fill=(255, 255, 255))
        page = page_box(image)
        self.assertEqual((page['left'], page['top'], page['width']), (425, 100, 750))
        self.assertEqual(point(page, [0, 0]), [425, 100])

    def test_unrecognizable_page_does_not_pass(self):
        with self.assertRaises(RuntimeError):
            page_box(Image.new('RGB', (1600, 1200), (82, 86, 89)))


if __name__ == '__main__':
    unittest.main()
