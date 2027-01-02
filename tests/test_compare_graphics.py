"""Regression checks for the comparison and median reports."""
import unittest

from compare_graphics import aggregate, compare


def sample(fps=100, gpu_ms=3, **settings):
    return dict(schema=2, results={"rear": {"frames": 10, "fps": fps,
                                             "mean_gpu_render_ms": gpu_ms}}, **settings)


class Reports(unittest.TestCase):
    def test_missing_timing_and_outlier(self):
        result = aggregate([sample(100), sample(120, None), sample(20)])
        self.assertEqual(result["results"]["rear"]["fps"], 100)
        self.assertIsNone(result["results"]["rear"]["mean_gpu_render_ms"])

    def test_incompatible_config(self):
        with self.assertRaisesRegex(SystemExit, "renderer"):
            list(compare(sample(renderer="a"), sample(renderer="b")))
        with self.assertRaisesRegex(SystemExit, "stages"):
            list(compare(sample(), {"results": {"front": {}}}))

    def test_occlusion_comparison(self):
        base = sample(100, None, occlusion=False)
        candidate = sample(110, 3, occlusion=True)
        report = "\n".join(compare(base, candidate))
        self.assertIn("+10.0%", report)
        self.assertIn("n/a", report)
        with self.assertRaisesRegex(SystemExit, "Mixed occlusion"):
            aggregate([base, candidate])


if __name__ == "__main__":
    unittest.main()
