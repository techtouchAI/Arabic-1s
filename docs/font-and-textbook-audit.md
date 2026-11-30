# Font and textbook-answer work: partial, independently audited

## Textbook fragments

The book exercises are `Topic.kind == exercises` in the generated curriculum,
not the separate 228-question revision bank. The current inventory covers 55
exercise topics and 752 source **fragments**. A fragment can be a heading,
continuation, or multiple subquestions; it must not be counted automatically as
a distinct exercise. `tools/audit_textbook_solutions.py` checks exact unchanged
prompt, unique location and source-topic references. Its `--require-complete`
mode fails while any fragment is unreviewed. A routine green structure test does
not claim that all exercises have been solved or substantiate answer quality.

Six answers have been drafted for the first grammar exercise in `p1-u1/t7`,
with evidence references to the same unit's text and rules; they appear under
the matching exact question in the topic view. The remaining 746 fragments are
**unreviewed**, not declared impossible or insufficient. Their classification,
answers and independent educational review remain outstanding. Existing Word
exam export and question-bank PDF do not export the book exercise topics: these
six answers are not yet available in Word/PDF export. The tests do not prove
that the entire book is solved or that answer exports work.

## Existing fonts and limits

The four source Word files reference Arial in directly inspected XML where an
explicit font was present; the separate sample also mentions Times New Roman.
None of these files embedded a font part in `word/fonts`. The daily-plan source
PDF has 17 image pages and no PDF fonts, so it cannot identify its original
typeface by embedded font metadata. The two book PDFs list embedded subset
fonts including Arial and `ae_AlMateen`/`ae_AlArabiya`; font names alone do not
establish licensing or which face should be redistributed. No new font was
added or extracted.

All six bundled regular faces (Almarai, Amiri, Cairo, IBM Plex Sans Arabic,
Noto Kufi Arabic, Tajawal) have Arabic GSUB, GPOS and cmap coverage for a
small sample of connected words, lam-alef, marks, Latin, digits and Arabic
punctuation. This is a coverage screen, not a visual quality ranking or a
proof of correct shaping for all text. The tentative application default is
IBM Plex Sans Arabic, already bundled and used by the existing question/daily
PDF settings; regular and bold are available under its bundled OFL license.
Existing alternatives remain available; no claims of universal superiority
or removal of fonts have been made.

The central application theme now allows selection among the six bundled
families and persists the choice; the verse widget follows that theme. New
question-print screens initially select the app preference but retain their
per-screen override. Previously saved daily-plan and exam typography settings
remain independent so their existing appearance is not silently overwritten.
Thus this is **not yet unified across all previews and exports**. In particular,
`ExamDocxBuilder` names a font but does not embed it, so offline Word display on
a machine without that font is not established. Arabic shaping, PDF font
embedding and mixed text still require independent rendered-file and device
verification. Android and Windows builds test asset packaging only, not these
visual/export acceptance requirements.
