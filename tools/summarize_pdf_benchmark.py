#!/usr/bin/env python3
"""Summarize isolated-process measurements; not a performance acceptance gate."""
import json
import statistics
import sys
from pathlib import Path


def summarize(root, iterations=3):
    result = {}
    for engine in ('raster', 'vector'):
        samples = []
        for i in range(1, iterations + 1):
            sample = json.loads((root / f'{engine}-{i}.json').read_text())
            if sample['engine'] != engine or str(sample['iteration']) != str(i):
                raise ValueError(f'incorrect benchmark identity: {engine}-{i}')
            if any(not isinstance(sample[k], int) or sample[k] <= 0
                   for k in ('bytes', 'elapsed_ms', 'process_max_rss_bytes')):
                raise ValueError(f'invalid measurement: {engine}-{i}')
            samples.append(sample)
        result[engine] = {
            'samples': samples,
            'median_elapsed_ms': statistics.median(s['elapsed_ms'] for s in samples),
            'median_max_rss_bytes': statistics.median(s['process_max_rss_bytes'] for s in samples),
            'sizes_bytes': [s['bytes'] for s in samples],
        }
    return result


def main():
    root = Path(sys.argv[1])
    summary = summarize(root)
    (root / 'benchmark-summary.json').write_text(json.dumps(summary, indent=2), encoding='utf8')
    print('::notice title=PDF_BENCHMARK::' + json.dumps(summary, separators=(',', ':')))


if __name__ == '__main__':
    main()
