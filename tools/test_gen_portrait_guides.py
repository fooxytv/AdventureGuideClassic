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


if __name__ == "__main__":
    unittest.main()
