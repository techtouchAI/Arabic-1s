# Arabic PDF renderer investigation — not a production renderer

The daily-plan PDF path currently rasterizes pages and its hidden text layer
fails the independent logical-order test. Do not merge or release it as a
finished Arabic PDF implementation. The production test in
`tools/inspect_daily_pdf.py` remains in force.

## Reproducible HarfBuzz experiment

`tools/probe_harfbuzz_pdf.py` is an isolated Python experiment, not application
code. It shapes six single-direction Arabic examples using HarfBuzz, emits a
vector PDF with a text-bearing glyph for each source cluster and paints the
other glyph outlines, and compares actual extraction with PyMuPDF, PDFium and,
when installed, Poppler. It exercises every `.ttf` in `assets/fonts` and saves
both the PDF files and the exact text returned by each reader. The comparison
uses NFC and ignores directional controls, but does not remove or reorder
letters or diacritics. A green research job means only that the experiment
ran; individual reader results are reported, not marked as production success.

For local reproduction (use a virtual environment):

```sh
pip install pymupdf==2.2 uharfbuzz==0.57.0 fonttools==4.69.1 pypdfium2==5.15.2
python tools/probe_harfbuzz_pdf.py assets/fonts /tmp/harfbuzz-review
```

With those versions in the agent environment, all six examples on each of the
14 font faces were recovered by PyMuPDF. PDFium returned zero exact matches for
12 faces and one out of six for each Noto Kufi face. For example, PDFium
returned `َأْقَساُم ...` for the first input: combining marks and ligature
characters were reordered. This is not a claim that every PDFium API or
viewer behaves identically, nor proof that every other PDF encoding fails.
The research job also runs `pdftotext` and saves its actual output.

The prototype is deliberately narrow: it cannot process mixed RTL/LTR runs,
wrap text, paginate, subset fonts, provide tagged PDF/accessibility, or print a
study plan. It does not test selection, search, mobile/Windows rendering, or
memory. Its custom minimal PDF writer is not production code. Glyph ordering,
clusters and mappings must be validated on the actual target viewers; passing
one extraction library is not sufficient. Reversing stored Unicode to suit a
particular reader would change the text mapping and is not a general fix.

Related independent reports document reader-specific handling of Arabic
ligature and mark clusters:

- https://github.com/pymupdf/PyMuPDF/issues/5296
- https://github.com/storytold/pdfcraft/pull/660
- https://github.com/cloudflare/kitesurf/pull/198

A finished replacement must incorporate a reliable bidi and shaping pipeline,
proper glyph-to-Unicode/cluster mapping, line breaking and pagination, and
must be tested with mixed text, marks, long content, search/copy and real
viewers on Android and Windows. Font licensing, memory and reproducible native
builds must also be checked before release.
