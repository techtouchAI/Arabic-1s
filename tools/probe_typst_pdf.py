#!/usr/bin/env python3
"""Screen Typst's vector PDF output. Not a Flutter integration or acceptance waiver."""
from __future__ import annotations

import argparse
import json
import shutil
import tempfile
from pathlib import Path

import pymupdf
import typst
from fontTools.ttLib import TTFont

from pdf_reader_audit import audit


# Every source is laid out on its own A4 page, short enough not to wrap.
# The long final section exercises actual automatic pagination separately.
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


def literal(text):
    # JSON string syntax is valid for these Typst strings; text is never
    # concatenated into markup unquoted or interpreted as user markup.
    return json.dumps(text, ensure_ascii=False)


def build_source(family, weight):
    lines = [
        '#set page(paper: "a4", margin: 15mm)',
        f'#set text(font: {literal(family)}, weight: {weight}, lang: "ar", dir: rtl, size: 14pt)',
        '#set par(leading: 8pt)',
    ]
    for source, _ in CASES:
        lines.append(f'#text({literal(source)})')
        lines.append('#pagebreak()')
    for index in range(100):
        line = f'L{index:03d} {CASES[0][0]}'
        lines.append(f'#text({literal(line)})\n')
    return '\n'.join(lines).encode('utf-8')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fonts', type=Path)
    parser.add_argument('output', type=Path)
    parser.add_argument('--allow-missing-poppler', action='store_true')
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    fonts = sorted(args.fonts.glob('*.ttf'))
    if not fonts:
        parser.error(f'No font faces found in {args.fonts}')
    manifest = {'cases': [
        {'page': number, 'source': source, 'query': query}
        for number, (source, query) in enumerate(CASES, 1)
    ], 'markers': [f'L{index:03d}' for index in range(100)]}
    (args.output / 'manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    summary = {}
    for font in fonts:
        with tempfile.TemporaryDirectory(prefix='typst-single-font-') as directory:
            shutil.copy2(font, directory)
            font_info = typst.Fonts(include_system_fonts=False, include_embedded_fonts=False, font_paths=[directory]).fonts()
            if len(font_info) != 1:
                raise RuntimeError(f'{font}: expected exactly one font face, found {len(font_info)}')
            family, weight = font_info[0].family, font_info[0].weight
            pdf = typst.compile(build_source(family, weight), font_paths=[directory], ignore_system_fonts=True)
        pdf_path = args.output / f'{font.stem}.pdf'
        pdf_path.write_bytes(pdf)
        result = audit(pdf_path, manifest, require_poppler=not args.allow_missing_poppler)
        source_font = TTFont(font)
        ps_name = source_font['name'].getDebugName(6)
        with pymupdf.open(pdf_path) as doc:
            used_fonts = {entry[3].split('+', 1)[-1] for page in doc for entry in page.get_fonts(full=True)}
            if ps_name not in used_fonts:
                result['structural_errors'].append(f'font substitution: expected {ps_name}, used {sorted(used_fonts)}')
                result['passed'] = False
            if len(doc) <= len(CASES) + 1:
                result['structural_errors'].append(f'long fixture did not paginate: {len(doc)} pages')
                result['passed'] = False
            if font.name == 'IBMPlexSansArabic-Regular.ttf':
                for page_index in (0, 3, len(doc) - 1):
                    doc[page_index].get_pixmap(matrix=pymupdf.Matrix(1.5, 1.5), alpha=False).save(
                        args.output / f'plex-page-{page_index + 1}.png')
        (args.output / f'{font.stem}.json').write_text(
            json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
        reader_names = result['cases'][0]['readers']
        summary[font.name] = {
            'passed': result['passed'],
            'exact': {reader: sum(case['readers'][reader]['exact'] for case in result['cases']) for reader in reader_names},
            'search': {reader: sum(case['readers'][reader].get('search', case['readers'][reader].get('extracted_query', False))
                                   for case in result['cases']) for reader in reader_names},
            'structural_errors': result['structural_errors'],
            'missing_markers': len(result['marker_errors']),
        }
        print(f'{font.name}: {summary[font.name]}', flush=True)
    (args.output / 'summary.json').write_text(json.dumps(summary, ensure_ascii=False, indent=2), encoding='utf-8')
    # Research execution returns success only when the measurements complete.
    # The individual strict audit verdicts remain false on any failed reader.


if __name__ == '__main__':
    main()
