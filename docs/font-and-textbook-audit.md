# Font and textbook-answer work: partial, independently audited

## Textbook fragments

The revision bank is not the textbook exercise inventory. Across all topic
`bullets`, `listItems`, and `taqwim` say/don't-say fields there are **2,276
fragments**, including 752 in 55 exercise topics. A fragment can be a heading, continuation, quoted prose or
multiple subquestions; it must not be counted as a distinct question. Outside
exercise bullets, 194 unreviewed fragments contain a question mark. These are
only candidates: some are quoted prose and other questions lack a mark or span
fragments. Other structured fields still need review too.

There are 20 drafted answers and one documented insufficient-material case,
including two questions outside exercise topics. Nineteen exercise fragments
have records, leaving 733 without a record; overall 2,255 topic fragments have
no record. None of the 21 records has a documented independent educational
review. The tool `tools/audit_textbook_solutions.py` checks unchanged prompt,
unique location, same-unit source-topic references, exact supporting quotations,
and a review record bound by digest to the claim and citations. The identified
`p1-u1/t7` response concerning «في دين الله» now cites `t7`, where the quoted
text appears, instead of the unrelated `t2`.

`--require-complete` fails until each inventoried fragment has a classification
and documented review, and every cited topic of an answer has an exact quotation
and an explanation. The automated checks establish traceability only: they
cannot verify whether the explanation entails the answer, whether a reviewer
actually performed a review, or whether that reviewer is independent. Reviewers
must actually examine the book, the question and the answer; no reviewer or
approval was invented for the current records. This is not a claim that all
fragments are questions or that all other content is covered. Split-question
grouping, source verification and pedagogical checking remain necessary.

The unit screen shows applicable draft records beside their exact fragments,
explicitly labelled as not educationally approved, including a reason for the
insufficient-material case. A Word export of those records only is available
when a unit has records, labelled incomplete and unapproved, with topic references. It embeds the selected bundled font's regular and bold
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

The theme persists a choice among the six families. The question-print and
plan selectors now change the same preference, and plan previews/exports use an
effective settings copy with the shared font without overwriting the old stored
plan preference. The open exam composer listens for subsequent preference
changes. Reopening a saved exam now initially applies the shared font before its
autosaver is attached; direct Word export from the saved-exam list uses an
effective copy and does not rewrite the stored paper. Later edits or exports
inside the composer can autosave its effective paper. Legacy system-font
choices in the composer remain independently selectable and cannot be embedded.
Thus full unification is not claimed. For bundled choices the exam Word
exporter embeds full regular and bold faces with OOXML font relationships.
Existing Arial, Times New Roman and Simplified Arabic choices remain available
but have no bundled licensed font file and are not embedded. Font package
checks do not establish that Word or LibreOffice renders the embedded face on a
machine without installed fonts. Actual Word/PDF visual, offline and printing
checks and Android/Windows behavior remain unverified. Builds alone cannot
establish these requirements.

The user no longer requires PDF copy, search, extraction, ToUnicode or
ActualText. Those results are diagnostics only, never rejection criteria.
Visual Arabic shaping, RTL, mixed text, table geometry, A4 pagination, offline
resources, print clarity and preview comparison are still required. A separate
visual PDF acceptance job remains blocked until actual visual review and paper
printing are verified; a structural screen is not proof of legibility.

The CI textbook completeness job fails while classification or review is
missing. The separate font/Word acceptance job remains blocked until
legacy-font conflicts are resolved and actual offline Word rendering is verified. A green structural test or build is not release
acceptance.
