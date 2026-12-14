#!/usr/bin/env python3
"""Tests for the pure parts of tools/forever_loot_tool.py: tooltip parsing, name
and alias matching, and the diff. No network, no cache.

    python tools/test_forever_loot_tool.py
"""
import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import forever_loot_tool as flt  # noqa: E402


# Trimmed from a real nether.wowhead.com/forever/tooltip/item/276732 response.
ALCAZ = {
    "name": "Alcaz Willcrusher", "quality": 3, "icon": "inv_mace_04",
    "tooltip": '<table><tr><td><b class="q3">Alcaz Willcrusher</b>'
               '<span class="q"><br>Item Level <!--ilvl-->52</span></td></tr></table>'
               '<div class="whtt-sellprice">Sell Price: 3</div>'
               '<div class="whtt-extra whtt-droppedby">Dropped by: Overseer Wrex</div>'
               '<div class="whtt-extra whtt-dropchance">Drop Chance: 33.73%</div>',
}


class ParseTooltip(unittest.TestCase):
    def test_dropper_and_chance(self):
        t = flt.parse_tooltip(ALCAZ)
        self.assertEqual(t["name"], "Alcaz Willcrusher")
        self.assertEqual(t["quality"], 3)
        self.assertEqual(t["dropper"], "Overseer Wrex")
        self.assertAlmostEqual(t["chance"], 33.73)

    def test_no_dropper(self):
        t = flt.parse_tooltip({"name": "Thing", "quality": 2, "tooltip": "<table></table>"})
        self.assertIsNone(t["dropper"])
        self.assertIsNone(t["chance"])

    def test_entity_not_found_is_none(self):
        self.assertIsNone(flt.parse_tooltip({"error": "Entity not found"}))
        self.assertIsNone(flt.parse_tooltip(None))

    def test_html_entities_in_dropper(self):
        t = flt.parse_tooltip({"name": "x", "quality": 2,
                               "tooltip": "Dropped by: Jammal&#39;an the Prophet</div>"})
        self.assertEqual(t["dropper"], "Jammal'an the Prophet")


class ParseNpc(unittest.TestCase):
    def tip(self, name, *lines):
        """Shaped like nether.wowhead.com/forever/tooltip/npc/<id>."""
        rows = "".join(f"<tr><td>{ln}</td></tr>" for ln in lines)
        return {"name": name,
                "tooltip": f'<table>\n    <tr><td><b class="q">{name}</b></td></tr>\n{rows}</table>\n'}

    def test_level_type_classification(self):
        m = flt.parse_npc_tooltip(self.tip("Miner Johnson", "Level 19 Humanoid (Rare Elite)"))
        self.assertEqual((m["level"], m["creatureType"], m["classification"]),
                         (19, "Humanoid", "Rare Elite"))
        self.assertIsNone(m["subtitle"])

    def test_subtitle_and_no_level(self):
        m = flt.parse_npc_tooltip(self.tip("Valdrus Blackthorne", "The Wild King", "Humanoid (Elite)"))
        self.assertEqual(m["subtitle"], "The Wild King")
        self.assertIsNone(m["level"])
        self.assertEqual((m["creatureType"], m["classification"]), ("Humanoid", "Elite"))

    def test_level_without_type(self):
        m = flt.parse_npc_tooltip(self.tip("Gahz'rilla", "Level 46 (Elite)"))
        self.assertEqual((m["level"], m["creatureType"], m["classification"]), (46, None, "Elite"))

    def test_boss_level(self):
        m = flt.parse_npc_tooltip(self.tip("Lord Valthalak", "Level ?? Humanoid (Boss)"))
        self.assertIsNone(m["level"])
        self.assertEqual(m["classification"], "Boss")

    def test_search_exact_names_only(self):
        data = {"results": [
            {"type": 1, "id": 643, "name": "Sneed"},
            {"type": 1, "id": 642, "name": "Sneed's Shredder"},
            {"type": 6, "id": 5141, "name": "Sneed"},          # a spell, not an npc
            {"type": 1, "id": 12, "name": "sneed"},
        ]}
        self.assertEqual(flt.parse_npc_search(data, "Sneed"), [12, 643])
        self.assertEqual(flt.parse_npc_search(None, "Sneed"), [])


class Resolve(unittest.TestCase):
    def test_member_and_rename_chain(self):
        r = flt.Resolver({"Doom'rel": "The Seven"}, {"The Seven": "Chest of The Seven"})
        self.assertEqual(r.key("Doom'rel"), flt.norm("Chest of The Seven"))
        self.assertEqual(r.key("The Seven"), flt.norm("Chest of The Seven"))
        self.assertEqual(r.key("Magmus"), "magmus")

    def test_case_and_punctuation(self):
        r = flt.Resolver()
        self.assertEqual(r.key("Ghamoo-Ra"), r.key("Ghamoo-ra"))
        self.assertEqual(r.key("C'Thun"), r.key("C'thun"))

    def test_pair_halves_point_at_the_pair(self):
        names = ["Weaver and Dreamscythe", "Weaver", "Dreamscythe", "Jarien and Sothos"]
        r = flt.Resolver(names=names, separate=["Weaver and Dreamscythe"])
        self.assertEqual(r.key("Weaver"), flt.norm("Weaver and Dreamscythe"))
        self.assertEqual(r.key("Sothos"), flt.norm("Jarien and Sothos"))

    def test_pair_half_we_model_alone_is_left_alone(self):
        r = flt.Resolver(names=["Warder Stilgiss & Verek", "Verek"],
                         separate=["Warder Stilgiss & Verek", "Verek"])
        self.assertEqual(r.key("Verek"), "verek")
        self.assertEqual(r.key("Warder Stilgiss"), flt.norm("Warder Stilgiss & Verek"))

    def test_cycle_does_not_hang(self):
        r = flt.Resolver({"A": "B", "B": "A"})
        self.assertIn(r.key("A"), ("a", "b"))

    def test_learn(self):
        r = flt.Resolver()
        r.learn("Bandalar, Summit Guardian", "bandalar")
        self.assertEqual(r.key("Bandalar, Summit Guardian"), "bandalar")


def enc(name, items=(), npcs=()):
    return {"name": name, "encounterID": 1, "npcs": list(npcs), "items": list(items)}


def boss(name, order, eid=None):
    return {"name": name, "order": order, "encounterID": eid, "source": "DungeonEncounter",
            "npcs": [], "inEraDungeonEncounter": True}


def tip(dropper, name="Item", quality=3, chance=30.0):
    return {"name": name, "quality": quality, "dropper": dropper, "chance": chance}


class Slots(unittest.TestCase):
    def test_pairs_forever_order_then_ours_only(self):
        r = flt.Resolver(renames={"Geilhast": "Gelihast"})
        ours = [enc("Gelihast"), enc("Baron Aquanis"), enc("Ghamoo-Ra")]
        forever = [boss("Geilhast", 2000), boss("Ghamoo-ra", 1000), boss("Lorgus Jett", 3000)]
        slots, unmatched = flt.build_slots(ours, forever, r)
        self.assertEqual([s["name"] for s in slots],
                         ["Ghamoo-Ra", "Gelihast", "Lorgus Jett", "Baron Aquanis"])
        self.assertIsNone(slots[2]["ours"])
        self.assertEqual([e["name"] for e in unmatched], ["Baron Aquanis"])

    def test_two_forever_bosses_one_of_ours(self):
        names = ["Hazzas and Morphaz", "Hazzas", "Morphaz"]
        r = flt.Resolver(names=names, separate=["Hazzas and Morphaz"])
        slots, unmatched = flt.build_slots([enc("Hazzas and Morphaz")],
                                           [boss("Hazzas", 1), boss("Morphaz", 2)], r)
        self.assertEqual(len(slots), 1)
        self.assertEqual(len(slots[0]["forever"]), 2)
        self.assertEqual(unmatched, [])

    def test_suggest(self):
        self.assertIn("Sneed", flt.suggest("Sneed's Shredder", ["Sneed", "Gilnid"]))


class Diff(unittest.TestCase):
    def setUp(self):
        self.r = flt.Resolver({"Grizzle": "Ring of Law"})
        ours = [enc("Rhahk'Zor", [(872, "classic"), (5187, "tbc")]),
                enc("Ring of Law", [(11702, "all")]),
                enc("Gilnid", [(500, "all")])]
        forever = [boss("Rhahk'Zor", 0), boss("Ring of Law", 1), boss("Gilnid", 2),
                   boss("Miner Johnson", 3)]
        self.slots, _ = flt.build_slots(ours, forever, self.r)

    def run_diff(self, tips, new_ids, in_client=None):
        return flt.diff_instance(self.slots, tips, set(new_ids), self.r, in_client)

    def test_additions_go_to_the_dropper(self):
        res = self.run_diff({900: tip("Rhahk'Zor", "Ogre Loincloth"), 901: tip("Miner Johnson")},
                            [900, 901])
        self.assertEqual([i["id"] for i in res["additions"]["Rhahk'Zor"]], [900])
        self.assertEqual([i["id"] for i in res["additions"]["Miner Johnson"]], [901])
        self.assertEqual(res["additions"]["Rhahk'Zor"][0]["name"], "Ogre Loincloth")

    def test_member_dropper_lands_on_the_encounter(self):
        res = self.run_diff({902: tip("Grizzle")}, [902])
        self.assertIn("Ring of Law", res["additions"])

    def test_low_quality_is_not_added(self):
        res = self.run_diff({903: tip("Gilnid", quality=1)}, [903])
        self.assertEqual(res["additions"], {})

    def test_idempotent_once_listed(self):
        slots, _ = flt.build_slots([enc("Gilnid", [(904, "forever")])], [boss("Gilnid", 0)], self.r)
        res = flt.diff_instance(slots, {904: tip("Gilnid")}, {904}, self.r)
        self.assertEqual(res["additions"], {})
        self.assertEqual(res["present_elsewhere"], [])

    def test_listed_but_hidden_is_reported_not_added(self):
        slots, _ = flt.build_slots([enc("Gilnid", [(905, "sod")])], [boss("Gilnid", 0)], self.r)
        res = flt.diff_instance(slots, {905: tip("Gilnid")}, {905}, self.r)
        self.assertEqual(res["additions"], {})
        self.assertEqual(res["hidden"][0]["tag"], "sod")

    def test_listed_under_another_boss(self):
        res = self.run_diff({500: tip("Rhahk'Zor")}, [500])
        self.assertEqual(res["additions"], {})
        self.assertEqual(res["present_elsewhere"][0]["listedUnder"], "Gilnid")

    def test_existing_loot_checks(self):
        tips = {872: tip("Rhahk'Zor"), 11702: tip("Gorosh the Dervish"), 500: None}
        res = self.run_diff(tips, [])
        self.assertEqual(res["same"], 1)
        self.assertEqual(res["notfound"], [{"id": 500, "boss": "Gilnid"}])
        # Gorosh is not in this test's member table, so it reads as moved.
        self.assertEqual(res["suspects"][0]["droppedBy"], "Gorosh the Dervish")
        self.assertIsNone(res["suspects"][0]["dropperIsBossHere"])
        # tbc loot is not shown on Forever, so it is never checked.
        self.assertNotIn(5187, [x["id"] for x in res["unfetched"]])

    def test_suspect_names_the_boss_it_moved_to(self):
        res = self.run_diff({872: tip("Gilnid")}, [])
        self.assertEqual(res["suspects"][0]["dropperIsBossHere"], "Gilnid")

    def test_not_in_client(self):
        res = self.run_diff({872: tip("Rhahk'Zor")}, [], in_client={11702, 500})
        self.assertEqual([x["id"] for x in res["notinclient"]], [872])

    def test_duplicate_listing_counted_once(self):
        slots, _ = flt.build_slots([enc("Gilnid", [(500, "all"), (500, "all")])],
                                   [boss("Gilnid", 0)], self.r)
        res = flt.diff_instance(slots, {500: tip("Rhahk'Zor")}, set(), self.r)
        self.assertEqual(len(res["suspects"]), 1)


class ParseInstance(unittest.TestCase):
    def test_reads_loot_with_both_tag_spellings_and_skips_abilities(self):
        src = '''select(2, ...).SetupGlobalFacade()
InstanceService.AddDungeon({
	name = "The Deadmines",
	{
		name = "Rhahk'Zor",
		encounterID = 644,
		loot = {
			{ id = 872, filter = "classic" },
			{ id = 5187, seasonFilter = "tbc" },
			{ id = 1 }
		},
		rareLoot = { { id = 2, filter = "forever" } },
		npcs = { 644 },
		abilities = { { id = 6304 } },
	},
})
'''
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False, encoding="utf-8") as f:
            f.write(src)
        try:
            inst = flt.parse_instance(f.name)
        finally:
            os.unlink(f.name)
        self.assertEqual(inst["name"], "The Deadmines")
        e = inst["encounters"][0]
        self.assertEqual(e["name"], "Rhahk'Zor")
        self.assertEqual(e["npcs"], [644])
        self.assertEqual(e["items"], [(872, "classic"), (5187, "tbc"), (1, "all"), (2, "forever")])

    def test_noforever_boss_hides_all_its_loot_on_forever(self):
        # The boss's own tag, not one inside a loot entry, decides: every item under
        # a noforever boss is hidden on Forever whatever the item itself says. The
        # boss after it is untouched.
        src = '''select(2, ...).SetupGlobalFacade()
InstanceService.AddDungeon({
	name = "Blackfathom Deeps",
	{
		name = "Baron Aquanis",
		filter = "noforever",
		encounterID = 12876,
		loot = { { id = 16782 }, { id = 3, filter = "forever" } },
	},
	{
		name = "Aku'mai",
		encounterID = 4829,
		loot = { { id = 6909, filter = "all" } },
	},
})
'''
        with tempfile.NamedTemporaryFile("w", suffix=".lua", delete=False, encoding="utf-8") as f:
            f.write(src)
        try:
            inst = flt.parse_instance(f.name)
        finally:
            os.unlink(f.name)
        aquanis, akumai = inst["encounters"]
        self.assertEqual(aquanis["filter"], "noforever")
        self.assertEqual(aquanis["items"], [(16782, "noforever"), (3, "noforever")])
        self.assertEqual(akumai["filter"], "all")
        self.assertEqual(akumai["items"], [(6909, "all")])
        self.assertIn("noforever", flt.HIDDEN_ON_FOREVER)
        model = {"instances": [{"inScope": True, "slots": [{"ours": aquanis}, {"ours": akumai}]}]}
        self.assertEqual(flt.our_item_ids(model), {6909})


class Achievements(unittest.TestCase):
    def test_boss_list_from_criteria(self):
        ach = [{"ID": "1", "Description_lang": "Defeat the following encounters in the Barrow Deeps.",
                "Criteria_tree": "10"},
               {"ID": "2", "Description_lang": "Defeat Onyxia.", "Criteria_tree": "20"}]
        trees = [{"ID": "11", "Parent": "10", "Description_lang": "Chillhowl", "OrderIndex": "1",
                  "CriteriaID": "100"},
                 {"ID": "12", "Parent": "10", "Description_lang": "Well of Sorrow", "OrderIndex": "0",
                  "CriteriaID": "101"}]
        crit = {"100": {"Type": "0", "Asset": "259867"}, "101": {"Type": "165", "Asset": "3483"}}
        bosses = flt.achievement_bosses("The Barrow Deeps", ach, trees, crit)
        self.assertEqual([(b["name"], b["order"]) for b in bosses],
                         [("Well of Sorrow", 0), ("Chillhowl", 1)])
        self.assertEqual(bosses[0]["encounterID"], 3483)
        self.assertEqual(bosses[1]["npcs"], [259867])


class Politeness(unittest.TestCase):
    def test_aborts_after_consecutive_failures(self):
        def boom(url, tries=5):
            raise RuntimeError("down")
        calls = []
        real = flt.http_get
        flt.http_get = lambda url, tries=5: (calls.append(url), boom(url))[1]
        try:
            with tempfile.TemporaryDirectory() as d:
                c = flt.Cache(root=d, online=True, jobs=1, delay=0, max_failures=3)
                c.fetch_all([(f"u{i}", os.path.join(d, f"{i}.json")) for i in range(50)], "x")
        finally:
            flt.http_get = real
        self.assertTrue(c.aborted)
        self.assertEqual(len(calls), 3)
        self.assertEqual(len(c.failures), 3)

    def test_success_resets_the_streak(self):
        real = flt.http_get
        n = [0]

        def get(url, tries=5):
            n[0] += 1
            if n[0] % 3:
                raise RuntimeError("blip")
            return 200, b"{}"
        flt.http_get = get
        try:
            with tempfile.TemporaryDirectory() as d:
                c = flt.Cache(root=d, online=True, jobs=1, delay=0, max_failures=3)
                c.fetch_all([(f"u{i}", os.path.join(d, f"{i}.json")) for i in range(12)], "x")
        finally:
            flt.http_get = real
        self.assertFalse(c.aborted)
        self.assertEqual(n[0], 12)

    def test_newest_build_ignores_list_order(self):
        entries = [{"version": "1.60.1.9999"}, {"version": "1.60.1.71346"},
                   {"version": "1.60.0.80000"}]
        self.assertEqual(flt.newest_build(entries), "1.60.1.71346")

    def test_builds_reads_newest(self):
        with tempfile.TemporaryDirectory() as d:
            with open(os.path.join(d, "builds.json"), "w") as f:
                f.write('{"wowf": [{"version": "1.60.1.100"}, {"version": "1.60.1.200"}],'
                        ' "wow_classic_era": [{"version": "1.15.9.5"}]}')
            got = flt.Cache(root=d).builds()
        self.assertEqual(got, {"wowf": "1.60.1.200", "wow_classic_era": "1.15.9.5"})

    def test_npc_search_path_does_not_collide(self):
        c = flt.Cache(root="/x")
        self.assertNotEqual(c.npc_search_path("Mr. Smite"), c.npc_search_path("Mr Smite!"))
        self.assertEqual(c.npc_search_path("Mr. Smite"), c.npc_search_path("Mr. Smite"))


if __name__ == "__main__":
    unittest.main()
