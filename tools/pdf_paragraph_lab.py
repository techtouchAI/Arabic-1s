#!/usr/bin/env python3
"""Word/paragraph extension of the controlled PDF lab, not an exporter.

Each specimen is a small page with original Unicode, a real shaped font, and
no hidden text. Bidi is resolved per source line before shaping each visual
run. This restricted harness rejects explicit bidi controls; it is not the
application's layout engine. Each case is generated in several controlled PDF
representations. Raw reader output, search, and selection coordinates are
saved independently. A passed measurement does not authorize a renderer.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import shutil
import subprocess
import unicodedata
from dataclasses import replace
from pathlib import Path

import pymupdf
import uharfbuzz as hb
from bidi.algorithm import (explicit_embed_and_overrides, get_embedding_levels,
                            get_empty_storage, reorder_resolved_levels,
                            resolve_implicit_levels, resolve_neutral_types,
                            resolve_weak_types)
from fontTools.ttLib import TTFont

from pdf_reader_audit import (BIDI_CONTROLS, matches_source_without_optional_marks,
                              without_optional_arabic_marks)
from pdf_representation_lab import audit, decode_stream, make_pdf, shape


# Explicit line breaks make the selection expectation unambiguous; they are
# not a production paragraph-wrapping algorithm.
CASES = {
    'connected_paragraph': {
        'lines': ['كتب الطالب الدرس في المدرسة', 'ثم كتب ملاحظات عن الكتاب'],
        'word': 'الدرس',
    },
    'ligature_paragraph': {
        'lines': ['قال الطالب لا إله إلا الله', 'ثم تحدث عن اللغة العربية'],
        'word': 'الطالب',
    },
    'marked_paragraph': {
        'lines': ['يَقْرَأُ الطَّالِبُ دَرْسَهُ', 'وَيَكْتُبُ بِخَطٍّ جَمِيلٍ'],
        'word': 'الطَّالِبُ',
    },
    'mixed_paragraph': {
        'lines': ['قرأ الطالب ABC 123 في الدرس', 'ثم كتب مثال English 45 في الكتاب'],
        'word': 'ABC',
    },
}


def visual_runs(line):
    if not line or any(c in BIDI_CONTROLS or unicodedata.mirrored(c) for c in line):
        raise ValueError('this restricted lab rejects explicit bidi controls and mirrored punctuation')
    storage = get_empty_storage()
    storage['base_level'] = 1
    storage['base_dir'] = 'R'
    get_embedding_levels(line, storage)
    for index, character in enumerate(storage['chars']):
        character['source_index'] = index
    explicit_embed_and_overrides(storage)
    resolve_weak_types(storage)
    resolve_neutral_types(storage, False)
    resolve_implicit_levels(storage, False)
    chars = storage['chars']
    if [c['source_index'] for c in chars] != list(range(len(line))):
        raise ValueError('unexpected removal or reordering before bidi runs')
    runs = []
    for char in chars:
        level = char['level']
        if not runs or runs[-1]['level'] != level:
            runs.append({'start': char['source_index'], 'end': char['source_index'] + 1, 'level': level})
        else:
            runs[-1]['end'] += 1
    reorder_resolved_levels(storage, False)
    order = []
    for char in storage['chars']:
        index = char['source_index']
        run_id = next(i for i, r in enumerate(runs) if r['start'] <= index < r['end'])
        if not order or order[-1] != run_id:
            order.append(run_id)
    if len(order) != len(runs) or len(set(order)) != len(runs):
        raise ValueError('visual runs are not contiguous')
    return [runs[i] for i in order]


def layout(font_data, lines):
    source = '\n'.join(lines)
    all_glyphs, line_records = [], []
    offset = 0
    units = None
    # Coordinates use the existing lab's 24-point font, 60-point page x
    # origin and 700-point baseline. Lines align to a common right margin.
    for line_no, line in enumerate(lines):
        runs = visual_runs(line)
        run_data = []
        for run in runs:
            text = line[run['start']:run['end']]
            glyphs, run_units = shape(font_data, text, direction='rtl' if run['level'] % 2 else 'ltr')
            if units is not None and run_units != units:
                raise ValueError('inconsistent font units')
            units = run_units
            run_data.append((run, glyphs, sum(g.advance for g in glyphs)))
        width = sum(width for _, _, width in run_data)
        if width * 24 / units > 470:
            raise ValueError(f'fixture line too wide: {line!r}')
        x = round(470 * units / 24) - width
        line_glyphs = []
        for run, glyphs, advance in run_data:
            for g in glyphs:
                shifted = replace(g, start=offset + run['start'] + g.start,
                                  end=offset + run['start'] + g.end,
                                  x=x + g.x, y=g.y - round(line_no * 32 * units / 24),
                                  cid=len(all_glyphs) + 1)
                all_glyphs.append(shifted)
                line_glyphs.append(shifted)
            x += advance
        line_records.append({'text': line, 'offset': offset, 'runs': runs,
                             'glyphs': line_glyphs})
        offset += len(line) + 1
    reconstructed = ''.join(g.source for g in sorted(all_glyphs, key=lambda g: g.start))
    if reconstructed != source.replace('\n', ''):
        raise ValueError('glyph source ranges do not partition each original line')
    return source, all_glyphs, line_records, units


def ink_bounds(glyphs, font, units):
    # PDF-space bounds from actual TrueType glyph outlines. The viewer test
    # uses these physical coordinates, not a text extractor's reconstructed
    # word positions. Page coordinates here are top-left, like a GUI screenshot.
    order = font.getGlyphOrder()
    boxes = []
    scale = 24 / units
    for g in glyphs:
        glyph = font['glyf'][order[g.gid]]
        if glyph.numberOfContours == 0:
            continue
        left, bottom, right, top = glyph.xMin, glyph.yMin, glyph.xMax, glyph.yMax
        boxes.append((60 + (g.x + left) * scale, 142 - (g.y + top) * scale,
                      60 + (g.x + right) * scale, 142 - (g.y + bottom) * scale))
    if not boxes:
        raise ValueError('selection has no visible glyphs')
    return [min(b[0] for b in boxes), min(b[1] for b in boxes),
            max(b[2] for b in boxes), max(b[3] for b in boxes)]


def selection_manifest(font_path, case, records, units):
    font = TTFont(font_path)
    word = case['word']
    first = records[0]
    word_at = first['text'].find(word)
    if word_at < 0 or first['text'].count(word) != 1:
        raise ValueError('word selection must be unique in first line')
    selected = [g for g in first['glyphs'] if g.start < word_at + len(word) and g.end > word_at]
    if ''.join(g.source for g in sorted(selected, key=lambda g: g.start)) != word:
        raise ValueError('word crosses a source cluster')
    word_box = ink_bounds(selected, font, units)
    first_box = ink_bounds(first['glyphs'], font, units)
    last_box = ink_bounds(records[-1]['glyphs'], font, units)
    return {'word': word, 'word_bounds': word_box,
            'word_click': [(word_box[0] + word_box[2]) / 2, (word_box[1] + word_box[3]) / 2],
            # Drag slightly outside first and last ink, not into an unrelated word.
            'paragraph_drag_start': [first_box[2] + 3, (first_box[1] + first_box[3]) / 2],
            'paragraph_drag_end': [last_box[0] - 3, (last_box[1] + last_box[3]) / 2]}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--font', type=Path, default=Path('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--poppler', default=shutil.which('pdftotext'))
    parser.add_argument('--omit-optional-marks', action='store_true',
                        help='research only: shape unvowelled copies, retain original in report')
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    font_data = args.font.read_bytes()
    versions = {'mupdf': pymupdf.VersionBind, 'pdfium': __import__('pypdfium2').PDFIUM_INFO.version,
                'harfbuzz': hb.version_string(), 'python_bidi': __import__('importlib.metadata', fromlist=['version']).version('python-bidi')}
    if args.poppler:
        version = subprocess.run([args.poppler, '-v'], check=True, capture_output=True, text=True)
        versions['poppler'] = (version.stderr or version.stdout).splitlines()[0]
    report = {'versions': versions, 'font': str(args.font),
              'font_sha256': hashlib.sha256(font_data).hexdigest(),
              'omit_optional_marks': args.omit_optional_marks, 'cases': {}}
    manifest = {'description': 'Experimental selection coordinates; not an admitted reference PDF', 'cases': {}}
    for name, original in CASES.items():
        case = ({'lines': [without_optional_arabic_marks(line) for line in original['lines']],
                 'word': without_optional_arabic_marks(original['word'])}
                if args.omit_optional_marks else original)
        source, glyphs, records, units = layout(font_data, case['lines'])
        summary = {'source': source, 'original_source': '\n'.join(original['lines']),
                   'lines': case['lines'], 'word': case['word'],
                   'bidi_visual_runs': [r['runs'] for r in records], 'variants': {}}
        selection = selection_manifest(args.font, case, records, units)
        selection['source'] = source
        selection['pdf'] = f'{name}-visual-none.pdf'
        manifest['cases'][name] = selection
        reference = None
        for order in ('visual', 'logical'):
            for marked in ('none', 'actual', 'per_glyph'):
                variant = f'{order}-{marked}'
                path = args.out / f'{name}-{variant}.pdf'
                path.write_bytes(make_pdf(font_data, source, glyphs, units, order, marked, 'matrix'))
                stream = decode_stream(path, glyphs)
                readers, pixels, render, trace = audit(path, source, reference, args.poppler)
                if reference is None:
                    reference = pixels
                expected = glyphs if order == 'visual' else sorted(glyphs, key=lambda g: g.start)
                traced = [g for t in trace for g in t['glyphs']]
                origins = [(60 + g.x * 24 / units, 142 - g.y * 24 / units) for g in expected]
                geometry_ok = (len(traced) == len(expected) and all(
                    actual['gid'] == g.gid and abs(actual['origin'][0] - xy[0]) < 0.01
                    and abs(actual['origin'][1] - xy[1]) < 0.01
                    for actual, g, xy in zip(traced, expected, origins)))
                for reader in readers.values():
                    raw = reader['text']
                    line_normalized = raw.replace('\r\n', '\n').replace('\r', '\n').strip(' \t\n\f')
                    without_reader_controls = ''.join(c for c in line_normalized if c not in BIDI_CONTROLS)
                    # Report the literal source comparison independently. A
                    # secondary diagnostic tolerates controls introduced by a
                    # reader and canonical Unicode equivalence, not dropped
                    # marks, punctuation, words or interior whitespace.
                    reader['raw_exact'] = raw == source
                    reader['source_exact_after_controls_line_endings_and_edge_whitespace'] = without_reader_controls == source
                    reader['canonical_exact_after_controls_line_endings_and_edge_whitespace'] = (
                        unicodedata.normalize('NFC', without_reader_controls) == unicodedata.normalize('NFC', source))
                    reader['diagnostic_match_without_optional_arabic_marks'] = matches_source_without_optional_marks(source, line_normalized)
                    reader['exact'] = reader['raw_exact']
                with pymupdf.open(path) as doc:
                    page = doc[0]
                    word_search = bool(page.search_for(case['word']))
                    if variant == 'visual-none':
                        page.get_pixmap(matrix=pymupdf.Matrix(1.5, 1.5), alpha=False).save(args.out / f'{name}.png')
                # Search each word independently; full paragraph extraction is
                # still checked without repairing line or direction order.
                readers['mupdf']['word_search'] = word_search
                import pypdfium2
                doc = pypdfium2.PdfDocument(str(path)); page = doc[0]; textpage = page.get_textpage()
                try:
                    search = textpage.search(case['word'], match_case=True)
                    try: readers['pdfium']['word_search'] = search.get_next() is not None
                    finally: search.close()
                finally: textpage.close(); page.close(); doc.close()
                readers.get('poppler', {})['word_in_extract'] = case['word'] in readers.get('poppler', {}).get('text', '')
                summary['variants'][variant] = {'stream': stream, 'readers': readers,
                    'glyph_geometry_ok': geometry_ok, 'render': render,
                    'visible_text': bool(trace) and all(t['type'] != 3 and t['opacity'] > 0 for t in trace)}
        report['cases'][name] = summary
        compact = {key: {'raw_exact': {n: v['raw_exact'] for n, v in r['readers'].items()},
                         'secondary_canonical': {n: v['canonical_exact_after_controls_line_endings_and_edge_whitespace'] for n, v in r['readers'].items()},
                         'without_optional_marks': {n: v['diagnostic_match_without_optional_arabic_marks'] for n, v in r['readers'].items()},
                         'word_search': {n: v.get('word_search', v.get('word_in_extract'))
                                         for n, v in r['readers'].items()}}
                   for key, r in summary['variants'].items()}
        print('::warning::PDF paragraph ' + name + ': ' + json.dumps(compact, ensure_ascii=False))
    (args.out / 'paragraph-report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    (args.out / 'selection-manifest.json').write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding='utf-8')
    print('::warning::PDF paragraph versions: ' + json.dumps(versions))
    # Completed research != admitted reference PDF; no production status.


if __name__ == '__main__':
    main()
