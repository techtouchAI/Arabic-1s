#!/usr/bin/env python3
"""Record pixel differences for the actual editor and its PDF; not acceptance."""
import json
import sys
from pathlib import Path
from PIL import Image, ImageChops, ImageStat


def main(root):
    with Image.open(root / 'editor-short.png') as source, Image.open(root / 'raster-short-page-1.png') as pdf:
        editor, exported = source.convert('RGB'), pdf.convert('RGB')
        # Compare the shared top-left page region without rescaling. The editor
        # can grow beyond A4, so its size is explicitly included in the report.
        width, height = min(editor.width, exported.width), min(editor.height, exported.height)
        bounds = (0, 0, width, height)
        difference = ImageChops.difference(editor.crop(bounds), exported.crop(bounds))
        mean = sum(ImageStat.Stat(difference).mean) / 3
        report = {'editor_size_px': list(editor.size), 'pdf_page_size_px': list(exported.size),
                  'compared_region_px': [width, height], 'mean_rgb_difference': round(mean, 4),
                  'visual_acceptance': 'not assessed'}
    (root / 'editor-export-comparison.json').write_text(json.dumps(report, indent=2), encoding='utf8')
    print('::notice title=EDITOR_EXPORT_COMPARISON::' + json.dumps(report, separators=(',', ':')))


if __name__ == '__main__':
    main(Path(sys.argv[1]))
