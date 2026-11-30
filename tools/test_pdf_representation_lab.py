"""Structural regression tests for the PDF micro-lab, not reader admission."""
import importlib.util
import tempfile
import unittest
from pathlib import Path


DEPENDENCIES = ('fontTools', 'uharfbuzz', 'pypdf', 'pymupdf', 'pypdfium2')
HAVE_DEPS = all(importlib.util.find_spec(module) for module in DEPENDENCIES)
if HAVE_DEPS:
    import pymupdf
    from pdf_representation_lab import decode_stream, make_pdf, shape
    from pdf_mark_composite_lab import composite_font
HAVE_PATHOPS = importlib.util.find_spec('pathops') is not None
if HAVE_DEPS and HAVE_PATHOPS:
    from pdf_ligature_split_lab import split_font


@unittest.skipUnless(HAVE_DEPS, 'install the micro-lab research dependencies')
class RepresentationLabTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.font = Path('assets/fonts/IBMPlexSansArabic-Regular.ttf').read_bytes()

    def test_one_ligature_maps_to_two_original_characters(self):
        glyphs, units = shape(self.font, 'لا')
        self.assertEqual(len(glyphs), 1)
        self.assertEqual(glyphs[0].source, 'لا')
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'ligature.pdf'
            path.write_bytes(make_pdf(self.font, 'لا', glyphs, units, 'visual', 'none', 'matrix'))
            self.assertEqual(decode_stream(path, glyphs), 'لا')
            with pymupdf.open(path) as doc:
                self.assertFalse(doc[0].get_images())
                trace = doc[0].get_texttrace()
                self.assertTrue(trace)
                self.assertTrue(all(t['type'] != 3 and t.get('opacity', 1) > 0 for t in trace))
                self.assertEqual(trace[0]['chars'][0][1], glyphs[0].gid)

    def test_stream_order_changes_without_mutating_cid_mapping(self):
        glyphs, units = shape(self.font, 'كتب')
        with tempfile.TemporaryDirectory() as root:
            root = Path(root)
            for order in ('logical', 'visual'):
                path = root / f'{order}.pdf'
                path.write_bytes(make_pdf(self.font, 'كتب', glyphs, units, order, 'none', 'matrix'))
                decoded = decode_stream(path, glyphs)
                self.assertEqual(decoded, 'كتب' if order == 'logical' else 'بتك')

    def test_actualtext_contains_source_not_a_reversed_surrogate(self):
        source = 'بَ'
        glyphs, units = shape(self.font, source)
        pdf = make_pdf(self.font, source, glyphs, units, 'visual', 'actual', 'matrix')
        encoded = ('/ActualText <FEFF' + source.encode('utf-16-be').hex().upper() + '>').encode()
        self.assertIn(encoded, pdf)

    def test_disabling_required_ligatures_is_not_the_same_shaping(self):
        original, _ = shape(self.font, 'لا')
        diagnostic, _ = shape(self.font, 'لا', disable_required_ligatures=True)
        self.assertEqual(len(original), 1)
        self.assertEqual(len(diagnostic), 2)
        self.assertNotEqual([g.gid for g in original], [g.gid for g in diagnostic])

    def test_mark_composite_keeps_original_source_in_one_code(self):
        font, original, composite, units = composite_font(self.font)
        self.assertEqual(len(original), 2)
        self.assertEqual(len(composite), 1)
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'composite.pdf'
            path.write_bytes(make_pdf(font, 'بَ', composite, units, 'visual', 'none', 'matrix'))
            self.assertEqual(decode_stream(path, composite), 'بَ')
            with pymupdf.open(path) as doc:
                trace = doc[0].get_texttrace()
                self.assertEqual(sum(c[1] >= 0 for t in trace for c in t['chars']), 1)
                self.assertTrue(all(t['type'] != 3 and t.get('opacity', 1) > 0 for t in trace))

    @unittest.skipUnless(HAVE_PATHOPS, 'install skia-pathops for the split diagnostic')
    def test_split_diagnostic_is_visible_and_encodes_each_scalar_once(self):
        font, original, parts, units, details = split_font(self.font)
        self.assertEqual(len(original), 1)
        self.assertEqual([g.source for g in parts], ['ا', 'ل'])
        self.assertTrue(all(p['bounds'][2] > p['bounds'][0] for p in details['parts']))
        with tempfile.TemporaryDirectory() as root:
            path = Path(root) / 'split.pdf'
            path.write_bytes(make_pdf(font, 'لا', parts, units, 'visual', 'none', 'matrix'))
            self.assertEqual(decode_stream(path, parts), 'ال')
            with pymupdf.open(path) as doc:
                trace = doc[0].get_texttrace()
                self.assertEqual(sum(c[1] >= 0 for t in trace for c in t['chars']), 2)
                self.assertTrue(all(t['type'] != 3 and t.get('opacity', 1) > 0 for t in trace))


if __name__ == '__main__':
    unittest.main()
