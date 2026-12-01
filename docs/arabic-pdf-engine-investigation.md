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
The previous research job also ran `pdftotext` and saved its actual output.
That job has been retired: it is not an implementation or an acceptance gate.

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

## Screening a complete layout engine

Typst was evaluated and is currently excluded from the adoption path.
It provides bidi, shaping, layout, tables, pagination and vector PDF output,
but did not meet the reader screen below. The separately published Flutter bridge
`typst_flutter` 3.0.0 declares Android and Windows support but requires Dart
3.11, while this repository's CI currently uses Flutter 3.35 / Dart 3.9; its
native binaries also require separate build and supply-chain verification.
It is not an approved dependency.

`tools/probe_typst_pdf.py` generates actual Typst PDFs using each isolated
project font, with Arabic diacritics, ligatures, mixed Arabic/Latin text,
Arabic-Indic and Western digits, explicit bidi isolates, and a 100-marker
automatically paginated section. It calls `tools/pdf_reader_audit.py`, which checks embedding,
ToUnicode, A4, absence of raster images and invisible text, exact one-line
extraction and native search APIs in MuPDF and PDFium, plus Poppler extraction
when available.
`pdf_reader_audit.py` returns a failing process status for a failed candidate;
`--allow-missing-poppler` permits exploratory reporting but cannot pass it.
The larger document's markers are checked for loss/duplication, not as proof
that every long paragraph is reconstructed correctly. Poppler's command-line
extraction is not an interactive search test. The audit does not prove correct
visual shaping, selection rectangles, tables, real-device performance,
accessibility, or application integration; all remain required.

Locally, `typst` Python package 0.15.2 produced vector A4 files with the
expected embedded font and all 100 markers for each face, but failed the
extraction/search screen in MuPDF and PDFium for every face. This Python probe
is not the Flutter bridge, and does not prove the exact bridge binary's
behavior. In CI run 46317306764, before the explicit-isolate case was added, Poppler's
exact extraction was 0/8 for 12 faces and 1/8 for each Amiri face; all faces
failed the overall screen.

## Legacy file: traced cause, not inferred from extraction alone

`tools/analyze_daily_pdf_structure.py` inspects the actual application fixture,
decodes its `TJ` operand through that font's `ToUnicode` CMap, records text
render mode and position, and compares the same page in three engines. In CI
run 46396825885, page 1's `L000` operator used `/Identity-H`, with no unmapped
codes; mapping in stream order produced exactly the original sentence. The
operator was `3 Tr` (invisible text), the page contained a raster image, and
no `/ActualText` was present in that page stream. MuPDF reported the Arabic
in reverse word/character order, PDFium also reversed the Latin marker, and
Poppler added directional controls while producing a different ordering.

Thus, for this particular file, neither a reversed stored string nor a wrong
per-character ToUnicode map explains the observed reversal. The visible
shaping is baked into a separate bitmap; the hidden text uses nominal glyph
metrics, not the positioned shaped glyphs. Reader text reconstruction from
that separate content and its geometry yields different orders. This finding
does not prove that every PDF with correct stream order or ToUnicode will
extract correctly, or that reader-independent extraction is impossible.

## Native candidate: source-cluster issue

The initial native candidate generated visible vector glyphs, but failed all
three readers on the marked 100-line fixture in CI 46399735327; MuPDF produced
duplicated marks and PDFium split some marks across extracted lines. Its first
page contained 248 `/ActualText` references and 30 `/ReversedChars` references.
Those counts alone do not establish an invalid PDF; the failed reader results
show the output is not acceptable.

Parley's ranges expose caret-oriented components rather than always assigning
the full source cluster to every glyph. In CI 46401534093 a glyph for the
combined shadda and fatha was associated with the latter component's byte range
`66..68`, while HarfRust's character-level cluster covered both source marks,
`64..68`. Requiring the latter range to fit inside the former therefore
rejected the input. The candidate now derives character-level ranges from a
second HarfRust shape and refuses output unless glyph IDs and positions agree
with layout; this is an implementation change, not yet evidence of reader
compatibility. Ligatures, bidi controls and line-break context remain to be
validated.

In CI 46403278104 the revised engine built, its Rust tests passed and the
actual Dart FFI generated both application fixtures, but it still failed the
screen: all three readers recovered the Arabic sentence 0/100 times, and
MuPDF and PDFium search failed. The first page had no images, zero
`/ActualText` spans and 216 `/ReversedChars` spans. PDFium split marks onto
separate extracted lines; MuPDF inserted spaces and line breaks. These
observations do not isolate a single cause, and do not establish visual parity.
The native candidate remains disconnected from the production export button.

## Independent Pango architecture screen

`tools/probe_pango_pdf.py` screens a different stack: HTML/CSS pagination,
Pango shaping and WeasyPrint PDF serialization. It uses an explicitly bundled
font and the same independent reader gate, including shaping, mixed text,
explicit isolates and a long 100-marker section. Its former dedicated CI job
reported results as research, not an application acceptance pass; the job has
been replaced by controlled PDF representation diagnostics. This is not an
Android/Windows integration and says nothing yet about Flutter preview parity,
interactive copy or native deployment. A failed screen cannot authorize the
stack; a passing screen would only justify further architectural evaluation.

CI 46404344695 ran WeasyPrint 66.0 with IBM Plex Sans Arabic Regular: all
three readers returned 0/9 exact case matches. Search found 4/9 queries in
MuPDF, 3/9 in PDFium, and 4/9 in Poppler's extracted text; the 100 markers
were found by MuPDF and no structural errors were reported. In the first
case PDFium split combining marks onto separate lines and both PDFium and
MuPDF returned unexpected Latin glyphs for some Arabic letters. The research
job's green status means only that the measurements ran, not that the PDF
passed. This screens one font and one stack configuration, not every possible
Pango-based implementation.

## Application integration and admission

`DailyPlanDocument` now supplies the same logical content, fallback values,
field order and visibility to both preview and the existing exporter. It is
not a shared layout engine: the preview and exporter still lay out separately.
The current exporter still uses raster pages and invisible text; it must remain
blocked from release until a replacement passes the gate.

The actual single- and full-plan fixture gate now requires MuPDF and PDFium
native search plus extraction from both and Poppler, A4, embedded fonts with
ToUnicode, no images or invisible text, and complete marker and Arabic
sentence counts. It does not establish interactive selection/copy behavior,
visual correctness, platform integration, complete pagination, or performance.
The existing fixture has no source bidi controls, so only controls inserted by
readers are ignored there; cases containing source controls still need a
separate exact-preservation test.

A finished replacement must incorporate a reliable bidi and shaping pipeline,
proper glyph-to-Unicode/cluster mapping, line breaking and pagination, and
must be tested with mixed text, marks, long content, search/copy and real
viewers on Android and Windows. Font licensing, memory and reproducible native
builds must also be checked before release.
