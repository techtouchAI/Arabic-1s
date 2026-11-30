import importlib.util
import tempfile
import unittest
from pathlib import Path

HAS_DEPS = all(importlib.util.find_spec(name) is not None for name in ('pymupdf', 'pypdfium2', 'PIL'))
if HAS_DEPS:
    import pymupdf as fitz
    from inspect_pdf_visual import annual_header_visible, annual_summary_band_height, inspect
    from PIL import Image, ImageDraw


@unittest.skipUnless(HAS_DEPS, 'install visual screening dependencies')
class VisualPdfScreenTest(unittest.TestCase):
    def test_annual_header_detector_requires_full_width_teal_band(self):
        image = Image.new('RGB', (595, 842), 'white')
        draw = ImageDraw.Draw(image)
        draw.rectangle((365, 28, 566, 98), fill=(15, 118, 110))  # title only
        self.assertFalse(annual_header_visible(image))
        draw.rectangle((28, 110, 567, 150), fill=(15, 118, 110))
        self.assertTrue(annual_header_visible(image))

    def test_annual_summary_geometry_regression(self):
        before = Image.open(Path(__file__).resolve().parent.parent /
                            'docs/pdf-visual-evidence/annual-summary-before-be9b04f.jpg')
        self.assertGreater(annual_summary_band_height(before), 80)
        after = Image.open(Path(__file__).resolve().parent.parent /
                           'docs/pdf-visual-evidence/annual-summary-after-463633f.jpg')
        self.assertLess(annual_summary_band_height(after), 80)
        healthy = Image.new('RGB', (595, 842), 'white')
        ImageDraw.Draw(healthy).rectangle((28, 350, 567, 388), fill=(204, 251, 241))
        self.assertLess(annual_summary_band_height(healthy), 80)
        self.assertIsNone(annual_summary_band_height(Image.new('RGB', (595, 842), 'white')))

    def test_image_page_without_font_or_text_is_not_rejected_for_semantics(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            doc = fitz.open()
            page = doc.new_page(width=595.276, height=841.89)
            # A visible rectangle ensures the source image is not blank.
            source = fitz.open()
            src_page = source.new_page(width=595.276, height=841.89)
            src_page.draw_rect(fitz.Rect(100, 100, 300, 200), fill=(0, 0, 0))
            image = src_page.get_pixmap(matrix=fitz.Matrix(2, 2), alpha=False)
            page.insert_image(page.rect, stream=image.tobytes('png'))
            path = root / 'raster.pdf'
            doc.save(path)
            source.close()
            doc.close()
            result = inspect(path, root)
            self.assertEqual(result['structural_errors'], [])
            self.assertEqual(result['pages'][0]['fonts'], [])
            self.assertGreaterEqual(result['pages'][0]['images'][0]['dpi'][0], 143)
            self.assertEqual(result['visual_acceptance'], 'not assessed')

    def test_every_page_is_rendered_with_both_readers(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            doc = fitz.open()
            for _ in range(4):
                page = doc.new_page(width=595.276, height=841.89)
                page.draw_rect(fitz.Rect(100, 100, 300, 200), fill=(0, 0, 0))
            path = root / 'four-pages.pdf'
            doc.save(path)
            doc.close()
            result = inspect(path, root)
            self.assertEqual(result['structural_errors'], [])
            for i in range(1, 5):
                self.assertTrue((root / f'four-pages-page-{i}.png').exists())
                self.assertTrue((root / f'four-pages-pdfium-page-{i}.png').exists())

    def test_blank_or_wrong_page_is_rejected_but_never_called_visual_pass(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            doc = fitz.open()
            doc.new_page(width=300, height=400)
            path = root / 'wrong.pdf'
            doc.save(path)
            doc.close()
            result = inspect(path, root)
            self.assertTrue(any('not portrait A4' in error for error in result['structural_errors']))
            self.assertTrue(any('blank' in error for error in result['structural_errors']))
            self.assertEqual(result['physical_print'], 'not assessed')


if __name__ == '__main__':
    unittest.main()
