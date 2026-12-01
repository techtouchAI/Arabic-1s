#!/usr/bin/env python3
"""Independent exploratory comparison of the candidate, not a production gate."""
import json
import subprocess
import sys
import unicodedata
from pathlib import Path

import pymupdf
import uharfbuzz as hb

project, root = map(Path, sys.argv[1:])
results = json.loads((root / 'shaping.json').read_text(encoding='utf-8'))
problems = []
for name, result in results.items():
    if 'error' in result:
        problems.append(f'{name}: generation error: {result["error"]}')
        continue
    font_file = project / 'assets' / 'fonts' / name
    font = hb.Font(hb.Face(font_file.read_bytes()))
    mismatches = []
    mismatch_example = None
    for case in result['cases']:
        buffer = hb.Buffer()
        buffer.add_str(case['text'])
        buffer.guess_segment_properties()
        hb.shape(font, buffer)
        expected = [[i.codepoint, i.cluster, p.x_advance, p.y_advance,
                     p.x_offset, p.y_offset]
                    for i, p in zip(buffer.glyph_infos, buffer.glyph_positions)]
        if expected != case['glyphs']:
            mismatches.append(case['text'])
            if mismatch_example is None:
                first = next((i for i, (a, b) in enumerate(zip(expected, case['glyphs'])) if a != b), 0)
                mismatch_example = (first, expected[first:first + 1], case['glyphs'][first:first + 1])
    if mismatches:
        problems.append(f'{name}: HarfBuzz mismatch {len(mismatches)}/{len(result["cases"])}; first difference {mismatch_example}')
    pdf = root / f'{name}.pdf'
    with pymupdf.open(pdf) as doc:
        if any(page.get_images() for page in doc):
            problems.append(f'{name}: contains raster images')
        if len(doc) != result['pageCount'] or len(doc) < 3:
            problems.append(f'{name}: unexpected page count {len(doc)}')
        if name == 'IBMPlexSansArabic-Regular.ttf':
            for i in (0, len(doc) - 1):
                doc[i].get_pixmap(matrix=pymupdf.Matrix(1.5, 1.5), alpha=False).save(
                    root / f'plex-page-{i + 1}.png')
        pymupdf_text = '\n'.join(page.get_text() for page in doc)
    poppler_text = subprocess.run(['pdftotext', str(pdf), '-'],
                                  check=True, capture_output=True, text=True).stdout
    expected_ar = 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.'
    for extractor, text in [('poppler', poppler_text), ('pymupdf', pymupdf_text)]:
        cleaned = ''.join(c for c in text if c not in '\u200e\u200f\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069')
        cleaned = unicodedata.normalize('NFC', cleaned)
        target = unicodedata.normalize('NFC', expected_ar)
        count = cleaned.count(target)
        missing = [f'L{i:03d}' for i in range(100) if cleaned.count(f'L{i:03d}') != 1]
        if count != 100 or missing:
            excerpt = cleaned[cleaned.find('L000'):cleaned.find('L000') + 160]
            problems.append(f'{name}: {extractor} Arabic={count}/100 markers_missing_or_duplicate={len(missing)}; sample={excerpt!r}')
(root / 'evaluation.json').write_text(json.dumps({'problems': problems, 'fonts': len(results)}, ensure_ascii=False, indent=2), encoding='utf-8')
print(f'Candidate evaluated on {len(results)} font faces; {len(problems)} issues')
for issue in problems:
    print(issue)
for family in ('Almarai', 'Amiri', 'Cairo', 'IBMPlexSansArabic', 'NotoKufiArabic', 'Tajawal'):
    family_problems = [item for item in problems if item.startswith(family + '-')]
    if family_problems:
        summary = ' | '.join(family_problems)
        print(f'::warning::{summary.replace(chr(10), " ")[:6500]}')
# A candidate failure is reported, not hidden. It is not an application test:
# this separate research job does not select a production implementation.
