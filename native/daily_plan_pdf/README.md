# Daily-plan native PDF candidate — not yet enabled

This crate is an implementation under acceptance, **not an approved production
exporter**. `DailyPlanNativePdf` calls it through a C ABI for application
fixtures. `StudyPlanPdf` is deliberately not switched until the required PDF
reader, visual, completeness, Android and Windows tests pass.

Parley performs text layout, Unicode BiDi and OpenType shaping with HarfRust;
Krilla paints those laid-out glyphs as PDF text. There is no raster page or
additional invisible text layer. Parley 0.6 infers paragraph direction from its
first strong character; the renderer prefixes an invisible RTL mark to the
layout-only string to match the application's RTL paragraph context, without
changing stored content. The original character-level re-shaping experiment is
retained only in tests, not used to reject generation. Text ranges are passed to
Krilla for serialization, but extraction, copy, search, `/ActualText` and
ToUnicode are not acceptance criteria. Visual order and shaping still require
independent review of every relevant case.

The C interface takes a null-terminated UTF-8 JSON document through
`bayan_pdf_generate` and returns an opaque result. The caller obtains data,
length or error from the accessors and always calls `bayan_pdf_result_free`.
Fonts are supplied as bundled bytes in the request; the font collection does
not consult system fonts or the network. Input validation, panic containment,
and ownership of the returned buffer are handled at the boundary.

Current limitations prevent adoption: explicit bidi controls and difficult
ligature cases are not yet proven; the cover, label colors and footer do not yet
match the existing exporter; platform libraries are not built or packaged for
Android/Windows; visual parity, physical A4 printing and target-device
memory/performance have not been validated. The fixture is a screening gate,
not evidence that these issues are solved.
