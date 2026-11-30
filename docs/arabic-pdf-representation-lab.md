# Arabic PDF representation: controlled diagnosis

This is an investigation, **not an approved PDF exporter**. It does not change
or remove the application's existing export path, nor enable the native
candidate. No merge or release is authorized by these results.

## What earlier failures do and do not show

* The application's old fixture used correct logical source order in `TJ` and
  `ToUnicode`, but drew that text invisibly with nominal glyph metrics while a
  separate image supplied the visible page. Readers reconstructed different
  orders. The bitmap and invisible text also fail the vector/visible-text
  requirement. This is evidence about that file, not a general PDF rule.
* The HarfBuzz outline experiment gave MuPDF exact text for six short Arabic
  examples on the 14 tested faces, but PDFium and Poppler generally did not;
  it lacked mixed-direction layout and pagination. It proved that reader
  disagreement remains even when a real shaper is used, not which encoding
  universally fails.
* The first Parley/Krilla candidate painted visible glyphs; duplicated source
  ranges and `/ActualText` coincided with duplicated marks. After a verified
  second shape refined source ranges, its actual application fixtures still
  produced 0/100 exact sentences in all three readers. The first page had no
  image or `/ActualText`, but many `/ReversedChars` spans. Thus duplicated
  source ranges were one defect, not a complete explanation.
* Payv, Typst, fpdf2 and Pango/WeasyPrint samples also failed their respective
  reader screens. Those screens used different inputs and pipelines and cannot
  establish a common individual bug or prove there is no compliant solution.
  Details and run numbers remain in `arabic-pdf-engine-investigation.md`.

## Separate questions

1. **Visual shaping:** HarfBuzz returns glyph IDs, advances and offsets from
   original source characters and the font. The lab checks that MuPDF's PDF
   glyph trace has those IDs and origins and that the text is visible. It also
   saves raster images. This proves neither that HarfBuzz's result is
   linguistically right nor that a viewer or printer renders all fonts right;
   images must be reviewed independently.
2. **Stored semantics:** a single embedded Type 0 / CIDFontType2 font has
   `/CIDToGIDMap` and a per-CID `/ToUnicode` mapping to the original source
   cluster. The lab decodes the content stream, checks those maps, and records
   stream order. `/ActualText`, when present, contains the actual original
   source, not a reversed substitute. No hidden text, bitmap layer, or source
   mutation is used. A correct mapping describes individual codes; it does
   not prescribe how every extractor reconstructs line order from geometry.
3. **Reading and search:** the original text is compared to MuPDF, PDFium and
   Poppler independently. Raw strings are saved; NFC and removal of
   reader-inserted directional controls are used only for comparison when the
   input itself has no such controls. No letters, punctuation, combining marks,
   or internal whitespace are removed or rearranged. MuPDF/PDFium use native
   search; Poppler's CLI is only checked for the query in extracted text.
   Neither CLI extraction nor these APIs prove interactive selection/copy.

## Controlled files

`tools/pdf_representation_lab.py` shapes one short single-direction run per
case. For each run it holds font, glyph IDs, source mappings, positions and
visible paint constant, and varies:

* logical versus visual glyph command order;
* no marked content, whole-run `/ActualText`, per-glyph `/ActualText`, or
  `/ReversedChars` for visual RTL runs;
* absolute `Tm`/`Tj` versus baseline `Tm` plus `Ts`/`TJ` positioning.

Latin and one Arabic character are controls; `كتب` isolates RTL ordering without
ligature or marks; `لا` isolates a two-character/one-glyph ligature; `بَ`
isolates one mark; `مُؤَكَّدٌ` and a sentence add overlapping marks and
many glyphs. The extra `_no_rlig` variants deliberately disable a **required**
font feature as a diagnostic, not as an acceptable rendering strategy.
PDFs, decoded mappings, raw output, native search, glyph traces and render
comparisons are written to the output directory. A green research job means
the measurements executed, not that the representation was admitted.

## Local observations: IBM Plex Sans Arabic Regular

MuPDF 1.25.5, PDFium 159.0.8149.0 via pypdfium2 5.15.2, HarfBuzz 15.0.0,
pypdf 5.9.0, and Poppler 21.04.0 (`pdftotext` WebAssembly build). The CI job
uses native Ubuntu Poppler; its own version and observations must be read
separately. All variants below used visible traced glyph IDs and origins that
matched the shaper. The tiny pixel differences between reversed paint orders
are recorded, not silently assumed to be zero.

| Minimal case / representation | Stream decoded through ToUnicode | MuPDF | PDFium | Poppler |
| --- | --- | --- | --- | --- |
| `كتب`, visual commands, no ActualText | `بتك` | `كتب`, search yes | `كتب`, search yes | `كتب` after removing reader-added controls |
| `كتب`, same glyph positions, whole-run ActualText=`كتب` | `بتك` | `بتك` | `بتك` | `بتك` |
| `لا`, one glyph, no ActualText | `لا` | `لا`, search yes | `ال`, search no | `ال` |
| `لا`, same glyph, whole-run ActualText=`لا` | `لا` | `لا`, search yes | `ال`, search no | `ال` |
| `بَ`, visual commands, no ActualText | `َب` | `َب` | `َب` | base and mark on separate lines |
| `بَ`, same glyph positions, whole-run ActualText=`بَ` | `َب` | `بَ`, search yes | `بَ`, search yes | `َب` |
| `بَ`, logical commands, no ActualText | `بَ` | `بَ`, search yes | `َب` | mark and base on separate lines |

For `سلام` the visual stream consists of `م`, `لا`, `س`; all three returned
`سالم`, whereas logical glyph commands produced `سلام` in MuPDF but `سالم`
in PDFium and Poppler. The single-glyph `لا` case demonstrates that reader
ordering can change *within a single multi-scalar ToUnicode mapping*; it is
not explainable solely as a reordering of multiple glyph commands. With marks,
geometry and text grouping also affect results: whole-run `/ActualText` helped
two readers for `بَ` but not Poppler, and did not rescue the full sentence.
These are observed behaviors for these versions, not claims about each
reader's internal algorithm or every valid PDF representation.

A targeted source review helps locate the divergence, with a version caveat:
we did not verify that the examined commits are the exact binaries in either
run. In Poppler's [`TextOutputDev.cc` at 4e31678](https://github.com/tsdgeos/poppler_mirror/blob/4e31678dd8f50720b2e18844fa9ebc138ecfc3f7/poppler/TextOutputDev.cc),
`TextPage::addChar` distributes one code's `uLen` Unicode characters across
its width; `dumpFragment` calls `reorderText`, whose RTL paths reverse scalar
sequences. The `ActualText` handler feeds replacement characters back into the
same text-page reconstruction. The combining helper's lookup table covers
specific spacing accents, not Arabic fatha; geometric overlap and baseline
thresholds also split words. This is consistent with the above isolated
observations, but is not a traced execution of the installed binary.
In a reviewed [`cpdf_textpage.cpp` at 70e8a41](https://github.com/chromium/pdfium/blob/70e8a41b9a4a7234dabb9e76eebc931e05f96951/core/fpdftext/cpdf_textpage.cpp),
PDFium appends each scalar returned by the font mapping to a temporary text
line, then `CloseTempLine` applies directional segmentation and reverses RTL
segments. Its ActualText path also builds character records and geometry
before line processing. These source paths explain plausible differences
between mapping, geometry and final extraction; the exact compiled revision
and execution path still require verification before treating them as proven
causes for a specific viewer.

CI run 46413153438 reproduced the one-glyph `لا` and split controls with native
Poppler 26.01.0, alongside MuPDF 1.25.5 and PDFium 159.0.8149.0. The original
was `لا` in stream order and MuPDF but `ال` in PDFium and Poppler; the split
control extracted `لا` in all three. In CI run 46413711983, native Poppler
26.01.0 reconstructed the separate-glyph `بَ` without ActualText correctly,
whereas the local Poppler 21.04.0 WebAssembly build split it across lines.
With whole-run ActualText, Poppler 26.01.0 returned `َب` while MuPDF and
PDFium returned `بَ`. These version-specific results must not be generalized
to all Poppler APIs or builds. The research job only reports measurements and
remains distinct from the failing application PDF gate.

Disabling `rlig` gave two glyphs for `لا` and all three extractors returned the
source, but rendering changed from the ligature into a U-like form. This is a
**visual shaping failure**, not a solution. It is useful only as a control
showing that character-to-glyph cardinality matters.

## Composite-mark control — not a solution

To distinguish geometric mark grouping from a multi-scalar mapping,
`tools/pdf_mark_composite_lab.py` constructs one experimental glyph from the
shaped outlines and offsets for `بَ`, maps its single CID to the original
`بَ`, and compares it to the two-glyph baseline. Locally MuPDF returned `بَ`;
PDFium returned `َب` without ActualText and `بَ` with it; Poppler returned
`َب` in both cases. Thus removing the separate mark text position alone did
not make all readers agree. The rendered pixels also differed from the
baseline at 4×, so the composite is not established as visually equivalent.
Its font is not shipped and its measurement is not an acceptance result.

## Geometric split diagnostic — not a solution

`tools/pdf_ligature_split_lab.py` tests a narrower causal hypothesis: split
one real ligature outline into two visible, horizontally positioned glyphs in
a renamed experimental derivative font, assign one source scalar to each,
and compare against the original single-glyph PDF. Locally, all three readers
returned and found `لا` for the split specimen while PDFium and Poppler
returned `ال` for the single glyph. No hidden text or extra page was used.

This does **not** establish a correct general representation. The vertical cut
is geometric, not a demonstrated division of the lam and alef components;
selection geometry and semantic attribution are unverified. Raster comparison
at 4× was not pixel-identical (the exact differences are recorded), and other
ligatures, overlapping marks, fonts, mixed text and copy interactions remain
untested. The derived font is a diagnostic artifact only and is never shipped.

## Reproduce

```sh
python -m pip install pymupdf==1.25.5 pypdfium2==5.15.2 pypdf==5.9.0 \
  fonttools==4.60.1 uharfbuzz==0.57.0 skia-pathops==0.8.0.post2
# Install a native Poppler pdftotext on PATH, then:
python -m unittest discover -s tools -p 'test_pdf_representation_lab.py' -v
python tools/pdf_representation_lab.py --out /tmp/pdf-lab
python tools/pdf_ligature_split_lab.py --out /tmp/pdf-lab/split
python tools/pdf_mark_composite_lab.py --out /tmp/pdf-lab/mark
```

`--poppler /path/to/pdftotext` selects a different executable. Missing Poppler
is reported and cannot pass a microcase. The lab is deliberately limited to
single-direction source: mixed-direction runs, source bidi controls, long
paragraphs, tagged PDF, real selection/copy and Android/Windows integration
require additional independent tests before any solution can be moved into the
application.

## Paragraph and desktop-interaction screen (not acceptance)

`tools/pdf_paragraph_lab.py` lays out two explicit lines of connected Arabic,
lam-alef, fully marked Arabic and mixed Arabic/Latin/digits. It varies logical
or visual command order and ActualText scope, and saves a geometry manifest,
raw reader outputs, search observations and page renders. Local results with
MuPDF 1.25.5, PDFium 159.0.8149.0 and Poppler wasm 21.04.0 had **no raw exact
paragraph match**. An explicitly separate diagnostic normalizes NFC and line
endings, removes edge whitespace and reader-added direction controls (only
when absent from the source); it is not evidence of preserving those bytes.
After that normalization only MuPDF matched the connected and lam-alef
paragraphs in the logical/no-ActualText and logical/per-glyph variants. No
variant matched the marked or mixed paragraph in all three readers. These
fixtures don't encode the line break as a PDF text code, and the whole-span
ActualText variant spans both lines; the results do not rule out other valid
representations.

CI run [46427769283](https://github.com/techtouchAI/Arabic-1s/actions/runs/46427769283)
tested mouse actions only on the `visual-none` paragraph variants, not every
variant. Chrome 158.0.8127.36 copied the exact selected word in the connected
(`الدرس`), ligature (`الطالب`), and mixed (`ABC`) cases, but copied `َّطال`
instead of `الطَّالِبُ` in the marked case. The exact two-line source was not
copied in any case: for instance, the connected result included `يف` instead
of `في`, and the ligature result included `ال` instead of `لا`. Those
observations depend on the automation's selection geometry; they are not a
blanket verdict about every representation or viewer operation.

MuPDF GL 1.27.0 left the X11 clipboard sentinel unchanged for all attempts,
so **no MuPDF clipboard result was observed**. Possible automation or build
limitations remain unverified: [MuPDF GL 1.27.0's source](https://github.com/ArtifexSoftware/mupdf/blob/1.27.0/platform/gl/gl-ui.c)
has both a FreeGLUT system-clipboard implementation and a fallback internal
clipboard; the installed binary's path was not determined. Evince 49.alpha
never presented a window to the automation, so **Poppler interactive behavior
was not measured**; the log included an accessibility-bus warning but that
alone does not establish the cause. Installed Poppler packages and the CLI were
26.01.0; their presence does not independently prove the exact runtime
library loaded by Evince. Chrome's embedded PDFium revision was not identified
and must not be conflated with the Python PDFium version. Screenshots and full
reports are in that run's `controlled-pdf-representation-lab` artifact; search
was attempted but screenshots have not been reviewed and search success was
not automatically asserted. A successful research job means the harness ran,
not that these tests passed. No Android/Windows or touch behavior was tested
by this desktop screen.

## Relaxed optional-mark policy (research only)

The user now permits optional vowel marks to be omitted if necessary, while
retaining all letters and their joined appearance, word order, mixed-direction
text, copy and search. A separate diagnostic compares NFC text after removing
only U+064B–U+0652 (tanwin, short vowels, shadda and sukun). It does not strip
combining hamza/madda, letters, punctuation, internal whitespace or controls
present in the source. Exact original-text output is still reported separately.
The actual daily-fixture screen now applies the same optional-mark relaxation
to sentence counts and accepts a native search for either the original or
unvowelled query, reporting both. All other structural, marker and reader checks
remain; this screen alone is not full admission. The generic audit also
screens optional-mark loss by default and records both queries and comparisons;
`--require-optional-marks` retains its strict mode. Poppler's extracted query
is still not interactive search.

The existing paragraph lab was run locally both with the original shaped text
and with an explicitly unvowelled copy using `--omit-optional-marks` (the report
retains both originals and input). With MuPDF 1.25.5, pypdfium2/PDFium
159.0.8149.0, Poppler wasm 21.04.0 and IBM Plex Sans Arabic, the unvowelled
version of the original marked paragraph matched in all three readers after
line-ending/edge/control normalization for `visual-none` and `logical-none`.
This is **one extraction observation**, not admission: the same variants did
not match the ligature and mixed paragraphs in all readers; their exact copy,
interactive search, visual equivalence and device behavior remain unproven.
Neither original curriculum nor application PDF output was silently modified.

The remaining failure is not limited to vocalization. With this font HarfBuzz
shapes `في` as one glyph (gid 1278 for this exact font file), as it does `لا`
(gid 1066). In the unvowelled mixed example, the visual/no-ActualText file
produced `يف` for `في` in all three extractors; PDFium also reconstructed
`ABC 123` as `123 ABC`, while MuPDF and Poppler had different mixed-run/spacing
results. This explains why dropping marks alone does not resolve these
fixtures. These observations do not identify a universally valid way to split
or remap either glyph.

### Amiri comparison

A separate unvowelled local run with the bundled Amiri regular face
(`--font assets/fonts/Amiri-Regular.ttf --omit-optional-marks`) was compared
using the same MuPDF, PDFium and Poppler wasm versions as above. For this font
HarfBuzz shapes `لا` as two native glyphs with separate logical source ranges;
no outline splitting is involved. One connected paragraph matched all three
extractors after the laboratory normalization with visual and logical ordering,
without ActualText. The ligature paragraph still failed PDFium on a line-end
space; other paragraphs had word-spacing and mixed-direction failures. This is
neither exact raw-copy nor interactive-copy evidence, nor a visual or layout
acceptance test. A separate CI research run records font path and SHA-256; it
is not an admission gate and does not replace the existing PDF engine.
