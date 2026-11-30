#!/usr/bin/env python3
"""Render actual fixture PDFs; screen geometry/assets, not text semantics.

A green structural screen is NOT visual/print acceptance. It does not assert
Arabic shaping, text order, overlap, completeness, preview match or paper print.
Copy, search, extraction, ToUnicode and ActualText are intentionally irrelevant.
"""
import argparse
import base64
import io
import json
import math
from pathlib import Path

import pymupdf as fitz
import pypdfium2 as pdfium
from PIL import Image, ImageChops, ImageStat

A4 = (595.276, 841.89)


def inspect(path, output):
    errors = []
    pages = []
    with fitz.open(path) as doc:
        other = pdfium.PdfDocument(str(path))
        try:
            if len(doc) != len(other):
                errors.append('reader page count mismatch')
            for i, page in enumerate(doc):
                entry = {'page': i + 1, 'size_pt': [round(page.rect.width, 2), round(page.rect.height, 2)], 'images': [], 'fonts': []}
                if abs(page.rect.width - A4[0]) > 1 or abs(page.rect.height - A4[1]) > 1:
                    errors.append(f'page {i + 1}: not portrait A4')
                for font in page.get_fonts(full=True):
                    try:
                        embedded = bool(doc.extract_font(font[0])[3])
                    except (ValueError, RuntimeError):
                        embedded = False
                    entry['fonts'].append({'name': font[3], 'embedded': embedded})
                for image in page.get_images(full=True):
                    boxes = page.get_image_rects(image[0])
                    for box in boxes:
                        if box.is_empty:
                            continue
                        entry['images'].append({'pixels': [image[2], image[3]],
                                                'dpi': [round(image[2] * 72 / box.width, 1), round(image[3] * 72 / box.height, 1)],
                                                'size_pt': [round(box.width, 1), round(box.height, 1)]})
                pix = page.get_pixmap(matrix=fitz.Matrix(2, 2), alpha=False)
                a = Image.frombytes('RGB', (pix.width, pix.height), pix.samples)
                inverse = ImageChops.invert(a).convert('L')
                bbox = inverse.point(lambda value: 255 if value > 30 else 0).getbbox()
                entry['ink_bbox_px_144dpi'] = list(bbox) if bbox else None
                if bbox is None:
                    errors.append(f'page {i + 1}: blank rendering')
                if i < len(other):
                    p = other[i]
                    try:
                        b = p.render(scale=2).to_pil().convert('RGB')
                        if a.size == b.size:
                            diff = ImageChops.difference(a, b)
                            entry['reader_mean_abs_rgb_difference'] = round(sum(ImageStat.Stat(diff).mean) / 3, 4)
                        else:
                            entry['reader_image_sizes'] = [list(a.size), list(b.size)]
                    finally:
                        p.close()
                if i == 0 or i == len(doc) - 1:
                    a.save(output / f'{path.stem}-page-{i + 1}.png')
                pages.append(entry)
        finally:
            other.close()
    return {'file': path.name, 'bytes': path.stat().st_size, 'pages': pages, 'structural_errors': errors,
            'visual_acceptance': 'not assessed', 'physical_print': 'not assessed'}


def emit_image(name, image_path):
    # CI annotations transport only synthetic fixtures, not user data. Full
    # resolution PNGs are also retained as CI artifacts for independent review.
    image = Image.open(image_path).convert('RGB')
    image.thumbnail((595, 842))
    data = io.BytesIO()
    image.save(data, format='JPEG', quality=72, optimize=True)
    encoded = base64.b64encode(data.getvalue()).decode('ascii')
    parts = math.ceil(len(encoded) / 8000)
    for i in range(parts):
        print(f'::notice title=PDF_VISUAL_{name}_{i + 1:03d}_OF_{parts:03d}::{encoded[i * 8000:(i + 1) * 8000]}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--emit-annotations', action='store_true')
    args = parser.parse_args()
    root = args.directory
    reports = [inspect(path, root) for path in sorted(root.glob('*.pdf'))]
    report = {'fixtures': reports, 'timings_ms': json.loads((root / 'timings.json').read_text()),
              'candidate_errors': json.loads((root / 'candidate-errors.json').read_text()),
              'warning': 'Screening only: independent visual review and physical printing have not been completed.'}
    (root / 'visual-report.json').write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding='utf8')
    print(json.dumps(report, ensure_ascii=False))
    if args.emit_annotations:
        print('::notice title=PDF_VISUAL_METRICS::' + json.dumps(report, ensure_ascii=False))
        for name in ('preview', 'raster-short-page-1', 'vector-short-page-1',
                     'raster-basic-page-1', 'vector-basic-page-1', 'annual-table-page-1'):
            path = root / f'{name}.png'
            if path.exists():
                emit_image(name, path)
        for stem in ('raster-long', 'vector-long'):
            paths = sorted(root.glob(f'{stem}-page-*.png'),
                           key=lambda p: int(p.stem.rsplit('-', 1)[1]))
            if paths:
                emit_image(f'{stem}-last', paths[-1])
    return int(not reports or any(item['structural_errors'] for item in reports))


if __name__ == '__main__':
    raise SystemExit(main())
