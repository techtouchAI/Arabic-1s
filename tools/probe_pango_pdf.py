#!/usr/bin/env python3
"""Research screen: Pango/WeasyPrint, not a Flutter exporter or admission waiver.

A different architecture from the native candidate: HTML/CSS pagination and
Pango shaping, serialized by WeasyPrint. This probe is intentionally isolated;
it does not establish an Android/Windows deployment path or preview parity.
"""
from __future__ import annotations

import argparse
import html
import io
import json
from pathlib import Path

import pymupdf
from fontTools.ttLib import TTFont
from weasyprint import HTML
from weasyprint.text.fonts import FontConfiguration

from pdf_reader_audit import audit


CASES = (
    ('أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.', 'الكَلام'),
    ('اللغة العربية لا إله إلا الله', 'لا'),
    ('بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ', 'الرَّحِيمِ'),
    ('الموضوع 123 ونص English في الدرس.', 'English'),
    ('التاريخ ٢٠٢٦/١١/٢٩ (الجزء 2) باللغة العربية.', '٢٠٢٦'),
    ('ABC 123 ثم اللغة العربية والعدد 45.', '123'),
    ('المثال \u2066ABC 123\u2069 في الجملة العربية.', 'ABC 123'),
    ('قُرْآنٌ هُدًى رَحْمَةٌ مُّؤْمِنٌ', 'رَحْمَةٌ'),
    ('السَّمَاءُ أَسْمَاءٌ مَسْؤُولٌ شَيْءٌ', 'أَسْمَاءٌ'),
)


def build_html(font_path: Path) -> str:
    # CSS URI and text are constructed from local fixtures, not user HTML.
    uri = font_path.resolve().as_uri().replace("'", '%27')
    pages = ''.join(
        '<section class="case" dir="rtl">' + html.escape(source) + '</section>'
        for source, _ in CASES
    )
    long_part = ''.join(
        '<p dir="rtl">' + html.escape(f'L{i:03d} {CASES[0][0]}') + '</p>'
        for i in range(100)
    )
    return f'''<!doctype html><html lang="ar"><head><meta charset="utf-8"><style>
@font-face {{ font-family: ProbeFont; src: url('{uri}'); }}
@page {{ size: A4; margin: 15mm; }}
body {{ font-family: ProbeFont; font-size: 14pt; }}
.case {{ break-after: page; }}
p {{ margin: 0 0 8pt; }}
</style></head><body>{pages}{long_part}</body></html>'''


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('font', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--allow-missing-poppler', action='store_true')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    manifest = {'cases': [
        {'page': page, 'source': source, 'query': query}
        for page, (source, query) in enumerate(CASES, 1)
    ], 'markers': [f'L{i:03d}' for i in range(100)]}
    (args.output / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    path = args.output / 'pango.pdf'
    path.write_bytes(HTML(string=build_html(args.font)).write_pdf(font_config=FontConfiguration()))
    result = audit(path, manifest, require_poppler=not args.allow_missing_poppler)
    ps_name = TTFont(args.font)['name'].getDebugName(6)
    with pymupdf.open(path) as doc:
        embedded_names = set()
        for xref in {entry[0] for page in doc for entry in page.get_fonts(full=True)}:
            data = doc.extract_font(xref)[3]
            if data:
                try:
                    embedded_names.add(TTFont(io.BytesIO(data))['name'].getDebugName(6))
                except Exception as error:
                    result['structural_errors'].append(f'font {xref} identity unreadable: {error}')
                    result['passed'] = False
        if ps_name not in embedded_names:
            result['structural_errors'].append(f'font substitution or renamed font: expected {ps_name}, embedded {sorted(str(n) for n in embedded_names)}')
            result['passed'] = False
        if len(doc) <= len(CASES) + 1:
            result['structural_errors'].append(f'long fixture did not paginate: {len(doc)} pages')
            result['passed'] = False
        for page_index in (0, 3, len(doc) - 1):
            doc[page_index].get_pixmap(matrix=pymupdf.Matrix(1.5, 1.5), alpha=False).save(
                args.output / f'pango-page-{page_index + 1}.png')
    (args.output / 'report.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    readers = result['cases'][0]['readers']
    summary = {
        'passed': result['passed'],
        'exact': {name: sum(case['readers'][name]['exact'] for case in result['cases']) for name in readers},
        'search': {name: sum(case['readers'][name].get('search', case['readers'][name].get('extracted_query', False))
                           for case in result['cases']) for name in readers},
        'structural_errors': result['structural_errors'],
        'missing_markers': len(result['marker_errors']),
    }
    print('::warning::Pango research screen: ' + json.dumps(summary, ensure_ascii=False), flush=True)
    for name, data in result['cases'][0]['readers'].items():
        print(f'::warning::Pango first case {name}: ' + json.dumps(data['text'][:200], ensure_ascii=False), flush=True)
    # Execution success only means the screen ran; the report carries its verdict.


if __name__ == '__main__':
    main()
