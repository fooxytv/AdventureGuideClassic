"""Tests for make_bossportrait.py's check against the portrait standard.

    python -m unittest tools/test_make_bossportrait.py

Needs Pillow, as the tool does. The portraits here are drawn in memory, so the
tests say exactly which shape each rule is meant to catch.
"""
import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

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

    def test_a_creature_under_the_boss_name_fails(self):
        # Cinder, Vitrix, Snowtalon and Bolt: a raptor's head filling the
        # right-hand end of the canvas, 22-57% of the strip the name is drawn
        # over. Otherwise within the standard: centred, wide, crown high.
        im = portrait((0, 6, 128, 64))
        self.assertGreater(mb.measure(im)["under_name"], 50)
        self.assertEqual(failed_rules(im), ["name"])

    def test_a_horn_or_an_elbow_under_the_boss_name_passes(self):
        # The template runs under the name too, but with little: Solistrasza's
        # wing is 9% of the strip, Plunder's fist 10%.
        im = portrait((0, 6, 104, 64))
        ImageDraw.Draw(im).rectangle((104, 40, 127, 45), fill=(120, 90, 60, 255))
        self.assertAlmostEqual(mb.measure(im)["under_name"], 100 * 6 / 64.0)
        self.assertEqual(failed_rules(im), [])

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

    def main_check(self, im, pick=None, extra=()):
        """(exit code, output) of `check` on `im` saved as UIEJBossOverseerWrex.png,
        with `pick` (fields over a matching record) in the picks file."""
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        path = os.path.join(tmp.name, "UIEJBossOverseerWrex.png")
        im.save(path)
        picks_path = os.path.join(tmp.name, "portrait_picks.json")
        if pick is not None:
            entry = {"key": "OverseerWrex", "encounterID": 3403,
                     "boss": "Overseer Wrex", "variant": "medium", "forced": False,
                     "on_head": False, "sha256": mb.file_sha256(path)}
            entry.update(pick)
            with open(picks_path, "w", encoding="utf-8") as fh:
                json.dump({"picks": [entry]}, fh)
        argv = ["make_bossportrait.py", "check", path] + list(extra)
        out = io.StringIO()
        code = 0
        with mock.patch.object(sys, "argv", argv), \
                mock.patch.object(mb, "PICKS_PATH", picks_path), \
                mock.patch("sys.stdout", out):
            try:
                mb.main()
            except SystemExit as err:
                code = err.code
        return code, out.getvalue()

    def test_a_forced_pick_is_accepted(self):
        narrow = portrait((33, 10, 87, 64))
        code, out = self.main_check(narrow, {"forced": True})
        self.assertFalse(code, out)
        self.assertIn("accepted (forced)", out)

    def test_a_head_framed_pick_is_accepted_on_width_and_margin_only(self):
        narrow = portrait((33, 10, 87, 64))
        self.assertEqual(sorted(failed_rules(narrow)), ["left margin", "width"])
        code, out = self.main_check(narrow, {"on_head": True})
        self.assertFalse(code, out)
        self.assertIn("accepted (head-framed)", out)
        low = portrait((14, 30, 104, 64))
        self.assertIn("top", failed_rules(low))
        code, out = self.main_check(low, {"on_head": True})
        self.assertEqual(code, 1, out)

    def test_an_unrecorded_or_changed_portrait_still_fails(self):
        narrow = portrait((33, 10, 87, 64))
        self.assertEqual(self.main_check(narrow)[0], 1)
        self.assertEqual(self.main_check(narrow, {"forced": True, "sha256": "0" * 64})[0], 1)
        self.assertEqual(self.main_check(narrow, {"forced": True, "key": "Other"})[0], 1)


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

    def test_a_timed_out_shot_claims_its_late_file(self):
        # The studio gave up waiting for plate 3 and stopped the run, then the
        # client wrote it anyway. That file is the failed shot's, not a stray
        # taken by hand, and is discarded rather than aborting the run.
        records = [record(1, "120626_213001"), record(2, "120626_213004"),
                   record(3, "120626_213005", ok=False)]
        files = [shot("120626_213001"), shot("120626_213004"),
                 shot("120626_213006")]
        pairs = mb.pair_shots(records, files)
        self.assertEqual([(r["seq"], f) for r, f in pairs],
                         [(1, files[0]), (2, files[1])])

    def test_a_timed_out_shot_inside_a_span_claims_its_late_file(self):
        records = [record(1, "120626_213001"),
                   record(2, "120626_213003", ok=False),
                   record(3, "120626_213010")]
        files = [shot("120626_213001"), shot("120626_213004"),
                 shot("120626_213010")]
        pairs = mb.pair_shots(records, files)
        self.assertEqual([(r["seq"], f) for r, f in pairs],
                         [(1, files[0]), (3, files[2])])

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


def tinted(im):
    """`im` through the colour grade the Hall of Thanes shots came back with.

    Fitted from the same boss shot with and without it (Dec 7, 11:10 and
    11:16): desaturated, blacks lifted to (45, 38, 25), magenta to (138, 86,
    146) and green to (118, 146, 89). It covers the creature as well as the
    backdrop, so the plates still differ by (1-a) times the backdrop gap.
    """
    return im.convert("RGB").convert("RGB", (0.409, 0.290, -0.045, 44.5,
                                             0.266, 0.425, -0.075, 38.0,
                                             0.126, 0.251, 0.351, 24.9))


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

    def test_difference_matte_reads_the_backdrops_from_the_plates(self):
        # The studio's backdrops are 242, not 255. Assuming 255 reads the gap
        # as wider than it is, so bare backdrop came out about 22% opaque.
        magenta, green = (242, 0, 242), (0, 242, 0)
        out = mb.difference_matte(plate(magenta), plate(green))
        floor = round(mb.ALPHA_FLOOR * 255) + 1
        for corner in ((0, 0), (63, 0), (0, 63), (63, 63), (30, 50)):
            self.assertLessEqual(out.getpixel(corner)[3], floor)
        self.assertGreaterEqual(out.getpixel((17, 27))[3], 250)
        self.assertTrue(120 <= out.getpixel((45, 27))[3] <= 135)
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

    def test_tinted_plates_agree_and_matte_from_both(self):
        # Hall of Thanes: a full-screen colour grade put the backdrops at
        # (138, 86, 146) and (119, 146, 88), out of reach of keys taken to be
        # MAGENTA and GREEN, so the whole frame read as creature, the plates
        # as disagreeing, and the magenta keyer kept everything.
        on_magenta, on_green = tinted(plate(mb.MAGENTA)), tinted(plate(mb.GREEN))
        self.assertTrue(mb.plates_agree(on_magenta, on_green))
        self.assertFalse(mb.plates_agree(on_magenta, tinted(plate(mb.GREEN, shift=3))))
        out, note = mb.matte(on_magenta, on_green)
        self.assertTrue(note.startswith("two plates"))
        self.assertLessEqual(out.getpixel((2, 2))[3], round(mb.ALPHA_FLOOR * 255) + 1)
        self.assertGreaterEqual(out.getpixel((17, 27))[3], 250)
        self.assertTrue(120 <= out.getpixel((45, 27))[3] <= 135)

    def test_tinted_plate_keyed_alone_clears_its_backdrop(self):
        out, note = mb.matte(tinted(plate(mb.MAGENTA)),
                             tinted(plate(mb.GREEN, shift=3)))
        self.assertTrue(note.startswith("magenta only"))
        self.assertEqual(out.getpixel((2, 2))[3], 0)
        self.assertGreaterEqual(out.getpixel((17, 27))[3], 250)

    def test_a_tinted_backdrop_is_reported(self):
        # The matte holds under the grade, but the creature's colours are
        # graded too, so the sheet has to say the shots want retaking.
        _, note = mb.matte(tinted(plate(mb.MAGENTA)), tinted(plate(mb.GREEN)))
        self.assertIn("backdrop tinted", note)
        _, note = mb.matte(plate((242, 0, 242)), plate((0, 242, 0)))
        self.assertEqual(note, "two plates")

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


SLIM_HEAD_TOP = 940
SLIM_CHIN = 980


def slim_figure(spike=False):
    """A slim humanoid at the scale of a real 3840x2160 shot, as `matte` hands it on.

    Measured on Katerina the Cleaner: about 350 pixels tall, a head about 30
    across, shoulders about 110. `spike` adds a 6-pixel spear tip standing 40
    above the head.
    """
    im = Image.new("RGBA", (3840, 2160), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    skin, cloth = (200, 160, 120, 255), (120, 90, 60, 255)
    if spike:
        draw.rectangle((1917, SLIM_HEAD_TOP - 40, 1922, SLIM_HEAD_TOP + 5), fill=skin)
    draw.ellipse((1905, SLIM_HEAD_TOP, 1935, SLIM_CHIN), fill=skin)
    draw.rectangle((1912, SLIM_CHIN - 2, 1928, SLIM_CHIN + 8), fill=skin)
    draw.polygon([(1895, SLIM_CHIN + 8), (1945, SLIM_CHIN + 8),
                  (1975, SLIM_CHIN + 30), (1865, SLIM_CHIN + 30)], fill=cloth)
    draw.rectangle((1865, SLIM_CHIN + 30, 1974, SLIM_CHIN + 150), fill=cloth)
    draw.rectangle((1885, SLIM_CHIN + 150, 1915, SLIM_HEAD_TOP + 350), fill=cloth)
    draw.rectangle((1925, SLIM_CHIN + 150, 1955, SLIM_HEAD_TOP + 350), fill=cloth)
    return im


BUST_HEAD_TOP = 900
BUST_CHIN = 947
BUST_FEET = 1246
BUST_WAIST = 1060


def bust_figure(shoulders=96):
    """A slim standing humanoid at 4K, proportioned like the real shots.

    Measured on Katerina the Cleaner, Overseer Wrex and The Questioner: about
    346 tall from the crown, crown to chin 0.13-0.15 of that (47 here), the
    waist about a third of the way down. `shoulders` is the chest's width; 96
    is Katerina's without her arms, narrower than any layer of the template
    once framed head and shoulders.
    """
    im = Image.new("RGBA", (3840, 2160), (0, 0, 0, 0))
    draw = ImageDraw.Draw(im)
    skin, cloth = (200, 160, 120, 255), (120, 90, 60, 255)
    half = shoulders // 2
    draw.ellipse((1903, BUST_HEAD_TOP, 1937, BUST_CHIN), fill=skin)
    draw.rectangle((1912, BUST_CHIN - 4, 1928, BUST_CHIN + 8), fill=skin)
    draw.polygon([(1900, BUST_CHIN + 8), (1940, BUST_CHIN + 8),
                  (1920 + half, BUST_CHIN + 25), (1920 - half, BUST_CHIN + 25)], fill=cloth)
    draw.rectangle((1920 - half, BUST_CHIN + 25, 1920 + half - 1, BUST_WAIST), fill=cloth)
    draw.rectangle((1890, BUST_WAIST, 1915, BUST_FEET - 1), fill=cloth)
    draw.rectangle((1925, BUST_WAIST, 1950, BUST_FEET - 1), fill=cloth)
    return im


def head_rows(crop, top=BUST_HEAD_TOP, chin=BUST_CHIN):
    """Rows of the 64 the head takes, crown to chin, in the portrait `crop` frames."""
    return (chin - top) * mb.HEIGHT / float(crop[3] - crop[1])


FIGURE_SLICE = 260


def sliced_figure(narrow=False):
    """figure() with its head sliced flat, as the studio's model frame cuts a
    creature too big for it -- well inside the shot, so the shot's edge says
    nothing."""
    im = figure(spike=False, narrow=narrow)
    ImageDraw.Draw(im).rectangle((0, 0, im.width - 1, FIGURE_SLICE - 1), fill=(0, 0, 0, 0))
    return im


def shape(size, draw_it):
    """A matted shot of `size` with whatever `draw_it(draw, colour)` draws."""
    im = Image.new("RGBA", size, (0, 0, 0, 0))
    draw_it(ImageDraw.Draw(im), (90, 60, 40, 255))
    return im


def robe():
    """A robed caster: a round head over a robe that widens to the hem."""
    def draw_it(draw, c):
        draw.ellipse((540, 200, 660, 350), fill=c)
        draw.polygon([(500, 340), (700, 340), (1100, 1150), (100, 1150)], fill=c)
    return shape((1200, 1200), draw_it)


def serpent():
    """A serpent reared up: a head on a long body no wider than itself."""
    def draw_it(draw, c):
        draw.ellipse((330, 200, 470, 330), fill=c)
        draw.rectangle((360, 320, 439, 1150), fill=c)
    return shape((800, 1200), draw_it)


def spider():
    """A spider: a small body, legs arching above it and spreading wide."""
    def draw_it(draw, c):
        draw.ellipse((700, 500, 1000, 700), fill=c)
        for knee, foot in (((550, 250), (150, 950)), ((620, 300), (300, 950)),
                           ((1050, 250), (1450, 950)), ((980, 300), (1300, 950))):
            draw.line([(850, 600), knee, foot], fill=c, width=24)
    return shape((1600, 1000), draw_it)


def beast():
    """A four-legged beast side on, head raised at the front, tail behind."""
    def draw_it(draw, c):
        draw.ellipse((300, 400, 1300, 800), fill=c)
        draw.polygon([(1200, 460), (1400, 250), (1500, 280), (1350, 600)], fill=c)
        draw.ellipse((1420, 200, 1600, 330), fill=c)
        for x in (360, 500, 1050, 1180):
            draw.rectangle((x, 700, x + 70, 1150), fill=c)
        draw.polygon([(300, 500), (100, 700), (120, 720), (320, 550)], fill=c)
    return shape((1700, 1200), draw_it)


RAPTOR_HEAD = (1100, 1400)    # the head's columns
RAPTOR_BODY = (880, 1400)     # everything but the tail
RAPTOR_TAIL_TIP = 300


def raptor(mirrored=False):
    """A raptor side on, at twice the size of a 3840x2160 shot of one: the head
    at the right-hand end over an upright neck and chest, two legs, and a thin
    tail trailing level behind it for half the creature's length. `mirrored`
    faces it left."""
    def draw_it(draw, c):
        draw.ellipse((RAPTOR_HEAD[0], 200, RAPTOR_HEAD[1], 400), fill=c)
        draw.polygon([(1080, 330), (1250, 380), (1200, 800), (900, 800),
                      (RAPTOR_BODY[0], 450)], fill=c)
        draw.rectangle((900, 800, 1000, 1150), fill=c)
        draw.rectangle((1100, 800, 1180, 1150), fill=c)
        draw.polygon([(900, 450), (900, 530), (RAPTOR_TAIL_TIP, 500),
                      (RAPTOR_TAIL_TIP, 480)], fill=c)
    shot = shape((1700, 1200), draw_it)
    return shot.transpose(Image.FLIP_LEFT_RIGHT) if mirrored else shot


class CandidatesTest(unittest.TestCase):
    def assertThreeDistinctBusts(self, shot):
        alpha = shot.getchannel("A")
        crops = [mb.bust_crop(alpha, v) for v in ("tight", "medium", "loose")]
        heights = [y1 - y0 for _, y0, _, y1 in crops]
        self.assertLess(heights[0], heights[1], crops)
        self.assertLess(heights[1], heights[2], crops)

    def test_robe_and_serpent_give_three_distinct_busts(self):
        # each widens downwards or never widens, so no width target is met
        # before the floor, and every variant used to fall to the same crop
        self.assertThreeDistinctBusts(robe())
        self.assertThreeDistinctBusts(serpent())

    def test_robe_medium_meets_standard(self):
        medium = mb.candidates(robe())["medium"]
        self.assertEqual(mb.against_standard(mb.measure(medium)), [])

    def test_spider_gives_three_distinct_busts(self):
        # its legs are wider than every crop, so every target is met at once
        self.assertThreeDistinctBusts(spider())

    def test_spider_loose_is_the_whole_creature(self):
        # the head finder takes the knees for a head, so the busts are legs;
        # the loose candidate is the whole spider to fall back on
        shot = spider()
        box = shot.getchannel("A").getbbox()
        crop = mb.bust_crop(shot.getchannel("A"), "loose")
        self.assertLessEqual(crop[1], box[1])
        self.assertGreaterEqual(crop[3], box[3])
        loose = mb.candidates(shot)["loose"]
        self.assertGreaterEqual(mb.measure(loose)["width"], 0.75 * mb.WIDTH)

    def test_wide_shapes_give_candidates(self):
        for shot in (beast(), spider()):
            got = mb.candidates(shot)
            self.assertEqual(sorted(got), sorted(mb.VARIANTS))
            for im in got.values():
                self.assertEqual(im.size, (mb.WIDTH, mb.HEIGHT))
                self.assertIsNotNone(im.getchannel("A").getbbox())

    def test_head_top_ignores_thin_spike(self):
        top = mb.head_top(figure().getchannel("A"), 8)
        self.assertGreaterEqual(top, FIGURE_HEAD_TOP)
        self.assertLessEqual(top, FIGURE_HEAD_TOP + 2)

    def test_head_top_finds_a_slim_head_in_a_4k_shot(self):
        # a run sized to the shot's width (38 at 3840) is wider than a slim
        # head, so the crown was taken to be the shoulders
        for spike in (False, True):
            top = mb.head_top(slim_figure(spike=spike).getchannel("A"))
            self.assertGreaterEqual(top, SLIM_HEAD_TOP, spike)
            self.assertLessEqual(top, SLIM_HEAD_TOP + 4, spike)

    def test_slim_figure_bust_starts_above_the_head(self):
        alpha = slim_figure(spike=True).getchannel("A")
        for variant in mb.VARIANTS:
            y0, y1 = mb.bust_crop(alpha, variant)[1::2]
            self.assertLess(y0, SLIM_HEAD_TOP, variant)
            self.assertGreater(y1, SLIM_CHIN, variant)

    def test_medium_frames_the_head_as_large_as_the_template_does(self):
        # The template's 42 humanoid layers: crown to chin 24-30 rows of the 64
        # (quartiles), median 26.5. A crop searched on shoulder width took Wrex
        # and The Questioner to the waist, where the head is 15 rows.
        crop = mb.bust_crop(bust_figure().getchannel("A"), "medium")
        self.assertGreaterEqual(head_rows(crop), 25)
        self.assertLessEqual(head_rows(crop), 28)

    def test_tight_and_loose_follow_the_templates_spread(self):
        alpha = bust_figure().getchannel("A")
        rows = [head_rows(mb.bust_crop(alpha, v)) for v in ("tight", "medium", "loose")]
        self.assertGreater(rows[0], rows[1])
        self.assertGreater(rows[1], rows[2])
        for got in rows:
            self.assertGreaterEqual(got, 23)
            self.assertLessEqual(got, 31)

    def test_every_variant_is_head_and_shoulders_not_waist(self):
        alpha = bust_figure().getchannel("A")
        for variant in mb.VARIANTS:
            y0, y1 = mb.bust_crop(alpha, variant)[1::2]
            self.assertLess(y0, BUST_HEAD_TOP, variant)
            self.assertGreater(y1, BUST_CHIN + 25, variant)   # shoulders in
            self.assertLess(y1, BUST_WAIST, variant)          # waist out

    def test_a_broad_figure_is_framed_no_wider_than_the_template(self):
        # Overseer Wrex: a dwarf whose shoulders are four heads across. Sized
        # on his height alone, they filled all 128 columns and his head came
        # out a sixth larger than The Questioner's. Capped at Blizzard's own
        # Blackrock Depths dwarves (81-85 wide), his head is their size.
        self.assertLessEqual(mb.BUST_WIDTH_MAX, 85)
        for variant in mb.VARIANTS:
            crop = mb.bust_crop(bust_figure(shoulders=200).getchannel("A"), variant)
            scale = mb.HEIGHT / float(crop[3] - crop[1])
            self.assertLessEqual(200 * scale, mb.bust_width_max(variant) + 1, variant)
        self.assertThreeDistinctBusts(bust_figure(shoulders=200))
        broad = head_rows(mb.bust_crop(bust_figure(shoulders=200).getchannel("A"), "medium"))
        slim = head_rows(mb.bust_crop(bust_figure().getchannel("A"), "medium"))
        self.assertLess(broad, slim - 2)

    def test_a_figure_within_the_templates_width_is_not_resized(self):
        # The Questioner (shoulders 140 across) and Katerina the Cleaner: the
        # cap leaves them alone.
        alpha = bust_figure(shoulders=140).getchannel("A")
        top = mb.head_top(alpha)
        height = alpha.getbbox()[3] - top
        for variant in mb.VARIANTS:
            crop = mb.bust_crop(alpha, variant)
            self.assertEqual(crop[3] - crop[1], int(round(
                mb.HEAD_SHARE * height * mb.HEIGHT / mb.HEAD_ROWS[variant])), variant)

    def test_a_side_on_creature_is_framed_no_wider_than_the_template(self):
        # Cinder, Snowtalon, Bolt and Vitrix: sized by the width on the bottom
        # row, head, neck and tail filled 122-128 of the 128 columns and ran
        # under the boss name. The bust without its tail is held to the cap an
        # upright one is, and the tail runs off behind it.
        alpha = raptor().getchannel("A")
        for variant in ("tight", "medium"):
            crop = mb.bust_crop(alpha, variant)
            scale = mb.HEIGHT / float(crop[3] - crop[1])
            body = (RAPTOR_BODY[1] - RAPTOR_BODY[0]) * scale
            self.assertLessEqual(body, mb.bust_width_max(variant) + 1, variant)
            # no smaller than that asks: the frame stops growing once the
            # tail has left its bottom row
            self.assertGreater(body, 0.9 * mb.bust_width_max(variant), variant)
            # the head is in the frame, the crown where the template puts it
            self.assertLess(crop[1], 200, variant)
            self.assertGreater(crop[2], RAPTOR_HEAD[1], variant)
            # head and shoulders: cut across the chest, above the feet
            self.assertLess(crop[3], 800, variant)
            # and the body, not the body and tail, is what sits on the centre
            middle = ((RAPTOR_BODY[0] + RAPTOR_BODY[1]) / 2.0 - crop[0]) * scale
            self.assertAlmostEqual(middle, mb.CENTRE_TARGET, delta=3, msg=variant)
        medium = mb.measure(mb.candidates(raptor())["medium"])
        self.assertLess(medium["left"] + medium["width"], mb.NAME_STARTS_AT)
        self.assertEqual(mb.against_standard(medium), [])
        self.assertThreeDistinctBusts(raptor())

    def test_a_side_on_creature_facing_left_keeps_its_head(self):
        alpha = raptor(mirrored=True).getchannel("A")
        head = (1700 - RAPTOR_HEAD[1], 1700 - RAPTOR_HEAD[0])
        for variant in ("tight", "medium"):
            crop = mb.bust_crop(alpha, variant)
            scale = mb.HEIGHT / float(crop[3] - crop[1])
            self.assertLess(crop[0], head[0], variant)
            self.assertGreater(crop[2], head[1], variant)
            body = (RAPTOR_BODY[1] - RAPTOR_BODY[0]) * scale
            self.assertLessEqual(body, mb.bust_width_max(variant) + 1, variant)

    def test_a_wide_creature_facing_the_camera_is_capped_whole(self):
        # Twilight Commander Zarmok: shoulder plates wider than he is tall, so
        # not sized on the head, and 105 across. Neither end trails, so the
        # whole bust is held to the cap and stays centred.
        def draw_it(draw, c):
            draw.ellipse((740, 200, 860, 350), fill=c)
            draw.rectangle((300, 330, 1299, 700), fill=c)     # plates and chest
            draw.rectangle((600, 700, 999, 1100), fill=c)
        shot = shape((1600, 1200), draw_it)
        alpha = shot.getchannel("A")
        self.assertFalse(mb.framed_on_head(alpha))
        for variant in ("tight", "medium"):
            crop = mb.bust_crop(alpha, variant)
            scale = mb.HEIGHT / float(crop[3] - crop[1])
            self.assertLessEqual(1000 * scale, mb.bust_width_max(variant) + 1, variant)
            self.assertAlmostEqual((800 - crop[0]) * scale, mb.CENTRE_TARGET,
                                   delta=1.5, msg=variant)

    def test_a_wide_creature_no_height_fits_is_left_as_it_was(self):
        # A robe widens to the hem and a spider's legs are wider than any
        # crop: zooming out never brings them inside the cap, and going all
        # the way would make every variant the whole creature.
        for shot in (robe(), spider()):
            alpha = shot.getchannel("A")
            top = mb.head_top(alpha)
            height = alpha.getbbox()[3] - top
            for variant in ("tight", "medium"):
                crop = mb.bust_crop(alpha, variant)
                self.assertEqual(crop[3] - crop[1],
                                 int(round(height * mb.BUST_SHARE[variant])), variant)

    def test_upright_creatures_are_framed_on_the_head(self):
        for shot in (bust_figure(), slim_figure(), figure(), serpent()):
            self.assertTrue(mb.framed_on_head(shot.getchannel("A")))
        # wider than tall: the head is not where a frame can be measured from
        for shot in (beast(), spider(), robe()):
            self.assertFalse(mb.framed_on_head(shot.getchannel("A")))

    def test_slim_figure_framed_on_its_head_is_not_failed_on_width(self):
        # Katerina the Cleaner, correctly framed, is narrower than any layer
        # of the template and so sits further right than its widest margin.
        medium = mb.measure(mb.candidates(bust_figure())["medium"])
        missed = [rule for rule, _ in mb.against_standard(medium)]
        self.assertIn("left margin", missed)
        self.assertLessEqual(set(missed), {"width", "left margin"})
        failures, warnings = mb.judge(medium, on_head=True)
        self.assertEqual(failures, [])
        self.assertEqual([rule for rule, _ in warnings], missed)

    def test_judge_off_the_head_is_the_standard(self):
        m = mb.measure(portrait((33, 10, 87, 64)))
        self.assertEqual(mb.judge(m), (mb.against_standard(m), mb.standard_warnings(m)))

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

    def test_head_sliced_flat_is_clipped(self):
        # the model frame cut it inside the shot, so touches_edge cannot see it
        alpha = sliced_figure().getchannel("A")
        self.assertFalse(mb.touches_edge(alpha))
        self.assertIn("top", mb.clipped_sides(alpha))

    def test_natural_outlines_are_not_clipped(self):
        for shot in (robe(), beast(), spider()):
            self.assertEqual(mb.clipped_sides(shot.getchannel("A")), [])
        # a round head under a horn is not a cut either
        self.assertNotIn("top", mb.clipped_sides(figure().getchannel("A")))

    def test_running_off_the_shot_is_left_to_touches_edge(self):
        alpha = figure(dy=-(FIGURE_SLICE - 1), spike=False).getchannel("A")
        self.assertTrue(mb.touches_edge(alpha))
        self.assertNotIn("top", mb.clipped_sides(alpha))


def figure_crop(h, crown=8, centre=60):
    """The 2:1 crop of figure() `h` tall that puts its crown at row `crown` of
    the 64 and its middle (x 400) at column `centre` of the 128."""
    y0 = int(round(FIGURE_HEAD_TOP - crown * h / float(mb.HEIGHT)))
    x0 = int(round(400 - centre * h / float(mb.HEIGHT)))
    return (x0, y0, x0 + 2 * h, y0 + h)


def guide_from(shot, crop):
    """A retail-style guide: `crop` of `shot` at 128x64, with no shadow, as
    retail ships its portraits."""
    return shot.crop(crop).resize((mb.WIDTH, mb.HEIGHT), Image.LANCZOS)


class GuideMetricsTest(unittest.TestCase):
    def test_a_bust_is_cut_by_the_bottom_edge(self):
        im = portrait((20, 6, 100, 64))
        g = mb.guide_metrics(im)
        self.assertEqual(g["top"], 6)
        self.assertGreaterEqual(g["crown"], 6)
        self.assertLessEqual(g["crown"], 8)
        self.assertTrue(g["cut"])
        self.assertEqual(g["crown_to_cut"], mb.HEIGHT - g["crown"])
        self.assertEqual((g["left"], g["right"], g["bottom"]), (20, 100, 64))
        self.assertAlmostEqual(g["mass_x"], 60, delta=0.5)
        self.assertAlmostEqual(g["coverage"], mb.measure(im)["coverage"])

    def test_a_full_body_standing_clear_of_the_edge_is_not_cut(self):
        g = mb.guide_metrics(portrait((40, 10, 80, 50)))
        self.assertFalse(g["cut"])
        self.assertIsNone(g["crown_to_cut"])
        self.assertEqual(g["bottom"], 50)
        self.assertEqual(g["body_rows"], 50 - g["crown"])

    def test_a_bottom_two_short_of_the_edge_is_still_cut(self):
        # retail's own portraits stop a row or two short, as the standard allows
        self.assertTrue(mb.guide_metrics(portrait((20, 6, 100, 62)))["cut"])

    def test_centre_of_mass_is_not_pulled_by_a_thin_weapon(self):
        im = portrait((30, 6, 90, 64))
        ImageDraw.Draw(im).rectangle((90, 30, 127, 31), fill=(90, 90, 90, 255))
        g = mb.guide_metrics(im)
        self.assertGreater(g["centre_x"], 70)        # the bbox follows the spear
        self.assertAlmostEqual(g["mass_x"], 61, delta=2)

    def test_faint_pixels_do_not_count_and_empty_is_none(self):
        im = portrait((20, 6, 100, 64))
        im.putpixel((2, 1), (0, 0, 0, 100))
        self.assertEqual(mb.guide_metrics(im)["top"], 6)
        self.assertIsNone(mb.guide_metrics(Image.new("RGBA", (128, 64), (0, 0, 0, 0))))


class LikeFramingTest(unittest.TestCase):
    def rendered(self, shot, crop):
        return mb.guide_metrics(guide_from(shot, crop))

    def test_recovers_the_guides_framing_of_the_same_model(self):
        shot = figure()
        alpha = shot.getchannel("A")
        for h in (420, 640):
            guide = guide_from(shot, figure_crop(h))
            want = mb.guide_metrics(guide)
            crop = mb.like_crop(alpha, guide)
            self.assertAlmostEqual(crop[3] - crop[1], h, delta=0.03 * h)
            self.assertEqual(crop[2] - crop[0], 2 * (crop[3] - crop[1]))
            got = self.rendered(shot, crop)
            self.assertAlmostEqual(got["crown"], want["crown"], delta=1)
            self.assertAlmostEqual(got["mass_x"], want["mass_x"], delta=1.5)

    def test_a_tighter_guide_gives_a_tighter_cut(self):
        shot = figure()
        alpha = shot.getchannel("A")
        tight = mb.like_crop(alpha, guide_from(shot, figure_crop(420)))
        loose = mb.like_crop(alpha, guide_from(shot, figure_crop(640)))
        self.assertLess(tight[3] - tight[1], loose[3] - loose[1])

    def test_follows_the_guides_crown_and_centre(self):
        shot = figure()
        guide = guide_from(shot, figure_crop(500, crown=20, centre=48))
        got = self.rendered(shot, mb.like_crop(shot.getchannel("A"), guide))
        self.assertAlmostEqual(got["crown"], 20, delta=1)
        self.assertAlmostEqual(got["mass_x"], mb.guide_metrics(guide)["mass_x"], delta=1.5)

    def test_a_full_body_guide_frames_the_whole_creature(self):
        # feet at row 56 of 64: the guide is not cut, so neither is the result
        shot = figure()
        guide = guide_from(shot, figure_crop(1100, crown=4))
        want = mb.guide_metrics(guide)
        self.assertFalse(want["cut"])
        got = self.rendered(shot, mb.like_crop(shot.getchannel("A"), guide))
        self.assertFalse(got["cut"])
        self.assertAlmostEqual(got["crown"], want["crown"], delta=1)
        self.assertAlmostEqual(got["bottom"], want["bottom"], delta=1)

    def test_a_different_shape_still_gets_the_guides_crown_and_centre(self):
        # The trade-off: a guide of another build cannot be matched everywhere.
        # The crown and the middle always are; the scale is the best overlap.
        shot = figure()
        other = bust_figure(shoulders=200)
        crop = (1920 - 300, BUST_HEAD_TOP - 30, 1920 + 300, BUST_HEAD_TOP + 270)
        guide = guide_from(other, crop)
        want = mb.guide_metrics(guide)
        got = self.rendered(shot, mb.like_crop(shot.getchannel("A"), guide))
        self.assertAlmostEqual(got["crown"], want["crown"], delta=1)
        self.assertAlmostEqual(got["mass_x"], want["mass_x"], delta=2)
        self.assertTrue(got["cut"])

    def test_arms_out_against_arms_down_is_framed_no_wider_than_the_guide(self):
        # Plunder against retail's Ancient Stone Keeper: one model, arms held
        # out in our shot and hanging in theirs. Overlap alone ran to a crop of
        # the face, where arms span the frame like retail's broad shoulders.
        shot = figure()
        # half as wide again as the chest: some crop down the legs is narrow enough
        ImageDraw.Draw(shot).rectangle((100, 480, 699, 540), fill=(120, 90, 60, 255))
        guide = guide_from(figure(), figure_crop(640))
        want = mb.guide_metrics(guide)
        got = self.rendered(shot, mb.like_crop(shot.getchannel("A"), guide))
        self.assertLessEqual(got["width"], want["width"] + mb.LIKE_WIDTH_SLACK)
        self.assertAlmostEqual(got["crown"], want["crown"], delta=1)
        self.assertTrue(got["cut"])

    def test_a_guide_at_twice_the_size_gives_the_same_crop(self):
        shot = figure()
        alpha = shot.getchannel("A")
        big = shot.crop(figure_crop(500)).resize((2 * mb.WIDTH, 2 * mb.HEIGHT),
                                                 Image.LANCZOS)
        guide = big.resize((mb.WIDTH, mb.HEIGHT), Image.LANCZOS)
        self.assertEqual(mb.like_crop(alpha, big), mb.like_crop(alpha, guide))

    def test_a_guide_not_two_to_one_is_refused(self):
        guide = Image.new("RGBA", (128, 128), (0, 0, 0, 0))
        with self.assertRaises(SystemExit) as caught:
            mb.like_crop(figure().getchannel("A"), guide)
        self.assertIn("128x128", str(caught.exception))

    def test_no_creature_or_empty_guide_gives_none(self):
        empty = Image.new("RGBA", (800, 1200), (0, 0, 0, 0))
        guide = guide_from(figure(), figure_crop(500))
        self.assertIsNone(mb.like_crop(empty.getchannel("A"), guide))
        self.assertIsNone(mb.like_crop(figure().getchannel("A"),
                                       Image.new("RGBA", (128, 64), (0, 0, 0, 0))))

    def test_build_like_frames_the_shot_as_the_guide(self):
        shot = figure()
        guide = guide_from(shot, figure_crop(500))
        with tempfile.TemporaryDirectory() as tmp:
            source = os.path.join(tmp, "shot.png")
            guide_path = os.path.join(tmp, "UI-EJ-BOSS-Guide.png")
            Image.alpha_composite(Image.new("RGBA", shot.size, mb.MAGENTA + (255,)),
                                  shot).convert("RGB").save(source)
            guide.save(guide_path)
            out, note = mb.build(source, shadow=False, like=guide_path)
        self.assertIn("UI-EJ-BOSS-Guide", note)
        want, got = mb.guide_metrics(guide), mb.guide_metrics(out)
        self.assertEqual(out.size, (mb.WIDTH, mb.HEIGHT))
        self.assertAlmostEqual(got["crown"], want["crown"], delta=1)
        self.assertAlmostEqual(got["mass_x"], want["mass_x"], delta=1.5)
        self.assertAlmostEqual(got["coverage"], want["coverage"], delta=4)


# Two bosses in one Forever-style data file, CRLF as the real ones are. The
# first still carries the placeholder; the second already has art.
DATA = (
    'local _, AGC = ...\n'
    'return {\n'
    '\tname = "Maw of Souls",\n'
    '\t{\n'
    '\t\tname = "Tidemistress Ca\'zass",\n'
    '\t\tdefeated = 0,\n'
    '\t\tencounterID = 3410,\n'
    '\t\tportrait = 521744,\n'
    '\t\tloot = {},\n'
    '\t},\n'
    '\t{\n'
    '\t\tname = "Overseer Wrex",\n'
    '\t\tdefeated = 0,\n'
    '\t\tencounterID = 3403,\n'
    '\t\tportrait = I.UIEJBossOverseerWrex,\n'
    '\t\tloot = {},\n'
    '\t},\n'
    '}\n').replace("\n", "\r\n")


class PlaceholderBossesTest(unittest.TestCase):
    def test_a_boss_with_no_portrait_line_needs_art_too(self):
        # Hyjal Summit's bosses carry no portrait at all and show the journal's
        # default, so the worklist must name them alongside the placeholder.
        bare = ('\t{\r\n\t\tname = "Bare Boss",\r\n\t\tdefeated = 0,\r\n'
                '\t\tencounterID = 9999,\r\n\t\tloot = {},\r\n\t},\r\n}\r\n')
        text = DATA[:DATA.rindex("}\r\n")] + bare
        with tempfile.TemporaryDirectory() as root:
            folder = os.path.join(root, "data", "Raids", "forever")
            os.makedirs(folder)
            with open(os.path.join(folder, "Maw.lua"), "w", newline="",
                      encoding="utf-8") as fh:
                fh.write(text)
            with mock.patch.object(mb, "AG_ROOT", root):
                found = [boss for _, _, boss in mb.placeholder_bosses()]
        self.assertEqual(found, ["Tidemistress Ca'zass", "Bare Boss"])


def saved_variables(bosses, guide_picks=None):
    """A SavedVariables file logging a magenta and a green shot per (id, boss),
    and the in-game guide picks {encounterID: fileID}, if any."""
    rows, seq = [], 0
    for encounter_id, boss in bosses:
        for backdrop in ("magenta", "green"):
            seq += 1
            rows.append('\t\t{\n\t\t\t["seq"] = %d,\n\t\t\t["stamp"] = "120626_2130%02d",\n'
                        '\t\t\t["encounterID"] = %d,\n\t\t\t["boss"] = "%s",\n'
                        '\t\t\t["instance"] = "Maw of Souls",\n\t\t\t["display"] = 1,\n'
                        '\t\t\t["backdrop"] = "%s",\n\t\t\t["ok"] = true,\n\t\t},\n'
                        % (seq, seq, encounter_id, boss, backdrop))
    picks = "".join('\t\t[%d] = %d,\n' % item for item in (guide_picks or {}).items())
    picks = '\t["PortraitGuidePicks"] = {\n%s\t},\n' % picks if guide_picks is not None else ""
    return ('AdventureGuideClassic_Account = {\n\t["PortraitShots"] = {\n%s\t},\n%s}\n'
            % ("".join(rows), picks))


class AutoTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        root = tmp.name
        self.shots = os.path.join(root, "shots")
        self.work = os.path.join(root, "work")
        self.data = os.path.join(root, "data")
        self.images = os.path.join(root, "images")
        for d in (self.shots, self.data, self.images,
                  os.path.join(self.data, "Dungeons", "forever")):
            os.makedirs(d, exist_ok=True)
        self.sv = os.path.join(root, "AdventureGuideClassic.lua")
        self.picks = os.path.join(root, "portrait_picks.json")
        self.data_file = os.path.join(self.data, "Dungeons", "forever", "Maw.lua")
        with open(self.data_file, "w", newline="", encoding="utf-8") as fh:
            fh.write(DATA)

    def shoot(self, bosses, creature=True, image=None, guide_picks=None):
        """Write the log and a magenta and a green screenshot for each boss."""
        with open(self.sv, "w", encoding="utf-8") as fh:
            fh.write(saved_variables(bosses, guide_picks))
        shot = image if image is not None else figure()
        seq = 0
        for _ in bosses:
            for backdrop in (mb.MAGENTA, mb.GREEN):
                seq += 1
                layer = shot if creature else Image.new("RGBA", shot.size, (0, 0, 0, 0))
                plate_im = Image.alpha_composite(
                    Image.new("RGBA", shot.size, backdrop + (255,)), layer)
                plate_im.save(os.path.join(self.shots,
                                           "WoWScrnShot_120626_2130%02d.tga" % seq))

    def auto(self, bosses=((3410, "Tidemistress Ca'zass"),), picks=None, creature=True,
             image=None, guides=None, guide_picks=None):
        """`guides` is (guides_dir, guides_path[, catalog_path]) to pass run_auto,
        or None; `guide_picks` the in-game picks the SavedVariables file holds."""
        self.shoot(bosses, creature, image, guide_picks)
        extra = {}
        if guides:
            extra = {"guides_dir": guides[0], "guides_path": guides[1]}
            if len(guides) > 2:
                extra["catalog_path"] = guides[2]
        sheet = mb.run_auto(self.shots, self.sv, picks or {}, self.work, **extra)
        with open(os.path.join(self.work, "manifest.json"), encoding="utf-8") as fh:
            return sheet, json.load(fh)

    def test_choose_prefers_medium_then_tight_then_loose(self):
        self.assertEqual(mb.choose({"tight": [], "medium": [], "loose": []}, None), "medium")
        self.assertEqual(mb.choose({"tight": [], "medium": ["top"], "loose": []}, None), "tight")
        self.assertEqual(mb.choose({"tight": ["top"], "medium": ["top"], "loose": []}, None),
                         "loose")
        self.assertIsNone(mb.choose({"tight": ["top"], "medium": ["top"],
                                     "loose": ["top"]}, None))
        self.assertIsNone(mb.choose({}, None))
        self.assertEqual(mb.choose({"tight": [], "medium": [], "loose": ["top"]}, "loose"),
                         "loose")
        self.assertIsNone(mb.choose({"tight": [], "medium": [], "loose": []}, "none"))

    def test_run_auto_writes_sheet_and_manifest(self):
        sheet, manifest = self.auto()
        self.assertEqual(sheet, os.path.join(self.work, "sheet.png"))
        with Image.open(sheet) as im:
            self.assertGreater(im.width, 3 * mb.WIDTH)
        self.assertEqual(len(manifest["bosses"]), 1)
        entry = manifest["bosses"][0]
        self.assertEqual(entry["boss"], "Tidemistress Ca'zass")
        self.assertEqual(entry["encounterID"], 3410)
        self.assertEqual(entry["matte"], "two plates")
        self.assertEqual(sorted(entry["candidates"]), sorted(mb.VARIANTS))
        self.assertEqual(entry["pick"], "medium")
        for variant, info in entry["candidates"].items():
            self.assertTrue(os.path.exists(os.path.join(self.work, info["file"])))
            self.assertEqual(len(info["sha256"]), 64)

    def test_boss_without_candidates_is_needs_studio(self):
        sheet, manifest = self.auto(creature=False)
        entry = manifest["bosses"][0]
        self.assertIsNone(entry["pick"])
        self.assertEqual(entry["matte"], "no creature")
        self.assertEqual(entry["candidates"], {})
        self.assertTrue(os.path.exists(sheet))

    def test_apostrophe_names_use_art_key(self):
        _, manifest = self.auto()
        entry = manifest["bosses"][0]
        self.assertEqual(entry["key"], "TidemistressCaZass")
        self.assertEqual(entry["candidates"]["medium"]["file"],
                         "TidemistressCaZass-3410-medium.png")

    def test_pick_overrides_and_is_forced(self):
        _, manifest = self.auto(picks={"Tidemistress Ca'zass": "loose"})
        self.assertEqual(manifest["bosses"][0]["pick"], "loose")
        self.assertIs(manifest["bosses"][0]["forced"], True)
        _, manifest = self.auto()
        self.assertIs(manifest["bosses"][0]["forced"], False)

    def test_pick_for_an_unknown_boss_refuses(self):
        with self.assertRaises(SystemExit) as caught:
            self.auto(picks={"Nobody": "loose"})
        self.assertIn("Nobody", str(caught.exception))

    def wire(self):
        return mb.wire_from_manifest(self.work, self.data, self.images, self.picks)

    def read_picks(self):
        with open(self.picks, encoding="utf-8") as fh:
            return json.load(fh)["picks"]

    def test_wire_records_each_pick(self):
        self.auto(picks={"Tidemistress Ca'zass": "loose"})
        self.wire()
        target = os.path.join(self.images, "UIEJBossTidemistressCaZass.png")
        self.assertEqual(self.read_picks(), [{
            "key": "TidemistressCaZass", "encounterID": 3410,
            "boss": "Tidemistress Ca'zass", "variant": "loose", "forced": True,
            "on_head": True, "sha256": mb.file_sha256(target)}])

    def test_wire_replaces_the_record_of_a_rewired_boss(self):
        self.auto(picks={"Tidemistress Ca'zass": "loose"})
        self.wire()
        self.auto(picks={"Tidemistress Ca'zass": "tight"})
        self.wire()
        picks = self.read_picks()
        self.assertEqual([(p["variant"], p["forced"]) for p in picks], [("tight", True)])

    def test_a_recorded_pick_that_misses_the_standard_is_not_replaced(self):
        # Wrex's shipped portrait fails the standard but was the maintainer's
        # pick: a re-run must leave it, unless he names Wrex in --pick.
        bosses = ((3410, "Tidemistress Ca'zass"), (3403, "Overseer Wrex"))
        target = os.path.join(self.images, "UIEJBossOverseerWrex.png")
        portrait((33, 10, 87, 64)).save(target)
        self.assertTrue(failed_rules(Image.open(target)))
        with open(self.picks, "w", encoding="utf-8") as fh:
            json.dump({"picks": [{"key": "OverseerWrex", "encounterID": 3403,
                                  "boss": "Overseer Wrex", "variant": "loose",
                                  "forced": True, "on_head": False,
                                  "sha256": mb.file_sha256(target)}]}, fh)
        with open(target, "rb") as fh:
            before = fh.read()
        self.auto(bosses)
        lines = self.wire()
        self.assertTrue(any("Overseer Wrex" in l and "accepted" in l for l in lines), lines)
        with open(target, "rb") as fh:
            self.assertEqual(fh.read(), before)

    def test_a_recorded_pick_whose_file_changed_is_not_protected(self):
        bosses = ((3410, "Tidemistress Ca'zass"), (3403, "Overseer Wrex"))
        target = os.path.join(self.images, "UIEJBossOverseerWrex.png")
        portrait((33, 10, 87, 64)).save(target)
        with open(self.picks, "w", encoding="utf-8") as fh:
            json.dump({"picks": [{"key": "OverseerWrex", "encounterID": 3403,
                                  "boss": "Overseer Wrex", "variant": "loose",
                                  "forced": True, "on_head": False,
                                  "sha256": "0" * 64}]}, fh)
        with open(target, "rb") as fh:
            before = fh.read()
        self.auto(bosses)
        self.wire()
        with open(target, "rb") as fh:
            self.assertNotEqual(fh.read(), before)

    def test_two_shot_bosses_with_one_art_key_refuse(self):
        # Same name in two instances: both would be UIEJBossOverseerWrex.png,
        # and the second wired would overwrite the first.
        with self.assertRaises(SystemExit) as caught:
            self.auto(((3403, "Overseer Wrex"), (9999, "Overseer Wrex")))
        message = str(caught.exception)
        self.assertIn("UIEJBossOverseerWrex.png", message)
        self.assertIn("3403", message)
        self.assertIn("9999", message)
        self.assertFalse(os.path.exists(os.path.join(self.work, "manifest.json")))

    def test_wire_without_manifest_refuses(self):
        with self.assertRaises(SystemExit) as caught:
            self.wire()
        self.assertIn("run auto first", str(caught.exception))

    def test_wire_refuses_changed_candidate(self):
        _, manifest = self.auto()
        name = manifest["bosses"][0]["candidates"]["tight"]["file"]
        Image.new("RGBA", (mb.WIDTH, mb.HEIGHT), (1, 2, 3, 255)).save(
            os.path.join(self.work, name))
        with self.assertRaises(SystemExit) as caught:
            self.wire()
        self.assertIn(name, str(caught.exception))
        self.assertEqual(os.listdir(self.images), [])
        self.assertEqual(mb.read_text(self.data_file), DATA)

    def test_wire_writes_picks_and_repoints_data(self):
        _, manifest = self.auto()
        lines = self.wire()
        self.assertEqual(len(lines), 1)
        key = manifest["bosses"][0]["key"]
        with open(os.path.join(self.images, "UIEJBoss%s.png" % key), "rb") as fh:
            written = fh.read()
        with open(os.path.join(self.work, manifest["bosses"][0]["candidates"]["medium"]["file"]),
                  "rb") as fh:
            self.assertEqual(written, fh.read())
        text = mb.read_text(self.data_file)
        self.assertEqual(text, DATA.replace("portrait = 521744,",
                                            "portrait = I.UIEJBoss%s," % key))
        self.assertEqual(text.count("\r\n"), text.count("\n"))

    def test_wire_skips_a_boss_whose_portrait_already_passes(self):
        bosses = ((3410, "Tidemistress Ca'zass"), (3403, "Overseer Wrex"))
        self.auto(bosses)
        portrait((14, 6, 104, 64)).save(os.path.join(self.images, "UIEJBossOverseerWrex.png"))
        with open(os.path.join(self.images, "UIEJBossOverseerWrex.png"), "rb") as fh:
            before = fh.read()
        lines = self.wire()
        self.assertTrue(any("Overseer Wrex" in l and "skipped" in l for l in lines), lines)
        with open(os.path.join(self.images, "UIEJBossOverseerWrex.png"), "rb") as fh:
            self.assertEqual(fh.read(), before)

    def test_wire_replaces_a_passing_portrait_when_named_in_pick(self):
        bosses = ((3410, "Tidemistress Ca'zass"), (3403, "Overseer Wrex"))
        self.shoot(bosses)
        portrait((14, 6, 104, 64)).save(os.path.join(self.images, "UIEJBossOverseerWrex.png"))
        with open(os.path.join(self.images, "UIEJBossOverseerWrex.png"), "rb") as fh:
            before = fh.read()
        mb.run_auto(self.shots, self.sv, {"Overseer Wrex": "medium"}, self.work)
        self.wire()
        with open(os.path.join(self.images, "UIEJBossOverseerWrex.png"), "rb") as fh:
            self.assertNotEqual(fh.read(), before)

    def test_pick_of_a_variant_with_no_candidate_refuses(self):
        for creature in (True, False):
            with self.assertRaises(SystemExit) as caught:
                self.auto(picks={"Tidemistress Ca'zass": "huge"}, creature=creature)
            self.assertIn("huge", str(caught.exception))
        with self.assertRaises(SystemExit) as caught:
            self.auto(picks={"Tidemistress Ca'zass": "loose"}, creature=False)
        self.assertIn("no candidates", str(caught.exception))
        # "none" needs no candidate
        _, manifest = self.auto(picks={"Tidemistress Ca'zass": "none"}, creature=False)
        self.assertIsNone(manifest["bosses"][0]["pick"])

    def test_pick_names_the_available_variants(self):
        with self.assertRaises(SystemExit) as caught:
            self.auto(picks={"Tidemistress Ca'zass": "huge"})
        for variant in mb.VARIANTS:
            self.assertIn(variant, str(caught.exception))

    def test_wire_validates_everything_before_writing(self):
        bosses = ((3410, "Tidemistress Ca'zass"), (3403, "Overseer Wrex"))
        _, manifest = self.auto(bosses)
        # the second boss's encounter vanishes from the data
        with open(self.data_file, "w", newline="", encoding="utf-8") as fh:
            fh.write(DATA.replace("encounterID = 3403", "encounterID = 1"))
        with self.assertRaises(SystemExit) as caught:
            self.wire()
        self.assertIn("Overseer Wrex", str(caught.exception))
        self.assertEqual(os.listdir(self.images), [])
        self.assertNotIn("UIEJBossTidemistress", mb.read_text(self.data_file))

    def test_wire_refuses_a_pick_with_no_candidate_file(self):
        _, manifest = self.auto()
        manifest["bosses"][0]["pick"] = "huge"
        with open(os.path.join(self.work, "manifest.json"), "w", encoding="utf-8") as fh:
            json.dump(manifest, fh)
        with self.assertRaises(SystemExit) as caught:
            self.wire()
        self.assertIn("Tidemistress Ca'zass", str(caught.exception))
        self.assertEqual(os.listdir(self.images), [])

    def test_wire_copies_nothing_when_the_data_has_no_portrait_line(self):
        self.auto()
        with open(self.data_file, "w", newline="", encoding="utf-8") as fh:
            fh.write(DATA.replace("\t\tportrait = 521744,\r\n", ""))
        with self.assertRaises(SystemExit):
            self.wire()
        self.assertEqual(os.listdir(self.images), [])

    def test_boss_whose_shots_failed_is_needs_the_studio(self):
        # Wrex's two shots failed: logged, ok false, no screenshots
        self.shoot(((3410, "Tidemistress Ca'zass"),))
        text = saved_variables(((3410, "Tidemistress Ca'zass"),))
        failed = saved_variables(((3403, "Overseer Wrex"),))
        rows = failed[failed.index("\t\t{"):failed.rindex("\t},")].replace(
            "[\"ok\"] = true", "[\"ok\"] = false").replace(
            "120626_2130", "120626_2131")
        with open(self.sv, "w", encoding="utf-8") as fh:
            fh.write(text.replace("\t},\n}", rows + "\t},\n}"))
        mb.run_auto(self.shots, self.sv, {}, self.work)
        with open(os.path.join(self.work, "manifest.json"), encoding="utf-8") as fh:
            manifest = json.load(fh)
        entries = {e["boss"]: e for e in manifest["bosses"]}
        self.assertEqual(sorted(entries), ["Overseer Wrex", "Tidemistress Ca'zass"])
        wrex = entries["Overseer Wrex"]
        self.assertIsNone(wrex["pick"])
        self.assertEqual(wrex["candidates"], {})
        self.assertEqual(wrex["matte"], "shot failed")
        lines = self.wire()
        self.assertIn("Overseer Wrex: needs the studio, left alone", lines)

    def main_auto(self):
        """Run `auto` as the command line does; the SystemExit if it refuses."""
        argv = ["make_bossportrait.py", "auto", self.shots, self.sv, "--work", self.work]
        with mock.patch.object(sys, "argv", argv), \
                mock.patch("sys.stdout", new_callable=io.StringIO):
            with self.assertRaises(SystemExit) as caught:
                mb.main()
        return str(caught.exception)

    def test_nothing_paired_refuses_with_the_stamps_it_saw(self):
        # The log is right but the screenshots are an hour later -- a client
        # clock or a naming the pairing does not expect. It must not pass as
        # an empty run.
        self.shoot(((3410, "Tidemistress Ca'zass"),))
        for name in os.listdir(self.shots):
            os.rename(os.path.join(self.shots, name),
                      os.path.join(self.shots, name.replace("_2130", "_2230")))
        open(os.path.join(self.shots, "notes.txt"), "w").close()
        message = self.main_auto()
        self.assertIn("120626_213002", message)    # newest logged
        self.assertIn("120626_223002", message)    # newest screenshot
        self.assertIn("2 screenshot", message)     # files named WoWScrnShot_
        self.assertFalse(os.path.exists(os.path.join(self.work, "manifest.json")))

    def test_empty_shot_log_refuses(self):
        self.shoot(((3410, "Tidemistress Ca'zass"),))
        with open(self.sv, "w", encoding="utf-8") as fh:
            fh.write("AdventureGuideClassic_Account = {\n}\n")
        self.assertIn("PortraitShots", self.main_auto())

    def test_clipped_creature_is_flagged_and_its_warnings_drawn(self):
        drawn = []
        # Narrow, so the width cap leaves the bust at head size: figure()'s
        # chest is over three heads across, and capped its head draws small
        # enough that the shadow's top row, not the cut, is the topmost.
        with mock.patch.object(mb, "draw_sheet", lambda rows, path: drawn.extend(rows)):
            _, manifest = self.auto(image=sliced_figure(narrow=True))
        entry = manifest["bosses"][0]
        self.assertIn("top", entry["clipped"])
        self.assertIn("flat top", entry["candidates"]["medium"]["warnings"])
        title, _, shown = drawn[0]
        self.assertIn("clipped (top", title)
        warned = {variant: warnings for variant, _, _, warnings in shown}
        self.assertIn("flat top", warned["medium"])

    def test_slim_figure_is_picked_with_its_margin_as_a_warning(self):
        _, manifest = self.auto(image=bust_figure())
        entry = manifest["bosses"][0]
        self.assertEqual(entry["pick"], "medium")
        self.assertIn("left margin", entry["candidates"]["medium"]["warnings"])

    def test_unclipped_creature_is_not_flagged(self):
        _, manifest = self.auto(image=robe())
        self.assertEqual(manifest["bosses"][0]["clipped"], [])

    def test_wire_leaves_a_boss_needing_the_studio_alone(self):
        self.auto(creature=False)
        self.assertEqual(self.wire(), ["Tidemistress Ca'zass: needs the studio, left alone"])
        self.assertEqual(os.listdir(self.images), [])
        self.assertEqual(mb.read_text(self.data_file), DATA)

    # Retail guides: data/PortraitGuides.lua names the portrait, a folder of
    # retail art holds it.

    def guides(self, guides_text=None, image=True, name="UI-EJ-BOSS-Ancient Stone Keeper.png"):
        """(guides_dir, guides_path) with GUIDES_LUA for 3410 and its portrait."""
        root = os.path.dirname(self.shots)
        folder = os.path.join(root, "retail")
        os.makedirs(folder, exist_ok=True)
        path = os.path.join(root, "PortraitGuides.lua")
        with open(path, "w", newline="", encoding="utf-8") as fh:
            fh.write(GUIDES_LUA if guides_text is None else guides_text)
        if image:
            guide_from(figure(), figure_crop(500)).save(os.path.join(folder, name))
        return folder, path

    def test_a_guide_adds_a_like_candidate_and_the_retail_portrait(self):
        drawn = []
        with mock.patch.object(mb, "draw_sheet", lambda rows, path: drawn.extend(rows)):
            _, manifest = self.auto(guides=self.guides())
        entry = manifest["bosses"][0]
        self.assertEqual(sorted(entry["candidates"]), sorted(mb.VARIANTS + (mb.LIKE,)))
        self.assertEqual(entry["guide"]["boss"], "Ancient Stone Keeper")
        self.assertEqual(entry["guide"]["image"], "UI-EJ-BOSS-Ancient Stone Keeper.png")
        self.assertEqual(entry["candidates"][mb.LIKE]["file"],
                         "TidemistressCaZass-3410-like.png")
        # the framing retail chose is the one to wire, when it meets the standard
        self.assertEqual(entry["pick"], mb.LIKE)
        _, _, shown = drawn[0]
        cells = {cell[0]: cell for cell in shown}
        self.assertEqual(cells[mb.LIKE][4], "like Ancient Stone Keeper")
        retail = [cell for cell in shown if cell[0] == mb.RETAIL]
        self.assertEqual(len(retail), 1)
        self.assertEqual(retail[0][4], "retail Ancient Stone Keeper (model)")
        self.assertEqual(retail[0][1].size, (mb.WIDTH, mb.HEIGHT))

    def test_a_race_or_family_guide_is_offered_but_not_picked_first(self):
        # Same race body or creature family: framing at best, so the like
        # candidate is on the sheet but the usual order picks.
        for match in ("race", "family"):
            text = GUIDES_LUA.replace('match = "model"', 'match = "%s"' % match)
            self.assertNotEqual(text, GUIDES_LUA)
            _, manifest = self.auto(guides=self.guides(text))
            entry = manifest["bosses"][0]
            self.assertIn(mb.LIKE, entry["candidates"])
            self.assertEqual(entry["pick"], "medium", match)

    def test_choose_puts_like_first_only_when_trusted(self):
        results = {mb.LIKE: [], "medium": [], "tight": [], "loose": []}
        self.assertEqual(mb.choose(results, None), mb.LIKE)
        self.assertEqual(mb.choose(results, None, like_first=False), "medium")
        only_like = {mb.LIKE: [], "medium": ["top"], "tight": ["top"], "loose": ["top"]}
        self.assertEqual(mb.choose(only_like, None, like_first=False), mb.LIKE)
        for match in ("display", "skin", "model", "name", "pick"):
            self.assertTrue(mb.like_trusted({"match": match}), match)
        for match in ("race", "family", None):
            self.assertFalse(mb.like_trusted({"match": match}), match)
        self.assertFalse(mb.like_trusted(None))

    def test_the_sheet_is_wide_enough_for_the_guide_columns(self):
        sheet, _ = self.auto(guides=self.guides())
        with Image.open(sheet) as im:
            self.assertGreaterEqual(im.width, 5 * mb.WIDTH * mb.SHEET_SCALE)

    def test_like_is_matched_to_the_guide(self):
        _, manifest = self.auto(guides=self.guides())
        with Image.open(os.path.join(self.work, manifest["bosses"][0]["candidates"]
                                     [mb.LIKE]["file"])) as im:
            got = mb.guide_metrics(im.convert("RGBA"))
        want = mb.guide_metrics(guide_from(figure(), figure_crop(500)))
        self.assertAlmostEqual(got["crown"], want["crown"], delta=1)

    def test_a_guide_for_another_boss_changes_nothing(self):
        other = GUIDES_LUA.replace("[3410]", "[9999]")
        _, manifest = self.auto(guides=self.guides(other))
        entry = manifest["bosses"][0]
        self.assertEqual(sorted(entry["candidates"]), sorted(mb.VARIANTS))
        self.assertIsNone(entry["guide"])
        self.assertEqual(entry["pick"], "medium")

    def test_a_guide_whose_portrait_is_not_in_the_folder_is_said_so(self):
        drawn = []
        with mock.patch.object(mb, "draw_sheet", lambda rows, path: drawn.extend(rows)):
            _, manifest = self.auto(guides=self.guides(image=False))
        entry = manifest["bosses"][0]
        self.assertEqual(sorted(entry["candidates"]), sorted(mb.VARIANTS))
        self.assertEqual(entry["guide"]["image"], None)
        self.assertIn("UI-EJ-BOSS-Ancient Stone Keeper not in", drawn[0][0])

    def test_no_guides_file_is_no_guides(self):
        folder, path = self.guides()
        os.remove(path)
        _, manifest = self.auto(guides=(folder, path))
        self.assertEqual(sorted(manifest["bosses"][0]["candidates"]), sorted(mb.VARIANTS))

    def test_the_guide_image_is_found_whatever_its_case_or_format(self):
        folder, path = self.guides(name="ui-ej-boss-ancient stone keeper.blp.png")
        self.assertIsNone(mb.find_guide_image(folder, {"name": "UI-EJ-BOSS-Ancient Stone Keeper"}))
        os.rename(os.path.join(folder, "ui-ej-boss-ancient stone keeper.blp.png"),
                  os.path.join(folder, "ui-ej-boss-ancient stone keeper.blp"))
        self.assertEqual(mb.find_guide_image(folder, {"name": "UI-EJ-BOSS-Ancient Stone Keeper"}),
                         os.path.join(folder, "ui-ej-boss-ancient stone keeper.blp"))

    def test_like_can_be_picked_and_wired(self):
        self.auto(picks={"Tidemistress Ca'zass": mb.LIKE}, guides=self.guides())
        self.assertEqual(self.wire(), ["Tidemistress Ca'zass -> UIEJBossTidemistressCaZass.png "
                                       "(like)"])
        self.assertEqual(self.read_picks()[0]["variant"], mb.LIKE)

    # In-game picks: SavedVariables.PortraitGuidePicks = { [encounterID] = fileID },
    # a catalog file id each; the catalog says which portrait that is.

    def picked(self, picks, generated=None, catalog=None, image=True, **kwargs):
        folder, path = self.guides(generated)
        cat = os.path.join(os.path.dirname(path), "PortraitGuideCatalog.lua")
        with open(cat, "w", newline="", encoding="utf-8") as fh:
            fh.write(CATALOG_LUA if catalog is None else catalog)
        if image:
            guide_from(figure(), figure_crop(500)).save(
                os.path.join(folder, "UI-EJ-BOSS-Rotgrip.png"))
        return self.auto(guides=(folder, path, cat), guide_picks=picks, **kwargs)

    def test_a_pick_overrides_the_generated_guide_and_is_trusted(self):
        # the generated guide is a family match, framing at best; the pick wins
        # and, being the maintainer's, is picked first
        text = GUIDES_LUA.replace('match = "model"', 'match = "family"')
        _, manifest = self.picked({3410: 607761}, generated=text)
        entry = manifest["bosses"][0]
        self.assertEqual(entry["guide"]["boss"], "Rotgrip")
        self.assertEqual(entry["guide"]["match"], "pick")
        self.assertEqual(entry["guide"]["image"], "UI-EJ-BOSS-Rotgrip.png")
        self.assertEqual(entry["pick"], mb.LIKE)

    def test_a_pick_works_for_a_boss_with_no_generated_guide(self):
        none = GUIDES_LUA.replace("[3410]", "[9999]")
        _, manifest = self.picked({3410: 607761}, generated=none)
        entry = manifest["bosses"][0]
        self.assertEqual(entry["guide"]["file"], 607761)
        self.assertIn(mb.LIKE, entry["candidates"])

    def test_a_pick_for_another_boss_changes_nothing(self):
        _, manifest = self.picked({9999: 607761})
        self.assertEqual(manifest["bosses"][0]["guide"]["boss"], "Ancient Stone Keeper")

    def test_a_pick_whose_portrait_is_missing_is_reported_not_fatal(self):
        drawn = []
        with mock.patch.object(mb, "draw_sheet", lambda rows, path: drawn.extend(rows)):
            _, manifest = self.picked({3410: 607761}, image=False)
        entry = manifest["bosses"][0]
        self.assertIsNone(entry["guide"]["image"])
        self.assertEqual(sorted(entry["candidates"]), sorted(mb.VARIANTS))
        self.assertIn("UI-EJ-BOSS-Rotgrip not in", drawn[0][0])

    def test_a_pick_not_in_the_catalog_is_reported_and_the_generated_guide_stands(self):
        drawn = []
        with mock.patch.object(mb, "draw_sheet", lambda rows, path: drawn.extend(rows)):
            _, manifest = self.picked({3410: 12345})
        self.assertEqual(manifest["bosses"][0]["guide"]["boss"], "Ancient Stone Keeper")
        self.assertIn("pick 12345 not in the catalog", drawn[0][0])

    def test_picks_are_read_from_the_saved_variables(self):
        self.shoot(((3410, "A"),), guide_picks={3410: 607761, 3412: 5})
        self.assertEqual(mb.read_portrait_guide_picks(self.sv), {3410: 607761, 3412: 5})
        self.shoot(((3410, "A"),))
        self.assertEqual(mb.read_portrait_guide_picks(self.sv), {})
        self.shoot(((3410, "A"),), guide_picks={})
        self.assertEqual(mb.read_portrait_guide_picks(self.sv), {})

    def test_the_catalog_is_read_by_file_id(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "PortraitGuideCatalog.lua")
            with open(path, "w", newline="", encoding="utf-8") as fh:
                fh.write(CATALOG_LUA)
            self.assertEqual(mb.read_portrait_catalog(path),
                             {607761: {"file": 607761, "name": "UI-EJ-BOSS-Rotgrip",
                                       "boss": "Rotgrip"},
                              607805: {"file": 607805, "name": "UI-EJ-BOSS-Verdan the Everliving",
                                       "boss": "Verdan the Everliving"}})
        self.assertEqual(mb.read_portrait_catalog("/nonexistent/x.lua"), {})

    def test_picking_like_without_a_guide_refuses(self):
        with self.assertRaises(SystemExit) as caught:
            self.auto(picks={"Tidemistress Ca'zass": mb.LIKE})
        self.assertIn("available", str(caught.exception))


# data/PortraitGuides.lua as the design fixes it: CRLF, the facade line, a
# header comment, one entry per line.
GUIDES_LUA = (
    'select(2, ...).SetupGlobalFacade()\n'
    '\n'
    '--[[\n'
    '\tRetail portraits to line a new cut up against, per encounterID.\n'
    '\tPortraitGuides = { ... } in a comment does not count.\n'
    ']]\n'
    'PortraitGuides = {\n'
    '\t[3410] = { file = 607538, boss = "Ancient Stone Keeper", '
    'name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, '
    '-- Tidemistress Ca\'zass (Maw of Souls)\n'
    '\t[3412] = { file = 1, boss = "Skycap\'n \\"Kragg\\"", name = "UI-EJ-BOSS-Skycapn Kragg", '
    'match = "skin" }, -- Bjork (Scarlet Monastery)\n'
    '}\n').replace("\n", "\r\n")


CATALOG_LUA = (
    'select(2, ...).SetupGlobalFacade()\n'
    '\n'
    'PortraitGuideCatalog = {\n'
    '\t{ file = 607761, name = "UI-EJ-BOSS-Rotgrip", boss = "Rotgrip" },\n'
    '\t{ file = 607805, name = "UI-EJ-BOSS-Verdan the Everliving", '
    'boss = "Verdan the Everliving" },\n'
    '}\n').replace("\n", "\r\n")


class ReadGuidesTest(unittest.TestCase):
    def read(self, text):
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "PortraitGuides.lua")
            with open(path, "w", newline="", encoding="utf-8") as fh:
                fh.write(text)
            return mb.read_portrait_guides(path)

    def test_reads_the_designs_format(self):
        guides = self.read(GUIDES_LUA)
        self.assertEqual(sorted(guides), [3410, 3412])
        self.assertEqual(guides[3410], {"file": 607538, "boss": "Ancient Stone Keeper",
                                        "name": "UI-EJ-BOSS-Ancient Stone Keeper",
                                        "match": "model"})
        self.assertEqual(guides[3412]["boss"], 'Skycap\'n "Kragg"')

    def test_an_empty_table_is_no_guides(self):
        self.assertEqual(self.read("select(2, ...).SetupGlobalFacade()\r\n"
                                   "PortraitGuides = {\r\n}\r\n"), {})

    def test_a_missing_file_is_no_guides(self):
        self.assertEqual(mb.read_portrait_guides("/nonexistent/PortraitGuides.lua"), {})

    def test_a_damaged_file_exits_with_a_message(self):
        with self.assertRaises(SystemExit) as caught:
            self.read("PortraitGuides = {\r\n\t[3410] = { file = 1, boss = \r\n}\r\n")
        self.assertIn("PortraitGuides", str(caught.exception))


if __name__ == "__main__":
    unittest.main()
