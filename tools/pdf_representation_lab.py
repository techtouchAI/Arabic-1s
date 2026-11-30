#!/usr/bin/env python3
"""Controlled Arabic PDF representation lab; NOT an application PDF writer.

Each file has one shaped run, a single embedded TrueType CID font and visible
text only. A run is shaped once; variants keep its font, glyph IDs, positions,
and Unicode mappings fixed while changing stream order, marked content, or
text positioning operators. The report keeps raw reader strings, native search
results, content-stream decode, glyph positions, and image comparisons separate.

Requires fonttools, uharfbuzz, pypdf, pymupdf, pypdfium2, and pdftotext.
Outputs can disprove a hypothesis or admit a *microcase*; they cannot approve
an exporter, prove interactive copy, or prove visual shaping without review.
"""
from __future__ import annotations

import argparse
import hashlib
import io
import json
import shutil
import struct
import subprocess
import unicodedata
from dataclasses import dataclass
from pathlib import Path

import pypdf
import pypdfium2
import pymupdf
import uharfbuzz as hb
from fontTools.ttLib import TTFont

from probe_harfbuzz_pdf import _Document, _stream
from pdf_reader_audit import BIDI_CONTROLS

CASES = {
    'latin_control': 'ABC',
    'arabic_letter': 'ب',
    'rtl_no_ligature': 'كتب',
    'rtl_plain': 'سلام',
    'rtl_plain_no_rlig': 'سلام',
    'mark': 'بَ',
    'ligature': 'لا',
    'ligature_no_rlig': 'لا',
    'marks': 'مُؤَكَّدٌ',
    'sentence': 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.',
}


@dataclass(frozen=True)
class Glyph:
    gid: int
    start: int
    end: int
    x: int
    y: int
    advance: int
    nominal: int
    source: str
    cid: int


def shape(font_data, text, *, disable_required_ligatures=False, direction=None):
    tt = TTFont(io.BytesIO(font_data))
    upem = tt['head'].unitsPerEm
    order = tt.getGlyphOrder()
    font = hb.Font(hb.Face(font_data))
    buf = hb.Buffer()
    buf.add_str(text)
    if direction is not None:
        if direction not in ('ltr', 'rtl'):
            raise ValueError('unsupported direction')
        buf.direction = direction
    buf.guess_segment_properties()
    buf.cluster_level = hb.BufferClusterLevel.CHARACTERS
    hb.shape(font, buf, {'rlig': False} if disable_required_ligatures else {})
    info, positions = buf.glyph_infos, buf.glyph_positions
    boundaries = sorted({i.cluster for i in info} | {len(text)})
    # A many-glyph-to-one-source cluster requires a separate semantic design;
    # duplicating source text in ToUnicode would be misleading.
    clusters = [i.cluster for i in info]
    if len(clusters) != len(set(clusters)):
        raise ValueError(f'many glyphs share a source cluster: {text!r} {clusters}')
    if not boundaries or boundaries[0] != 0:
        raise ValueError('shaping did not cover the start of the source')
    cursor, glyphs = 0, []
    for index, (item, pos) in enumerate(zip(info, positions), 1):
        start = item.cluster
        end = next(x for x in boundaries if x > start)
        if item.codepoint == 0 or pos.y_advance:
            raise ValueError('missing or vertical glyph')
        advance = tt['hmtx'].metrics[order[item.codepoint]][0]
        glyphs.append(Glyph(item.codepoint, start, end, cursor + pos.x_offset,
                            pos.y_offset, pos.x_advance, advance,
                            text[start:end], index))
        cursor += pos.x_advance
    if ''.join(g.source for g in sorted(glyphs, key=lambda g: g.start)) != text:
        raise ValueError('clusters do not partition the source')
    return glyphs, upem


def make_pdf(font_data, text, visual_glyphs, upem, stream_order, marked, positioning):
    glyphs = visual_glyphs if stream_order == 'visual' else sorted(visual_glyphs, key=lambda g: g.start)
    # Explicit reverse semantics are meaningful only when the glyphs are in
    # reverse character order. The original source is always in ToUnicode.
    if marked == 'reversed' and (stream_order != 'visual' or text == 'ABC'):
        raise ValueError('ReversedChars requires an RTL visual/reverse stream')
    doc = _Document()
    doc.add('<< /Type /Catalog /Pages 2 0 R >>')
    doc.add('<< /Type /Pages /Kids [3 0 R] /Count 1 >>')
    doc.add('<< /Type /Page /MediaBox [0 0 595 842] /Parent 2 0 R /Resources << /Font << /F1 4 0 R >> >> /Contents 9 0 R >>')
    doc.add('<< /Type /Font /Subtype /Type0 /BaseFont /LabFont /Encoding /Identity-H /DescendantFonts [5 0 R] /ToUnicode 8 0 R >>')
    widths = [round(g.nominal * 1000 / upem, 5) for g in visual_glyphs]
    doc.add('<< /Type /Font /Subtype /CIDFontType2 /BaseFont /LabFont /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor 6 0 R /CIDToGIDMap 10 0 R /W [1 [' + ' '.join(map(str, widths)) + ']] >>')
    doc.add('<< /Type /FontDescriptor /FontName /LabFont /Flags 4 /FontBBox [-1000 -1000 3000 3000] /ItalicAngle 0 /Ascent 1000 /Descent -300 /CapHeight 700 /StemV 80 /FontFile2 7 0 R >>')
    doc.add(_stream(font_data, f'/Length1 {len(font_data)}'))
    mappings = [f'<{g.cid:04X}> <{g.source.encode("utf-16-be").hex().upper()}>' for g in visual_glyphs]
    cmap = ('/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n'
            '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n'
            '/CMapName /Lab def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n'
            + str(len(mappings)) + ' beginbfchar\n' + '\n'.join(mappings)
            + '\nendbfchar\nendcmap CMapName currentdict /CMap defineresource pop end end').encode('ascii')
    doc.add(_stream(cmap))
    commands = []
    if marked == 'actual':
        commands.append('/Span << /ActualText <FEFF' + text.encode('utf-16-be').hex().upper() + '> >> BDC')
    elif marked == 'reversed':
        commands.append('/ReversedChars BMC')
    commands.append('BT /F1 24 Tf')
    scale = 24 / upem
    if positioning == 'rise':
        # Text matrix remains at the baseline. TJ positions horizontally and
        # Ts applies actual shaping y-offset; glyph widths remain nominal.
        commands.append('1 0 0 1 60 700 Tm')
    elif positioning != 'matrix':
        raise ValueError(positioning)
    cursor = 0.0
    for g in glyphs:
        if marked == 'per_glyph':
            commands.append('/Span << /ActualText <FEFF' + g.source.encode('utf-16-be').hex().upper() + '> >> BDC')
        if positioning == 'matrix':
            commands.append(f'1 0 0 1 {60 + g.x * scale:.6f} {700 + g.y * scale:.6f} Tm <{g.cid:04X}> Tj')
        else:
            target = g.x * 1000 / upem
            adjustment = cursor - target
            commands.append(f'{g.y * scale:.6f} Ts [{adjustment:.6f} <{g.cid:04X}>] TJ')
            cursor = target + widths[g.cid - 1]
        if marked == 'per_glyph':
            commands.append('EMC')
    commands.append('ET')
    if marked in ('actual', 'reversed'):
        commands.append('EMC')
    doc.add(_stream('\n'.join(commands).encode('ascii')))
    doc.add(_stream(b'\x00\x00' + b''.join(struct.pack('>H', g.gid) for g in visual_glyphs)))
    return doc.save()


def normalize(text, source):
    if not any(c in BIDI_CONTROLS for c in source):
        text = ''.join(c for c in text if c not in BIDI_CONTROLS)
    return unicodedata.normalize('NFC', text).strip(' \t\r\n\f')


def decode_stream(path, glyphs):
    reader = pypdf.PdfReader(path)
    page = reader.pages[0]
    font = page['/Resources']['/Font']['/F1']
    cmap = font['/ToUnicode'].get_object().get_data()
    cid_map = font['/DescendantFonts'][0].get_object()['/CIDToGIDMap'].get_object().get_data()
    import re
    block = re.search(rb'beginbfchar\s*(.*?)\s*endbfchar', cmap, re.S)
    if not block:
        raise ValueError('ToUnicode bfchar block missing')
    mapping = {int(a, 16): bytes.fromhex(b.decode()).decode('utf-16-be')
               for a, b in re.findall(rb'<([0-9A-F]{4})>\s+<([0-9A-F]+)>', block.group(1))}
    expected = {g.cid: g.source for g in glyphs}
    if mapping != expected:
        raise ValueError(f'ToUnicode mismatch: {mapping!r} vs {expected!r}')
    for g in glyphs:
        if struct.unpack_from('>H', cid_map, 2 * g.cid)[0] != g.gid:
            raise ValueError('CIDToGIDMap mismatch')
    stream = page.get_contents().get_data()
    codes = [int(x, 16) for x in re.findall(rb'<([0-9A-F]{4})>\s*(?:Tj|\])', stream)]
    if len(codes) != len(glyphs):
        raise ValueError(f'Could not decode content stream CIDs: {codes!r}')
    return ''.join(mapping[c] for c in codes)


def audit(path, source, reference, poppler):
    with pymupdf.open(path) as doc:
        page = doc[0]
        text = page.get_text()
        search = bool(page.search_for(source))
        pix = page.get_pixmap(matrix=pymupdf.Matrix(2, 2), alpha=False)
        pixels = bytes(pix.samples)
        trace = [{'text': ''.join(chr(c[0]) for c in t['chars']),
                  'type': t['type'], 'opacity': t.get('opacity', 1),
                  'glyphs': [{'gid': c[1], 'origin': list(c[2])} for c in t['chars'] if c[1] >= 0]}
                 for t in page.get_texttrace()]
    pdf = pypdfium2.PdfDocument(str(path))
    p = pdf[0]
    t = p.get_textpage()
    try:
        pdfium_text = t.get_text_bounded()
        s = t.search(source, match_case=True)
        try:
            pdfium_search = s.get_next() is not None
        finally:
            s.close()
    finally:
        t.close(); p.close(); pdf.close()
    result = {'mupdf': {'text': text, 'search': search},
              'pdfium': {'text': pdfium_text, 'search': pdfium_search}}
    if poppler:
        output = subprocess.run([poppler, str(path), '-'], check=True, capture_output=True).stdout.decode('utf-8')
        result['poppler'] = {'text': output, 'extracted_query': normalize(source, source) in normalize(output, source)}
    for item in result.values():
        item['exact'] = normalize(item['text'], source) == normalize(source, source)
    delta = sum(a != b for a, b in zip(pixels, reference)) if reference is not None else 0
    return result, pixels, {'sha256': hashlib.sha256(pixels).hexdigest(), 'different_color_bytes': delta}, trace


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--font', type=Path, default=Path('assets/fonts/IBMPlexSansArabic-Regular.ttf'))
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--poppler', default=shutil.which('pdftotext'))
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    font_data = args.font.read_bytes()
    poppler_version = None
    if args.poppler:
        version = subprocess.run([args.poppler, '-v'], check=True, capture_output=True, text=True)
        poppler_version = (version.stderr or version.stdout).splitlines()[0]
    report = {'font': str(args.font), 'font_sha256': hashlib.sha256(font_data).hexdigest(),
              'poppler': args.poppler, 'versions': {'pymupdf': pymupdf.VersionBind,
              'pdfium': pypdfium2.PDFIUM_INFO.version, 'harfbuzz': hb.version_string(),
              'pypdf': pypdf.__version__, 'poppler': poppler_version}, 'cases': {}}
    for name, source in CASES.items():
        disabled = name.endswith('_no_rlig')
        glyphs, upem = shape(font_data, source, disable_required_ligatures=disabled)
        case = {'source': source, 'units_per_em': upem, 'required_ligatures_disabled': disabled,
                'glyphs': [vars(g) for g in glyphs], 'variants': {}}
        reference = None
        for stream_order in ('visual', 'logical'):
            for marked in ('none', 'actual', 'per_glyph', 'reversed'):
                if marked == 'reversed' and (stream_order != 'visual' or source == 'ABC'):
                    continue
                for positioning in ('matrix', 'rise'):
                    variant = f'{stream_order}-{marked}-{positioning}'
                    path = args.out / f'{name}-{variant}.pdf'
                    path.write_bytes(make_pdf(font_data, source, glyphs, upem, stream_order, marked, positioning))
                    stream_text = decode_stream(path, glyphs)
                    readers, pixels, render, trace = audit(path, source, reference, args.poppler)
                    if reference is None:
                        reference = pixels
                    expected_glyphs = glyphs if stream_order == 'visual' else sorted(glyphs, key=lambda g: g.start)
                    traced_glyphs = [g for t in trace for g in t['glyphs']]
                    expected_origins = [(60 + g.x * 24 / upem, 142 - g.y * 24 / upem)
                                        for g in expected_glyphs]
                    glyph_geometry_ok = (len(traced_glyphs) == len(expected_glyphs)
                        and all(t['gid'] == g.gid and abs(t['origin'][0] - origin[0]) < 0.01
                                and abs(t['origin'][1] - origin[1]) < 0.01
                                for t, g, origin in zip(traced_glyphs, expected_glyphs, expected_origins)))
                    visible = bool(trace) and all(t['type'] != 3 and t['opacity'] > 0 for t in trace)
                    microcase_pass = (not disabled and glyph_geometry_ok and visible and len(readers) == 3
                        and all(r['exact'] and r.get('search', r.get('extracted_query', False))
                                for r in readers.values()))
                    case['variants'][variant] = {'stream_text': stream_text, 'readers': readers,
                                                  'render': render, 'glyph_geometry_ok': glyph_geometry_ok,
                                                  'visible_text': visible, 'microcase_pass': microcase_pass,
                                                  'mupdf_trace': trace}
                    flags = ', '.join(f'{reader}={"ok" if r["exact"] else "FAIL"}' for reader, r in readers.items())
                    print(f'{name:10} {variant:24} {flags}; delta={render["different_color_bytes"]}', flush=True)
        # Save an independent rendering for review; this is not a visual pass.
        with pymupdf.open(args.out / f'{name}-visual-none-matrix.pdf') as review:
            review[0].get_pixmap(matrix=pymupdf.Matrix(3, 3),
                                 clip=pymupdf.Rect(50, 90, 570, 160), alpha=False).save(
                                     args.out / f'{name}-render.png')
        report['cases'][name] = case
    (args.out / 'report.json').write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    print('::warning::PDF lab versions: ' + json.dumps(report['versions']))
    for name in ('rtl_no_ligature', 'rtl_plain', 'ligature', 'ligature_no_rlig', 'mark', 'marks'):
        case = report['cases'][name]
        summary = {}
        for variant in ('visual-none-matrix', 'logical-none-matrix', 'visual-actual-matrix'):
            item = case['variants'][variant]
            summary[variant] = {'stream': item['stream_text'],
                'readers': {reader: {'text': r['text'], 'exact': r['exact'],
                                     'search': r.get('search', r.get('extracted_query'))}
                            for reader, r in item['readers'].items()},
                'geometry': item['glyph_geometry_ok'], 'visible': item['visible_text'],
                'microcase_pass': item['microcase_pass']}
        # Keep one annotation per case; GitHub caps annotations per step.
        print('::warning::PDF lab ' + name + ': ' + json.dumps(summary, ensure_ascii=False).replace('%', '%25'))
    if not args.poppler:
        print('Poppler not available; no microcase has passed all three readers.')
    # A completed experiment is not a production acceptance result.


if __name__ == '__main__':
    main()
