#!/usr/bin/env python3
"""Strict, independent admission audit for candidate Arabic vector PDFs.

The manifest contains one short, unwrapped source string and search query per
page, plus optional long-document markers. The default screen tolerates loss
of common optional Arabic marks but not letters or reordered text; a strict
mark-preserving mode is also available. Raw text and both comparisons remain
in the report. This is not a substitute for interactive, visual, accessibility,
device, large-document or table testing.
"""
from __future__ import annotations

import argparse
import json
import re
import shutil
import subprocess
import unicodedata
from pathlib import Path


BIDI_CONTROLS = frozenset('\u200e\u200f\u061c\u202a\u202b\u202c\u202d\u202e\u2066\u2067\u2068\u2069')


def normalize(text, *, strip_controls=True):
    """Canonical equivalence and edge whitespace; optionally drop direction controls."""
    if strip_controls:
        text = ''.join(c for c in text if c not in BIDI_CONTROLS)
    return unicodedata.normalize('NFC', text).strip(' \t\r\n\f')


def matches_source(source, extracted):
    # When the source contains an explicit direction control, it must survive;
    # otherwise readers may insert their own formatting marks around RTL text.
    strip_controls = not any(c in BIDI_CONTROLS for c in source)
    return normalize(extracted, strip_controls=strip_controls) == normalize(source, strip_controls=strip_controls)


# The user's relaxed policy permits omission of common vowel marks, tanwin,
# shadda and sukun; it does NOT permit dropping combining hamza/madda, Arabic
# letters, tatweel, punctuation, digits or direction controls from the source.
# Compose first so decomposed أ/إ/آ/ؤ/ئ remain distinct from base letters.
OPTIONAL_ARABIC_MARKS = frozenset(chr(c) for c in range(0x064B, 0x0653))


def without_optional_arabic_marks(text):
    composed = unicodedata.normalize('NFC', text)
    return ''.join(c for c in composed if c not in OPTIONAL_ARABIC_MARKS)


def matches_source_without_optional_marks(source, extracted):
    """Diagnostic only: do not reorder or remove letters, spaces or punctuation.

    This does not imply native search, interactive copy, visual shaping or
    complete-document acceptance. Original source remains untouched.
    """
    return matches_source(without_optional_arabic_marks(source),
                          without_optional_arabic_marks(extracted))


def visible_text_trace(trace):
    """MuPDF uses text trace type 3 for invisible PDF text rendering mode."""
    return trace.get('type') != 3 and trace.get('opacity', 1) > 0


def validate_manifest(manifest):
    cases = manifest.get('cases')
    if not isinstance(cases, list) or not cases:
        raise ValueError('manifest must contain at least one case')
    pages = set()
    for case in cases:
        page, source, query = case.get('page'), case.get('source'), case.get('query')
        if not isinstance(page, int) or page < 1 or page in pages:
            raise ValueError('case pages must be distinct positive integers')
        if not isinstance(source, str) or not source or '\n' in source:
            raise ValueError('each case requires a nonempty single-line source')
        if not isinstance(query, str) or not query or query not in source:
            raise ValueError('search query must be a nonempty exact source substring')
        pages.add(page)
    markers = manifest.get('markers', [])
    if not isinstance(markers, list) or any(not isinstance(m, str) or not m for m in markers):
        raise ValueError('markers must be nonempty strings')
    if len(markers) != len(set(markers)):
        raise ValueError('markers must be unique')


def reader_passes_screen(reader, allow_optional_marks):
    if allow_optional_marks:
        return (reader['match_without_optional_arabic_marks'] and
                (reader.get('search', reader.get('extracted_query', False)) or
                 reader.get('unvowelled_query_search', reader.get('unvowelled_query_in_extract', False))))
    return reader['exact'] and reader.get('search', reader.get('extracted_query', False))


def audit(pdf_path, manifest, require_poppler=True, allow_optional_marks=True):
    import pymupdf
    import pypdfium2

    validate_manifest(manifest)
    poppler = shutil.which('pdftotext')
    if require_poppler and not poppler:
        raise RuntimeError('pdftotext (Poppler) is required for admission')
    results = {'file': str(pdf_path), 'allow_optional_marks': allow_optional_marks,
               'cases': [], 'structural_errors': [], 'marker_errors': []}
    with pymupdf.open(pdf_path) as mupdf:
        pdfium = pypdfium2.PdfDocument(str(pdf_path))
        try:
            if len(mupdf) != len(pdfium):
                results['structural_errors'].append('readers disagree on page count')
            for page in mupdf:
                if abs(page.rect.width - 595.276) > 1 or abs(page.rect.height - 841.89) > 1:
                    results['structural_errors'].append(f'page {page.number + 1}: not A4')
                if page.get_images():
                    results['structural_errors'].append(f'page {page.number + 1}: raster image present')
                if any(not visible_text_trace(trace) for trace in page.get_texttrace()):
                    results['structural_errors'].append(f'page {page.number + 1}: invisible text present')
                fonts = page.get_fonts(full=True)
                if not fonts:
                    results['structural_errors'].append(f'page {page.number + 1}: no PDF font')
                for font in fonts:
                    xref = font[0]
                    obj = mupdf.xref_object(xref)
                    if not re.search(r'/ToUnicode\s+\d+\s+\d+\s+R', obj):
                        results['structural_errors'].append(f'page {page.number + 1}: font {xref} lacks ToUnicode')
                    try:
                        font_bytes = mupdf.extract_font(xref)[3]
                    except (ValueError, RuntimeError):
                        font_bytes = b''
                    if not font_bytes:
                        results['structural_errors'].append(f'page {page.number + 1}: font {xref} not embedded')
            for case in manifest['cases']:
                number = case['page']
                if number > len(mupdf):
                    results['structural_errors'].append(f'page {number}: missing')
                    continue
                query, source = case['query'], case['source']
                mupdf_page = mupdf[number - 1]
                mupdf_text = mupdf_page.get_text()
                pdfium_page = pdfium[number - 1]
                textpage = pdfium_page.get_textpage()
                try:
                    pdfium_text = textpage.get_text_bounded()
                    search = textpage.search(query, match_case=True)
                    try:
                        pdfium_search = search.get_next() is not None
                    finally:
                        search.close()
                    search = textpage.search(without_optional_arabic_marks(query), match_case=True)
                    try:
                        pdfium_unvowelled_search = search.get_next() is not None
                    finally:
                        search.close()
                finally:
                    textpage.close()
                    pdfium_page.close()
                readers = {
                    'mupdf': {'text': mupdf_text, 'search': bool(mupdf_page.search_for(query)),
                              'unvowelled_query_search': bool(mupdf_page.search_for(without_optional_arabic_marks(query)))},
                    'pdfium': {'text': pdfium_text, 'search': pdfium_search,
                               'unvowelled_query_search': pdfium_unvowelled_search},
                }
                if poppler:
                    text = subprocess.run([poppler, '-f', str(number), '-l', str(number), str(pdf_path), '-'],
                                          check=True, capture_output=True, text=True).stdout
                    # Poppler's CLI has no interactive search API; report only
                    # whether its extracted text contains the original query.
                    strip_controls = not any(c in BIDI_CONTROLS for c in source)
                    readers['poppler'] = {'text': text,
                        'extracted_query': normalize(query, strip_controls=strip_controls) in normalize(text, strip_controls=strip_controls),
                        # This is a literal substring of extraction, NOT native search.
                        'unvowelled_query_in_extract': without_optional_arabic_marks(query) in normalize(text, strip_controls=strip_controls)}
                for reader in readers.values():
                    reader['exact'] = matches_source(source, reader['text'])
                    reader['match_without_optional_arabic_marks'] = matches_source_without_optional_marks(source, reader['text'])
                results['cases'].append({'page': number, 'source': source, 'query': query, 'readers': readers})
            if manifest.get('markers'):
                # Marker accounting is a loss/duplication check, not proof of
                # complete pagination, reading order, or Arabic extraction.
                text = '\n'.join(page.get_text() for page in mupdf)
                for marker in manifest['markers']:
                    count = text.count(marker)
                    if count != 1:
                        results['marker_errors'].append({'marker': marker, 'count': count})
        finally:
            pdfium.close()
    results['passed'] = (
        not results['structural_errors'] and not results['marker_errors']
        and len(results['cases']) == len(manifest['cases'])
        and all(all(reader_passes_screen(reader, allow_optional_marks)
                    for reader in case['readers'].values()) for case in results['cases'])
        and bool(poppler)  # exploration without all readers is never admission
    )
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pdf', type=Path)
    parser.add_argument('manifest', type=Path)
    parser.add_argument('--report', type=Path, required=True)
    parser.add_argument('--allow-missing-poppler', action='store_true',
                        help='exploration only; cannot prove admission without Poppler')
    parser.add_argument('--require-optional-marks', action='store_true',
                        help='use strict mark-preserving screening instead of the relaxed policy')
    args = parser.parse_args()
    manifest = json.loads(args.manifest.read_text(encoding='utf-8'))
    result = audit(args.pdf, manifest, require_poppler=not args.allow_missing_poppler,
                   allow_optional_marks=not args.require_optional_marks)
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding='utf-8')
    print(f"{'PASS' if result['passed'] else 'FAIL'}: {args.pdf} ({len(result['cases'])} cases)")
    return 0 if result['passed'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
