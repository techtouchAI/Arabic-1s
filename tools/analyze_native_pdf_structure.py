#!/usr/bin/env python3
"""Record source/geometry evidence for the application's native PDF candidate."""
import json
import re
import subprocess
import sys
from pathlib import Path

import pypdfium2
import pymupdf


def context(text):
    # Reader bidi handling may reverse even the marker; retain surrounding text.
    for marker in ('L000', '000L', 'L001', '100L'):
        pos = text.find(marker)
        if pos >= 0:
            return text[max(0, pos - 120):pos + 400]
    return text[:600]


def main():
    path = Path(sys.argv[1])
    report_path = Path(sys.argv[2])
    report = {'pages': []}
    pdfium = pypdfium2.PdfDocument(str(path))
    try:
        with pymupdf.open(path) as doc:
            for index in range(min(2, len(doc))):
                page = doc[index]
                raw = page.read_contents()
                traces = page.get_texttrace()
                pdfium_page = pdfium[index]
                textpage = pdfium_page.get_textpage()
                try:
                    pdfium_text = textpage.get_text_bounded()
                finally:
                    textpage.close()
                    pdfium_page.close()
                poppler_text = subprocess.run(
                    ['pdftotext', '-f', str(index + 1), '-l', str(index + 1), str(path), '-'],
                    check=True, capture_output=True, text=True,
                ).stdout
                trace_summary = []
                for trace in traces:
                    chars = trace.get('chars', [])
                    text = ''.join(chr(char[0]) for char in chars if 0 <= char[0] <= 0x10ffff)
                    if 'L000' in text or any('\u0600' <= c <= '\u06ff' for c in text):
                        trace_summary.append({'text': text, 'type': trace.get('type'),
                                              'chars': [{'unicode': chr(char[0]), 'gid': char[1],
                                                         'origin': char[2]} for char in chars[:30]]})
                    if len(trace_summary) >= 12:
                        break
                report['pages'].append({
                    'page': index + 1,
                    'images': len(page.get_images()),
                    'actualtext_count': len(re.findall(rb'/ActualText\b', raw)),
                    'reversedchars_count': len(re.findall(rb'/ReversedChars\b', raw)),
                    'mupdf': context(page.get_text()),
                    'pdfium': context(pdfium_text),
                    'poppler': context(poppler_text),
                    'traces': trace_summary,
                })
    finally:
        pdfium.close()
    report_path.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding='utf-8')
    page = report['pages'][0]
    counts = {key: page[key] for key in ('page', 'images', 'actualtext_count', 'reversedchars_count')}
    print('::warning::Native PDF structure: ' + json.dumps(counts))
    for reader in ('mupdf', 'pdfium', 'poppler'):
        text = page[reader]
        marker = next((text.find(m) for m in ('L000', '000L') if m in text), 0)
        sample = text[marker:marker + 200]
        print(f'::warning::Native PDF {reader}: ' + json.dumps(sample, ensure_ascii=False).replace('%', '%25'))
    for trace in page['traces'][:3]:
        print('::warning::Native PDF glyph trace: ' + json.dumps(
            {'text': trace['text'][:100], 'type': trace['type']}, ensure_ascii=False).replace('%', '%25'))


if __name__ == '__main__':
    main()
