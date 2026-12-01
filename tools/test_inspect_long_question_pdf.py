import importlib.util
import tempfile
import unittest
from pathlib import Path

HAS_DEPS = all(importlib.util.find_spec(name) is not None for name in ('pymupdf', 'pypdfium2'))
if HAS_DEPS:
    import pymupdf
    from inspect_long_question_pdf import inspect


@unittest.skipUnless(HAS_DEPS, 'install PDF screening dependencies')
class LongPdfScreenTest(unittest.TestCase):
    def write_pdf(self, root, markers):
        doc = pymupdf.open()
        for marker in markers:
            page = doc.new_page()
            page.insert_text((50, 50), marker)
        path = Path(root) / 'test.pdf'
        doc.save(path)
        doc.close()
        return path

    def test_normal_and_reordered_pdfium_markers(self):
        with tempfile.TemporaryDirectory() as root:
            for markers in (['Q000', 'Q001'], ['000Q', '001Q']):
                path = self.write_pdf(root, markers)
                result = inspect(path, ('Q',), count=2)
                # MuPDF extraction checks logical marker order strictly.
                pdfium_errors = [error for error in result['errors'] if 'PDFium' in error]
                self.assertEqual(pdfium_errors, [])
                path.unlink()

    def test_missing_or_duplicate_marker_fails(self):
        with tempfile.TemporaryDirectory() as root:
            path = self.write_pdf(root, ['Q000', 'Q000'])
            result = inspect(path, ('Q',), count=2)
            self.assertTrue(any('Q000' in e for e in result['errors']))
            self.assertTrue(any('Q001' in e for e in result['errors']))
