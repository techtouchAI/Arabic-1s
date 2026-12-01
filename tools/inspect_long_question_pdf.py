#!/usr/bin/env python3
"""Check synthetic long-document marker continuity, not Arabic visual acceptance."""
import json
import sys
from pathlib import Path

import pymupdf
import pypdfium2


def inspect(path, prefixes, count=80):
    errors = []
    with pymupdf.open(path) as pdf:
        page_texts = [page.get_text() for page in pdf]
        if len(pdf) < 2:
            errors.append(f'{path.name}: expected multiple pages, got {len(pdf)}')
        text = ''.join(page_texts)
        for prefix in prefixes:
            for i in range(count):
                marker = f'{prefix}{i:03}'
                if text.count(marker) != 1:
                    errors.append(f'{path.name}: MuPDF {marker} count={text.count(marker)}')
        with pypdfium2.PdfDocument(str(path)) as other:
            if len(pdf) != len(other):
                errors.append(f'{path.name}: reader page counts differ')
            result = []
            for page in other:
                try:
                    text_page = page.get_textpage()
                    try:
                        result.append(text_page.get_text_range())
                    finally:
                        text_page.close()
                finally:
                    page.close()
            other_text = '\n'.join(result)
            for prefix in prefixes:
                for i in range(count):
                    marker = f'{prefix}{i:03}'
                    # PDFium's RTL extraction reverses the marker's LTR prefix
                    # relative to its digits (Q000 -> 000Q) in this fixture.
                    alternate = f'{i:03}{prefix}'
                    matches = other_text.count(marker) + other_text.count(alternate)
                    if matches != 1:
                        errors.append(f'{path.name}: PDFium {marker} count={matches}')
        return {'pages': len(pdf), 'errors': errors}


def main(root):
    report = {name: inspect(root / f'{name}.pdf', prefixes) for name, prefixes in (
        ('questions-long', ('Q', 'A')), ('summary-long', ('S', 'T')))}
    (root / 'long-question-screening.json').write_text(json.dumps(report, indent=2), encoding='utf8')
    summary = {name: {'pages': value['pages'], 'error_count': len(value['errors']),
                      'examples': value['errors'][:8]} for name, value in report.items()}
    print('::notice title=LONG_QUESTION_PDF_SCREENING::' + json.dumps(summary, separators=(',', ':')))
    return int(any(value['errors'] for value in report.values()))


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[1])))
