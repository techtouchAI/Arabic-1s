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

Disabling `rlig` gave two glyphs for `لا` and all three extractors returned the
source, but rendering changed from the ligature into a U-like form. This is a
**visual shaping failure**, not a solution. It is useful only as a control
showing that character-to-glyph cardinality matters.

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
```

`--poppler /path/to/pdftotext` selects a different executable. Missing Poppler
is reported and cannot pass a microcase. The lab is deliberately limited to
single-direction source: mixed-direction runs, source bidi controls, long
paragraphs, tagged PDF, real selection/copy and Android/Windows integration
require additional independent tests before any solution can be moved into the
application.
