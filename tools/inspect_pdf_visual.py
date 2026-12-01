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


def annual_header_visible(image):
    """Detect the wide teal fixture table header, not its text or cell bounds.

    This is a regression check for the fixed annual fixture, not a general
    table parser or evidence that its Arabic text is readable and unclipped.
    """
    rgb = image.convert('RGB')
    width, height = rgb.size
    pixels = rgb.load()
    for y in range(int(height * 0.12), min(height, int(height * 0.25))):
        teal = sum(1 for x in range(width)
                   if (lambda c: c[0] < 50 and 65 < c[1] < 160 and 60 < c[2] < 150)(pixels[x, y]))
        if teal > width * 0.70:
            return True
    return False


def annual_summary_band_height(image):
    """Measure the light-teal summary band in the fixed annual fixture.

    A very tall band exposed the total being wrapped one character per line
    in the narrow index column. This cannot prove the words themselves are
    correct or readable; it is only a targeted geometry regression.
    """
    rgb = image.convert('RGB')
    width, height = rgb.size
    pixels = rgb.load()
    rows = []
    for y in range(height):
        count = sum(1 for x in range(width)
                    if (lambda c: 194 <= c[0] <= 214 and 244 <= c[1] <= 255 and 230 <= c[2] <= 250)(pixels[x, y]))
        if count > width * 0.70:
            rows.append(y)
    return (rows[-1] - rows[0] + 1) * A4[1] / height if rows else None


def inspect(path, output):
    errors = []
    pages = []
    with fitz.open(path) as doc:
        if path.stem in ('raster-short', 'raster-long', 'raster-bidi'):
            suffix = path.stem.removeprefix('raster-')
            previews = list(output.glob(f'lazy-{suffix}-page-*.png'))
            if len(previews) != len(doc):
                errors.append(f'preview page count {len(previews)} differs from PDF page count {len(doc)}')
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
                if path.stem in ('raster-short', 'raster-long', 'raster-bidi') or (path.stem == 'raster-cover' and i == 0):
                    suffix = path.stem.removeprefix('raster-')
                    preview_path = output / f'lazy-{suffix}-page-{i + 1}.png'
                    if not preview_path.exists():
                        errors.append(f'page {i + 1}: lazy preview page missing')
                    else:
                        with Image.open(preview_path) as preview:
                            preview = preview.convert('RGB')
                            if preview.size != a.size:
                                errors.append(f'page {i + 1}: lazy preview dimensions differ')
                            else:
                                difference = ImageChops.difference(a, preview)
                                mean = sum(ImageStat.Stat(difference).mean) / 3
                                entry['lazy_preview_mean_abs_rgb_difference'] = round(mean, 4)
                                if mean > 5:
                                    errors.append(f'page {i + 1}: lazy preview differs from PDF rendering')
                inverse = ImageChops.invert(a).convert('L')
                bbox = inverse.point(lambda value: 255 if value > 30 else 0).getbbox()
                entry['ink_bbox_px_144dpi'] = list(bbox) if bbox else None
                # Exclude the footer; this describes occupancy, not whether a
                # sparse page is a defect or the content is complete.
                body = inverse.crop((0, 0, a.width, min(a.height, round(780 * 2))))
                body_bbox = body.point(lambda value: 255 if value > 30 else 0).getbbox()
                entry['body_ink_bbox_px_144dpi'] = list(body_bbox) if body_bbox else None
                if path.stem in ('raster-long', 'vector-long') and i == len(doc) - 1:
                    # Fixed 100-line fixture: the former final pages contained
                    # only a few fields. This is a geometry regression, not
                    # proof that every word or mark is correctly rendered.
                    if body_bbox is None or body_bbox[3] - body_bbox[1] < a.height / 6:
                        errors.append(f'page {i + 1}: unbalanced {path.stem} fixture tail')
                if bbox is None:
                    errors.append(f'page {i + 1}: blank rendering')
                if path.stem == 'annual-table':
                    entry['fixture_header_visible'] = annual_header_visible(a)
                    if not entry['fixture_header_visible']:
                        errors.append(f'page {i + 1}: annual fixture table header not visible')
                    if i == len(doc) - 1:
                        band = annual_summary_band_height(a)
                        entry['fixture_summary_band_height_pt'] = round(band, 1) if band else None
                        if band is None or band > 80:
                            errors.append(f'page {i + 1}: missing or excessively wrapped annual fixture summary')
                if i < len(other):
                    p = other[i]
                    try:
                        b = p.render(scale=2).to_pil().convert('RGB')
                        b.save(output / f'{path.stem}-pdfium-page-{i + 1}.png')
                        if a.size == b.size:
                            diff = ImageChops.difference(a, b)
                            entry['reader_mean_abs_rgb_difference'] = round(sum(ImageStat.Stat(diff).mean) / 3, 4)
                        else:
                            entry['reader_image_sizes'] = [list(a.size), list(b.size)]
                    finally:
                        p.close()
                # Retain every page, not just selected thumbnails, for review.
                a.save(output / f'{path.stem}-page-{i + 1}.png')
                if i == 0 and path.stem in ('daily-bidi', 'raster-bidi', 'vector-bidi'):
                    clip = (fitz.Rect(200, 280, 570, 450) if path.stem == 'daily-bidi'
                            else fitz.Rect(200, 160, 570, 330))
                    detail = page.get_pixmap(matrix=fitz.Matrix(4, 4), clip=clip, alpha=False)
                    Image.frombytes('RGB', (detail.width, detail.height), detail.samples).save(
                        output / f'{path.stem}-zoom.png')
                if i == 0 and path.stem in ('daily-basic', 'raster-basic', 'vector-basic'):
                    clip = (fitz.Rect(300, 255, 570, 355) if path.stem == 'daily-basic'
                            else fitz.Rect(390, 185, 570, 260))
                    detail = page.get_pixmap(matrix=fitz.Matrix(4, 4), clip=clip, alpha=False)
                    Image.frombytes('RGB', (detail.width, detail.height), detail.samples).save(
                        output / f'{path.stem}-zoom.png')
                if i == len(doc) // 2 and len(doc) > 1 and path.stem in ('daily-long', 'raster-long', 'vector-long'):
                    detail = page.get_pixmap(matrix=fitz.Matrix(4, 4),
                                             clip=fitz.Rect(270, 55, 570, 145), alpha=False)
                    Image.frombytes('RGB', (detail.width, detail.height), detail.samples).save(
                        output / f'{path.stem}-zoom.png')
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
    quality = 65
    while True:
        data = io.BytesIO()
        image.save(data, format='JPEG', quality=quality, optimize=True)
        encoded = base64.b64encode(data.getvalue()).decode('ascii')
        if len(encoded) <= 35000:
            break
        if quality > 25:
            quality -= 10
        else:
            image.thumbnail((int(image.width * .85), int(image.height * .85)))
    parts = math.ceil(len(encoded) / 3500)
    for i in range(parts):
        print(f'::notice title=PDF_VISUAL_{name}_{i + 1:03d}_OF_{parts:03d}::{encoded[i * 3500:(i + 1) * 3500]}')


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=Path)
    parser.add_argument('--emit-image', help='emit one synthetic PNG thumbnail as CI annotations')
    args = parser.parse_args()
    root = args.directory
    if args.emit_image:
        name = args.emit_image
        path = root / f'{name}.png'
        if name.endswith(('-last', '-middle')):
            stem = name.rsplit('-', 1)[0]
            paths = sorted(root.glob(f'{stem}-page-*.png'),
                           key=lambda p: int(p.stem.rsplit('-', 1)[1]))
            if paths:
                path = paths[-1] if name.endswith('-last') else paths[len(paths) // 2]
        if path.exists():
            emit_image(name, path)
        else:
            print(f'Fixture {name} unavailable; candidate may have failed generation.')
        return 0
    reports = [inspect(path, root) for path in sorted(root.glob('*.pdf'))]
    report = {'fixtures': reports, 'timings_ms': json.loads((root / 'timings.json').read_text()),
              'memory': json.loads((root / 'memory.json').read_text()),
              'candidate_errors': json.loads((root / 'candidate-errors.json').read_text()),
              'warning': 'Screening only: independent visual review and physical printing have not been completed.'}
    (root / 'visual-report.json').write_text(json.dumps(report, indent=2, ensure_ascii=False), encoding='utf8')
    print(json.dumps(report, ensure_ascii=False))
    # Per-fixture process snapshots remain in visual-report.json; keep the
    # CI notice compact enough not to truncate the reference case list.
    summary = {'timings_ms': report['timings_ms'],
               'candidate_errors': report['candidate_errors'],
               'fixtures': [{'file': item['file'], 'bytes': item['bytes'], 'page_count': len(item['pages']),
                             'first_page_images': item['pages'][0]['images'] if item['pages'] else [],
                             'first_page_fonts': item['pages'][0]['fonts'] if item['pages'] else [],
                             'max_reader_difference': max((p.get('reader_mean_abs_rgb_difference', 0) for p in item['pages']), default=0),
                             'structural_errors': item['structural_errors']} for item in reports]}
    print('::notice title=PDF_VISUAL_METRICS::' + json.dumps(summary, ensure_ascii=False, separators=(',', ':')))
    for item in reports:
        geometry = {'file': item['file'], 'pages': [
            {'page': page['page'], 'body_bbox': page['body_ink_bbox_px_144dpi'],
             'header_visible': page.get('fixture_header_visible'),
             'summary_height_pt': page.get('fixture_summary_band_height_pt')}
            for page in item['pages']]}
        print('::notice title=PDF_PAGE_GEOMETRY::' + json.dumps(geometry, separators=(',', ':')))
    return int(not reports or any(item['structural_errors'] for item in reports))


if __name__ == '__main__':
    raise SystemExit(main())
