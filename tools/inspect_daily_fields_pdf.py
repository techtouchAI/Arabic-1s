#!/usr/bin/env python3
"""Check long-field fixture markers and PNG/PDF agreement, not visual acceptance."""
import json
import sys
from pathlib import Path

import pymupdf
from PIL import Image, ImageChops, ImageStat


def inspect(root):
    errors = []
    pages = []
    with pymupdf.open(root / 'long-daily-fields.pdf') as doc:
        all_text = '\n'.join(page.get_text() for page in doc)
        if len(doc) < 2:
            errors.append('fixture must span more than one page')
        for prefix in ('LABEL', 'VALUE'):
            for i in range(80):
                marker = f'{prefix}{i:03}'
                if all_text.count(marker) != 1:
                    errors.append(f'{marker} count={all_text.count(marker)}')
        for i, page in enumerate(doc, 1):
            preview = root / f'long-daily-fields-preview-{i}.png'
            if not preview.is_file():
                errors.append(f'page {i}: preview missing')
                continue
            pix = page.get_pixmap(matrix=pymupdf.Matrix(2, 2), alpha=False)
            rendered = Image.frombytes('RGB', (pix.width, pix.height), pix.samples)
            with Image.open(preview) as original:
                original = original.convert('RGB')
                if i == 1:
                    colors = original.getcolors(maxcolors=original.width * original.height) or []
                    counts = {color: count for count, color in colors}
                    for color, label in (((255, 252, 246), 'sheet fill'), ((226, 216, 197), 'sheet border')):
                        if counts.get(color, 0) < 100:
                            errors.append(f'page 1: expected {label} color not found')
                if original.size != rendered.size:
                    errors.append(f'page {i}: PNG dimensions differ')
                else:
                    mean = sum(ImageStat.Stat(ImageChops.difference(original, rendered)).mean) / 3
                    pages.append({'page': i, 'mean_rgb_difference': round(mean, 4)})
                    if mean > 5:
                        errors.append(f'page {i}: PNG and PDF pixels differ ({mean:.2f})')
        if len(list(root.glob('long-daily-fields-preview-*.png'))) != len(doc):
            errors.append('PNG and PDF page counts differ')
    return {'pages': pages, 'errors': errors}


def main(root):
    report = inspect(root)
    (root / 'long-daily-fields-screening.json').write_text(json.dumps(report, indent=2), encoding='utf8')
    print('::notice title=LONG_DAILY_FIELDS::' + json.dumps({
        'pages': len(report['pages']), 'error_count': len(report['errors']), 'examples': report['errors'][:8]},
        separators=(',', ':')))
    return int(bool(report['errors']))


if __name__ == '__main__':
    sys.exit(main(Path(sys.argv[1])))
