#!/usr/bin/env python3
"""Inspect Flutter-generated PDF fixtures with an independent PDF renderer."""
import sys
from pathlib import Path

import pymupdf as fitz

root = Path(sys.argv[1])
for name in ('single', 'full'):
    with fitz.open(root / f'{name}.pdf') as doc:
        assert len(doc) >= (3 if name == 'single' else 5), (name, len(doc))
        for index in sorted({0, 1, len(doc) - 1}):
            doc[index].get_pixmap(matrix=fitz.Matrix(1.5, 1.5), alpha=False).save(
                root / f'{name}-page-{index + 1}.png'
            )
        pages = [page.get_text() for page in doc]
        text = '\n'.join(pages)
        for i in range(100):
            marker = f'L{i:03d}'
            assert text.count(marker) == 1, (name, marker, text.count(marker), repr(text[:1200]))
        assert 'HIDDENHOMEWORK' not in text
        if name == 'full':
            assert text.count('LASTTOPIC') == 1
        else:
            assert 'LASTTOPIC' not in text
        # Marks alone are insufficient: extraction must preserve logical
        # Arabic and its combining marks for copy and search as well.
        expected_arabic = 'أَقْسَامُ الكَلام إِيمانٌ مُؤَكَّدٌ بِيئَةٌ وآيَةٌ.'
        assert text.count(expected_arabic) == 100, (
            name, 'Arabic text order or marks differ from the original',
            text.count(expected_arabic), repr(text[:1200]),
        )
        for page in doc:
            assert abs(page.rect.width - 595.28) < 1
            assert abs(page.rect.height - 841.89) < 1
            assert not page.get_images(), (name, page.number, 'raster image present')
            assert all(trace.get('type') != 3 and trace.get('opacity', 1) > 0
                       for trace in page.get_texttrace()), (
                name, page.number, 'invisible or transparent text present',
            )
        print(f'{name}: {len(doc)} pages, {len(text)} extracted characters')
