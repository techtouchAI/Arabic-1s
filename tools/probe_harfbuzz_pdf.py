#!/usr/bin/env python3
"""Research only: exercise a shaped, vector PDF against independent readers.

This is NOT the application renderer: it handles one RTL shaping run per
page, without bidi, line breaking, subsetting, accessibility or pagination.
It intentionally fails to provide a universal copy/search guarantee. It keeps
its report separate from production acceptance tests.

Requires fonttools, uharfbuzz, pymupdf and pypdfium2. Optional: pdftotext.
"""
from __future__ import annotations

import argparse
import io
import json
import shutil
import struct
import subprocess
import unicodedata
from pathlib import Path

import pypdfium2
import pymupdf
import uharfbuzz as hb
from fontTools.pens.basePen import BasePen
from fontTools.ttLib import TTFont


CORPUS = (
    'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.',
    'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ',
    'اللغة العربية لا إله إلا الله',
    'قُرْآنٌ هُدًى رَحْمَةٌ مُّؤْمِنٌ',
    'السَّمَاءُ أَسْمَاءٌ مَسْؤُولٌ شَيْءٌ',
    'عِلْمٌ طَالِبٌ وَتَعْلِيمٌ',
)


class _Outline(BasePen):
    def __init__(self, glyph_set):
        super().__init__(glyph_set)
        self.operations = []

    def _moveTo(self, p):
        self.operations.append('%.4f %.4f m' % p)

    def _lineTo(self, p):
        self.operations.append('%.4f %.4f l' % p)

    def _curveToOne(self, p1, p2, p3):
        self.operations.append('%.4f %.4f %.4f %.4f %.4f %.4f c' % (*p1, *p2, *p3))

    def _qCurveToOne(self, p1, p2):
        p0 = self._getCurrentPoint()
        self._curveToOne(
            (p0[0] + 2 / 3 * (p1[0] - p0[0]), p0[1] + 2 / 3 * (p1[1] - p0[1])),
            (p2[0] + 2 / 3 * (p1[0] - p2[0]), p2[1] + 2 / 3 * (p1[1] - p2[1])),
            p2,
        )

    def _closePath(self):
        self.operations.append('h')

    def _endPath(self):
        pass


class _Document:
    def __init__(self):
        self.objects = []

    def add(self, value):
        self.objects.append(value if isinstance(value, bytes) else value.encode('ascii'))
        return len(self.objects)

    def save(self):
        output = io.BytesIO()
        output.write(b'%PDF-1.7\n%\xff\xff\xff\xff\n')
        offsets = [0]
        for number, value in enumerate(self.objects, 1):
            offsets.append(output.tell())
            output.write(f'{number} 0 obj\n'.encode('ascii') + value + b'\nendobj\n')
        start = output.tell()
        output.write(f'xref\n0 {len(offsets)}\n0000000000 65535 f \n'.encode('ascii'))
        for offset in offsets[1:]:
            output.write(f'{offset:010} 00000 n \n'.encode('ascii'))
        output.write(f'trailer\n<< /Size {len(offsets)} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n'.encode('ascii'))
        return output.getvalue()


def _stream(data, extra=''):
    return f'<< /Length {len(data)} {extra} >>\nstream\n'.encode('ascii') + data + b'\nendstream'


def make_probe(font_path, text):
    font_bytes = font_path.read_bytes()
    tt = TTFont(io.BytesIO(font_bytes))
    units = tt['head'].unitsPerEm
    shape_font = hb.Font(hb.Face(font_bytes))
    buffer = hb.Buffer()
    buffer.add_str(text)
    buffer.guess_segment_properties()
    if str(buffer.direction) != 'rtl':
        raise ValueError('This experiment only accepts a single RTL run')
    hb.shape(shape_font, buffer)
    clusters = {}
    x = 0
    for info, pos in zip(buffer.glyph_infos, buffer.glyph_positions):
        clusters.setdefault(info.cluster, []).append(
            (info.codepoint, x + pos.x_offset, pos.y_offset, pos.x_advance))
        x += pos.x_advance
    if x * 18 / units > 490:
        raise ValueError('Probe must fit a single page')
    indices = sorted(clusters)
    document = _Document()
    document.add('<< /Type /Catalog /Pages 2 0 R >>')
    document.add('<< /Type /Pages /Kids [3 0 R] /Count 1 >>')
    document.add('<< /Type /Page /MediaBox [0 0 595 842] /Parent 2 0 R /Resources << /Font << /F1 4 0 R >> >> /Contents 9 0 R >>')
    document.add('<< /Type /Font /Subtype /Type0 /BaseFont /Probe /Encoding /Identity-H /DescendantFonts [5 0 R] /ToUnicode 8 0 R >>')
    document.add('')  # CID font, filled in after measuring the cluster widths
    document.add('<< /Type /FontDescriptor /FontName /Probe /Flags 4 /FontBBox [-1000 -1000 3000 3000] /ItalicAngle 0 /Ascent 1000 /Descent -300 /CapHeight 700 /StemV 80 /FontFile2 7 0 R >>')
    document.add(_stream(font_bytes, f'/Length1 {len(font_bytes)}'))
    mapping = []
    glyph_ids = [0]
    widths = []
    commands = []
    glyph_set = tt.getGlyphSet()
    glyph_order = tt.getGlyphOrder()
    scale = 18 / units
    for index, start in enumerate(indices):
        end = indices[index + 1] if index + 1 < len(indices) else len(text)
        source = text[start:end]
        glyphs = clusters[start]
        # The text-bearing glyph carries the complete cluster's original
        # Unicode. Other glyphs in that cluster are painted as vector outlines.
        # This is a reader-compatibility experiment, not a final PDF design.
        base_index = next((i for i, g in enumerate(glyphs) if g[3]), len(glyphs) - 1)
        width = sum(g[3] for g in glyphs)
        for i, (gid, gx, gy, advance) in enumerate(glyphs):
            if i == base_index:
                cid = len(glyph_ids)
                glyph_ids.append(gid)
                widths.append(round(width * 1000 / units))
                mapping.append(f'<{cid:04X}> <{source.encode("utf-16-be").hex().upper()}>')
                commands.append(f'BT /F1 18 Tf 1 0 0 1 {50 + gx * scale:.4f} {700 + gy * scale:.4f} Tm <{cid:04X}> Tj ET')
            else:
                pen = _Outline(glyph_set)
                glyph_set[glyph_order[gid]].draw(pen)
                if pen.operations:
                    commands.append(f'q {scale} 0 0 {scale} {50 + gx * scale} {700 + gy * scale} cm ' + ' '.join(pen.operations) + ' f Q')
    document.objects[4] = ('<< /Type /Font /Subtype /CIDFontType2 /BaseFont /Probe /CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> /FontDescriptor 6 0 R /CIDToGIDMap 10 0 R /W [1 [' + ' '.join(map(str, widths)) + ']] >>').encode('ascii')
    cmap = ('/CIDInit /ProcSet findresource begin\n12 dict begin\nbegincmap\n'
            '/CIDSystemInfo << /Registry (Adobe) /Ordering (UCS) /Supplement 0 >> def\n'
            '/CMapName /Probe def\n/CMapType 2 def\n1 begincodespacerange\n<0000> <FFFF>\nendcodespacerange\n'
            + str(len(mapping)) + ' beginbfchar\n' + '\n'.join(mapping)
            + '\nendbfchar\nendcmap CMapName currentdict /CMap defineresource pop end end').encode('ascii')
    document.add(_stream(cmap))
    document.add(_stream('\n'.join(commands).encode('ascii')))
    document.add(_stream(b''.join(struct.pack('>H', gid) for gid in glyph_ids)))
    return document.save()


def normalize(text):
    controls = '\u200e\u200f\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069'
    return unicodedata.normalize('NFC', ''.join(c for c in text if c not in controls))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('fonts', type=Path)
    parser.add_argument('output', type=Path)
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    fonts = sorted(args.fonts.glob('*.ttf'))
    if not fonts:
        parser.error(f'No TrueType font faces found in {args.fonts}')
    report = {}
    for font in fonts:
        cases = []
        for index, text in enumerate(CORPUS):
            pdf = make_probe(font, text)
            name = args.output / f'{font.stem}-{index}.pdf'
            name.write_bytes(pdf)
            with pymupdf.open(stream=pdf, filetype='pdf') as doc:
                extracted = {'pymupdf': doc[0].get_text().strip()}
                if font.name == 'IBMPlexSansArabic-Regular.ttf' and index == 0:
                    doc[0].get_pixmap(matrix=pymupdf.Matrix(2, 2), alpha=False).save(args.output / 'harfbuzz-review.png')
            pdfium_doc = pypdfium2.PdfDocument(pdf)
            page = pdfium_doc[0]
            textpage = page.get_textpage()
            try:
                extracted['pdfium'] = textpage.get_text_bounded().strip()
            finally:
                textpage.close()
                page.close()
                pdfium_doc.close()
            if shutil.which('pdftotext'):
                extracted['poppler'] = subprocess.run(
                    ['pdftotext', str(name), '-'], check=True, capture_output=True, text=True).stdout.strip()
            cases.append({'source': text, 'readers': {
                reader: {'match': normalize(value) == normalize(text), 'text': value}
                for reader, value in extracted.items()}})
        report[font.name] = cases
    (args.output / 'harfbuzz-evaluation.json').write_text(
        json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    for font, cases in report.items():
        counts = {reader: sum(case['readers'][reader]['match'] for case in cases)
                  for reader in cases[0]['readers']}
        print(f'{font}: {counts} / {len(cases)}')
    # A successful run means only that the probe ran. Do not turn its results
    # into an application acceptance gate or infer that any reader is correct.


if __name__ == '__main__':
    main()
