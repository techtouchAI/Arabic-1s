#!/usr/bin/env python3
"""Legacy text-extraction diagnostics using MuPDF, PDFium and Poppler.

These diagnostics intentionally do not determine PDF visual/print acceptance.
The user does not require copy, search, text extraction, ToUnicode or ActualText.
"""
import re
import shutil
import subprocess
import sys
import unicodedata
from pathlib import Path

from pdf_reader_audit import BIDI_CONTROLS, visible_text_trace, without_optional_arabic_marks


EXPECTED = 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.'


def normalized_fixture_text(text):
    # This fixture contains no bidi controls. Readers can add direction marks;
    # never remove any letters, diacritics, punctuation, or interior spaces.
    return unicodedata.normalize('NFC', ''.join(c for c in text if c not in BIDI_CONTROLS))


def text_errors(reader, text, name):
    """Check completeness and logical text without repairing reader output."""
    errors = []
    text = normalized_fixture_text(text)
    # Permit the user-authorized loss of optional vowel marks only. Keep
    # hamza/madda, letters, ordering, punctuation and internal whitespace.
    relaxed_text = without_optional_arabic_marks(text)
    count = relaxed_text.count(without_optional_arabic_marks(normalized_fixture_text(EXPECTED)))
    if count != 100:
        errors.append(f'{reader}: expected Arabic sentence appears {count}/100 times (optional marks ignored)')
    for i in range(100):
        marker = f'L{i:03d}'
        if text.count(marker) != 1:
            errors.append(f'{reader}: {marker} appears {text.count(marker)} times')
    if 'HIDDENHOMEWORK' in text:
        errors.append(f'{reader}: hidden homework included')
    last_count = text.count('LASTTOPIC')
    if last_count != (1 if name == 'full' else 0):
        errors.append(f'{reader}: LASTTOPIC appears {last_count} times')
    return errors


def inspect(root, name):
    import pymupdf as fitz
    import pypdfium2

    path = root / f'{name}.pdf'
    errors = []
    poppler = shutil.which('pdftotext')
    if not poppler:
        raise RuntimeError('pdftotext (Poppler) is required')
    poppler_result = subprocess.run([poppler, str(path), '-'], check=True,
                                    capture_output=True, text=True)
    texts = {'mupdf': [], 'pdfium': [], 'poppler': [poppler_result.stdout]}
    queries = {'original': EXPECTED, 'without_optional_marks': without_optional_arabic_marks(EXPECTED)}
    searches = {reader: {kind: False for kind in queries} for reader in ('mupdf', 'pdfium')}
    with fitz.open(path) as doc:
        pdfium = pypdfium2.PdfDocument(str(path))
        try:
            if len(doc) < (3 if name == 'single' else 5):
                errors.append(f'too few pages: {len(doc)}')
            if len(doc) != len(pdfium):
                errors.append('MuPDF and PDFium disagree on page count')
            for index in sorted({0, 1, len(doc) - 1}):
                if 0 <= index < len(doc):
                    doc[index].get_pixmap(matrix=fitz.Matrix(1.5, 1.5), alpha=False).save(
                        root / f'{name}-page-{index + 1}.png')
            for index, page in enumerate(doc):
                texts['mupdf'].append(page.get_text())
                for kind, query in queries.items():
                    searches['mupdf'][kind] |= bool(page.search_for(query))
                if abs(page.rect.width - 595.28) >= 1 or abs(page.rect.height - 841.89) >= 1:
                    errors.append(f'page {index + 1}: not A4')
                if page.get_images():
                    errors.append(f'page {index + 1}: raster image present')
                if any(not visible_text_trace(trace) for trace in page.get_texttrace()):
                    errors.append(f'page {index + 1}: invisible or transparent text present')
                fonts = page.get_fonts(full=True)
                if not fonts:
                    errors.append(f'page {index + 1}: no PDF font')
                for font in fonts:
                    xref = font[0]
                    if not re.search(r'/ToUnicode\s+\d+\s+\d+\s+R', doc.xref_object(xref)):
                        errors.append(f'page {index + 1}: font {xref} lacks ToUnicode')
                    try:
                        embedded = doc.extract_font(xref)[3]
                    except (ValueError, RuntimeError):
                        embedded = b''
                    if not embedded:
                        errors.append(f'page {index + 1}: font {xref} not embedded')
                if index < len(pdfium):
                    pdfium_page = pdfium[index]
                    textpage = pdfium_page.get_textpage()
                    try:
                        texts['pdfium'].append(textpage.get_text_bounded())
                        for kind, query in queries.items():
                            search = textpage.search(query, match_case=True)
                            try:
                                searches['pdfium'][kind] |= search.get_next() is not None
                            finally:
                                search.close()
                    finally:
                        textpage.close()
                        pdfium_page.close()
        finally:
            pdfium.close()
    for reader, pages in texts.items():
        raw_text = '\n'.join(pages)
        errors.extend(text_errors(reader, raw_text, name))
        # Preserve raw extraction for diagnostics without disguising errors.
        (root / f'{name}-{reader}.txt').write_text(raw_text, encoding='utf-8')
    for reader, found in searches.items():
        print(f'{name}: {reader} native searches {found}')
        if not any(found.values()):
            errors.append(f'{reader}: native search failed')
    if errors:
        print(f'{name}: FAIL\n  ' + '\n  '.join(errors))
    else:
        print(f'{name}: PASS')
    return not errors


def main():
    root = Path(sys.argv[1])
    results = [inspect(root, name) for name in ('single', 'full')]
    return 0 if all(results) else 1


if __name__ == '__main__':
    raise SystemExit(main())
