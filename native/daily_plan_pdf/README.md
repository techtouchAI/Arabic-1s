# Daily-plan native PDF candidate — not yet enabled

This crate is an implementation under acceptance, **not an approved production
exporter**. `DailyPlanNativePdf` calls it through a C ABI for application
fixtures. `StudyPlanPdf` is deliberately not switched until the required PDF
reader, visual, completeness, Android and Windows tests pass.

Parley performs text layout, Unicode BiDi and OpenType shaping with HarfRust;
Krilla paints the actual shaped glyphs as PDF text and receives the original
UTF-8 ranges. There is no raster page and no additional invisible text layer.
The character-level shaping pass must produce the same glyph sequence and
positions as Parley's layout or the renderer returns an error. Its byte ranges
refer to the original run, not the caret-oriented per-character Parley ranges;
the renderer never rewrites the source text to suit a particular PDF reader.
Krilla may use `/ActualText` for many-to-many glyph mappings. Those spans must
be checked together with glyphs, ToUnicode, geometry and actual reader output;
their existence is not evidence that copy or search works.

The C interface takes a null-terminated UTF-8 JSON document through
`bayan_pdf_generate` and returns an opaque result. The caller obtains data,
length or error from the accessors and always calls `bayan_pdf_result_free`.
Fonts are supplied as bundled bytes in the request; the font collection does
not consult system fonts or the network. Input validation, panic containment,
and ownership of the returned buffer are handled at the boundary.

Current limitations prevent adoption: reader extraction/search has failed;
explicit bidi controls and difficult ligature cases are not yet proven; the
cover, label colors and footer do not yet match the existing exporter; platform
libraries are not built or packaged for Android/Windows; interactive selection,
visual parity and device memory/performance have not been validated. The
fixture is a screening gate, not evidence that these issues are solved.
