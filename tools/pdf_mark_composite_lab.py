#!/usr/bin/env python3
"""Isolate mark positioning from multi-scalar ToUnicode reconstruction.

One diagnostic TrueType glyph combines a real base and mark outline at their
HarfBuzz offsets. It maps to the original two-character source. It is compared
with the independently positioned source glyphs. Not production code: this
one case does not establish visual, font-licensing, selection or layout parity.
"""
from __future__ import annotations

import argparse
import io
import json
import shutil
from pathlib import Path

import pymupdf
from fontTools.pens.transformPen import TransformPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

from pdf_representation_lab import Glyph, audit, decode_stream, make_pdf, shape


def composite_font(font_data):
    source = 'بَ'
    original, units = shape(font_data, source)
    if len(original) != 2:
        raise ValueError('probe requires one base and one mark glyph')
    marks = [g for g in original if g.source == 'َ']
    bases = [g for g in original if g.source == 'ب']
    if len(marks) != 1 or len(bases) != 1 or marks[0].advance != 0:
        raise ValueError('unexpected shaping for mark fixture')
    base = bases[0]
    font = TTFont(io.BytesIO(font_data))
    font_order = font.getGlyphOrder()
    glyph_set = font.getGlyphSet()
    pen = TTGlyphPen(glyph_set)
    for glyph in original:
        target = TransformPen(pen, (1, 0, 0, 1, glyph.x - base.x, glyph.y - base.y))
        glyph_set[font_order[glyph.gid]].draw(target)
    font_order.append('LabBaseAndMark')
    font.setGlyphOrder(font_order)
    font['glyf'].glyphs[font_order[-1]] = pen.glyph()
    font['hmtx'][font_order[-1]] = (base.nominal, 0)
    replacements = {1: 'Bayan PDF Lab', 3: 'Bayan PDF Lab Experimental',
                    4: 'Bayan PDF Lab Experimental', 6: 'BayanPDFLabExperimental',
                    16: 'Bayan PDF Lab', 17: 'Experimental'}
    for record in list(font['name'].names):
        if record.nameID in replacements:
            font['name'].setName(replacements[record.nameID], record.nameID,
                                 record.platformID, record.platEncID, record.langID)
    output = io.BytesIO()
    font.save(output)
    combined = Glyph(len(font_order) - 1, 0, len(source), base.x, base.y,
                     base.advance, base.nominal, source, 1)
    return output.getvalue(), original, [combined], units


def pixels(path):
    with pymupdf.open(path) as doc:
        return bytes(doc[0].get_pixmap(matrix=pymupdf.Matrix(4, 4),
                                      clip=pymupdf.Rect(52, 105, 190, 155), alpha=False).samples)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--font', type=Path, default=Path('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--poppler', default=shutil.which('pdftotext'))
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    font_data = args.font.read_bytes()
    combined_data, original, combined, units = composite_font(font_data)
    source = 'بَ'
    baseline = args.out / 'separate-none.pdf'
    baseline.write_bytes(make_pdf(font_data, source, original, units, 'visual', 'none', 'matrix'))
    reference = pixels(baseline)
    results = {}
    for label, data, glyphs in [('separate', font_data, original), ('combined', combined_data, combined)]:
        for marked in ('none', 'actual'):
            pdf = args.out / f'{label}-{marked}.pdf'
            pdf.write_bytes(make_pdf(data, source, glyphs, units, 'visual', marked, 'matrix'))
            readers, _, _, trace = audit(pdf, source, None, args.poppler)
            delta = [abs(a - b) for a, b in zip(reference, pixels(pdf))]
            with pymupdf.open(pdf) as doc:
                doc[0].get_pixmap(matrix=pymupdf.Matrix(4, 4),
                                  clip=pymupdf.Rect(52, 105, 190, 155), alpha=False).save(
                                      args.out / f'{label}-{marked}.png')
            results[f'{label}-{marked}'] = {
                'stream_text': decode_stream(pdf, glyphs), 'readers': readers,
                'visible_text': bool(trace) and all(t['type'] != 3 and t['opacity'] > 0 for t in trace),
                'pixel_comparison_at_4x': {'different_color_bytes': sum(d != 0 for d in delta),
                                           'max_channel_difference': max(delta), 'sum_difference': sum(delta)}}
    result = {'input': source, 'results': results, 'admitted': False,
              'reason': 'diagnostic only; reader and visual equivalence not established'}
    (args.out / 'mark-composite-report.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    print('::warning::Mark composite diagnostic, NOT ADMITTED: ' + json.dumps(result, ensure_ascii=False).replace('%', '%25'))


if __name__ == '__main__':
    main()
