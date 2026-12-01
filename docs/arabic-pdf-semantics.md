# Arabic text semantics in PDF: design constraints, not an admitted renderer

A PDF code, CID, glyph, Unicode character and logical text range are different
objects. Visual correctness, encoded semantic correctness and what a given
viewer selects/copies/searches must be tested independently. None of the
existing fixtures is currently a production reference or a proof of a universal
encoding.

## Mappings and granularity

* In a Type 0 font, an encoded PDF **character code** is mapped by its Encoding
  CMap to a CID; a CID font maps the CID to a glyph. `CIDToGIDMap` is a
  glyph-selection map, not a Unicode map. The font's `ToUnicode` maps each
  **PDF character code**, not an arbitrary displayed glyph, to a Unicode
  sequence. Independent codes may select the same glyph and carry different
  `ToUnicode` values when the original source semantics differ.
* One visible lam-alef glyph can legitimately map to the original logical
  two-character Unicode sequence `ل` + `ا` in `ToUnicode`. A contextual
  Arabic glyph corresponding to one source character maps to that original
  character, not to a guessed presentation form. A composed mark glyph can
  map to the exact original source sequence if that is genuinely the cluster
  represented by that code. Mapping is correct only when it preserves the
  actual source, including combining marks, and the font code really paints
  the intended shape at the intended position.
* A `ToUnicode` entry is per code, so it cannot by itself unambiguously encode
  every many-to-many cluster. Mapping the full source cluster to *every* one
  of several glyph codes duplicates the text; guessing or omitting marks is
  not a valid fix. When there is no faithful per-code partition, a suitably
  scoped `ActualText` span can provide the original replacement text for the
  *whole* corresponding marked content or structure element. It must not
  duplicate text outside the span or reverse/alter characters to accommodate
  one reader. The mere presence of `ActualText` does not guarantee extraction,
  partial selection, search, accessibility or a correct reading order.
* A tagged logical structure tree, appropriate document language and correct
  ordering are additional accessibility concerns. They are not substitutes
  for visible shaping or a proof that ordinary viewer copy/search uses the
  tree. These labs do not yet generate or validate a tagged reference PDF.
* Glyph splitting is not automatically semantic: every emitted code must
  correspond to the source it claims and paint the right part without a
  hidden duplicate; selection boxes must remain meaningful. Splitting an
  intertwined ligature at an arbitrary geometric coordinate does not establish
  which strokes represent which character. The earlier split microcase is a
  causal diagnostic, not an approved method. Likewise, disabling a required
  ligature just to get extraction changes shaping and is not acceptable.

These are design constraints grounded in the PDF format's distinction between
encoding and Unicode mapping, not a claim of conformance for any existing
fixture. ISO 32000-1 §9.10.3 describes `ToUnicode` mappings to UTF-16BE
character **sequences**, including ligatures; the PDF Association's [Tagged
PDF Best Practice Guide](https://pdfa.org/download-area/publications/Tagged-PDF-Best-Practice-Guide.pdf)
explains `ActualText`, narrow spans and logical structure. W3C's [PDF3
technique](https://www.w3.org/WAI/WCAG22/Techniques/pdf/PDF3) distinguishes
logical reading order from visual layout. Those sources do not establish
consistent implementation across reader versions.

## Admission obligations

The current user policy permits omitting or simplifying optional Arabic vowel
marks if necessary for compatibility. A candidate must still preserve all
original base letters (including hamza/madda distinctions), spaces, punctuation,
word/paragraph order and source direction controls; draw correctly joined
letter shapes; and pass independent text extraction, native search, word selection
and clipboard copying, and paragraph selection/copy for Arabic and mixed
Arabic/Latin/digits. Record raw output as well as any normalization used for a
secondary diagnostic; never silently discard source controls or combining
hamza/madda. The diagnostic removes only U+064B–U+0652 after NFC, not all
combining characters. This is an explicitly lossy comparison, not permission
to alter stored curriculum content or a substitute for native search/copy.
PDFium, MuPDF and Poppler all matter, and viewer/library versions must
be recorded. Neither `ToUnicode` nor `ActualText` alone supplies this proof.
The full suite also needs multiple fonts, long wrapped/paginated content,
accessibility, offline Android and Windows builds, and actual device touch and
mouse tests. If any are missing, the application path remains unchanged.
