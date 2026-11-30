"""Invariants for the restricted paragraph fixture generator, not acceptance."""
import importlib.util
import tempfile
import unittest
from pathlib import Path


DEPS = ('fontTools', 'uharfbuzz', 'pypdf', 'pymupdf', 'pypdfium2', 'bidi')
HAVE_DEPS = all(importlib.util.find_spec(name) for name in DEPS)
if HAVE_DEPS:
    from pdf_paragraph_lab import CASES, layout, selection_manifest, visual_runs
    from pdf_representation_lab import decode_stream, make_pdf, shape


@unittest.skipUnless(HAVE_DEPS, 'install paragraph research dependencies')
class ParagraphFixtureTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.path = Path('assets/fonts/IBMPlexSansArabic-Regular.ttf')
        cls.font = cls.path.read_bytes()

    def test_mixed_bidi_runs_preserve_original_ranges(self):
        line = CASES['mixed_paragraph']['lines'][0]
        runs = visual_runs(line)
        self.assertEqual(''.join(line[r['start']:r['end']] for r in sorted(runs, key=lambda r: r['start'])), line)
        self.assertTrue(any(r['level'] % 2 == 0 and 'ABC 123' in line[r['start']:r['end']] for r in runs))
        self.assertEqual(line[runs[0]['start']:runs[0]['end']], ' في الدرس')

    def test_amiri_native_lam_alef_has_two_source_components_without_splitting(self):
        font = Path('assets/fonts/Amiri-Regular.ttf').read_bytes()
        glyphs, _ = shape(font, 'لا')
        self.assertEqual(len(glyphs), 2)
        self.assertEqual([g.source for g in sorted(glyphs, key=lambda g: g.start)], ['ل', 'ا'])
        # The comparison is about native HarfBuzz shaping, not proof that the
        # full paragraphs, viewer selection or visual rendering pass.
        plex, _ = shape(self.font, 'لا')
        self.assertEqual(len(plex), 1)
        self.assertEqual(plex[0].source, 'لا')

    def test_explicit_controls_and_mirrored_punctuation_are_rejected(self):
        for text in ('مثال \u2066ABC\u2069', 'نص (مثال)'):
            with self.assertRaises(ValueError):
                visual_runs(text)

    def test_all_sources_partition_and_logical_stream_is_original(self):
        for name, case in CASES.items():
            with self.subTest(name=name):
                source, glyphs, records, units = layout(self.font, case['lines'])
                self.assertEqual(''.join(g.source for g in sorted(glyphs, key=lambda g: g.start)), source.replace('\n', ''))
                select = selection_manifest(self.path, case, records, units)
                self.assertEqual(select['word'], case['word'])
                with tempfile.TemporaryDirectory() as root:
                    path = Path(root) / 'paragraph.pdf'
                    path.write_bytes(make_pdf(self.font, source, glyphs, units, 'logical', 'none', 'matrix'))
                    self.assertEqual(decode_stream(path, glyphs), source.replace('\n', ''))


if __name__ == '__main__':
    unittest.main()
