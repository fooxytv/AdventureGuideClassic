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
# Quest 17 is started by NPC 1000, finished at object 2000 and needs quest 16, which is
# filed outside the dungeon; its preQuestGroup names a quest the table does not have.
# Quest 18 is started by object 2000 and quest 19 by item 5000.
ERA = {
    "data/Classic/classicQuestDB.lua":
        '[16] = {"The Quest Before",{{1000}},{{1000}},1,5,0,'
        'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1},\n'
        '[17] = {"Uldaman Reagent Run",{{1000}},{nil,{2000}},30,42,77,'
        'nil,{"Bring reagents."},nil,nil,nil,{999},{16},nil,nil,nil,1337},\n'
        '[18] = {"Posted",{nil,{2000}},{{1000}},30,42,0,'
        'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1337},\n'
        '[19] = {"From a Drop",{nil,nil,{5000}},{{1000}},30,42,0,'
        'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1337},\n',
    "data/Classic/classicNpcDB.lua":
        "[1000] = {'Giver',1,1,1,1,0,{[1]={{47.2,52.1}}},nil,1,nil,nil,35,\"A\",nil,0},\n",
    "data/Classic/classicObjectDB.lua":
        '[2000] = {"Wanted Poster",nil,nil,{[1]={{30.5,71.0}}},1},\n',
    "data/Classic/classicItemDB.lua": "[5000] = {'Reward',nil,nil,nil,nil,{17}},\n",
    "src/corrections/Era/classicQuestFixes.lua": FIXES,
    "src/corrections/Era/classicNPCFixes.lua": EMPTY_FIXES,
    "src/corrections/Era/classicObjectFixes.lua": EMPTY_FIXES,
    "src/corrections/Era/classicItemFixes.lua": EMPTY_FIXES,
    "support/Zones/dungeons.lua": '    [1337] = {"Uldaman",{1517,10033},3,{{3, 44.6, 12.1}}},\n',
    "support/Zones/areaIdToUiMapId.lua": "    [1] = 1426, -- Dun Morogh\n",
    "src/corrections/enum/zones.lua": "  DUN_MOROGH = 1,\n  ULDAMAN = 1337,\n",
}
SHA = "a" * 40
# Quest 17 as the tool shipped it before the quest help fields: these keep their values.
BASE = {"id": 17, "name": "Uldaman Reagent Run", "level": 42, "minLevel": 38,
        "side": "Alliance", "startedBy": "Giver", "startedById": 1000,
        "startedByDisplay": 4242, "startZone": "Dun Morogh",
        "startZoneMap": 1426, "rewards": [5000]}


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

    def test_a_row_with_a_comment_after_it_is_read(self):
        root = tree({"db.lua": '[1] = {"One",1}, -- a note, with {braces}\n[2] = {"Two",2},\n'})
        read = dict(gen.rows("db.lua", root))
        self.assertEqual(sorted(read), [1, 2])
        self.assertEqual(read[1], ['"One"', "1"])

    def test_only_the_table_is_read(self):
        # The real files: a key table, then the data as `[[return {` ... `}]]`.
        root = tree({"db.lua": "-- AUTO GENERATED\n\nDB.keys = {\n    ['name'] = 1, -- string\n}\n\n"
                               "DB.data = [[return {\n"
                               '[1] = {"One",1},\n\n-- a comment\n[2] = {"Two",2},\n}]]\n'})
        self.assertEqual(sorted(dict(gen.rows("db.lua", root))), [1, 2])

    def test_a_line_that_is_not_a_row_stops_the_tool(self):
        for bad in ('[2] = {"Two",2}, oops',          # something after the row
                    '[2] = {"Two",{2},',              # never closed
                    '["two"] = {"Two",2},',           # not an id
                    '[2] = {"Two",\n2},'):            # a row over two lines
            root = tree({"db.lua": '[1] = {"One",1},\n%s\n[3] = {"Three",3},\n' % bad})
            with self.assertRaises(SystemExit) as stopped:
                list(gen.rows("db.lua", root))
            message = str(stopped.exception)
            self.assertIn(os.path.join(root, "db.lua"), message, bad)
            self.assertIn("line 2", message, bad)
            self.assertIn(bad.split("\n")[0], message, bad)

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
        for key, value in BASE.items():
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
        filed = [q["id"] for quests in gen.load_era({})[1].values() for q in quests]
        self.assertEqual(filed, [16, 18, 19])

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
                self.assertEqual([q["id"] for q in by_area[1337]], [17, 18, 19], target)
                # The same refiling with the quest not in the table: it is gone.
                gen.ALSO_UNDER = {}
                self.assertEqual([q["id"] for q in gen.load_era({})[1][1337]], [18, 19], target)
                gen.ALSO_UNDER = {17: "uldaman"}
            gen.ALSO_UNDER = {17: "No Such Dungeon"}
            with self.assertRaises(SystemExit):
                gen.load_era({})
        finally:
            gen.ALSO_UNDER = was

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
        # The quest help fields add lines; with those taken out the body is what it was.
        new = ("startAt", "startSide", "objective", "endedBy", "endKind", "endZone",
               "endZoneMap", "endAt", "requires")
        body = gen.render("Uldaman", [self.quest()]).split(
            "select(2, ...).SetupGlobalFacade()\r\n", 1)[1]
        kept = [line for line in body.split("\r\n")
                if line.strip().split(" = ")[0] not in new]
        self.assertEqual(len(body.split("\r\n")) - len(kept), 9)
        self.assertEqual("\r\n".join(kept), BODY)

    def test_header_credits_questiedb_and_gpl(self):
        out = gen.render("Uldaman", [self.quest()])
        self.assertIn("QuestieDB (https://github.com/Questie/QuestieDB)", out)
        self.assertIn(gen.PINNED_QUESTIEDB, out)
        self.assertIn("GNU General Public License v3.0", out)
        self.assertNotIn("All rights reserved", out)
        self.assertNotIn("\n", out.replace("\r\n", ""))     # CRLF throughout

    def test_coverage_counts(self):
        gen.QDB_ROOT = tree(ERA)
        quests = gen.load_era({})[1][1337]
        gen.mark_inside(quests, [1337, 1517])
        self.assertEqual(gen.coverage(quests), [
            ("quests", 3), ("with a giver", 3), ("with a start map", 2),
            ("with a start point", 2), ("with an objective", 1), ("with a turn-in", 3),
            ("with a turn-in point", 3), ("with a prerequisite", 1), ("started inside", 0),
            ("started by an object or item", 2), ("giver serves one faction", 1),
            ("with other givers", 0), ("handed in inside", 0)])


class Spawns(unittest.TestCase):
    def test_numeric_and_symbolic_keys(self):
        raw = "{[17] = {{46.3, 73.9}}, [zoneIDs.WESTFALL] = {{37.4, 50.6}, {37.5, 50.7}}}"
        self.assertEqual(gen.parse_spawns(raw, {"WESTFALL": 40}),
                         {17: [(46.3, 73.9)], 40: [(37.4, 50.6), (37.5, 50.7)]})

    def test_nothing(self):
        self.assertEqual(gen.parse_spawns(None, {}), {})
        self.assertEqual(gen.parse_spawns("{}", {}), {})

    def test_a_phase_is_dropped_and_an_unknown_symbol_skipped(self):
        raw = "{[zoneIDs.NOWHERE]={{1,2}},[12]={{-1,-1},{82.76,73.78,phases.ONE}}}"
        self.assertEqual(gen.parse_spawns(raw, {}), {12: [(-1.0, -1.0), (82.76, 73.78)]})

    def test_layers_remove_set_then_add(self):
        layers = [
            {5: {"spawns": "{[1]={{1,1},{2,2}},[3]={{9,9}}}"}},
            {5: {"spawns_remove": "{[1]={{1,1}}}", "spawns_add": "{[1]={{4,4}},[7]={{5,5}}}"}},
            {6: {"spawns": "{[1]={{8,8}}}"}},
        ]
        self.assertEqual(gen.fold_spawns(layers, 5, {}),
                         {1: [(2.0, 2.0), (4.0, 4.0)], 3: [(9.0, 9.0)], 7: [(5.0, 5.0)]})
        layers.append({5: {"spawns": "{[2]={{6,6}}}"}})
        self.assertEqual(gen.fold_spawns(layers, 5, {}), {2: [(6.0, 6.0)]})


MAPS = {17: 1413, 40: 1436, 1584: 243}


class Point(unittest.TestCase):
    def test_first_spawn_in_own_zone(self):
        spawns = {17: [(46.3, 73.9)], 40: [(37.4, 50.6), (37.5, 50.7)]}
        self.assertEqual(gen.pick_point(spawns, 40, MAPS), (40, (37.4, 50.6)))

    def test_own_zone_without_spawn_gives_no_point(self):
        self.assertEqual(gen.pick_point({17: [(46.3, 73.9)]}, 40, MAPS), (40, None))

    def test_instance_placeholder_is_not_a_point(self):
        self.assertEqual(gen.pick_point({1584: [(-1, -1)]}, 1584, MAPS), (1584, None))
        self.assertEqual(gen.pick_point({40: [(-1, -1), (3.0, 4.0)]}, 40, MAPS), (40, (3.0, 4.0)))
        self.assertEqual(gen.pick_point({40: [(50.0, 100.5)]}, 40, MAPS), (40, None))

    def test_no_own_zone_takes_lowest_mapped_zone(self):
        spawns = {40: [(37.4, 50.6)], 17: [(46.3, 73.9)], 5: [(1.0, 1.0)]}
        self.assertEqual(gen.pick_point(spawns, None, MAPS), (17, (46.3, 73.9)))

    def test_nothing_mapped(self):
        self.assertEqual(gen.pick_point({5: [(1.0, 1.0)]}, None, MAPS), (None, None))

    def test_no_own_zone_never_takes_a_continent_or_a_zero_map(self):
        maps = {**MAPS, 10074: 1415, 2257: 0}
        spawns = {2257: [(1.0, 1.0)], 10074: [(40.0, 40.0)]}
        self.assertEqual(gen.pick_point(spawns, None, maps), (None, None))


class Small(unittest.TestCase):
    def test_fmt_coord(self):
        self.assertEqual([gen.fmt_coord(v) for v in (46.3, 35.0, 48.892, 0.0, 100.0)],
                         ["46.3", "35", "48.89", "0", "100"])

    def test_objective_text(self):
        self.assertEqual(gen.objective_text('{"Bring 5 pelts to Nara.","Then rest."}'),
                         "Bring 5 pelts to Nara. Then rest.")
        self.assertEqual(gen.objective_text('{"Kill one, then {two}."}'), "Kill one, then {two}.")
        self.assertIsNone(gen.objective_text(None))
        self.assertIsNone(gen.objective_text("{}"))
        self.assertIsNone(gen.objective_text('{""}'))

    def test_mark_inside(self):
        quests = [{"_startArea": 1517, "startAt": (1.0, 2.0)}, {"_startArea": 1, "startAt": (3.0, 4.0)}]
        gen.mark_inside(quests, [1337, 1517])
        self.assertTrue(quests[0]["startsInside"])
        self.assertNotIn("startAt", quests[0])
        self.assertNotIn("startsInside", quests[1])
        self.assertEqual(quests[1]["startAt"], (3.0, 4.0))

    def test_mark_inside_the_turn_in_and_the_other_starters(self):
        quests = [
            {"_startArea": 1, "startAt": (1.0, 2.0), "_endArea": 1517, "endAt": (5.0, 6.0),
             "endZone": "Uldaman", "endZoneMap": 230,
             "otherStarts": [{"_startArea": 1337, "startAt": (7.0, 8.0)},
                             {"_startArea": 1, "startAt": (9.0, 9.0)}]},
            {"_startArea": 1517, "_endArea": 1, "endAt": (3.0, 4.0)},
        ]
        gen.mark_inside(quests, [1337, 1517])
        first, second = quests
        self.assertTrue(first["endsInside"])
        self.assertNotIn("endAt", first)
        self.assertEqual((first["endZone"], first["endZoneMap"]), ("Uldaman", 230))    # kept
        self.assertNotIn("startsInside", first)
        self.assertEqual(first["otherStarts"][0], {"_startArea": 1337, "startsInside": True})
        self.assertEqual(first["otherStarts"][1], {"_startArea": 1, "startAt": (9.0, 9.0)})
        self.assertNotIn("endsInside", second)
        self.assertEqual(second["endAt"], (3.0, 4.0))


class NewFields(unittest.TestCase):
    """ERA: quest 17 is finished by object 2000 and needs quest 16; quest 18 is started
    by object 2000; quest 19 by item 5000."""

    def quests(self, changes=None):
        gen.QDB_ROOT = era(changes or {})
        by_area = gen.load_era({1000: 4242})[1]
        return {q["id"]: q for quests in by_area.values() for q in quests}

    def test_npc_start_gains_a_point_and_keeps_the_old_keys(self):
        q = self.quests()[17]
        self.assertEqual(q["startAt"], (47.2, 52.1))
        self.assertEqual((q["startedBy"], q["startedById"], q["startZoneMap"]), ("Giver", 1000, 1426))
        self.assertIsNone(q.get("startKind"))

    def test_object_turn_in(self):
        q = self.quests()[17]
        self.assertEqual((q["endedBy"], q["endKind"], q["endZone"], q["endZoneMap"], q["endAt"]),
                         ("Wanted Poster", "object", "Dun Morogh", 1426, (30.5, 71.0)))

    def test_npc_turn_in(self):
        q = self.quests()[18]
        self.assertEqual((q["endedBy"], q.get("endKind"), q["endZoneMap"], q["endAt"]),
                         ("Giver", None, 1426, (47.2, 52.1)))

    def test_prerequisite_is_named_even_outside_the_dungeon(self):
        self.assertEqual(self.quests()[17]["requires"], [(16, "The Quest Before")])

    def test_unnamed_prerequisite_is_dropped(self):
        self.assertFalse(self.quests()[17].get("requiresAll"))  # preQuestGroup = {999}, not in the table

    def test_object_starter(self):
        q = self.quests()[18]
        self.assertEqual((q["startedBy"], q["startKind"], q["startAt"]), ("Wanted Poster", "object", (30.5, 71.0)))
        self.assertEqual((q["startZone"], q["startZoneMap"]), ("Dun Morogh", 1426))
        self.assertIsNone(q.get("startedById"))
        self.assertIsNone(q.get("startedByDisplay"))

    def test_item_starter(self):
        q = self.quests()[19]
        self.assertEqual((q["startedBy"], q["startKind"]), ("Reward", "item"))
        self.assertIsNone(q.get("startZone"))
        self.assertIsNone(q.get("startAt"))

    def test_objective(self):
        self.assertEqual(self.quests()[17]["objective"], "Bring reagents.")
        self.assertIsNone(self.quests()[18]["objective"])

    def test_no_point_without_a_map(self):
        # The giver's zone has a name but no map id: the zone is said, the point is not.
        q = self.quests({"support/Zones/areaIdToUiMapId.lua": "    [9] = 1, -- elsewhere\n"})[17]
        self.assertEqual((q["startZone"], q["startZoneMap"]), ("Dun Morogh", None))
        self.assertIsNone(q.get("startAt"))
        self.assertIsNone(q.get("endAt"))

    def test_a_continent_gives_no_zone_and_no_point(self):
        q = self.quests({
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,{[10074]={{47.2,52.1}},[1]={{5,5}}},nil,10074,nil,nil,35,\"A\",nil,0},\n",
            "support/Zones/areaIdToUiMapId.lua":
                "    [1] = 1426, -- Dun Morogh\n    [10074] = 1415, -- Eastern Kingdoms\n",
            "src/corrections/enum/zones.lua":
                "  EASTERN_KINGDOMS = 10074,\n  DUN_MOROGH = 1,\n  ULDAMAN = 1337,\n",
        })[17]
        self.assertEqual(q["startedBy"], "Giver")
        for key in ("startZone", "startZoneMap", "startAt"):
            self.assertIsNone(q.get(key), key)

    def test_a_giver_with_no_zone_of_its_own_is_found_by_its_spawns(self):
        q = self.quests({
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,{[1]={{47.2,52.1}}},nil,0,nil,nil,35,\"A\",nil,0},\n",
        })[17]
        self.assertEqual((q["startZone"], q["startZoneMap"], q["startAt"]),
                         ("Dun Morogh", 1426, (47.2, 52.1)))

    def test_a_starter_inside_the_dungeon(self):
        quests = self.quests({
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,{[1337]={{-1,-1}}},nil,1337,nil,nil,35,\"A\",nil,0},\n",
        })
        gen.mark_inside(list(quests.values()), [1337, 1517])
        self.assertTrue(quests[17]["startsInside"])
        self.assertIsNone(quests[17].get("startAt"))
        self.assertIsNone(quests[18].get("startsInside"))   # the poster is in Dun Morogh

    def test_a_turn_in_inside_the_dungeon(self):
        # Quest 18 is handed to the Giver, who is now inside; quest 17 to the poster outside.
        quests = self.quests({
            "data/Classic/classicNpcDB.lua":
                "[1000] = {'Giver',1,1,1,1,0,{[1337]={{-1,-1}}},nil,1337,nil,nil,35,\"A\",nil,0},\n",
            "support/Zones/areaIdToUiMapId.lua": "    [1] = 1426,\n    [1337] = 230,\n",
        })
        gen.mark_inside(list(quests.values()), [1337, 1517])
        self.assertTrue(quests[18]["endsInside"])
        self.assertIsNone(quests[18].get("endAt"))
        self.assertEqual((quests[18]["endZone"], quests[18]["endZoneMap"]), ("Uldaman", 230))
        self.assertIsNone(quests[17].get("endsInside"))
        self.assertEqual(quests[17]["endAt"], (30.5, 71.0))


# Quest 17 with four givers: 1000 is the Horde's by QuestieDB's per-faction fixes, 1001
# the Alliance's by the same, 1002 is friendly to the Horde only, 1003 to both. 1004 has
# no name. 1005 is in neither list but the Alliance fix adds it.
GIVERS = {
    "data/Classic/classicQuestDB.lua":
        '[17] = {"Uldaman Reagent Run",{{1000,1001,1002,1004,1003}},{{1000}},30,42,0,'
        'nil,nil,nil,nil,nil,nil,nil,nil,nil,nil,1337},\n',
    "data/Classic/classicNpcDB.lua":
        "[1000] = {'Giver',1,1,1,1,0,{[1]={{47.2,52.1}}},nil,1,nil,nil,35,\"AH\",nil,0},\n"
        "[1001] = {'Second',1,1,1,1,0,{[2]={{10,20}},[1]={{1,1}}},nil,2,nil,nil,35,\"AH\",nil,0},\n"
        "[1002] = {'Third',1,1,1,1,0,{[10074]={{5,5}}},nil,10074,nil,nil,35,\"H\",nil,0},\n"
        "[1003] = {'Fourth',1,1,1,1,0,{[1337]={{-1,-1}}},nil,1337,nil,nil,35,\"AH\",nil,0},\n"
        "[1004] = {nil,1,1,1,1,0,nil,nil,1,nil,nil,35,\"A\",nil,0},\n"
        "[1005] = {'Fifth',1,1,1,1,0,nil,nil,2,nil,nil,35,nil,nil,0},\n",
    "src/corrections/Era/classicQuestFixes.lua":
        "function X:Load()\n    return {\n    }\nend\n\n"
        "function X:LoadFactionFixes()\n"
        "    local questFixesHorde = {\n        [17] = { -- a note\n"
        "            [questKeys.startedBy] = {{1000, 1002, 1003}},\n        },\n    }\n\n"
        "    local questFixesAlliance = {\n        [17] = {\n"
        "            [questKeys.startedBy] = {{1001, 1003, 1005}},\n        },\n"
        "        [18] = {\n            [questKeys.requiredLevel] = 99,\n        },\n    }\n\n"
        "    if UnitFactionGroup('Player') == 'Horde' then\n        return questFixesHorde\n"
        "    else\n        return questFixesAlliance\n    end\nend\n",
    "support/Zones/areaIdToUiMapId.lua":
        "    [1] = 1426,\n    [2] = 1427,\n    [10074] = 1415,\n    [1337] = 230,\n",
    "src/corrections/enum/zones.lua":
        "  DUN_MOROGH = 1,\n  BADLANDS = 2,\n  EASTERN_KINGDOMS = 10074,\n  ULDAMAN = 1337,\n",
}


class Givers(unittest.TestCase):
    def quest(self, changes=None):
        gen.QDB_ROOT = era(dict(GIVERS, **(changes or {})))
        return gen.load_era({1000: 4242, 1001: 4343})[1][1337][0]

    def test_the_faction_halves_are_read_apart(self):
        gen.QDB_ROOT = era(GIVERS)
        halves = gen.faction_corrections("src/corrections/Era/classicQuestFixes.lua")
        self.assertEqual(halves["Horde"], {17: {"startedBy": "{{1000, 1002, 1003}}"}})
        self.assertEqual(sorted(halves["Alliance"]), [17, 18])
        gen.QDB_ROOT = tree({"fixes.lua": EMPTY_FIXES})
        self.assertEqual(gen.faction_corrections("fixes.lua"), {"Alliance": {}, "Horde": {}})

    def test_the_first_starter_stays_and_says_who_it_serves(self):
        q = self.quest()
        for key, value in dict(BASE, minLevel=30, side=None).items():
            self.assertEqual(q[key], value, key)
        self.assertEqual(q["startAt"], (47.2, 52.1))
        self.assertEqual(q["startSide"], "Horde")

    def test_the_other_starters(self):
        others = self.quest()["otherStarts"]
        for other in others:
            other.pop("_startArea")
        self.assertEqual(others, [
            # In its own zone, with the first spawn there; the Alliance's by the fixes.
            {"startedBy": "Second", "startedById": 1001, "startedByDisplay": 4343,
             "startZone": "Badlands", "startZoneMap": 1427, "startAt": (10.0, 20.0),
             "startSide": "Alliance"},
            # On a continent: no zone, no point. The Horde's by the fixes.
            {"startedBy": "Third", "startedById": 1002, "startedByDisplay": None,
             "startZone": None, "startZoneMap": None, "startSide": "Horde"},
            # An instance placeholder is no point. In both halves: either faction.
            {"startedBy": "Fourth", "startedById": 1003, "startedByDisplay": None,
             "startZone": "Uldaman", "startZoneMap": 230, "startSide": None},
            # Only in the Alliance half.
            {"startedBy": "Fifth", "startedById": 1005, "startedByDisplay": None,
             "startZone": "Badlands", "startZoneMap": 1427, "startSide": "Alliance"},
        ])

    def test_without_faction_fixes_the_npc_says_who_it_serves(self):
        q = self.quest({"src/corrections/Era/classicQuestFixes.lua": EMPTY_FIXES})
        self.assertIsNone(q["startSide"])                       # 1000 is friendly to both
        self.assertEqual([(o["startedById"], o["startSide"]) for o in q["otherStarts"]],
                         [(1001, None), (1002, "Horde"), (1003, None)])

    def test_one_starter_has_no_others(self):
        gen.QDB_ROOT = tree(ERA)
        q = gen.load_era({})[1][1337][0]
        self.assertEqual(q["startSide"], "Alliance")            # the fixture's Giver is "A"
        self.assertEqual(q["otherStarts"], [])

    def test_an_object_starter_has_neither(self):
        gen.QDB_ROOT = tree(ERA)
        q = gen.load_era({})[1][1337][1]
        self.assertEqual(q["startKind"], "object")
        self.assertIsNone(q.get("startSide"))
        self.assertIsNone(q.get("otherStarts"))

    def test_the_faction_half_is_still_not_folded(self):
        # The Alliance half sets quest 18's level to 99; the entry keeps its own.
        gen.QDB_ROOT = era(GIVERS)
        self.assertEqual(gen.corrections("src/corrections/Era/classicQuestFixes.lua",
                                         stop_at=gen.FACTION_FIXES), {})

    def test_rendered(self):
        q = self.quest()
        gen.mark_inside([q], [1337])
        lines = gen.render("Uldaman", [q]).split("\r\n")
        at = lines.index('\t\tstartSide = "Horde",')
        self.assertEqual(lines[at - 1], "\t\tstartAt = { 47.2, 52.1 },")
        self.assertEqual(lines[at + 1:at + 8], [
            "\t\totherStarts = {",
            '\t\t\t{ startedBy = "Second", startZone = "Badlands", startZoneMap = 1427, '
            'startedById = 1001, startedByDisplay = 4343, startAt = { 10, 20 }, startSide = "Alliance" },',
            '\t\t\t{ startedBy = "Third", startedById = 1002, startSide = "Horde" },',
            '\t\t\t{ startedBy = "Fourth", startZone = "Uldaman", startZoneMap = 230, '
            'startedById = 1003, startsInside = true },',
            '\t\t\t{ startedBy = "Fifth", startZone = "Badlands", startZoneMap = 1427, '
            'startedById = 1005, startSide = "Alliance" },',
            "\t\t},",
            '\t\tendedBy = "Giver",'])


class RenderNew(unittest.TestCase):
    def test_new_lines_in_order_before_rewards(self):
        q = dict(BASE, startAt=(75.6, 31.2), objective='Say "hi"', endedBy="Crate",
                 endKind="object", endZone="Darnassus", endZoneMap=1457, endAt=(35.0, 8.4),
                 requires=[(92340, "The Twin Bears")])
        lines = gen.render("Uldaman", [q]).split("\r\n")
        new = ['\t\tstartAt = { 75.6, 31.2 },', '\t\tobjective = "Say \\"hi\\"",',
               '\t\tendedBy = "Crate",', '\t\tendKind = "object",', '\t\tendZone = "Darnassus",',
               '\t\tendZoneMap = 1457,', '\t\tendAt = { 35, 8.4 },',
               '\t\trequires = { { id = 92340, name = "The Twin Bears" } },']
        at = lines.index(new[0])
        self.assertEqual(lines[at:at + len(new)], new)
        self.assertEqual(lines[at - 1], "\t\tstartedByDisplay = 4242,")
        self.assertEqual(lines[at + len(new)], "\t\trewards = { 5000 },")

    def test_kind_first_and_two_prerequisite_lists(self):
        q = dict(BASE, startKind="object", startAt=(1.0, 2.0),
                 requires=[(1, "A"), (2, "B")], requiresAll=[(3, "C")])
        lines = gen.render("Uldaman", [q]).split("\r\n")
        at = lines.index('\t\tstartKind = "object",')
        self.assertEqual(lines[at + 1:at + 4], [
            "\t\tstartAt = { 1, 2 },",
            '\t\trequires = { { id = 1, name = "A" }, { id = 2, name = "B" } },',
            '\t\trequiresAll = { { id = 3, name = "C" } },'])

    def test_inside_has_no_point(self):
        out = gen.render("Uldaman", [dict(BASE, startsInside=True)])
        self.assertIn("\t\tstartsInside = true,", out)
        self.assertNotIn("startAt", out)

    def test_handed_in_inside_has_no_point_and_keeps_its_zone(self):
        q = dict(BASE, endedBy="Rocknot", endZone="Uldaman", endZoneMap=230, endsInside=True,
                 endAt=(1.0, 2.0))
        lines = gen.render("Uldaman", [q]).split("\r\n")
        at = lines.index('\t\tendedBy = "Rocknot",')
        self.assertEqual(lines[at + 1:at + 5], ['\t\tendZone = "Uldaman",', "\t\tendZoneMap = 230,",
                                                "\t\tendsInside = true,", "\t\trewards = { 5000 },"])
        # With no map for the dungeon the flag is still written.
        out = gen.render("Uldaman", [dict(q, endZoneMap=None)])
        self.assertIn("\t\tendsInside = true,", out)
        self.assertNotIn("endAt", out)

    def test_no_side_and_no_others_writes_neither(self):
        out = gen.render("Uldaman", [dict(BASE, startSide=None, otherStarts=[])])
        self.assertEqual(out.split("select(2, ...).SetupGlobalFacade()\r\n", 1)[1], BODY)

    def test_no_point_without_a_map(self):
        q = dict(BASE, startZoneMap=None, startAt=(1.0, 2.0), endedBy="Crate", endAt=(3.0, 4.0))
        out = gen.render("Uldaman", [q])
        self.assertNotIn("startAt", out)
        self.assertNotIn("endAt", out)

    def test_internal_keys_are_not_written(self):
        out = gen.render("Uldaman", [dict(BASE, _startArea=1, text="words")])
        self.assertEqual(out.split("select(2, ...).SetupGlobalFacade()\r\n", 1)[1], BODY)

    def test_old_shape_when_nothing_new(self):
        out = gen.render("Uldaman", [BASE])
        self.assertEqual(out.split("select(2, ...).SetupGlobalFacade()\r\n", 1)[1], BODY)


if __name__ == "__main__":
    unittest.main()
