#!/usr/bin/env python3
"""Tests for tools/gen_dungeon_quests.py: the QuestieDB pin, the Era layers and the
rendered file. Every test builds its own tiny checkout; nothing reads a real one.

    python tools/test_gen_dungeon_quests.py
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import gen_dungeon_quests as gen  # noqa: E402


def tree(files):
    """Write {relative path: text} under a new temporary directory and return it."""
    root = tempfile.mkdtemp()
    for path, text in files.items():
        full = os.path.join(root, path)
        os.makedirs(os.path.dirname(full), exist_ok=True)
        with open(full, "w", encoding="utf-8", newline="") as handle:
            handle.write(text)
    return root


# The shape of QuestieDB's Era fixes: one table returned by Load(), then a second
# function holding a table per faction. Ours are not per-faction files.
FIXES = '''
function QuestieQuestFixes:Load()
    local questKeys = QuestieDB.questKeys
    return {
        [17] = { -- Uldaman Reagent Run
            [questKeys.requiredLevel] = 38, -- #2437
        },
    }
end

function QuestieQuestFixes:LoadFactionFixes()
    local questKeys = QuestieDB.questKeys
    local questFixesHorde = {
        [17] = {
            [questKeys.requiredLevel] = 99,
        },
    }
end
'''
EMPTY_FIXES = "function X:Load()\n    return {\n    }\nend\n"
ERA = {
    "data/Classic/classicQuestDB.lua":
        '[17] = {"Uldaman Reagent Run",{{1000}},{{1000}},30,42,77,'
        'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1337},\n',
    "data/Classic/classicNpcDB.lua":
        "[1000] = {'Giver',1,1,1,1,0,{[1]={{47.2,52.1}}},nil,1,nil,nil,35,\"A\",nil,0},\n",
    "data/Classic/classicItemDB.lua": "[5000] = {'Reward',nil,nil,nil,nil,{17}},\n",
    "src/corrections/Era/classicQuestFixes.lua": FIXES,
    "src/corrections/Era/classicNPCFixes.lua": EMPTY_FIXES,
    "src/corrections/Era/classicItemFixes.lua": EMPTY_FIXES,
    "support/Zones/dungeons.lua": '    [1337] = {"Uldaman",{1517,10033},3,{{3, 44.6, 12.1}}},\n',
    "support/Zones/areaIdToUiMapId.lua": "    [1] = 1426, -- Dun Morogh\n",
    "src/corrections/enum/zones.lua": "  DUN_MOROGH = 1,\n  ULDAMAN = 1337,\n",
}
SHA = "a" * 40


def era(changes):
    """The ERA checkout with some files replaced."""
    files = dict(ERA)
    files.update(changes)
    return tree(files)


class Pin(unittest.TestCase):
    def test_detached_head(self):
        self.assertEqual(gen.checkout_commit(tree({".git/HEAD": SHA + "\n"})), SHA)

    def test_through_a_ref(self):
        root = tree({".git/HEAD": "ref: refs/heads/main\n", ".git/refs/heads/main": SHA + "\n"})
        self.assertEqual(gen.checkout_commit(root), SHA)

    def test_through_packed_refs(self):
        root = tree({".git/HEAD": "ref: refs/heads/main\n",
                     ".git/packed-refs": "# pack-refs with: peeled\n%s refs/heads/other\n"
                                         "%s refs/heads/main\n" % ("b" * 40, SHA)})
        self.assertEqual(gen.checkout_commit(root), SHA)

    def test_no_checkout_is_none(self):
        self.assertIsNone(gen.checkout_commit(tree({})))

    def test_a_ref_that_leaves_the_checkout_is_none(self):
        root = tree({".git/HEAD": "ref: ../../outside\n"})
        self.assertIsNone(gen.checkout_commit(root))

    def test_wrong_commit_stops(self):
        with self.assertRaises(SystemExit):
            gen.require_pin(tree({".git/HEAD": SHA + "\n"}))

    def test_no_checkout_stops(self):
        with self.assertRaises(SystemExit):
            gen.require_pin(tree({}))

    def test_pinned_commit_passes(self):
        gen.require_pin(tree({".git/HEAD": gen.PINNED_QUESTIEDB + "\n"}))


class Rows(unittest.TestCase):
    """A comma, brace or quote inside a string is text, not structure."""

    def fields(self, row):
        root = tree({"db.lua": row + "\n"})
        return dict(gen.rows("db.lua", root))

    def test_comma_inside_a_name(self):
        f = self.fields('[1109] = {"Going, Going, Guano!",{{1000}},nil,30,33},')[1109]
        self.assertEqual(len(f), 5)
        self.assertEqual(gen.unquote(gen.field(f, 1)), "Going, Going, Guano!")
        self.assertEqual(gen.field(f, 5), "33")

    def test_escaped_quote_inside_a_name(self):
        f = self.fields("[7] = {'Zaetar\\'s Spirit, Freed',1,2},")[7]
        self.assertEqual(len(f), 3)
        self.assertEqual(gen.unquote(gen.field(f, 1)), "Zaetar's Spirit, Freed")
        f = self.fields('[8] = {"Say \\"hi\\", twice",1,2},')[8]
        self.assertEqual(gen.unquote(gen.field(f, 1)), 'Say "hi", twice')
        self.assertEqual(gen.field(f, 3), "2")

    def test_comma_and_brace_inside_a_nested_table_string(self):
        f = self.fields('[9] = {"Name",{{1000}},nil,1,2,0,nil,{"Kill one, then {two.","Rest."},nil,5},')[9]
        self.assertEqual(len(f), 10)
        self.assertEqual(gen.field(f, 8), '{"Kill one, then {two.","Rest."}')
        self.assertEqual(gen.field(f, 10), "5")

    def test_a_quest_with_a_comma_in_its_name_is_loaded(self):
        gen.QDB_ROOT = era({
            "data/Classic/classicQuestDB.lua":
                '[17] = {"Going, Going, Guano!",{{1000}},{{1000}},30,42,77,'
                'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1337},\n',
        })
        q = gen.load_era({})[1][1337][0]
        self.assertEqual((q["name"], q["level"], q["minLevel"]), ("Going, Going, Guano!", 42, 38))


class EraLayers(unittest.TestCase):
    def test_faction_fixes_are_not_folded(self):
        gen.QDB_ROOT = tree({"fixes.lua": FIXES})
        self.assertEqual(gen.corrections("fixes.lua", stop_at=gen.FACTION_FIXES)[17]["requiredLevel"], "38")
        # Without the cut the Horde half wins, which is the bug this guards.
        self.assertEqual(gen.corrections("fixes.lua")[17]["requiredLevel"], "99")

    def test_era_quest_takes_the_correction(self):
        gen.QDB_ROOT = tree(ERA)
        areas, by_area = gen.load_era({1000: 4242})
        self.assertEqual(areas["Uldaman"][0], 1337)
        q = by_area[1337][0]
        want = {"id": 17, "name": "Uldaman Reagent Run", "level": 42, "minLevel": 38,
                "side": "Alliance", "startedBy": "Giver", "startedById": 1000,
                "startedByDisplay": 4242, "startZone": "Dun Morogh",
                "startZoneMap": 1426, "rewards": [5000]}
        for key, value in want.items():
            self.assertEqual(q[key], value, key)

    def test_symbolic_values_in_a_correction(self):
        gen.QDB_ROOT = era({
            "src/corrections/Era/classicQuestFixes.lua":
                "function X:Load()\n    return {\n        [17] = {\n"
                "            [questKeys.requiredRaces] = raceIDs.ALL_HORDE,\n"
                "            [questKeys.zoneOrSort] = zoneIDs.ULDAMAN,\n"
                "        },\n    }\nend\n",
            "src/corrections/Era/classicNPCFixes.lua":
                "function X:Load()\n    return {\n        [1000] = {\n"
                "            [npcKeys.zoneID] = zoneIDs.DUN_MOROGH,\n"
                "        },\n    }\nend\n",
            "data/Classic/classicQuestDB.lua":
                '[17] = {"Uldaman Reagent Run",{{1000}},{{1000}},30,42,77,'
                'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1},\n',
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,nil,nil,1337,nil,nil,35,\"A\",nil,0},\n",
        })
        q = gen.load_era({})[1][1337][0]
        self.assertEqual(q["side"], "Horde")
        self.assertEqual(q["startZone"], "Dun Morogh")

    def test_a_sort_key_is_not_an_area(self):
        gen.QDB_ROOT = era({
            "src/corrections/Era/classicQuestFixes.lua":
                "function X:Load()\n    return {\n        [17] = {\n"
                "            [questKeys.zoneOrSort] = sortKeys.WARLOCK,\n"
                "        },\n    }\nend\n",
        })
        self.assertEqual(gen.load_era({})[1], {})

    def test_a_negative_sort_is_not_an_area(self):
        gen.QDB_ROOT = era({
            "data/Classic/classicQuestDB.lua":
                '[17] = {"Uldaman Reagent Run",{{1000}},{{1000}},30,42,77,'
                'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,-262},\n',
        })
        self.assertEqual(gen.load_era({})[1], {})

    def test_also_under_keeps_a_refiled_quest_in_its_dungeon(self):
        refiled = ("function X:Load()\n    return {\n        [17] = {\n"
                   "            [questKeys.zoneOrSort] = %s,\n        },\n    }\nend\n")
        was = gen.ALSO_UNDER
        try:
            gen.ALSO_UNDER = {17: "uldaman"}        # matched whatever the capitals
            for target in ("sortKeys.WARLOCK", "zoneIDs.DUN_MOROGH"):
                gen.QDB_ROOT = era({"src/corrections/Era/classicQuestFixes.lua": refiled % target})
                by_area = gen.load_era({})[1]
                self.assertEqual([q["id"] for q in by_area[1337]], [17], target)
            gen.ALSO_UNDER = {17: "No Such Dungeon"}
            with self.assertRaises(SystemExit):
                gen.load_era({})
        finally:
            gen.ALSO_UNDER = was

    def test_also_under_is_only_the_two_ruled_on(self):
        self.assertEqual(gen.ALSO_UNDER, {7463: "Dire Maul", 4146: "The Temple of Atal'Hakkar"})

    def test_a_continent_is_not_a_start_zone(self):
        gen.QDB_ROOT = era({
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,{[10074]={{47.2,52.1}}},nil,10074,nil,nil,35,\"A\",nil,0},\n",
            "support/Zones/areaIdToUiMapId.lua":
                "    [1] = 1426, -- Dun Morogh\n    [10074] = 1415, -- Eastern Kingdoms\n",
            "src/corrections/enum/zones.lua":
                "  EASTERN_KINGDOMS = 10074,\n  DUN_MOROGH = 1,\n  ULDAMAN = 1337,\n",
        })
        q = gen.load_era({})[1][1337][0]
        self.assertEqual(q["startedBy"], "Giver")
        self.assertIsNone(q["startZone"])
        self.assertIsNone(q["startZoneMap"])

    def test_synthetic_dungeon_ids_are_skipped_and_lowest_wins(self):
        gen.QDB_ROOT = era({
            "support/Zones/dungeons.lua":
                '    [6066] = {"Uldaman",{10077},3,{{3, 1, 1}}}, -- a later version\n'
                '    [1337] = {"Uldaman",{1517,10033},3,{{3, 44.6, 12.1}}},\n'
                '    -- [7307] = {"Commented Out",nil,51,{{51, 1, 1}}},\n'
                '    [10001] = {"Uldaman",nil,3,{{3, 1, 1}}},\n'
                '    [15475] = {"Demon Fall Canyon",nil,331,{{331, 84.7, 74.4}}},\n',
        })
        areas = gen.load_era({})[0]
        self.assertEqual(areas, {"Uldaman": [1337, 1517, 10033]})


BODY = "\r\n".join([
    "", 'QuestService.Register("Uldaman", {', "\t{",
    "\t\tid = 17,", '\t\tname = "Uldaman Reagent Run",', "\t\tlevel = 42,",
    "\t\tminLevel = 38,", '\t\tside = "Alliance",', '\t\tstartedBy = "Giver",',
    '\t\tstartZone = "Dun Morogh",', "\t\tstartZoneMap = 1426,",
    "\t\tstartedById = 1000,", "\t\tstartedByDisplay = 4242,",
    "\t\trewards = { 5000 },", "\t},", "})", ""])


class Render(unittest.TestCase):
    def quest(self):
        gen.QDB_ROOT = tree(ERA)
        return gen.load_era({1000: 4242})[1][1337][0]

    def test_body_shape_is_unchanged(self):
        out = gen.render("Uldaman", [self.quest()])
        self.assertEqual(out.split("select(2, ...).SetupGlobalFacade()\r\n", 1)[1], BODY)

    def test_header_credits_questiedb_and_gpl(self):
        out = gen.render("Uldaman", [self.quest()])
        self.assertIn("QuestieDB (https://github.com/Questie/QuestieDB)", out)
        self.assertIn(gen.PINNED_QUESTIEDB, out)
        self.assertIn("GNU General Public License v3.0", out)
        self.assertNotIn("All rights reserved", out)
        self.assertNotIn("\n", out.replace("\r\n", ""))     # CRLF throughout

    def test_coverage_counts(self):
        self.assertEqual(gen.coverage([self.quest()]),
                         [("quests", 1), ("with a giver", 1), ("with a start map", 1)])


if __name__ == "__main__":
    unittest.main()
