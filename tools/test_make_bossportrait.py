"""Tests for make_bossportrait.py's check against the portrait standard.

    python -m unittest tools/test_make_bossportrait.py

Needs Pillow, as the tool does. The portraits here are drawn in memory, so the
tests say exactly which shape each rule is meant to catch.
"""
import os
import sys
import tempfile
import unittest

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import make_bossportrait as mb  # noqa: E402


def portrait(box, ellipse_top=True):
    """A 128x64 cut-out filling `box` (x0, y0, x1, y1, exclusive), head rounded."""
    im = Image.new("RGBA", (mb.WIDTH, mb.HEIGHT), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    x0, y0, x1, y1 = box
    if ellipse_top:
        # shoulders: the lower part of the box, full width
        draw.rectangle((x0, y0 + 16, x1 - 1, y1 - 1), fill=(120, 90, 60, 255))
        # head: a round shape centred above them, so the top row is short
        cx = (x0 + x1) // 2
        draw.ellipse((cx - 12, y0, cx + 12, y0 + 30), fill=(200, 160, 120, 255))
    else:
        draw.rectangle((x0, y0, x1 - 1, y1 - 1), fill=(120, 90, 60, 255))
    return im


def failed_rules(im):
    return [rule for rule, _ in mb.against_standard(mb.measure(im))]


class MeasureTest(unittest.TestCase):
    def test_measures_the_solid_silhouette(self):
        m = mb.measure(portrait((20, 6, 100, 64)))
        self.assertEqual(m["top"], 6)
        self.assertEqual(m["bottom"], 64)
        self.assertEqual(m["left"], 20)
        self.assertEqual(m["width"], 80)
        self.assertEqual(m["centre_x"], 60.0)

    def test_ignores_faint_pixels(self):
        im = portrait((20, 6, 100, 64))
        im.putpixel((2, 2), (0, 0, 0, 100))   # a wisp of shadow, alpha <= 128
        self.assertEqual(mb.measure(im)["left"], 20)

    def test_coverage_is_of_the_whole_canvas(self):
        m = mb.measure(portrait((0, 0, 64, 64), ellipse_top=False))
        self.assertAlmostEqual(m["coverage"], 50.0)

    def test_top_run_is_the_longest_straight_stretch_of_the_top_row(self):
        m = mb.measure(portrait((10, 20, 100, 64), ellipse_top=False))
        self.assertEqual(m["top_run"], 90)

    def test_top_run_is_not_counted_when_the_model_leaves_the_canvas(self):
        # Running off the top edge is the template's own framing, not a cut.
        m = mb.measure(portrait((10, 0, 100, 64), ellipse_top=False))
        self.assertEqual(m["top_run"], 0)


class StandardTest(unittest.TestCase):
    def test_a_bust_framed_like_the_template_passes(self):
        self.assertEqual(failed_rules(portrait((14, 6, 104, 64))), [])

    def test_a_small_waist_up_figure_fails_width_and_margin(self):
        # Atrexis, Lyn and Shade: about 54 wide, starting at x 33.
        failed = failed_rules(portrait((33, 10, 87, 64)))
        self.assertIn("width", failed)
        self.assertIn("left margin", failed)

    def test_a_model_sitting_low_fails_top(self):
        self.assertIn("top", failed_rules(portrait((10, 24, 110, 64))))

    def test_a_model_floating_above_the_bottom_edge_fails(self):
        self.assertIn("bottom", failed_rules(portrait((14, 6, 104, 61))))

    def test_a_bottom_up_to_two_short_of_the_edge_passes(self):
        # Portraits cut from retail art often stop a pixel or two short.
        self.assertNotIn("bottom", failed_rules(portrait((14, 6, 104, 62))))
        self.assertNotIn("bottom", failed_rules(portrait((14, 6, 104, 63))))

    def test_off_centre_fails(self):
        self.assertIn("centre", failed_rules(portrait((0, 6, 60, 64))))
        self.assertIn("centre", failed_rules(portrait((60, 6, 128, 64))))

    def test_a_flat_cut_across_the_top_only_warns(self):
        # Arms or a throne back measure the same as a cut, so it is not a failure.
        m = mb.measure(portrait((14, 12, 104, 64), ellipse_top=False))
        self.assertNotIn("flat top", [rule for rule, _ in mb.against_standard(m)])
        self.assertIn("flat top", [rule for rule, _ in mb.standard_warnings(m)])

    def test_a_round_head_raises_no_warning(self):
        m = mb.measure(portrait((14, 6, 104, 64)))
        self.assertEqual(mb.standard_warnings(m), [])

    def test_too_little_creature_fails_coverage(self):
        im = Image.new("RGBA", (mb.WIDTH, mb.HEIGHT), (0, 0, 0, 0))
        ImageDraw.Draw(im).rectangle((20, 6, 100, 8), fill=(255, 255, 255, 255))
        ImageDraw.Draw(im).rectangle((20, 6, 21, 63), fill=(255, 255, 255, 255))
        ImageDraw.Draw(im).rectangle((99, 6, 100, 63), fill=(255, 255, 255, 255))
        self.assertIn("coverage", failed_rules(im))

    def test_wrong_canvas_size_fails(self):
        im = Image.new("RGBA", (256, 128), (0, 0, 0, 255))
        self.assertIn("size", failed_rules(im))

    def test_failure_names_the_value_and_the_range(self):
        failures = mb.against_standard(mb.measure(portrait((33, 10, 87, 64))))
        message = dict(failures)["width"]
        self.assertIn("54", message)
        self.assertIn("58", message)


class CheckTest(unittest.TestCase):
    def write(self, im):
        handle, path = tempfile.mkstemp(suffix=".png")
        os.close(handle)
        im.save(path)
        self.addCleanup(os.remove, path)
        return path

    def test_check_reports_failures(self):
        lines, failures = mb.check(self.write(portrait((33, 10, 87, 64))), None)
        self.assertTrue(failures)
        self.assertTrue(any("[fail]" in line for line in lines))

    def test_check_passes_a_good_portrait(self):
        lines, failures = mb.check(self.write(portrait((14, 6, 104, 64))), None)
        self.assertEqual(failures, [])

    def test_check_still_counts_leftover_backdrop(self):
        im = portrait((14, 6, 104, 64))
        ImageDraw.Draw(im).rectangle((40, 40, 50, 50), fill=(242, 0, 242, 255))
        lines, _ = mb.check(self.write(im), (242, 0, 242))
        self.assertTrue(any("match the backdrop" in line for line in lines))

    def test_check_prints_a_flat_top_as_a_warning_not_a_failure(self):
        im = portrait((14, 12, 104, 64), ellipse_top=False)
        lines, failures = mb.check(self.write(im), None)
        self.assertEqual(failures, [])
        self.assertTrue(any(line.startswith("  [warn] flat top") for line in lines))
        self.assertFalse(any("[fail]" in line for line in lines))

    def test_empty_portrait_fails(self):
        im = Image.new("RGBA", (mb.WIDTH, mb.HEIGHT), (0, 0, 0, 0))
        lines, failures = mb.check(self.write(im), None)
        self.assertTrue(failures)


if __name__ == "__main__":
    unittest.main()
