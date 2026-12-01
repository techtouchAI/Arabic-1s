#!/usr/bin/env python3
"""Screen PDFs rendered from synthetic DOCX files; not Microsoft Word acceptance."""
import json
import re
import sys
from pathlib import Path

import fitz


def main(directory: Path) -> int:
    report = {}
    errors = []
    for name in ('short', 'long', 'bidi'):
        path = directory / f'{name}.pdf'
        if not path.is_file():
            errors.append(f'{path.name} missing')
            continue
        with fitz.open(path) as pdf:
            pages = []
            all_text = ''
            for index, page in enumerate(pdf):
                text = page.get_text()
                all_text += text
                if abs(page.rect.width - 595.28) > 2 or abs(page.rect.height - 841.89) > 2:
                    errors.append(f'{name} page {index + 1} not A4: {page.rect}')
                if not text.strip():
                    errors.append(f'{name} page {index + 1} contains no extractable text')
                pages.append({'width_pt': page.rect.width, 'height_pt': page.rect.height,
                              'characters': len(text)})
                if index == 0:
                    page.get_pixmap(matrix=fitz.Matrix(1, 1), alpha=False).save(
                        str(directory / f'{name}-page-1.png'))
            if not pages:
                errors.append(f'{name} has no pages')
            if not re.search(r'[\u0600-\u06ff]', all_text):
                errors.append(f'{name} has no extractable Arabic')
            if name == 'long':
                for i in range(80):
                    marker = f'Line{i:03}'
                    if marker not in all_text:
                        errors.append(f'{name} missing {marker}')
            report[name] = {'pages': pages, 'arabic_characters': len(re.findall(r'[\u0600-\u06ff]', all_text))}
    report['errors'] = errors
    (directory / 'screening.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf8')
    print(json.dumps(report, ensure_ascii=False))
    return int(bool(errors))


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[1])))
