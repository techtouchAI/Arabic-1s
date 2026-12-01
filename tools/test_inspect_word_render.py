import contextlib
import io
import tempfile
import unittest
from pathlib import Path

try:
    import fitz
except ImportError:
    fitz = None


@unittest.skipIf(fitz is None, 'PyMuPDF is not installed')
class WordRenderScreenTests(unittest.TestCase):
    def setUp(self):
        from inspect_word_render import main
        self.inspect = main
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.directory = Path(self.temp.name)
        self.font = Path(__file__).resolve().parent.parent / 'assets/fonts/Almarai-Regular.ttf'

    def create_pdf(self, name, *, valid_size=True):
        document = fitz.open()
        page = document.new_page(width=595.28 if valid_size else 400, height=841.89)
        page.insert_font(fontname='arab', fontfile=str(self.font))
        page.insert_text((40, 40), 'العربية ABC', fontname='arab', fontsize=12)
        if name == 'long':
            for i in range(80):
                if i == 40:
                    page = document.new_page(width=595.28, height=841.89)
                    page.insert_font(fontname='arab', fontfile=str(self.font))
                page.insert_text((40, 60 + (i % 40) * 16), f'Line{i:03} العربية', fontname='arab', fontsize=10)
        document.save(self.directory / f'{name}.pdf')
        document.close()

    def test_success_and_missing_file(self):
        for name in ('short', 'long', 'bidi'):
            self.create_pdf(name)
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(self.inspect(self.directory), 0)
            (self.directory / 'bidi.pdf').unlink()
            self.assertEqual(self.inspect(self.directory), 1)

    def test_incorrect_page_size_is_rejected(self):
        for name in ('short', 'long', 'bidi'):
            self.create_pdf(name, valid_size=(name != 'short'))
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(self.inspect(self.directory), 1)


if __name__ == '__main__':
    unittest.main()
