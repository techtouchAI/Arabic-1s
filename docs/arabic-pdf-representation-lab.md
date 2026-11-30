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
