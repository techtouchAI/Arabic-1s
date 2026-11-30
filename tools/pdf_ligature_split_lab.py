#!/usr/bin/env python3
"""Causal micro-experiment: split one lam-alif outline, never a production fix.

A single glyph maps to two Unicode scalars in the baseline. In the probe a
copy of that same outline is intersected with two vertical half-planes; each
*visible* derived glyph receives one scalar. It tests whether multi-scalar
mapping contributes to reader differences. An arbitrary geometric cut does
NOT establish correct character ownership, Arabic semantics, accessible
selection, font licensing, or a general way to handle ligatures. The derived
font and these PDFs must not be shipped or used as an acceptance waiver.
"""
from __future__ import annotations

import argparse
import io
import json
import shutil
from pathlib import Path

import pathops
import pymupdf
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.ttLib import TTFont

from pdf_representation_lab import Glyph, audit, decode_stream, make_pdf, shape


def split_font(font_data):
    original, units = shape(font_data, 'لا')
    if len(original) != 1 or original[0].source != 'لا':
        raise ValueError('probe requires a single lam-alif glyph')
    glyph = original[0]
    font = TTFont(io.BytesIO(font_data))
    font_name = font.getGlyphOrder()[glyph.gid]
    glyph_set = font.getGlyphSet()
    outline = pathops.Path()
    glyph_set[font_name].draw(outline.getPen())
    xmin, ymin, xmax, ymax = outline.bounds
    cut = round((xmin + xmax) / 2)
    # Two visible shapes, no duplicate invisible or transparent text.
    bounds = [(-units * 4, -units * 4, cut, units * 4),
              (cut, -units * 4, units * 4, units * 4)]
    offsets = [0, cut]
    widths = [cut, glyph.nominal - cut]
    if min(widths) <= 0 or not (xmin < cut < xmax):
        raise ValueError('invalid cut or widths')
    names = ['LabLeftPart', 'LabRightPart']
    details = []
    for name, (left, bottom, right, top), offset, width in zip(names, bounds, offsets, widths):
        clip = pathops.Path()
        pen = clip.getPen()
        pen.moveTo((left, bottom)); pen.lineTo((right, bottom))
        pen.lineTo((right, top)); pen.lineTo((left, top)); pen.closePath()
        part = pathops.op(outline, clip, pathops.PathOp.INTERSECTION).transform(1, 0, 0, 1, -offset, 0)
        if not len(part):
            raise ValueError('split must yield two nonempty outlines')
        glyph_pen = TTGlyphPen(None)
        part.draw(glyph_pen)
        order = font.getGlyphOrder()
        order.append(name)
        font.setGlyphOrder(order)
        font['glyf'].glyphs[name] = glyph_pen.glyph()
        font['hmtx'][name] = (width, 0)
        details.append({'name': name, 'bounds': list(part.bounds), 'gid': len(order) - 1})
    # Rename the experimental derivative; it is never distributed as a font.
    replacements = {1: 'Bayan PDF Lab', 3: 'Bayan PDF Lab Experimental',
                    4: 'Bayan PDF Lab Experimental', 6: 'BayanPDFLabExperimental',
                    16: 'Bayan PDF Lab', 17: 'Experimental'}
    for record in list(font['name'].names):
        if record.nameID in replacements:
            font['name'].setName(replacements[record.nameID], record.nameID,
                                 record.platformID, record.platEncID, record.langID)
    output = io.BytesIO()
    font.save(output)
    # The assignment of these two slices to letters is an experimental
    # hypothesis, NOT proof that the cut follows the font's letter components.
    split_glyphs = [
        Glyph(details[0]['gid'], 1, 2, 0, 0, cut, widths[0], 'ا', 1),
        Glyph(details[1]['gid'], 0, 1, cut, 0, glyph.advance - cut, widths[1], 'ل', 2),
    ]
    return output.getvalue(), original, split_glyphs, units, {'cut': cut, 'original_bounds': [xmin, ymin, xmax, ymax], 'parts': details}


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
    split_data, original, parts, units, details = split_font(font_data)
    baseline = args.out / 'ligature-original.pdf'
    baseline.write_bytes(make_pdf(font_data, 'لا', original, units, 'visual', 'none', 'matrix'))
    reference = pixels(baseline)
    results = {}
    for name, data, glyphs in [('original', font_data, original), ('split', split_data, parts)]:
        pdf = args.out / f'ligature-{name}.pdf'
        pdf.write_bytes(make_pdf(data, 'لا', glyphs, units, 'visual', 'none', 'matrix'))
        readers, _, _, trace = audit(pdf, 'لا', None, args.poppler)
        sample = pixels(pdf)
        delta = [abs(a - b) for a, b in zip(reference, sample)]
        with pymupdf.open(pdf) as doc:
            doc[0].get_pixmap(matrix=pymupdf.Matrix(4, 4),
                              clip=pymupdf.Rect(52, 105, 190, 155), alpha=False).save(
                                  args.out / f'ligature-{name}.png')
        results[name] = {'stream_text': decode_stream(pdf, glyphs), 'readers': readers,
                         'visible_text': bool(trace) and all(t['type'] != 3 and t['opacity'] > 0 for t in trace),
                         'pixel_comparison_at_4x': {'different_color_bytes': sum(d != 0 for d in delta),
                                                    'max_channel_difference': max(delta), 'sum_difference': sum(delta)}}
    result = {'input': 'لا', 'segmentation': details, 'results': results,
              'admitted': False, 'reason': 'arbitrary geometric partition is not verified semantic or visual equivalence'}
    (args.out / 'split-report.json').write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    print('::warning::Ligature split diagnostic, NOT ADMITTED: ' + json.dumps(result, ensure_ascii=False).replace('%', '%25'))


if __name__ == '__main__':
    main()
