import json
import tempfile
import unittest
from pathlib import Path

from summarize_pdf_benchmark import summarize


class BenchmarkSummaryTest(unittest.TestCase):
    def test_requires_all_independent_samples_and_reports_medians(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            for engine in ('raster', 'vector'):
                for i in range(1, 4):
                    (root / f'{engine}-{i}.json').write_text(json.dumps({
                        'engine': engine, 'iteration': str(i), 'bytes': i * 100,
                        'elapsed_ms': i * 10, 'process_max_rss_bytes': i * 1000,
                    }))
            result = summarize(root)
            self.assertEqual(result['raster']['median_elapsed_ms'], 20)
            self.assertEqual(result['vector']['median_max_rss_bytes'], 2000)
            (root / 'vector-3.json').unlink()
            with self.assertRaises(FileNotFoundError):
                summarize(root)


if __name__ == '__main__':
    unittest.main()
