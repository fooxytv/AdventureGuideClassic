#!/usr/bin/env python3
"""
Forever loot tool: what WoW Forever (1.60.x) drops from the original dungeons and
raids that our Era data does not list, and which bosses Forever has that we lack.

Forever publishes no journal, so this is assembled from two sources:

  * wago.tools DB2 exports for the `wowf` and `wow_classic_era` products --
    `Item` (new gear is what Forever has and Era does not), `DungeonEncounter`
    (each map's real boss list, in order), `Map`, and the achievement tables
    (`Achievement`, `CriteriaTree`, `Criteria`), which are the only place the
    Forever raids' bosses are listed: their maps have no DungeonEncounter rows.
  * Wowhead's Forever tooltips (`nether.wowhead.com/forever/tooltip/item/<id>`),
    whose "Dropped by: <npc>" / "Drop Chance: N%" lines name the top dropper.
    Only the top dropper -- an item two bosses share shows one of them.

Subcommands:
    fetch   download whatever is not cached yet (DB2 tables, tooltips, npc lookups)
    report  build report.txt and additions.json from the cache only, no network
    run     fetch, then report

    python tools/forever_loot_tool.py run --out .superpowers/forever-loot
    python tools/forever_loot_tool.py fetch --refresh            # pick up a new build
    python tools/forever_loot_tool.py fetch --refetch-missing    # retry thin tooltips
    python tools/forever_loot_tool.py report --out <dir>

Nothing here writes to data/. `additions.json` is what an apply step reads.

Downloaded data is untrusted: it is parsed (csv, json, regex) and never executed.
"""
import argparse
import csv
import datetime
import difflib
import hashlib
import html
import json
import os
import re
import sys
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.dirname(HERE)
sys.path.insert(0, HERE)
from atlasloot_tool import match_brace, norm, parse_user  # noqa: E402

CACHE = os.environ.get("FOREVER_LOOT_CACHE") or os.path.join(HERE, ".cache", "forever_loot")

FOREVER = "wowf"
ERA = "wow_classic_era"
BUILDS_URL = "https://wago.tools/api/builds"
DB2_URL = "https://wago.tools/db2/{table}/csv?build={build}"
ITEM_TOOLTIP_URL = "https://nether.wowhead.com/forever/tooltip/item/{id}"
NPC_TOOLTIP_URL = "https://nether.wowhead.com/forever/tooltip/npc/{id}"
# The search endpoint lives on www, which refuses urllib's default User-Agent.
NPC_SEARCH_URL = "https://www.wowhead.com/forever/search/suggestions-template?q={q}"
USER_AGENT = "Mozilla/5.0 (compatible; forever-loot-tool)"

GEAR_CLASSES = {"2", "4"}           # Item.ClassID: 2 = Weapon, 4 = Armor
MIN_ADD_QUALITY = 2                 # uncommon and up; greys and whites are not boss loot
HIDDEN_ON_FOREVER = {"tbc", "sod", "exclusive", "noforever"}   # loot tags Forever does not show
# DungeonEncounter difficulties that are the normal dungeon. Blackfathom Deeps,
# Gnomeregan and Sunken Temple also carry their SoD raid encounters (198, 201, 215).
NORMAL_DIFFICULTIES = {0, 1}

# Our instance file -> Forever map id. Explicit, because `mapID` in the Era files
# is not reliably a map id (Scarlet Monastery says 1004, Scholomance 1007).
INSTANCES = {
    "data/Dungeons/era/Blackfathom_Deeps.lua": 48,
    "data/Dungeons/era/Blackrock_Depths.lua": 230,
    "data/Dungeons/era/Blackrock_Spire.lua": 229,
    "data/Dungeons/era/Dire_Maul.lua": 429,
    "data/Dungeons/era/Gnomeregan.lua": 90,
    "data/Dungeons/era/Maraudon.lua": 349,
    "data/Dungeons/era/Ragefire_Chasm.lua": 389,
    "data/Dungeons/era/Razorfen_Downs.lua": 129,
    "data/Dungeons/era/Razorfen_Kraul.lua": 47,
    "data/Dungeons/era/Scarlet_Monastery.lua": 189,
    "data/Dungeons/era/Scholomance.lua": 289,
    "data/Dungeons/era/Shadowfang_Keep.lua": 33,
    "data/Dungeons/era/Stratholme.lua": 329,
    "data/Dungeons/era/The_Deadmines.lua": 36,
    "data/Dungeons/era/The_Stockade.lua": 34,
    "data/Dungeons/era/The_Temple_of_Atal_hakkar.lua": 109,
    "data/Dungeons/era/Uldaman.lua": 70,
    "data/Dungeons/era/Wailing_Caverns.lua": 43,
    "data/Dungeons/era/Zul_Farrak.lua": 209,
    "data/Raids/era/Molten_Core.lua": 409,
    # Not registered in data/Data.xml (its data is wrong), but Forever has the raid.
    "data/Raids/era/Onyxias_Lair.lua": 249,
    "data/Raids/era/Blackwing_Lair.lua": 469,
    "data/Raids/era/Zul_Gurub.lua": 309,
    "data/Raids/era/Ruins_of_Ahn_Qiraj.lua": 509,
    "data/Raids/era/Temple_of_Ahn_Qiraj.lua": 531,
    "data/Raids/era/Naxxramas.lua": 533,
    "data/Raids/forever/Hyjal_Summit.lua": 2981,
    "data/Raids/forever/The_Barrow_Deeps.lua": 3052,
}
# Forever's own dungeons are curated by hand already. They are indexed only so that
# their bosses' drops are recognised rather than listed as unmatched droppers.
OUT_OF_SCOPE_GLOB = "data/Dungeons/forever"

# Multi-NPC encounters: a tooltip names the creature that dropped the item, which
# for these is one member of the fight. Per instance file, member -> encounter.
# Names joined by " and " or " & " are split automatically (Jarien and Sothos).
MEMBERS = {
    "Blackrock_Depths": {
        "Anub'shiah": "Ring of Law", "Eviscerator": "Ring of Law",
        "Gorosh the Dervish": "Ring of Law", "Grizzle": "Ring of Law",
        "Hedrum the Creeper": "Ring of Law", "Ok'thor the Breaker": "Ring of Law",
        "Anger'rel": "The Seven", "Seeth'rel": "The Seven", "Dope'rel": "The Seven",
        "Gloom'rel": "The Seven", "Vile'rel": "The Seven", "Hate'rel": "The Seven",
        "Doom'rel": "The Seven",
        "Verek": "Warder Stilgiss",
    },
    "Blackrock_Spire": {"Gyth": "Warchief Rend Blackhand"},
    "Uldaman": {"Baelog": "The Lost Dwarves", "Olaf": "The Lost Dwarves",
                'Eric "The Swift"': "The Lost Dwarves"},
    "Zul_Gurub": {"Gri'lek": "Edge of Madness", "Hazza'rah": "Edge of Madness",
                  "Renataki": "Edge of Madness", "Wushoolay": "Edge of Madness"},
    "Temple_of_Ahn_Qiraj": {"Lord Kri": "Silithid Royalty", "Princess Yauj": "Silithid Royalty",
                            "Vem": "Silithid Royalty",
                            "Emperor Vek'lor": "Twin Emperors",
                            "Emperor Vek'nilash": "Twin Emperors"},
    "Naxxramas": {"Thane Korth'azz": "The Four Horsemen", "Lady Blaumeux": "The Four Horsemen",
                  "Highlord Mograine": "The Four Horsemen", "Sir Zeliek": "The Four Horsemen"},
    # The achievement names the fight; tooltips name the creatures. Council of
    # Thorns' criterion is npc 250082 (Elder Sendariel, "Druid of Thorns"); the
    # others carry "... of Thorns" subtitles and neighbouring ids. Wowhead's raid
    # guide lists Vaelorian's 278218 and Basaltus' 278269 as Time-Lost Battalion loot.
    "Hyjal_Summit": {"Elder Sendariel": "Council of Thorns", "Lady Starsong": "Council of Thorns",
                     "Baelin Ashleaf": "Council of Thorns", "Mave Whisperwind": "Council of Thorns",
                     "Vaelorian": "Time-Lost Battalion", "Basaltus": "Time-Lost Battalion",
                     # Tooltips name the creature; the encounter carries its title.
                     "Valdrus Blackthorne": "The Wild King", "Kathris": "Kathris the Haunted",
                     # Our encounters carry DungeonEncounter's name for the fight;
                     # tooltips and the achievement name the boss in it. Same encounter
                     # id in each case; Anara Chillwind's npc subtitle is "Priestess of
                     # the Eclipse".
                     "Sylvestris Dusksong": "Sylvestris and Stormwraith",
                     "Anara Chillwind": "Priestess of the Eclipse",
                     "Elder Minderel": "The Restoration of Ala'ro"},
    # "Ravus and Darlissa" is the achievement's name for the fight.
    "The_Barrow_Deeps": {"Ravus": "Torment of the Sayaad", "Darlissa": "Torment of the Sayaad",
                         "Ravus and Darlissa": "Torment of the Sayaad"},
}
# Droppers with at least this many new items that match no boss by name are looked
# up by npc id, which finds "Bandalar, Summit Guardian" (npc 249790) for the
# achievement's "Bandalar" and Valdrus Blackthorne for "The Wild King".
NPC_LOOKUP_MIN_ITEMS = 3

# The same encounter under a different name in DungeonEncounter and in our data.
# Per instance file, DungeonEncounter name -> our name. Only confirmed renames go
# here; anything uncertain is left for the report to call out.
RENAMES = {
    "Blackfathom_Deeps": {"Geilhast": "Gelihast"},
    "Blackrock_Depths": {"The Seven": "Chest of The Seven",
                         "Warder Stilgiss": "Warder Stilgiss & Verek"},
    "Scholomance": {"Kirtonos": "Kirtonos the Herald",
                    "Ras Frostwhisperer": "Ras Frostwhisper"},
    # Build 1.60.1.71619 gave the Forever raids DungeonEncounter rows. Our encounters
    # use those names, except this one, which keeps the achievement's shorter form.
    "Hyjal_Summit": {"Bandalar, Summit Guardian": "Bandalar"},
}


# ---------------------------------------------------------------- pure parsing

def parse_tooltip(data):
    """A Wowhead tooltip JSON object -> dict, or None when Wowhead has no such item.

    Keys: name, quality, dropper (None if the tooltip names none), chance (float
    percent or None).
    """
    if not isinstance(data, dict) or "error" in data:
        return None
    tip = data.get("tooltip") or ""
    m = re.search(r"Dropped by:\s*(?:<[^>]+>)*\s*([^<]+)", tip)
    c = re.search(r"Drop Chance:\s*(?:<[^>]+>)*\s*([\d.]+)\s*%", tip)
    return {
        "name": data.get("name"),
        "quality": data.get("quality"),
        "dropper": html.unescape(m.group(1)).strip() if m else None,
        "chance": float(c.group(1)) if c else None,
    }


def parse_npc_tooltip(data):
    """Wowhead npc tooltip JSON -> {name, subtitle, level, creatureType, classification}.

    The last line reads "Level 19 Humanoid (Rare Elite)", "Level 46 (Elite)" or, for
    the Forever raids, just "Humanoid (Elite)". level is None when absent or "??".
    A line before it is a subtitle ("The Wild King"). None if Wowhead has no such npc.
    """
    if not isinstance(data, dict) or "error" in data:
        return None
    tip = html.unescape(re.sub(r"<[^>]+>", "\n", data.get("tooltip") or ""))
    lines = [ln.strip() for ln in tip.split("\n") if ln.strip()]
    out = {"name": data.get("name"), "subtitle": None, "level": None,
           "creatureType": None, "classification": None}
    lines = lines[1:] if lines and lines[0] == out["name"] else lines
    for i, ln in enumerate(lines):
        m = re.match(r"^(?:Level\s+(\d+|\?\?)\s*)?([A-Za-z ]*?)\s*(?:\(([^)]+)\))?$", ln)
        if m and (m.group(1) or m.group(3)):
            if m.group(1) and m.group(1).isdigit():
                out["level"] = int(m.group(1))
            out["creatureType"] = m.group(2).strip() or None
            out["classification"] = m.group(3)
            if i > 0:
                out["subtitle"] = lines[i - 1]
            break
    return out


def parse_npc_search(data, name):
    """Wowhead search-suggestions JSON -> npc ids whose name is exactly `name`, by id."""
    want = norm(name)
    return sorted(r["id"] for r in (data or {}).get("results", [])
                  if r.get("type") == 1 and norm(r.get("name", "")) == want)


def item_filter(entry_text):
    """`{ id = N, filter = "x" }` body -> its tag; `filter` and `seasonFilter` mean the same."""
    m = re.search(r"\b(?:seasonFilter|filter)\s*=\s*\"(\w+)\"", entry_text)
    return m.group(1) if m else "all"


def encounter_filter(entry):
    """A boss entry `{ ... }` -> its own tag, read at its top level only, so a tag
    on a loot entry inside it is not mistaken for the boss's."""
    depth, top = 0, []
    for c in entry:
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
        elif depth == 1:
            top.append(c)
    return item_filter("".join(top))


LOOT_CATS = ("loot", "sharedLoot", "rareLoot", "veryRareLoot", "extremelyRareLoot")


def parse_instance(path):
    """A data file -> {name, encounters: [{name, encounterID, filter, npcs, items}]}.

    Encounters are found by atlasloot_tool.parse_user. `items` is [(itemID, tag)]
    from the five loot categories only, never `abilities`. Under a boss tagged
    noforever every item reads as noforever: the addon hides the whole boss on
    Forever, so none of its loot shows there whatever the item's own tag.
    """
    with open(path, encoding="utf-8") as f:
        text = f.read()
    nm = re.search(r"\bname\s*=\s*\"([^\"]+)\"", text)
    encounters = []
    for boss in parse_user(path):
        st, en = boss["span"]
        entry = text[st:en]
        items = []
        for cat in LOOT_CATS:
            cm = re.search(r"(?<![A-Za-z])" + cat + r"\s*=\s*\{", entry)
            if not cm:
                continue
            cstart = entry.find("{", cm.end() - 1)
            body = entry[cstart + 1:match_brace(entry, cstart) - 1]
            for im in re.finditer(r"\{\s*id\s*=\s*(\d+)([^}]*)\}", body):
                items.append((int(im.group(1)), item_filter(im.group(2))))
        boss_filter = encounter_filter(entry)
        if boss_filter == "noforever":
            items = [(iid, "noforever") for iid, _ in items]
        npcs = re.search(r"\bnpcs\s*=\s*\{([^}]*)\}", entry)
        encounters.append({
            "name": boss["name"],
            "encounterID": boss["encounterID"],
            "filter": boss_filter,
            "npcs": [int(x) for x in re.findall(r"\d+", npcs.group(1))] if npcs else [],
            "items": items,
        })
    return {"name": nm.group(1) if nm else None, "encounters": encounters}


# ------------------------------------------------------------ name resolution

def split_pair(name):
    """'Jarien and Sothos' -> ['Jarien', 'Sothos']; anything else -> []."""
    parts = re.split(r"\s+(?:and|&)\s+", name)
    return parts if len(parts) > 1 else []


class Resolver:
    """Maps any name -- ours, DungeonEncounter's, or a tooltip's dropper -- to the
    canonical key of the boss slot it belongs to within one instance.
    """

    def __init__(self, members=None, renames=None, names=(), separate=()):
        """names: every boss name in the instance, ours and Forever's; separate:
        our encounter names, which are bosses in their own right."""
        self.map = {}
        for src in (members or {}), (renames or {}):
            for k, v in src.items():
                self.map[norm(k)] = norm(v)
        # A paired encounter's halves point at the pair -- Forever lists Sunken
        # Temple's Weaver and Dreamscythe apart, we list "Weaver and Dreamscythe" --
        # unless we model that half as an encounter of its own.
        own = {norm(n) for n in separate}
        for n in names:
            for half in split_pair(n):
                h = norm(half)
                if h not in own and h not in self.map:
                    self.map[h] = norm(n)

    def learn(self, name, key):
        """Point a further name at a slot key (a dropper matched by npc id)."""
        self.map.setdefault(norm(name), key)

    def key(self, name):
        k = norm(name)
        seen = set()
        while k in self.map and k not in seen:     # member -> DE name -> our name
            seen.add(k)
            k = self.map[k]
        return k


def build_slots(ours, forever, resolver):
    """Pair our encounters with Forever's boss list.

    Returns (slots, ours_unmatched) where each slot is
    {key, name, forever: [boss...], ours: encounter or None}, in Forever's order
    first and then any of ours that Forever does not list.
    """
    by_key = {}
    slots = []
    for boss in sorted(forever, key=lambda b: b["order"]):
        k = resolver.key(boss["name"])
        if k not in by_key:
            by_key[k] = {"key": k, "name": boss["name"], "forever": [], "ours": None}
            slots.append(by_key[k])
        by_key[k]["forever"].append(boss)
    unmatched = []
    for enc in ours:
        k = resolver.key(enc["name"])
        if k in by_key and by_key[k]["ours"] is None:
            by_key[k]["ours"] = enc
            by_key[k]["name"] = enc["name"]
        elif k not in by_key:
            by_key[k] = {"key": k, "name": enc["name"], "forever": [], "ours": enc}
            slots.append(by_key[k])
            unmatched.append(enc)
    return slots, unmatched


def suggest(name, candidates):
    """Closest names among candidates, for a likely rename the tables do not know yet."""
    by_norm = {norm(c): c for c in candidates}
    out = difflib.get_close_matches(norm(name), list(by_norm), n=2, cutoff=0.6)
    n = norm(name)
    out += [k for k in by_norm if k not in out and len(n) > 3 and len(k) > 3 and (n in k or k in n)]
    return [by_norm[k] for k in out]


def diff_instance(slots, tooltips, new_ids, resolver, in_client=None):
    """The core comparison for one instance.

    tooltips: {itemID: parse_tooltip() result or None}; new_ids: Forever-only gear;
    in_client: every item id in Forever's Item table (None to skip that check).
    Returns {additions: {slot name: [item]}, present_elsewhere, hidden, suspects,
    nodropper, notfound, notinclient, unfetched, same}.

    Idempotent by construction: an item already listed, visible on Forever, under
    the boss that drops it is never proposed again.
    """
    slot_by_key = {s["key"]: s for s in slots}
    where = {}      # itemID -> [(slot key, tag)] across the instance
    for s in slots:
        for iid, tag in (s["ours"] or {}).get("items", []):
            where.setdefault(iid, []).append((s["key"], tag))

    res = {"additions": {}, "present_elsewhere": [], "hidden": [], "suspects": [],
           "nodropper": [], "notfound": [], "notinclient": [], "unfetched": [], "same": 0}

    # New gear whose dropper is a boss of this instance.
    for iid in sorted(new_ids):
        tip = tooltips.get(iid)
        if not tip or not tip["dropper"]:
            continue
        k = resolver.key(tip["dropper"])
        if k not in slot_by_key:
            continue
        if (tip["quality"] or 0) < MIN_ADD_QUALITY:
            continue
        slot = slot_by_key[k]
        item = {"id": iid, "name": tip["name"], "chance": tip["chance"],
                "quality": tip["quality"], "droppedBy": tip["dropper"]}
        here = where.get(iid, [])
        visible_here = [t for sk, t in here if sk == k and t not in HIDDEN_ON_FOREVER]
        hidden_here = [t for sk, t in here if sk == k and t in HIDDEN_ON_FOREVER]
        elsewhere = [sk for sk, t in here if sk != k]
        if visible_here:
            continue                                    # already listed: idempotent
        if hidden_here:
            res["hidden"].append(dict(item, boss=slot["name"], tag=hidden_here[0]))
        elif elsewhere:
            res["present_elsewhere"].append(dict(item, boss=slot["name"],
                                                 listedUnder=slot_by_key[elsewhere[0]]["name"]))
        else:
            res["additions"].setdefault(slot["name"], []).append(item)

    # Our existing loot, checked against what Forever says drops it.
    seen = set()
    for s in slots:
        if not s["ours"]:
            continue
        for iid, tag in s["ours"]["items"]:
            if tag in HIDDEN_ON_FOREVER or iid in new_ids or (s["key"], iid) in seen:
                continue
            seen.add((s["key"], iid))
            if in_client is not None and iid not in in_client:
                res["notinclient"].append({"id": iid, "boss": s["name"]})
                continue
            if iid not in tooltips:
                res["unfetched"].append({"id": iid, "boss": s["name"]})
                continue
            tip = tooltips[iid]
            if tip is None:
                res["notfound"].append({"id": iid, "boss": s["name"]})
            elif not tip["dropper"]:
                res["nodropper"].append({"id": iid, "name": tip["name"], "boss": s["name"]})
            elif resolver.key(tip["dropper"]) == s["key"]:
                res["same"] += 1
            else:
                k = resolver.key(tip["dropper"])
                res["suspects"].append({
                    "id": iid, "name": tip["name"], "boss": s["name"],
                    "droppedBy": tip["dropper"], "chance": tip["chance"],
                    "dropperIsBossHere": slot_by_key[k]["name"] if k in slot_by_key else None,
                })
    return res


# ------------------------------------------------------------------ the cache

_print_lock = threading.Lock()


def log(*a):
    with _print_lock:
        print(*a, flush=True)


def http_get(url, tries=5):
    """GET with retries and backoff. Returns (status, body); a 404 is an answer."""
    delay = 1.0
    for attempt in range(tries):
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
            with urllib.request.urlopen(req, timeout=60) as r:
                return r.status, r.read()
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return 404, e.read()
            if e.code < 500 and e.code != 429:
                raise
            err = e
        except (urllib.error.URLError, TimeoutError, ConnectionError, OSError) as e:
            err = e         # DNS blips and resets happen; back off and retry
        if attempt < tries - 1:
            time.sleep(delay)
            delay *= 2
    raise RuntimeError(f"{url}: {err}")


def build_key(version):
    """Sort key for '1.60.1.71346': its numbers, so 71346 beats 9999."""
    return tuple(int(n) for n in re.findall(r"\d+", version))


def newest_build(entries):
    """The highest version in a product's build list, whatever order it came in."""
    return max((e["version"] for e in entries), key=build_key)


def write_atomic(path, data):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    with open(tmp, "wb") as f:
        f.write(data)
    os.replace(tmp, path)


def read_json(path):
    try:
        with open(path, encoding="utf-8") as f:
            return json.load(f)
    except (OSError, ValueError):
        return None


class Cache:
    def __init__(self, root=CACHE, online=False, jobs=3, delay=0.2, max_failures=25):
        self.root = root
        self.online = online
        self.jobs = jobs
        self.delay = delay                  # seconds each worker waits between requests
        self.max_failures = max_failures    # consecutive failures before the fetch aborts
        self.failures = []
        self.streak = 0
        self.aborted = False

    def path(self, *parts):
        return os.path.join(self.root, *parts)

    # builds ----------------------------------------------------------------
    def builds(self, refresh=False):
        p = self.path("builds.json")
        if self.online and (refresh or not os.path.exists(p)):
            status, body = http_get(BUILDS_URL)
            json.loads(body)                        # refuse to cache garbage
            write_atomic(p, body)
        data = read_json(p)
        if not data:
            sys.exit(f"no builds.json in {self.root}; run `fetch` first")
        return {prod: newest_build(data[prod]) for prod in (FOREVER, ERA)}

    # db2 -------------------------------------------------------------------
    def table(self, product, build, name):
        p = self.path("db2", product, build, name + ".csv")
        if not os.path.exists(p):
            if not self.online:
                sys.exit(f"{p} missing; run `fetch` first")
            log(f"fetch {product} {build} {name}")
            status, body = http_get(DB2_URL.format(table=name, build=build))
            header = body.split(b"\n", 1)[0].split(b",")
            if status != 200 or b"ID" not in header:
                raise RuntimeError(f"{name}@{build}: unexpected response")
            write_atomic(p, body)
        csv.field_size_limit(10 ** 9)
        with open(p, newline="", encoding="utf-8") as f:
            return list(csv.DictReader(f))

    # wowhead ----------------------------------------------------------------
    def _fetch_json(self, url, path):
        if self.aborted:
            return
        try:
            if self.delay:
                time.sleep(self.delay)
            status, body = http_get(url)
            json.loads(body)
            write_atomic(path, body)
            with _print_lock:
                self.streak = 0
        except Exception as e:                      # one bad id must not stop the run
            with _print_lock:
                self.failures.append((url, str(e)))
                self.streak += 1
                if self.max_failures and self.streak >= self.max_failures and not self.aborted:
                    self.aborted = True
                    print(f"aborting: {self.streak} fetches in a row failed (last: {e}). "
                          "The site is down or is refusing us; rerun `fetch` later "
                          "(finished downloads are kept).", flush=True)

    def fetch_all(self, jobs, label):
        """jobs: [(url, path)]; fetch with at most self.jobs in flight."""
        if not jobs or not self.online:
            return
        log(f"fetch {len(jobs)} {label} ({self.jobs} at a time)")
        done = [0]

        def one(job):
            self._fetch_json(*job)
            with _print_lock:
                done[0] += 1
                if done[0] % 200 == 0:
                    print(f"  {done[0]}/{len(jobs)}", flush=True)

        with ThreadPoolExecutor(max_workers=self.jobs) as ex:
            list(ex.map(one, jobs))

    def item_path(self, iid):
        return self.path("tooltip", "item", f"{iid}.json")

    def fetch_items(self, ids, refetch_missing=False):
        jobs = []
        for iid in sorted(ids):
            p = self.item_path(iid)
            if os.path.exists(p):
                if not refetch_missing:
                    continue
                tip = parse_tooltip(read_json(p))
                if tip and tip["dropper"]:
                    continue
            jobs.append((ITEM_TOOLTIP_URL.format(id=iid), p))
        self.fetch_all(jobs, "item tooltips")

    def tooltips(self, ids):
        """{id: parse_tooltip()} for every cached id; uncached ids are absent."""
        out = {}
        for iid in ids:
            p = self.item_path(iid)
            if os.path.exists(p):
                out[iid] = parse_tooltip(read_json(p))
        return out

    def npc_search_path(self, name):
        # The slug alone collides ("Mr. Smite" / "Mr Smite!"), so add a hash of the real name.
        slug = re.sub(r"[^a-z0-9]+", "_", name.lower())
        digest = hashlib.sha1(name.encode("utf-8")).hexdigest()[:8]
        return self.path("search", "npc", f"{slug}-{digest}.json")

    def npc_path(self, nid):
        return self.path("tooltip", "npc", f"{nid}.json")


# ------------------------------------------------------------------- the model

def stem(relpath):
    return os.path.splitext(os.path.basename(relpath))[0]


def load_model(cache, refresh=False):
    builds = cache.builds(refresh=refresh)
    fb, eb = builds[FOREVER], builds[ERA]
    f_items = cache.table(FOREVER, fb, "Item")
    e_items = {r["ID"] for r in cache.table(ERA, eb, "Item")}
    new_gear = {int(r["ID"]) for r in f_items
                if r["ID"] not in e_items and r["ClassID"] in GEAR_CLASSES
                and r.get("InventoryType", "0") != "0"}

    f_de = cache.table(FOREVER, fb, "DungeonEncounter")
    e_de = cache.table(ERA, eb, "DungeonEncounter")
    maps = {int(r["ID"]): r for r in cache.table(FOREVER, fb, "Map")}
    ach = cache.table(FOREVER, fb, "Achievement")
    trees = cache.table(FOREVER, fb, "CriteriaTree")
    crit = {r["ID"]: r for r in cache.table(FOREVER, fb, "Criteria")}

    de_by_map = {}
    for r in f_de:
        if int(r["DifficultyID"]) not in NORMAL_DIFFICULTIES:
            continue
        de_by_map.setdefault(int(r["MapID"]), []).append({
            "name": r["Name_lang"], "encounterID": int(r["ID"]),
            "order": int(r["OrderIndex"]), "source": "DungeonEncounter", "npcs": []})
    era_names = {}
    for r in e_de:
        era_names.setdefault(int(r["MapID"]), set()).add(norm(r["Name_lang"]))

    instances = []
    for rel, mapid in INSTANCES.items():
        instances.append(load_instance(rel, mapid, de_by_map, era_names, maps,
                                       ach, trees, crit, in_scope=True))
    fdir = os.path.join(REPO, OUT_OF_SCOPE_GLOB)
    for fn in sorted(os.listdir(fdir)):
        if fn.endswith(".lua"):
            rel = f"{OUT_OF_SCOPE_GLOB}/{fn}"
            with open(os.path.join(REPO, rel), encoding="utf-8") as f:
                m = re.search(r"\bmapID\s*=\s*(\d+)", f.read())
            instances.append(load_instance(rel, int(m.group(1)) if m else None, de_by_map,
                                           era_names, maps, ach, trees, crit, in_scope=False))

    covered = {i["mapID"] for i in instances}
    uncovered = {m: bs for m, bs in de_by_map.items() if m not in covered}
    return {"builds": builds, "new_gear": new_gear, "instances": instances,
            "uncovered": uncovered, "maps": maps,
            "in_client": {int(r["ID"]) for r in f_items}}


def achievement_bosses(map_name, ach, trees, crit):
    """Bosses from the 'Defeat the following encounters in <map>.' achievements.

    The Forever raids have no DungeonEncounter rows; these achievements are the
    only list. Each criterion is a creature kill (npc id) or an encounter id.
    The newest achievement's order wins; ids from all of them are merged.
    """
    want = norm(re.sub(r"^the\s+", "", map_name, flags=re.I))
    roots = []
    for a in ach:
        m = re.match(r"Defeat the following encounters in (?:the )?(.+?)\.?$", a["Description_lang"], re.I)
        if m and norm(m.group(1)) == want:
            roots.append((int(a["ID"]), a["Criteria_tree"]))
    kids = {}
    for t in trees:
        kids.setdefault(t["Parent"], []).append(t)
    bosses = {}
    for _, root in sorted(roots, reverse=True):
        for t in sorted(kids.get(root, []), key=lambda r: int(r["OrderIndex"])):
            name = t["Description_lang"]
            b = bosses.setdefault(norm(name), {"name": name, "encounterID": None,
                                               "order": int(t["OrderIndex"]),
                                               "source": "Achievement", "npcs": []})
            c = crit.get(t["CriteriaID"])
            if not c:
                continue
            if c["Type"] == "0" and int(c["Asset"]) not in b["npcs"]:
                b["npcs"].append(int(c["Asset"]))
            elif c["Type"] == "165" and b["encounterID"] is None:
                b["encounterID"] = int(c["Asset"])
    return list(bosses.values())


def load_instance(rel, mapid, de_by_map, era_names, maps, ach, trees, crit, in_scope):
    parsed = parse_instance(os.path.join(REPO, rel))
    forever = list(de_by_map.get(mapid, []))
    if not forever and mapid in maps:
        forever = achievement_bosses(maps[mapid]["MapName_lang"], ach, trees, crit)
    for b in forever:
        b["inEraDungeonEncounter"] = norm(b["name"]) in era_names.get(mapid, set())
    names = [e["name"] for e in parsed["encounters"]] + [b["name"] for b in forever]
    st = stem(rel)
    resolver = Resolver(MEMBERS.get(st), RENAMES.get(st), names,
                        separate=[e["name"] for e in parsed["encounters"]])
    slots, ours_unmatched = build_slots(parsed["encounters"], forever, resolver)
    return {"file": rel, "stem": st, "name": parsed["name"], "mapID": mapid,
            "kind": "raid" if "/Raids/" in rel else "dungeon", "inScope": in_scope,
            "forever": forever, "slots": slots, "oursUnmatched": ours_unmatched,
            "resolver": resolver, "eraNames": era_names.get(mapid, set())}


def our_item_ids(model):
    ids = set()
    for inst in model["instances"]:
        if inst["inScope"]:
            for enc in (s["ours"] for s in inst["slots"] if s["ours"]):
                ids.update(i for i, tag in enc["items"] if tag not in HIDDEN_ON_FOREVER)
    return ids


def forever_only_slots(inst):
    """Slots Forever lists and we do not."""
    return [s for s in inst["slots"] if s["forever"] and not s["ours"]]


# ------------------------------------------------------------------ npc lookup

def fetch_npcs(cache, model):
    """For each Forever boss we have no encounter for, find its npc ids (search by
    name, or the achievement criterion) and fetch the npc tooltip for its level."""
    searches = []
    for inst in model["instances"]:
        if not inst["inScope"]:
            continue
        for s in forever_only_slots(inst):
            for b in s["forever"]:
                if not b["npcs"] and not os.path.exists(cache.npc_search_path(b["name"])):
                    q = urllib.parse.quote(b["name"])
                    searches.append((NPC_SEARCH_URL.format(q=q), cache.npc_search_path(b["name"])))
    cache.fetch_all(searches, "npc searches")
    tips = []
    for nid in sorted(set(n for b in all_forever_only(cache, model) for n in b["npcs"])):
        if not os.path.exists(cache.npc_path(nid)):
            tips.append((NPC_TOOLTIP_URL.format(id=nid), cache.npc_path(nid)))
    cache.fetch_all(tips, "npc tooltips")


def all_forever_only(cache, model):
    """Every Forever-only boss, with npc ids filled from the cached searches."""
    for inst in model["instances"]:
        if not inst["inScope"]:
            continue
        for s in forever_only_slots(inst):
            for b in s["forever"]:
                if not b["npcs"]:
                    found = read_json(cache.npc_search_path(b["name"]))
                    b["npcs"] = parse_npc_search(found, b["name"]) if found else []
                yield b


def classify_droppers(model, tips):
    """Which instance claims each new item's dropper.

    Returns (claimed {file: {itemID}}, ambiguous {dropper: [(itemID, [stems])]},
    unmatched {dropper: [(itemID, name, quality)]}).
    """
    claimed, ambiguous, unmatched = {}, {}, {}
    keys = {i["file"]: {s["key"] for s in i["slots"]} for i in model["instances"]}
    for iid in sorted(model["new_gear"]):
        tip = tips.get(iid)
        if not tip or not tip["dropper"]:
            continue
        hits = [i for i in model["instances"] if i["resolver"].key(tip["dropper"]) in keys[i["file"]]]
        if len(hits) == 1:
            claimed.setdefault(hits[0]["file"], set()).add(iid)
        elif len(hits) > 1:
            ambiguous.setdefault(tip["dropper"], []).append((iid, [h["stem"] for h in hits]))
        else:
            unmatched.setdefault(tip["dropper"], []).append((iid, tip["name"], tip["quality"]))
    return claimed, ambiguous, unmatched


def lookup_candidates(unmatched):
    """Unmatched droppers worth an npc-id lookup: enough items to look like a boss."""
    return sorted(who for who, v in unmatched.items() if len(v) >= NPC_LOOKUP_MIN_ITEMS)


def fetch_dropper_searches(cache, model):
    for _ in all_forever_only(cache, model):     # fill Forever-only bosses' npc ids
        pass
    tips = cache.tooltips(model["new_gear"])
    _, _, unmatched = classify_droppers(model, tips)
    jobs = [(NPC_SEARCH_URL.format(q=urllib.parse.quote(who)), cache.npc_search_path(who))
            for who in lookup_candidates(unmatched)
            if not os.path.exists(cache.npc_search_path(who))]
    cache.fetch_all(jobs, "dropper npc searches")


def learn_by_npc(cache, model, unmatched):
    """Match unmatched droppers to a boss through npc ids, and teach the resolvers.

    A boss's npc ids come from the achievement criterion, the search for a
    Forever-only boss, or our own `npcs` field; only an id that belongs to exactly
    one boss slot counts. Returns [(dropper, npcID, instance name, boss name)].
    """
    owners = {}
    for inst in model["instances"]:
        if not inst["inScope"]:
            continue
        for s in inst["slots"]:
            ids = set((s["ours"] or {}).get("npcs", []))
            for b in s["forever"]:
                ids.update(b["npcs"])
            for nid in ids:
                owners.setdefault(nid, set()).add((inst["file"], s["key"]))
    by_file = {i["file"]: i for i in model["instances"]}
    learned = []
    for who in lookup_candidates(unmatched):
        found = read_json(cache.npc_search_path(who))
        for nid in parse_npc_search(found, who) if found else []:
            own = owners.get(nid, set())
            if len(own) == 1:
                f, key = next(iter(own))
                inst = by_file[f]
                inst["resolver"].learn(who, key)
                boss = next(s["name"] for s in inst["slots"] if s["key"] == key)
                learned.append((who, nid, inst["name"], boss))
                break
    return learned


# --------------------------------------------------------------------- report

def fmt_item(it):
    ch = f"{it['chance']:.1f}%" if it.get("chance") is not None else "?%"
    return f"{it['id']} {it.get('name') or '?'} ({ch})"


def build_outputs(cache, model):
    new_gear = model["new_gear"]
    tips = cache.tooltips(new_gear | our_item_ids(model))
    npc_meta = {}
    for b in all_forever_only(cache, model):
        for nid in b["npcs"]:
            meta = parse_npc_tooltip(read_json(cache.npc_path(nid)))
            if meta:
                npc_meta[nid] = meta

    # Which instance claims each new-gear dropper; then a second pass after
    # matching the remaining boss-sized droppers by npc id.
    _, _, unmatched = classify_droppers(model, tips)
    learned = learn_by_npc(cache, model, unmatched)
    claimed, ambiguous, unmatched = classify_droppers(model, tips)

    with_dropper = sum(1 for i in new_gear if tips.get(i) and tips[i]["dropper"])
    lines, out = [], {"generated": datetime.date.today().isoformat(),
                      "builds": model["builds"], "instances": {}}
    totals = {"added": 0, "suspects": 0, "foreverOnly": 0, "nodropper": 0}
    body = []
    for inst in model["instances"]:
        if not inst["inScope"]:
            continue
        res = diff_instance(inst["slots"], tips, claimed.get(inst["file"], set()),
                            inst["resolver"], model["in_client"])
        rec = instance_record(inst, res, npc_meta)
        out["instances"][inst["file"]] = rec
        totals["added"] += sum(len(v) for v in res["additions"].values())
        totals["suspects"] += len(res["suspects"])
        totals["foreverOnly"] += len(forever_only_slots(inst))
        totals["nodropper"] += len(res["nodropper"])
        body += instance_report(inst, res, rec)

    lines.append(f"Forever loot report -- {FOREVER} {model['builds'][FOREVER]} "
                 f"vs {ERA} {model['builds'][ERA]}, {out['generated']}")
    lines.append(f"New Forever gear ids: {len(new_gear)}; tooltip names a dropper for "
                 f"{with_dropper}; not fetched yet: {sum(1 for i in new_gear if i not in tips)}")
    lines.append(f"Additions: {totals['added']} items.  Forever bosses we lack: "
                 f"{totals['foreverOnly']}.  Suspect moved/removed: {totals['suspects']}.  "
                 f"Our items with no dropper on Forever: {totals['nodropper']}.")
    lines.append("Legend: '=' matched to ours, '+' Forever lists it and we do not, "
                 "'-' ours and Forever does not list it.")
    lines.append("")
    lines += body

    if learned:
        lines.append("== Droppers matched to a boss by npc id rather than by name ==")
        for who, nid, iname, boss in learned:
            lines.append(f"  {who} (npc {nid}) -> {iname}: {boss}")
        lines.append("")
    lines.append("== New gear dropped by Forever's own dungeons (already curated, not compared) ==")
    for inst in model["instances"]:
        if not inst["inScope"] and claimed.get(inst["file"]):
            lines.append(f"  {inst['name']}: {len(claimed[inst['file']])}")
    lines.append("")
    if ambiguous:
        lines.append("== Droppers that match a boss in more than one instance (not added) ==")
        for who, v in sorted(ambiguous.items()):
            lines.append(f"  {who}: {len(v)} items, in {', '.join(v[0][1])}")
        lines.append("")
    lines.append("== New gear whose dropper matches no boss we know (trash, rares, world, "
                 "or a boss missing from every list) ==")
    for who, v in sorted(unmatched.items(), key=lambda kv: (-len(kv[1]), kv[0])):
        sample = ", ".join(f"{i} {n}" for i, n, q in v[:3])
        lines.append(f"  {who}: {len(v)}  e.g. {sample}")
    lines.append("")
    if model["uncovered"]:
        lines.append("== DungeonEncounter maps no data file covers ==")
        for m, bs in sorted(model["uncovered"].items()):
            mname = model["maps"].get(m, {}).get("MapName_lang", "not in Map")
            names = ", ".join(b["name"] for b in sorted(bs, key=lambda b: b["order"]))
            lines.append(f"  map {m} ({mname}): {names}")
        lines.append("")
    if cache.failures:
        lines.append(f"== Fetch failures this run: {len(cache.failures)} ==")
        for url, err in cache.failures[:50]:
            lines.append(f"  {url}: {err}")
    out["learnedByNpcId"] = [{"dropper": w, "npcID": n, "instance": i, "boss": b}
                             for w, n, i, b in learned]
    out["unmatchedDroppers"] = {who: [i for i, _, _ in v] for who, v in sorted(unmatched.items())}
    return "\n".join(lines) + "\n", out


def instance_record(inst, res, npc_meta):
    bosses = []
    for s in inst["slots"]:
        for b in s["forever"]:
            meta = [npc_meta[n] for n in b["npcs"] if n in npc_meta]
            rec = {"name": b["name"], "encounterID": b["encounterID"], "order": b["order"],
                   "source": b["source"], "ours": s["ours"]["name"] if s["ours"] else None,
                   "inEraDungeonEncounter": b["inEraDungeonEncounter"]}
            if not s["ours"]:
                rec["npcs"] = b["npcs"]
                if meta:
                    rec["npcName"] = meta[0]["name"]
                    rec.update({k: meta[0][k] for k in
                                ("subtitle", "level", "creatureType", "classification")})
            bosses.append(rec)
    return {
        "name": inst["name"], "mapID": inst["mapID"], "kind": inst["kind"],
        "foreverBosses": bosses,
        "oursNotInForever": [{"name": e["name"],
                              "inEraDungeonEncounter": norm(e["name"]) in inst["eraNames"]}
                             for e in inst["oursUnmatched"]],
        "additions": {boss: [{"id": i["id"], "name": i["name"], "chance": i["chance"]}
                             for i in items] for boss, items in res["additions"].items()},
        "suspects": res["suspects"],
        "presentUnderOtherBoss": res["present_elsewhere"],
        "hiddenOnForever": res["hidden"],
        "notInForeverClient": res["notinclient"],
        "counts": {"matchingDropper": res["same"], "noDropper": len(res["nodropper"]),
                   "notOnWowhead": len(res["notfound"]),
                   "notInForeverClient": len(res["notinclient"]),
                   "unfetched": len(res["unfetched"])},
    }


def instance_report(inst, res, rec):
    L = [f"== {inst['name']} ({inst['file']}, map {inst['mapID']}) =="]
    src = inst["forever"][0]["source"] if inst["forever"] else None
    if not inst["forever"]:
        L.append("  Forever boss list: none found (no DungeonEncounter rows, no achievement)")
    else:
        L.append(f"  Forever boss list ({src}):")
    others = [s["name"] for s in inst["slots"] if s["forever"]]
    for s in inst["slots"]:
        if not s["forever"]:
            continue
        for b in s["forever"]:
            eid = f"[{b['encounterID']}]" if b["encounterID"] else ""
            if s["ours"]:
                same = norm(s["ours"]["name"]) == norm(b["name"])
                note = "" if same else f'  (ours: "{s["ours"]["name"]}")'
                L.append(f"    = {b['name']} {eid}{note}")
            else:
                era = "also in Era's DungeonEncounter" if b["inEraDungeonEncounter"] \
                    else "new in Forever"
                npcs = f" npc {','.join(map(str, b['npcs']))}" if b["npcs"] else " npc ?"
                boss = next((x for x in rec["foreverBosses"] if x["name"] == b["name"]), {})
                named = boss.get("npcName") and norm(boss["npcName"]) != norm(b["name"])
                parts = [f'"{boss["npcName"]}"' if named else None,
                         f"<{boss['subtitle']}>" if boss.get("subtitle") else None,
                         f"L{boss['level']}" if boss.get("level") else None,
                         boss.get("creatureType"), boss.get("classification")]
                lvl = "".join(f" {p}" for p in parts if p)
                L.append(f"    + {b['name']} {eid}{npcs}{lvl} -- {era}")
    for e in inst["oursUnmatched"]:
        era = "Era's DungeonEncounter lists it" if norm(e["name"]) in inst["eraNames"] \
            else "not in Era's DungeonEncounter either"
        close = suggest(e["name"], [n for n in others])
        hint = f"; close to {', '.join(close)}" if close else ""
        L.append(f"    - {e['name']} ({era}{hint})")

    if res["additions"]:
        L.append("  Added (new Forever gear):")
        for boss, items in res["additions"].items():
            L.append(f"    {boss}:")
            for it in items:
                L.append(f"      {fmt_item(it)}")
    else:
        L.append("  Added: none")
    for it in res["present_elsewhere"]:
        L.append(f"  New item listed under another boss: {fmt_item(it)} drops from "
                 f"{it['boss']}, ours lists it under {it['listedUnder']}")
    for it in res["hidden"]:
        L.append(f"  New item listed but hidden on Forever: {fmt_item(it)} on {it['boss']} "
                 f"tagged {it['tag']}")
    if res["suspects"]:
        L.append("  Suspect moved/removed (Forever's tooltip names another dropper):")
        for s in res["suspects"]:
            where = f"boss here: {s['dropperIsBossHere']}" if s["dropperIsBossHere"] \
                else "not a boss here"
            L.append(f"    {s['boss']}: {fmt_item(s)} -> {s['droppedBy']} ({where})")
    c = rec["counts"]
    L.append(f"  Our items: {c['matchingDropper']} same dropper, {c['noDropper']} no dropper on "
             f"Forever, {c['notOnWowhead']} not on Wowhead Forever (but in its client), "
             f"{c['notInForeverClient']} not in Forever's client, {c['unfetched']} not fetched")
    for key, label in (("notinclient", "not in Forever's Item table"),
                       ("notfound", "not on Wowhead Forever")):
        if res[key]:
            ids = sorted({x["id"] for x in res[key]})
            L.append(f"    {label} ({len(ids)} distinct): " + ", ".join(map(str, ids)))
    L.append("")
    return L


# ----------------------------------------------------------------------- main

def cmd_fetch(args):
    cache = Cache(online=True, jobs=args.jobs, delay=args.delay, max_failures=args.max_failures)
    model = load_model(cache, refresh=args.refresh)
    cache.fetch_items(model["new_gear"] | our_item_ids(model), refetch_missing=args.refetch_missing)
    fetch_npcs(cache, model)
    fetch_dropper_searches(cache, model)
    if cache.failures:
        log(f"{len(cache.failures)} fetch failure(s); rerun `fetch` to retry them")
    return cache


def cmd_report(args, cache=None):
    cache = cache or Cache(online=False)
    model = load_model(cache)
    report, additions = build_outputs(cache, model)
    out = args.out or cache.path("out")
    os.makedirs(out, exist_ok=True)
    with open(os.path.join(out, "report.txt"), "w", encoding="utf-8", newline="\n") as f:
        f.write(report)
    with open(os.path.join(out, "additions.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(additions, f, indent=1, ensure_ascii=False)
        f.write("\n")
    print(report.split("\n\n", 1)[0])
    print(f"wrote {out}/report.txt and additions.json")


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = ap.add_subparsers(dest="cmd", required=True)
    for name in ("fetch", "run"):
        p = sub.add_parser(name, help="download what is not cached" if name == "fetch"
                           else "fetch, then report")
        p.add_argument("--refresh", action="store_true",
                       help="re-read the build list, so a new build's tables are fetched")
        p.add_argument("--refetch-missing", action="store_true",
                       help="refetch cached tooltips that name no dropper")
        p.add_argument("--jobs", type=int, default=3, help="parallel requests (default 3)")
        p.add_argument("--delay", type=float, default=0.2,
                       help="seconds each worker waits before a request (default 0.2)")
        p.add_argument("--max-failures", type=int, default=25,
                       help="abort fetching after this many failures in a row (default 25, 0 = never)")
        if name == "run":
            p.add_argument("--out", help="output directory (default: the cache's out/)")
    p = sub.add_parser("report", help="write report.txt and additions.json from the cache")
    p.add_argument("--out", help="output directory (default: the cache's out/)")
    args = ap.parse_args(argv)
    if args.cmd == "fetch":
        cmd_fetch(args)
    elif args.cmd == "report":
        cmd_report(args)
    else:
        cache = cmd_fetch(args)
        cache.online = False
        cmd_report(args, cache)


if __name__ == "__main__":
    main()
