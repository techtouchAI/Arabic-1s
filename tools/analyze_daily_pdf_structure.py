#!/usr/bin/env python3
"""Trace the actual L000 fixture from PDF text operators to reader output.

This is a diagnostic for the legacy exporter, not a PDF repair or a reader
acceptance test. It intentionally reports stream order separately from reader
order and never normalizes or reverses the stored text.
"""
import json
import re
import subprocess
import sys
from pathlib import Path

import pypdfium2
import pymupdf
from pypdf import PdfReader
from pypdf.generic import ContentStream

from inspect_daily_pdf import EXPECTED


def unicode_map(font):
    """Decode the bfchar entries used by the legacy writer's Type0 CMap."""
    cmap = font['/ToUnicode'].get_object().get_data()
    mappings = {}
    for block in re.findall(rb'beginbfchar(.*?)endbfchar', cmap, re.S):
        for source, destination in re.findall(rb'<([0-9A-Fa-f]+)>\s*<([0-9A-Fa-f]+)>', block):
            mappings[bytes.fromhex(source.decode())] = bytes.fromhex(destination.decode()).decode('utf-16-be')
    return mappings


def raw_bytes(value):
    if isinstance(value, bytes):
        return bytes(value)
    return value.original_bytes


def diagnose(pdf_path):
    reader = PdfReader(str(pdf_path))
    findings = []
    for page_number, page in enumerate(reader.pages, 1):
        fonts = page['/Resources'].get('/Font', {})
        if not fonts:
            continue
        streams = ContentStream(page.get_contents(), reader)
        current_font = None
        mode = 0
        position = None
        for operands, op in streams.operations:
            if op == b'Tf':
                current_font = str(operands[0])
            elif op == b'Tr':
                mode = int(operands[0])
            elif op in (b'Td', b'Tm'):
                position = [float(v) for v in operands]
            elif op in (b'Tj', b'TJ') and current_font:
                font = fonts[current_font].get_object()
                if '/ToUnicode' not in font:
                    continue
                cmap = unicode_map(font)
                parts = operands[0] if op == b'TJ' else [operands[0]]
                encoded = b''.join(raw_bytes(v) for v in parts if not isinstance(v, (int, float)))
                if len(encoded) % 2:
                    raise ValueError('unexpected odd-length Identity-H text')
                chunks = [encoded[i:i + 2] for i in range(0, len(encoded), 2)]
                decoded = ''.join(cmap.get(chunk, '\ufffd') for chunk in chunks)
                if 'L000' not in decoded:
                    continue
                findings.append({
                    'page': page_number,
                    'operator': op.decode(),
                    'font': current_font,
                    'encoding': str(font.get('/Encoding')),
                    'mode': mode,
                    'position': position,
                    'encoded_hex': encoded.hex(),
                    'mapped_text': decoded,
                    'expected_sentence_in_stream_order': EXPECTED in decoded,
                    'unmapped_codes': [code.hex() for code in chunks if code not in cmap],
                    'mapping': [{'code': code.hex(), 'unicode': cmap.get(code)} for code in chunks],
                })
    if len(findings) != 1:
        raise ValueError(f'expected exactly one L000 text operator, found {len(findings)}')
    finding = findings[0]
    page_number = finding['page']
    with pymupdf.open(pdf_path) as doc:
        page = doc[page_number - 1]
        mupdf = page.get_text()
        trace = page.get_texttrace()
        finding['page_image_count'] = len(page.get_images())
        finding['trace_modes'] = sorted(set((t.get('type'), t.get('opacity', 1)) for t in trace))
        finding['has_actualtext'] = b'/ActualText' in page.read_contents()
    pdf = pypdfium2.PdfDocument(str(pdf_path))
    try:
        page = pdf[page_number - 1]
        textpage = page.get_textpage()
        try:
            pdfium = textpage.get_text_bounded()
        finally:
            textpage.close()
            page.close()
    finally:
        pdf.close()
    poppler = subprocess.run(['pdftotext', '-f', str(page_number), '-l', str(page_number),
                              str(pdf_path), '-'], check=True, capture_output=True, text=True).stdout
    def snippet(text):
        lines = text.splitlines()
        return next((line for line in lines if 'L000' in line or '000L' in line), text[:300])
    finding['readers'] = {name: snippet(text) for name, text in
                          (('mupdf', mupdf), ('pdfium', pdfium), ('poppler', poppler))}
    return finding


def main():
    pdf_path, report_path = map(Path, sys.argv[1:3])
    report = diagnose(pdf_path)
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    summary = {key: report[key] for key in ('page', 'operator', 'encoding', 'mode', 'position',
                'mapped_text', 'expected_sentence_in_stream_order', 'unmapped_codes',
                'page_image_count', 'trace_modes', 'has_actualtext', 'readers')}
    # GitHub annotations allow the report to be inspected even when artifact
    # storage is unavailable; the complete per-code mapping remains in JSON.
    text = json.dumps(summary, ensure_ascii=False).replace('%', '%25').replace('\r', '%0D').replace('\n', '%0A')
    print('::warning::Legacy PDF structural trace: ' + text)


if __name__ == '__main__':
    main()
