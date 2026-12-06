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


SAVED = '''AdventureGuideClassic_Account = {
\t["Other"] = { 1, 2 },
\t["PortraitShots"] = {
\t\t{
\t\t\t["seq"] = 1,
\t\t\t["stamp"] = "120626_213001",
\t\t\t["encounterID"] = 1234,
\t\t\t["boss"] = "Tidemistress Ca'zass",
\t\t\t["instance"] = "Maw of \\"Souls\\"",
\t\t\t["display"] = 98765,
\t\t\t["backdrop"] = "magenta",
\t\t\t["ok"] = true,
\t\t}, -- [1]
\t\t{
\t\t\t["seq"] = 2,
\t\t\t["stamp"] = "120626_213004",
\t\t\t["encounterID"] = 1234,
\t\t\t["boss"] = "Tidemistress Ca'zass",
\t\t\t["instance"] = "Maw of \\"Souls\\"",
\t\t\t["display"] = 98765,
\t\t\t["backdrop"] = "green",
\t\t\t["ok"] = false,
\t\t}, -- [2]
\t},
}
'''


def record(seq, stamp, ok=True):
    return {"seq": seq, "stamp": stamp, "encounterID": 1, "boss": "B",
            "instance": "I", "display": 1,
            "backdrop": "magenta" if seq % 2 else "green", "ok": ok}


def shot(stamp):
    return "WoWScrnShot_%s.tga" % stamp


class ReadShotsTest(unittest.TestCase):
    def read(self, text, newline="\n"):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "AdventureGuideClassic.lua")
            with open(path, "w", newline="", encoding="utf-8") as fh:
                fh.write(text.replace("\n", newline))
            return mb.read_portrait_shots(path)

    def test_reads_portrait_shots(self):
        shots = self.read(SAVED)
        self.assertEqual(len(shots), 2)
        self.assertEqual(shots[0], {
            "seq": 1, "stamp": "120626_213001", "encounterID": 1234,
            "boss": "Tidemistress Ca'zass", "instance": 'Maw of "Souls"',
            "display": 98765, "backdrop": "magenta", "ok": True})
        self.assertIs(shots[1]["ok"], False)
        self.assertEqual(shots[1]["backdrop"], "green")

    def test_reads_windows_line_endings(self):
        self.assertEqual(self.read(SAVED, "\r\n"), self.read(SAVED))

    def test_truncated_file_exits_with_a_message(self):
        with self.assertRaises(SystemExit) as caught:
            self.read(SAVED[:SAVED.index('["display"]')])
        self.assertIn("AdventureGuideClassic.lua", str(caught.exception))

    def test_missing_table_is_empty(self):
        self.assertEqual(self.read('X = {\n\t["Other"] = { 1 },\n}\n'), [])


class PairShotsTest(unittest.TestCase):
    def test_stamp_from_filename(self):
        self.assertEqual(mb.screenshot_stamp("WoWScrnShot_120626_213001.tga"),
                         "120626_213001")
        self.assertIsNone(mb.screenshot_stamp("notes.txt"))

    def test_pairs_by_stamp_in_order(self):
        records = [record(1, "120626_213001"), record(2, "120626_213005"),
                   record(3, "120626_213010"), record(4, "120626_213014")]
        files = [shot("120626_213002"), shot("120626_213005"),
                 shot("120626_213011"), shot("120626_213015")]
        pairs = mb.pair_shots(records, files)
        self.assertEqual([(r["seq"], f) for r, f in pairs],
                         list(zip([1, 2, 3, 4], files)))

    def test_two_shots_in_one_second(self):
        records = [record(1, "120626_213001"), record(2, "120626_213001")]
        files = [shot("120626_213001") + ".b", shot("120626_213001")]
        pairs = mb.pair_shots(records, files)
        self.assertEqual([f for _, f in pairs], sorted(files))
        self.assertEqual([r["seq"] for r, _ in pairs], [1, 2])

    def test_old_records_and_files_outside_span_are_ignored(self):
        # A record from an earlier run has lost its screenshot, and a file from
        # an earlier day has lost its record; neither is part of this run.
        old = [record(1, "120426_100000"), record(2, "120426_100005")]
        new = [record(3, "120626_213001"), record(4, "120626_213005")]
        files = [shot("120526_213002"), shot("120526_213006"),
                 shot("120626_213001"), shot("120626_213006")]
        pairs = mb.pair_shots(old + new, files)
        self.assertEqual([(r["seq"], f) for r, f in pairs],
                         [(3, files[2]), (4, files[3])])

    def sessions(self):
        first = [record(1, "120526_213001"), record(2, "120526_213005")]
        second = [record(3, "120626_213001"), record(4, "120626_213005"),
                  record(5, "120626_213010")]
        files = [shot("120526_213001"), shot("120526_213005"),
                 shot("120526_230000"),          # unrelated, between sessions
                 shot("120626_213001"), shot("120626_213005"),
                 shot("120626_213010")]
        return first + second, files

    def test_each_session_is_checked_on_its_own(self):
        records, files = self.sessions()
        pairs = mb.pair_shots(records, files)
        self.assertEqual([r["seq"] for r, _ in pairs], [1, 2, 3, 4, 5])

    def test_gap_inside_second_session_refuses(self):
        records, files = self.sessions()
        files.remove(shot("120626_213005"))
        with self.assertRaises(mb.ShotMismatch) as caught:
            mb.pair_shots(records, files)
        self.assertEqual([r["seq"] for r in caught.exception.unmatched_records],
                         [4])

    def test_failed_shots_pair_with_nothing(self):
        records = [record(1, "120626_213001"),
                   record(2, "120626_213003", ok=False),
                   record(3, "120626_213005")]
        files = [shot("120626_213001"), shot("120626_213005")]
        pairs = mb.pair_shots(records, files)
        self.assertEqual([r["seq"] for r, _ in pairs], [1, 3])

    def test_gap_inside_span_refuses(self):
        records = [record(1, "120626_213001"), record(2, "120626_213005"),
                   record(3, "120626_213010")]
        files = [shot("120626_213001"), shot("120626_213010")]
        with self.assertRaises(mb.ShotMismatch) as caught:
            mb.pair_shots(records, files)
        self.assertEqual([r["seq"] for r in caught.exception.unmatched_records],
                         [2])
        self.assertEqual(caught.exception.unmatched_files, [])

    def test_stray_file_inside_span_refuses(self):
        records = [record(1, "120626_213001"), record(2, "120626_213010")]
        files = [shot("120626_213001"), shot("120626_213005"),
                 shot("120626_213010")]
        with self.assertRaises(mb.ShotMismatch) as caught:
            mb.pair_shots(records, files)
        self.assertEqual(caught.exception.unmatched_files,
                         [shot("120626_213005")])


def plate(backdrop, colour=(255, 128, 0), shift=0, size=64, glass=(0, 255, 255),
          halo=False):
    """A creature over `backdrop`: an opaque square beside a 50% cyan one.

    `shift` moves the creature sideways, as a model that was not quite frozen
    between the two shots would.
    """
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    draw = ImageDraw.Draw(layer)
    if halo:
        # about 10% opaque: faint enough for a keyer to clear on one plate
        draw.rectangle((6 + shift, 16, 57 + shift, 39), fill=(0, 255, 255, 26))
    draw.rectangle((10 + shift, 20, 25 + shift, 35), fill=colour + (255,))
    draw.rectangle((38 + shift, 20, 53 + shift, 35), fill=glass + (128,))
    return Image.alpha_composite(Image.new("RGBA", (size, size), backdrop + (255,)),
                                 layer)


class MatteTest(unittest.TestCase):
    def test_difference_matte_recovers_alpha(self):
        out = mb.difference_matte(plate(mb.MAGENTA), plate(mb.GREEN))
        self.assertEqual(out.size, (64, 64))
        self.assertGreaterEqual(out.getpixel((17, 27))[3], 250)
        self.assertTrue(120 <= out.getpixel((45, 27))[3] <= 135)
        self.assertLessEqual(out.getpixel((2, 2))[3], 5)
        r, g, b, _ = out.getpixel((45, 27))
        for got, want in zip((r, g, b), (0, 255, 255)):
            self.assertLessEqual(abs(got - want), 8)

    def test_plates_agree_and_disagree(self):
        self.assertTrue(mb.plates_agree(plate(mb.MAGENTA), plate(mb.GREEN)))
        self.assertFalse(mb.plates_agree(plate(mb.MAGENTA),
                                         plate(mb.GREEN, shift=3)))

    def test_faint_halo_does_not_make_plates_disagree(self):
        self.assertTrue(mb.plates_agree(plate(mb.MAGENTA, halo=True),
                                        plate(mb.GREEN, halo=True)))

    def test_matte_uses_green_when_magenta_ate_the_creature(self):
        # the creature is all but the backdrop's own colour, so keying magenta
        # clears it. (Exactly magenta and shifted is not a mismatch anything
        # can see: it matches an opaque magenta creature wherever it is.)
        near = (255, 40, 255)
        out, note = mb.matte(plate(mb.MAGENTA, near, glass=near),
                             plate(mb.GREEN, near, shift=3, glass=near))
        self.assertEqual(note, "green only")
        self.assertIsNotNone(out.split()[3].getbbox())

    def test_matte_of_two_empty_plates_says_so(self):
        out, note = mb.matte(Image.new("RGBA", (64, 64), mb.MAGENTA + (255,)),
                             Image.new("RGBA", (64, 64), mb.GREEN + (255,)))
        self.assertEqual(note, "no creature")
        self.assertIsNone(out.split()[3].getbbox())

    def test_matte_uses_both_plates_when_they_agree(self):
        out, note = mb.matte(plate(mb.MAGENTA), plate(mb.GREEN))
        self.assertEqual(note, "two plates")
        self.assertTrue(120 <= out.getpixel((45, 27))[3] <= 135)

    def test_matte_falls_back_when_plates_disagree(self):
        out, note = mb.matte(plate(mb.MAGENTA), plate(mb.GREEN, shift=3))
        self.assertEqual(note, "magenta only")
        self.assertGreaterEqual(out.getpixel((17, 27))[3], 250)
        purple = (190, 40, 230)
        _, note = mb.matte(plate(mb.MAGENTA, purple, glass=purple),
                           plate(mb.GREEN, purple, shift=3, glass=purple))
        self.assertEqual(note, "green only")

    def test_matte_with_one_plate(self):
        _, note = mb.matte(plate(mb.MAGENTA), None)
        self.assertEqual(note, "magenta only")
        _, note = mb.matte(None, plate(mb.GREEN))
        self.assertEqual(note, "green only")


FIGURE_HEAD_TOP = 200
FIGURE_CHIN = 350


def figure(dx=0, dy=0, spike=True, narrow=False):
    """A matted 800x1200 shot of a standing figure, as `matte` hands it on.

    Head, shoulders broad from the neck down as a WoW model's are, arms at the
    sides, two legs, and a 3-pixel spike above the head standing in for a horn,
    antenna or spear tip. `narrow` gives sloping shoulders that never get wide
    enough for the tighter targets. `dx`, `dy` move the figure, which is drawn
    clipped by the shot.
    """
    im = Image.new("RGBA", (800, 1200), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    skin, cloth = (200, 160, 120, 255), (120, 90, 60, 255)

    def box(x0, y0, x1, y1):
        return (x0 + dx, y0 + dy, x1 + dx, y1 + dy)

    if spike:
        draw.rectangle(box(399, 100, 401, 199), fill=skin)
    draw.ellipse(box(340, FIGURE_HEAD_TOP, 460, FIGURE_CHIN), fill=skin)
    draw.rectangle(box(380, 340, 420, 370), fill=skin)
    neck, chest = ((330, 470), (240, 560)) if narrow else ((250, 550), (200, 600))
    draw.polygon([(neck[0] + dx, 360 + dy), (neck[1] + dx, 360 + dy),
                  (chest[1] + dx, 480 + dy), (chest[0] + dx, 480 + dy)], fill=cloth)
    draw.rectangle(box(chest[0], 480, chest[1] - 1, 750), fill=cloth)
    draw.rectangle(box(280, 750, 379, 1150), fill=cloth)
    draw.rectangle(box(420, 750, 519, 1150), fill=cloth)
    return im


class CandidatesTest(unittest.TestCase):
    def test_head_top_ignores_thin_spike(self):
        top = mb.head_top(figure().getchannel("A"), 8)
        self.assertGreaterEqual(top, FIGURE_HEAD_TOP)
        self.assertLessEqual(top, FIGURE_HEAD_TOP + 2)

    def test_medium_candidate_meets_standard(self):
        medium = mb.candidates(figure())["medium"]
        self.assertEqual(mb.against_standard(mb.measure(medium)), [])

    def test_variants_are_ordered(self):
        got = mb.candidates(figure())
        self.assertEqual(sorted(got), sorted(mb.VARIANTS))
        widths = [mb.measure(got[v])["width"] for v in ("tight", "medium", "loose")]
        self.assertGreater(widths[0], widths[1])
        self.assertGreater(widths[1], widths[2])

    def test_every_variant_is_cut_below_the_chin(self):
        # a head fills a tight frame as wide as shoulders do, so a width
        # search that reaches the head finds a crop across the face
        for narrow in (False, True):
            alpha = figure(narrow=narrow).getchannel("A")
            for variant in mb.VARIANTS:
                self.assertGreater(mb.bust_crop(alpha, variant)[3], FIGURE_CHIN,
                                   (variant, narrow))

    def test_crop_past_the_shot_is_transparent(self):
        shot = figure(dx=-320)
        crop = mb.bust_crop(shot.getchannel("A"), "medium")
        self.assertLess(crop[0], 0)
        out = mb.render_candidate(shot, crop)
        self.assertEqual(out.size, (mb.WIDTH, mb.HEIGHT))
        # the padding is clear, not a colour: only the shadow's faint edge
        # may reach the left column
        self.assertLess(max(out.getpixel((0, y))[3] for y in range(mb.HEIGHT)), 32)
        self.assertGreater(out.getchannel("A").getbbox()[0], 0)

    def test_empty_plate_gives_no_candidates(self):
        self.assertEqual(mb.candidates(Image.new("RGBA", (800, 1200), (0, 0, 0, 0))), {})

    def test_touching_edge_is_flagged(self):
        self.assertTrue(mb.touches_edge(figure(dy=-FIGURE_HEAD_TOP, spike=False)
                                        .getchannel("A")))
        self.assertFalse(mb.touches_edge(figure().getchannel("A")))


if __name__ == "__main__":
    unittest.main()
