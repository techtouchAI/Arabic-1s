# Font and textbook-answer work: answers from the official teacher's guide

## Textbook fragments and the official teacher's guide

The revision bank is not the textbook exercise inventory. Across all topic
`bullets`, `listItems`, and `taqwim` say/don't-say fields there are **2,276
fragments**, including 752 in 55 exercise topics. A fragment can be a heading,
continuation, quoted prose or multiple subquestions; it must not be counted as a
distinct question.

### Source of the answers

Every answer in `assets/content/textbook_exercise_solutions.json` (schema 2) is
now transcribed from the **official, approved teacher's guide** (دليل مدرس اللغة
العربية للصف الأول المتوسط، الجزءان الأول والثاني), shipped as a split archive in
`دليل اللغة العربية/`. The scanned guide pages were transcribed unit by unit into
`docs/teacher-guide/` (`00-intro.md` plus one file per unit) and checked against
the student's book. `tools/teacher_guide_solutions.py` maps each guide answer to
the exact textbook fragment it answers and writes the asset; `--check` fails
when the asset is stale.

| Measure | Value |
|---|---|
| Records from the guide (`source: teacher_guide`) | 446 (408 exercises/activities + 38 oral-expression questions) |
| Records marked insufficient | 0 |
| Records carrying a «ملاحظة تدقيق» | 48 |
| Exercise fragments with a record | 313 of 752 (the rest are headings, continuations or sub-items covered by the record on their exercise heading) |

Each record keeps the exact prompt, `guidePart` and `guidePages`, so the app,
the Word export and the PDF export cite «دليل المدرس الرسمي (ج١ ص ٤٢)». Guide
text is reproduced as printed. Where the guide and the book differ (item labels
or numbering, an answer that does not match the printed item, an obvious slip)
the record carries an `auditNote` beginning «ملاحظة تدقيق»; the note explains
the difference and never replaces the guide's answer. No reviewer or approval
is invented.

`tools/audit_textbook_solutions.py` rejects unknown sources, guide records
without part/page provenance, changed prompts and duplicate locations, and
reports the coverage figures above. `tools/test_textbook_solutions.py` runs it
together with `--check`.

### Titles corrected to the guide and the book

The guide's semester table (ص ١٨–٢٢) and the student's book were used to correct
the third-lesson titles of p1-u2 «العلم والعلماء», p1-u5 «صفات الرسول (ص)»,
p2-u1 «أهمية الحفاظ على البيئة», p2-u6 «الوقت ثروة» and p2-u8 «العفو عن الإساءة
شجاعة», and the p2-u4 reading title «من عهد الإمام علي (ع) إلى محمد بن أبي بكر».
The تقويم اللسان pairs already matched the guide.

### Plans

`tools/teacher_guide_plan.py` builds `assets/content/teacher_guide_plan.json`
from the guide's semester table and the «الأهداف السلوكية والسقف الزمني» page of
every unit. The annual plan schedules each unit for the guide's lesson count
(part 1: 62 lessons, part 2: 56) and lists the per-lesson breakdown in the exam
focus cell; the daily topic sheets carry the guide's behavioural objectives for
their lesson and follow the guide's teaching-plan steps (ص ٢٣–٢٨) for التمهيد
and الواجب. One conflict is recorded: p1-u8's unit page gives the evaluative
text two lessons while the semester table gives one; the table is adopted.

### Display

The unit screen shows each guide answer beside its exact fragment with its
citation and any audit note. A Word export and a PDF export of a unit's guide
answers are available; the Word file embeds the selected bundled font's regular
and bold faces. The original OCR backspace in one question is displayed as
U+2408 in Word because XML forbids U+0008, while the original content is
unchanged. The documents still need inspection in Word/LibreOffice and on
devices.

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
resources, print clarity and preview comparison are still required. Visual review and paper printing are
performed manually by the user and are not CI jobs.

Manual-confirmation CI jobs (textbook completeness review, font/Word
acceptance, and PDF display, layout, physical print and performance
acceptance) were removed at the user's request: they could only fail until a
person confirmed them. `tools/audit_textbook_solutions.py --require-complete`
remains available as a local report.
