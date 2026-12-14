"""Tests for gen_portrait_guides.py.

    python3 tools/test_gen_portrait_guides.py

The matches here are written out in full, in the shape the matching run
writes, so the tests say exactly which candidate each rule is meant to pick.
"""
import json
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_portrait_guides as gen  # noqa: E402
import make_bossportrait as mb  # noqa: E402


def candidate(kind, creature, file_id, file_name=None, encounter=None):
    return {"retailCreature": creature, "retailEncounter": encounter or creature,
            "retailInstance": "Somewhere", "journalEncounterID": 1,
            "retailDisplay": 1, "fileID": file_id,
            "fileName": file_name or "interface/encounterjournal/ui-ej-boss-%s.blp"
            % creature.lower().replace("'", ""),
            "kind": kind, "ourDisplay": 1}


def boss(name, instance, *candidates):
    return {"name": name, "instance": instance, "portrait": None, "file": "x.lua",
            "npcs": [], "displays": [], "displayModels": {},
            "candidates": list(candidates), "notes": []}


# The matching run's real shape: keyed by encounterID as a string.
MATCHES = {
    "3479": boss("Min'loth the Serpent", "Zul'Farrak",
                 candidate("same model+skin", "Chief Ukorz Sandscalp", 607570),
                 candidate("same model", "Ruuzlu", 1)),
    "3412": boss("Bjork", "Scarlet Monastery",
                 candidate("same creature family (model path)", "Somebody", 2),
                 candidate("same model", "Magistrate Barthilas", 607697)),
    "3452": boss("Twilight Commander Zarmok", "Somewhere",
                 candidate("same model+skin", "Skycap'n Kragg", 607782,
                           "interface/encounterjournal/ui-ej-boss-skycapn kragg.blp")),
    "3301": boss("Mana Elemental", "City of Dalaran"),
    "noEncounterID:Bandalar": boss("Bandalar", "Somewhere",
                                   candidate("same model", "Someone", 3)),
    "476": boss('Malor "the" Zealous', "Stratholme",
                candidate("same race body (humanoid)", "A Human", 4),
                candidate("same name", "Malor the Zealous", 5),
                candidate("same model (retail HD remake)", "Remade", 6)),
}

EXPECTED_ENTRIES = (
    '\t[476] = { file = 5, boss = "Malor the Zealous", name = "UI-EJ-BOSS-Malor the Zealous", '
    'match = "name" }, -- Malor "the" Zealous (Stratholme)\r\n'
    '\t[3412] = { file = 607697, boss = "Magistrate Barthilas", '
    'name = "UI-EJ-BOSS-Magistrate Barthilas", match = "model" }, -- Bjork (Scarlet Monastery)\r\n'
    '\t[3452] = { file = 607782, boss = "Skycap\'n Kragg", name = "UI-EJ-BOSS-Skycapn Kragg", '
    'match = "skin" }, -- Twilight Commander Zarmok (Somewhere)\r\n'
    '\t[3479] = { file = 607570, boss = "Chief Ukorz Sandscalp", '
    'name = "UI-EJ-BOSS-Chief Ukorz Sandscalp", match = "skin" }, '
    '-- Min\'loth the Serpent (Zul\'Farrak)\r\n')

SEED = (
    'select(2, ...).SetupGlobalFacade()\r\n'
    '\r\n'
    '--[[\r\n\tan older header\r\n]]\r\n'
    'PortraitGuides = {\r\n'
    '\t[3412] = { file = 9, boss = "Old", name = "UI-EJ-BOSS-Old", match = "model" }, '
    '-- Bjork (Scarlet Monastery)\r\n'
    '\t[3494] = { file = 607538, boss = "Ancient Stone Keeper", '
    'name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, -- Plunder (The Hall of Thanes)\r\n'
    '}\r\n')


class GenerateTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.matches = os.path.join(tmp.name, "matches.json")
        self.out = os.path.join(tmp.name, "PortraitGuides.lua")
        self.write_matches(MATCHES)

    def write_matches(self, matches):
        with open(self.matches, "w", encoding="utf-8") as fh:
            json.dump(matches, fh)

    def generate(self):
        return gen.generate(self.matches, self.out)

    def text(self):
        with open(self.out, newline="", encoding="utf-8") as fh:
            return fh.read()

    def test_writes_the_designs_format(self):
        self.generate()
        text = self.text()
        self.assertTrue(text.startswith("select(2, ...).SetupGlobalFacade()\r\n\r\n--[[\r\n"))
        self.assertIn("\r\nPortraitGuides = {\r\n" + EXPECTED_ENTRIES + "}\r\n", text)
        self.assertTrue(text.endswith("}\r\n"))
        self.assertNotIn("\n", text.replace("\r\n", ""))

    def test_reads_back_with_the_cutters_reader(self):
        self.generate()
        guides = mb.read_portrait_guides(self.out)
        self.assertEqual(sorted(guides), [476, 3412, 3452, 3479])
        self.assertEqual(guides[3452], {"file": 607782, "boss": "Skycap'n Kragg",
                                        "name": "UI-EJ-BOSS-Skycapn Kragg", "match": "skin"})

    def test_kinds_map_to_the_designs_match_values(self):
        self.assertEqual(gen.MATCH_KINDS["same model+skin"], "skin")
        self.assertEqual(gen.MATCH_KINDS["same model"], "model")
        self.assertEqual(gen.MATCH_KINDS["same model (retail HD remake)"], "model")
        self.assertEqual(gen.MATCH_KINDS["same name"], "name")
        self.assertEqual(gen.MATCH_KINDS["same race body (humanoid)"], "race")
        self.assertEqual(gen.MATCH_KINDS["same creature family (model path)"], "family")
        self.assertEqual(gen.MATCH_KINDS["same display"], "display")

    def test_the_best_kind_wins_whatever_the_order(self):
        # Bjork lists the family match first; the same model beats it
        self.generate()
        self.assertEqual(mb.read_portrait_guides(self.out)[3412]["boss"], "Magistrate Barthilas")

    def test_a_display_match_beats_every_other(self):
        matches = dict(MATCHES)
        matches["3412"] = boss("Bjork", "Scarlet Monastery",
                               candidate("same model+skin", "Skin", 1),
                               candidate("same display", "Display", 2))
        self.write_matches(matches)
        self.generate()
        self.assertEqual(mb.read_portrait_guides(self.out)[3412]["match"], "display")

    def test_bosses_with_no_candidate_or_no_encounter_are_skipped(self):
        self.generate()
        guides = mb.read_portrait_guides(self.out)
        self.assertNotIn(3301, guides)
        self.assertNotIn("Bandalar", self.text())

    def test_an_unknown_kind_refuses(self):
        self.write_matches({"1": boss("A", "B", candidate("same vibe", "C", 1))})
        with self.assertRaises(SystemExit) as caught:
            self.generate()
        self.assertIn("same vibe", str(caught.exception))
        self.assertFalse(os.path.exists(self.out))

    def test_is_idempotent(self):
        self.assertTrue(self.generate())
        first = self.text()
        self.assertFalse(self.generate())
        self.assertEqual(self.text(), first)

    def test_keeps_entries_the_matches_do_not_cover(self):
        # Plunder already has a portrait, so the matching run leaves him out;
        # his seed guide must survive, and Bjork's old one is replaced.
        with open(self.out, "w", newline="", encoding="utf-8") as fh:
            fh.write(SEED)
        self.generate()
        guides = mb.read_portrait_guides(self.out)
        self.assertEqual(guides[3494]["boss"], "Ancient Stone Keeper")
        self.assertEqual(guides[3412]["boss"], "Magistrate Barthilas")
        self.assertIn('\t[3494] = { file = 607538, boss = "Ancient Stone Keeper", '
                      'name = "UI-EJ-BOSS-Ancient Stone Keeper", match = "model" }, '
                      '-- Plunder (The Hall of Thanes)\r\n', self.text())
        self.assertNotIn("an older header", self.text())
        self.assertFalse(self.generate())

    def seed(self, *lines):
        with open(self.out, "w", newline="", encoding="utf-8") as fh:
            fh.write(SEED[:SEED.rindex("}\r\n")] + "".join(lines) + "}\r\n")

    def test_a_hand_entry_missing_fields_is_kept_verbatim(self):
        line = '\t[3500] = { file = 1, boss = "Half Done" }, -- hand, no match yet\r\n'
        self.seed(line)
        self.generate()
        self.assertIn(line, self.text())
        self.assertFalse(self.generate())

    def test_an_override_survives_even_when_the_matches_cover_it(self):
        # Bjork is in MATCHES; marked as an override, the hand entry stays.
        line = ('\t[3412] = { file = 9, boss = "Old", name = "UI-EJ-BOSS-Old", '
                'match = "model" }, -- Bjork, override: frames him better\r\n')
        with open(self.out, "w", newline="", encoding="utf-8") as fh:
            fh.write(SEED.replace(SEED.splitlines(True)[6], line))
        self.generate()
        self.assertEqual(mb.read_portrait_guides(self.out)[3412]["boss"], "Old")
        self.assertIn(line, self.text())
        self.assertFalse(self.generate())

    def test_the_header_says_how_to_override(self):
        self.generate()
        self.assertIn('"override"', self.text()[:self.text().index("PortraitGuides =")])

    def test_the_portrait_name_keeps_retails_capitals(self):
        self.assertEqual(gen.portrait_name("interface/encounterjournal/ui-ej-boss-skycapn kragg.blp",
                                           "Skycap'n Kragg"), "UI-EJ-BOSS-Skycapn Kragg")
        # no creature name that fits: the file's own spelling
        self.assertEqual(gen.portrait_name("interface/encounterjournal/ui-ej-boss-odd_one.blp",
                                           "Someone Else"), "UI-EJ-BOSS-odd_one")

    def test_reads_the_briefs_sample_shape_too(self):
        self.write_matches({"3494": {
            "instance": "The Hall of Thanes", "boss": "Plunder", "display": 142840,
            "candidates": [{"kind": "model", "retail_boss": "Ancient Stone Keeper",
                            "file_id": 607538,
                            "file_name": "UI-EJ-BOSS-Ancient Stone Keeper.blp"}]}})
        self.generate()
        self.assertEqual(mb.read_portrait_guides(self.out)[3494],
                         {"file": 607538, "boss": "Ancient Stone Keeper",
                          "name": "UI-EJ-BOSS-Ancient Stone Keeper", "match": "model"})
        self.assertIn("-- Plunder (The Hall of Thanes)", self.text())


LISTFILE = (
    "521744;interface/encounterjournal/ui-ej-boss-default.blp\n"
    "607761;interface/encounterjournal/ui-ej-boss-rotgrip.blp\n"
    "522230;interface/encounterjournal/ui-ej-boss-grilek.blp\n"
    "607664;interface/encounterjournal/ui-ej-boss-gonks-aspect.blp\n"
    "5875512;interface/encounterjournal/ui-ej-boss-sneed.blp\n"
    "607900;interface/encounterjournal/ui-ej-boss-skycapn kragg.blp\n"
    "607901;interface/encounterjournal/ui-ej-boss-skycapn kragg.png\n"
    "607902;interface/encounterjournal/ui-ej-bosstextures/other.blp\n")

NAMES = (
    "Name_lang,Description_lang,ID,JournalEncounterID,CreatureDisplayInfoID,FileDataID,"
    "OrderIndex,UiModelSceneID\n"
    "Rotgrip,,1,1,1,607761,0,9\n"
    "\"Gri'lek\",,2,2,1,522230,0,9\n"
    "\"Skycap'n Kragg\",,3,3,1,607900,0,9\n"
    "Second Creature,,4,4,1,607761,1,9\n"
    "Nobody,,5,5,1,0,0,9\n")


class CatalogTest(unittest.TestCase):
    def build(self, **kwargs):
        return gen.catalog_entries(LISTFILE.splitlines(), NAMES.splitlines(), **kwargs)

    def test_the_rule_is_a_named_constant(self):
        self.assertEqual(gen.CATALOG_MAX_FILE_ID, 1000000)

    def test_keeps_only_boss_portraits_below_the_threshold_without_the_placeholder(self):
        files = [e["file"] for e in self.build()]
        self.assertEqual(sorted(files), [522230, 607664, 607761, 607900])

    def test_a_higher_threshold_lets_newer_art_in(self):
        self.assertIn(5875512, [e["file"] for e in self.build(max_file_id=10 ** 8)])

    def test_the_default_art_is_never_in_it(self):
        self.assertNotIn(521744, [e["file"] for e in self.build(max_file_id=10 ** 8)])

    def test_names_come_from_the_journal_and_fall_back_to_the_file_name(self):
        by_file = {e["file"]: e for e in self.build()}
        self.assertEqual(by_file[607761], {"file": 607761, "name": "UI-EJ-BOSS-Rotgrip",
                                           "boss": "Rotgrip"})
        self.assertEqual(by_file[522230]["boss"], "Gri'lek")
        self.assertEqual(by_file[607900]["name"], "UI-EJ-BOSS-Skycapn Kragg")
        # no journal row: derived from the file name
        self.assertEqual(by_file[607664]["boss"], "Gonks Aspect")
        self.assertEqual(by_file[607664]["name"], "UI-EJ-BOSS-gonks-aspect")

    def test_sorted_by_boss(self):
        bosses = [e["boss"] for e in self.build()]
        self.assertEqual(bosses, sorted(bosses, key=str.lower))

    def test_renders_crlf_and_reads_back_with_the_cutters_reader(self):
        text = gen.render_catalog(self.build())
        self.assertTrue(text.startswith("select(2, ...).SetupGlobalFacade()\r\n"))
        self.assertIn("\r\nPortraitGuideCatalog = {\r\n", text)
        self.assertIn("1000000", text)
        self.assertNotIn("\n", text.replace("\r\n", ""))
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "PortraitGuideCatalog.lua")
            with open(path, "w", newline="", encoding="utf-8") as fh:
                fh.write(text)
            read = mb.read_portrait_catalog(path)
        self.assertEqual(sorted(read), [522230, 607664, 607761, 607900])
        self.assertEqual(read[522230]["boss"], "Gri'lek")

    def test_a_name_with_quotes_survives(self):
        text = gen.render_catalog([{"file": 1, "name": "UI-EJ-BOSS-X", "boss": 'A "B" \\C'}])
        with tempfile.TemporaryDirectory() as tmp:
            path = os.path.join(tmp, "c.lua")
            with open(path, "w", newline="", encoding="utf-8") as fh:
                fh.write(text)
            self.assertEqual(mb.read_portrait_catalog(path)[1]["boss"], 'A "B" \\C')

    def test_writing_twice_changes_nothing(self):
        with tempfile.TemporaryDirectory() as tmp:
            lf, names, out = (os.path.join(tmp, n) for n in ("l.csv", "n.csv", "c.lua"))
            for path, text in ((lf, LISTFILE), (names, NAMES)):
                with open(path, "w", encoding="utf-8") as fh:
                    fh.write(text)
            self.assertTrue(gen.generate_catalog(lf, names, out))
            self.assertFalse(gen.generate_catalog(lf, names, out))


def silhouette(left, right, top=8, bottom=64, soft=0):
    """A 128x64 portrait with an opaque box (`soft` alpha if given)."""
    from PIL import Image
    im = Image.new("RGBA", (128, 64), (0, 0, 0, 0))
    im.paste((200, 100, 50, soft or 255), (left, top, right, bottom))
    return im


class AverageTest(unittest.TestCase):
    def folder(self, tmp, shots):
        """A folder of portraits named as the catalog says; returns the catalog."""
        catalog = []
        for i, (name, im) in enumerate(shots):
            im.save(os.path.join(tmp, name + ".png"))
            catalog.append({"file": i + 1, "name": name, "boss": name})
        return catalog

    def staggered(self, tmp):
        """Ten portraits whose left edge steps 4px apart, so coverage climbs
        from 10% at x=8 to 100% at x=44 and stays there to x=100."""
        return self.folder(tmp, [("UI-EJ-BOSS-%d" % i, silhouette(8 + 4 * i, 100))
                                 for i in range(10)])

    def test_the_guide_is_white_contour_lines_at_four_times_the_size(self):
        with tempfile.TemporaryDirectory() as tmp:
            im, used = gen.average_portrait(tmp, self.staggered(tmp))
        s = gen.AVERAGE_SCALE
        self.assertEqual((used, im.size), (10, (128 * s, 64 * s)))
        self.assertEqual(s, 4)
        px = im.load()
        self.assertEqual(px[200, 200][:3], (255, 255, 255))
        # a typical boss's edge (50%, x about 20) is the crisp line...
        line50 = max(px[x, 200][3] for x in range(100, 124))
        self.assertGreaterEqual(line50, 200)
        # ...the 90% line is fainter, the 10% line fainter still
        line90 = max(px[x, 200][3] for x in range(160, 190))
        line10 = max(px[x, 200][3] for x in range(14, 50))
        self.assertTrue(line50 > line90 > line10 > 0, (line50, line90, line10))
        # inside the 50% line is a very light fill, not a blob
        fill = px[300, 200][3]
        self.assertTrue(0 < fill <= 60, fill)
        # nothing above every head, nor right of every right edge
        self.assertEqual(px[200, 4][3], 0)
        self.assertEqual(px[4 * 126, 200][3], 0)

    def test_the_lines_are_not_the_filled_average(self):
        with tempfile.TemporaryDirectory() as tmp:
            im, _ = gen.average_portrait(tmp, self.staggered(tmp))
        # the old guide was opaque everywhere every portrait was
        self.assertLess(im.getchannel("A").getextrema()[1], 256)
        self.assertLessEqual(im.load()[4 * 80, 4 * 40][3], 60)

    def test_a_larger_two_to_one_portrait_is_resized_and_others_are_skipped(self):
        from PIL import Image
        big = silhouette(0, 64).resize((256, 128))
        with tempfile.TemporaryDirectory() as tmp:
            catalog = self.folder(tmp, [("UI-EJ-BOSS-A", big),
                                        ("UI-EJ-BOSS-Square", Image.new("RGBA", (64, 64)))])
            catalog.append({"file": 99, "name": "UI-EJ-BOSS-Missing", "boss": "Missing"})
            im, used = gen.average_portrait(tmp, catalog)
        self.assertEqual(used, 1)
        self.assertEqual(im.size, (128 * gen.AVERAGE_SCALE, 64 * gen.AVERAGE_SCALE))

    def test_an_empty_folder_refuses(self):
        with tempfile.TemporaryDirectory() as tmp:
            with self.assertRaises(SystemExit):
                gen.average_portrait(tmp, [{"file": 1, "name": "UI-EJ-BOSS-A", "boss": "A"}])


if __name__ == "__main__":
    unittest.main()
