# Font and textbook-answer work: partial, independently audited

## Textbook fragments

The revision bank is not the textbook exercise inventory. Across all topic
`bullets` and `listItems` there are **2,200 fragments**, including 752 in 55
exercise topics. A fragment can be a heading, continuation, quoted prose or
multiple subquestions; it must not be counted as a distinct question. Outside
exercise bullets, 194 unreviewed fragments contain a question mark. These are
only candidates: some are quoted prose and other questions lack a mark or span
fragments. Other structured fields still need review too.

There are 20 drafted answers and one documented insufficient-material case,
including two questions outside exercise topics. Nineteen exercise fragments
have records, leaving 733 without a record; overall 2,179 topic fragments have
no record. The answers are proposals, not independently reviewed by an
educator. The tool `tools/audit_textbook_solutions.py` checks unchanged prompt,
unique location and same-unit source-topic references. Its `--require-complete`
mode conservatively fails until every inventoried fragment is classified; this
is not a claim that all fragments are questions or that other content fields
are covered. Review, grouping split questions, source verification and genuine
pedagogical checking remain necessary.

The unit screen shows applicable records beside their exact fragments, including
an explicit reason for the insufficient-material case. A Word export of those
records only is available when a unit has records, labelled incomplete and
with topic references. It embeds the selected bundled font's regular and bold
faces; the original OCR backspace in one question is displayed as U+2408 in
Word because XML forbids U+0008, while the original content is unchanged.
The document still requires actual Word/LibreOffice and device inspection; PDF
export of these answers is not implemented. Neither export implies completion.

## Existing fonts and limits

The four source Word files reference Arial in directly inspected XML where an
explicit font was present; the separate sample also mentions Times New Roman.
None embedded font parts. The daily-plan source PDF has 17 image pages and no
PDF fonts. The two book PDFs list embedded subset fonts including Arial and
`ae_AlMateen`/`ae_AlArabiya`; names alone do not establish licensing. No new
font was added or extracted.

All six bundled regular faces (Almarai, Amiri, Cairo, IBM Plex Sans Arabic,
Noto Kufi Arabic, Tajawal) have Arabic GSUB, GPOS and cmap coverage for a
small sample of connected words, lam-alef, marks, Latin, digits and Arabic
punctuation. This is a screen, not a visual ranking. fontTools reported fsType
0 for all 14 bundled TTF files (including regular and bold); the fonts have
bundled OFL licenses. IBM Plex is a tentative default, not proven best.

The theme persists a choice among the six families; new question-print and
new exam-composer screens initialize from it while retaining their independent
controls. Previously saved exam and daily-plan typography is not silently
overwritten. For bundled choices the exam Word exporter embeds full regular
and bold faces with OOXML font relationships. Existing Arial, Times New Roman
and Simplified Arabic choices remain available but have no bundled licensed font
file and are not embedded. Font package checks do not establish that Word or
LibreOffice renders the embedded face on a machine without installed fonts.
Live propagation to already-open screens, the independent daily plan, all PDF
paths, visual shaping and Android/Windows offline behavior remain unverified or
unimplemented. Builds alone cannot establish these requirements.
