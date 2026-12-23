#!/usr/bin/env python3
"""
QuestieDB -> Adventure Guide Classic dungeon quest tool.

Generates `data/Quests/<flavour>/<Dungeon>.lua`, one QuestService.Register call per
dungeon, from one QuestieDB checkout (https://github.com/Questie/QuestieDB). Both
flavours come from it, each as layers where a later one overrides: Era is the raw
Classic database then QuestieDB's Era corrections; Forever is the raw database, a
generated base, what players' traces saw, then hand-written fixes.

The checkout must be at PINNED_QUESTIEDB, the commit every generated file names in its
header. The tool reads `<checkout>/.git/HEAD` as a file to check that, and stops if it
differs; it never runs anything in the checkout. To move the pin, change the constant,
check that commit out, regenerate both flavours and review the diff.

Join key: the dungeon's AreaTable id == the quest's `zoneOrSort` (field 17).
Our own instance files supply the dungeon names; QuestieDB's dungeon list supplies
the area ids.

Rewards are not in the quest table. They are in the *item* table, where field 6
(`questRewards`) lists the quests an item is a reward for, so this inverts that.

Usage:
    python tools/gen_dungeon_quests.py --questiedb <dir>                    # data/Quests/era/*.lua
    python tools/gen_dungeon_quests.py --questiedb <dir> --flavour forever  # data/Quests/forever/*.lua
    python tools/gen_dungeon_quests.py --questiedb <dir> --dry-run          # report coverage, write nothing
"""
import argparse
import io
import os
import re
import sys

QDB_ROOT = os.path.expanduser("~/workspaces/home-projects/QuestieDB")
# The QuestieDB commit the shipped quest files were generated from.
PINNED_QUESTIEDB = "5a68449a377a079b5266ded5ce8bcc132586de17"
AG_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# npc id -> display id, so the Quests tab can show the giver's model on hover.
NPC_MODELS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "npc_models.tsv")

# QuestieDB names a few dungeons differently from us.
DUNGEON_ALIASES = {
    "Stormwind Stockade": "The Stockade",
}

# Season of Discovery instances. QuestieDB lists them only under ids of 10000 and above,
# which the Era dungeon list leaves out, so they have no entry here.
# Named so a missing match reads as expected rather than as a fault.
NO_QUESTIE_ENTRY = {"Demon Fall Canyon", "Karazhan Crypts"}

# Quests done inside a dungeon that QuestieDB's Era corrections file somewhere else, so
# the join on `zoneOrSort` no longer finds them. Quest id -> the dungeon, by QuestieDB's
# name for it, to show the quest under as well. Applied after the corrections. Each entry
# is a maintainer's ruling; add one only for a quest that is really done in the dungeon.
ALSO_UNDER = {
    7463: "Dire Maul",                  # Arcane Refreshment: refiled to the mage class sort
    4146: "The Temple of Atal'Hakkar",  # Zapper Fuel: refiled to Un'Goro Crater
}

# The world and continent maps, which QuestieDB gives area ids of their own. An entity
# "in" one of them is somewhere on a continent, which tells a player nothing and opens a
# map of half the world, so it counts as having no zone.
CONTINENT_AREAS = {10073, 10074, 10075, 10089}  # Kalimdor, Eastern Kingdoms, Pandaria, Azeroth

RACES_ALLIANCE = 1 | 4 | 8 | 64      # Human, Dwarf, Night Elf, Gnome
RACES_HORDE = 2 | 16 | 32 | 128      # Orc, Undead, Tauren, Troll


def checkout_commit(root):
    """
    The commit a checkout is at, or None when that cannot be read.

    Read out of `.git` as files, following HEAD through one ref. The checkout is
    someone else's data, so nothing in it is ever run, git included.
    """
    def read(*parts):
        try:
            return io.open(os.path.join(root, ".git", *parts), encoding="utf-8",
                           errors="replace").read()
        except (OSError, IOError):
            return None

    def sha(text):
        text = (text or "").strip()
        return text if re.match(r"^[0-9a-f]{40}$", text) else None

    head = (read("HEAD") or "").strip()
    if not head.startswith("ref: "):
        return sha(head)
    ref = head[len("ref: "):].strip()
    if not re.match(r"^refs/[\w./-]+$", ref) or ".." in ref:
        return None
    loose = sha(read(*ref.split("/")))
    if loose:
        return loose
    for line in (read("packed-refs") or "").splitlines():
        parts = line.split()
        if len(parts) == 2 and parts[1] == ref:
            return sha(parts[0])
    return None


def require_pin(root):
    """Stop unless the checkout at root is the commit the generated files name."""
    found = checkout_commit(root)
    if found != PINNED_QUESTIEDB:
        sys.exit("QuestieDB checkout %s is at %s, not the pinned commit %s"
                 % (root, found or "no commit that can be read", PINNED_QUESTIEDB))


def rows(path, root=None):
    """
    Yield (id, fields) for each `[id] = {...},` line of a QuestieDB database file.

    Split by split_fields, the same way a corrections entry is, so a comma inside a
    name ("Going, Going, Guano!") does not shift every field after it.
    """
    full = os.path.join(root or QDB_ROOT, path)
    if not os.path.exists(full):
        sys.exit("QuestieDB file not found: %s" % full)
    text = io.open(full, encoding="utf-8", errors="replace").read()
    for m in re.finditer(r"^\[(\d+)\] = (\{.*\}),\s*$", text, re.M):
        yield int(m.group(1)), split_fields(m.group(2), 0)[0]


def field(fields, index):
    """1-based QuestieDB field, or None when absent or nil."""
    if len(fields) < index:
        return None
    value = fields[index - 1].strip()
    return None if value in ("", "nil") else value


def unquote(value):
    """
    A QuestieDB string with its Lua quoting removed.

    Names are single-quoted in the NPC table and double-quoted in the quest table, and
    an apostrophe inside a single-quoted one arrives escaped, as in Zaetar's Spirit.
    Stripping the outer quotes alone leaves that backslash in the name.
    """
    if not value:
        return ""
    value = value.strip()
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "'\"":
        value = value[1:-1]
    return value.replace("\\'", "'").replace('\\"', '"').replace("\\\\", "\\")


def load_area_maps(path):
    """AreaTable id -> uiMapID, so the guide can open the map at a quest giver's zone."""
    if not os.path.exists(path):
        return {}
    text = io.open(path, encoding="utf-8", errors="replace").read()
    maps = {}
    for m in re.finditer(r"^\s*\[(\d+)\]\s*=\s*(\d+)", text, re.M):
        maps[int(m.group(1))] = int(m.group(2))
    return maps


def load_npc_displays():
    """NPC id -> display id, from tools/npc_models.tsv."""
    displays = {}
    if not os.path.exists(NPC_MODELS):
        return displays
    for line in io.open(NPC_MODELS, encoding="utf-8", errors="replace"):
        if line.startswith("#"):
            continue
        parts = line.rstrip("\r\n").split("\t")
        if len(parts) < 2 or not parts[0].isdigit() or not parts[1].isdigit():
            continue
        display = int(parts[1])
        if display:
            displays[int(parts[0])] = display
    return displays


def lua_string(value):
    return '"%s"' % value.replace("\\", "\\\\").replace('"', '\\"')


# --- The QuestieDB checkout: layers of corrections over a raw database ---------

ERA = "src/corrections/Era/"
ERA_ZONES = "support/Zones/"
# Each Era fixes file is a Load() returning one table, then a LoadFactionFixes() with a
# table per faction. Our files are not per-faction, so only the first half is read.
FACTION_FIXES = r"function \w+:LoadFactionFixes"

FOREVER = "src/corrections/Forever/"
FOREVER_ZONES = "support/Forever/Zones/"

# Instances QuestieDB's dungeon list does not carry yet, by the area it files them under.
FOREVER_EXTRA_AREAS = {
    "The Shaper's Terrace": [16985],
    "Krol'dok Stronghold": [17780],
}

# Forever adds a Skyborne race to each side, on bits the Classic masks do not reach.
FOREVER_SIDES = (
    ("Alliance", RACES_ALLIANCE | 1 << 32),
    ("Horde", RACES_HORDE | 1 << 33),
)
RACE_SIDES = {
    "HUMAN": "Alliance", "DWARF": "Alliance", "NIGHT_ELF": "Alliance", "GNOME": "Alliance",
    "ORC": "Horde", "UNDEAD": "Horde", "TAUREN": "Horde", "TROLL": "Horde",
}

LUA_STRING = r'"(?:\\.|[^"\\])*"' + "|" + r"'(?:\\.|[^'\\])*'"
LUA_COMMENT = re.compile("(%s)|--\\[\\[.*?\\]\\]|--[^\n]*" % LUA_STRING, re.S)
STRUCTURE = re.compile(LUA_STRING + "|[{},]")
ENTRY = re.compile(r"\[(\d+)\]\s*=\s*\{")
KEYED = re.compile(r"\s*\[\w+Keys\.(\w+)\]\s*=\s*(.*)", re.S)


def qdb_text(path):
    full = os.path.join(QDB_ROOT, path)
    if not os.path.exists(full):
        sys.exit("QuestieDB file not found: %s" % full)
    return io.open(full, encoding="utf-8", errors="replace").read()


def split_fields(text, start):
    """
    The comma-separated pieces of the table opening at text[start], and the index just
    past its closing brace. A brace or comma inside a string is text, not structure.
    """
    pieces, depth, cut = [], 0, start + 1
    for m in STRUCTURE.finditer(text, start):
        token = m.group()
        if token == "{":
            depth += 1
        elif token == "}":
            depth -= 1
            if depth == 0:
                pieces.append(text[cut:m.start()])
                return pieces, m.end()
        elif token == "," and depth == 1:
            pieces.append(text[cut:m.start()])
            cut = m.end()
    sys.exit("unbalanced Lua table at offset %d" % start)


def corrections(path, stop_at=None):
    """
    One layer: id -> {key: raw value}, from a QuestieDB corrections file.

    Those are written `[id] = { [questKeys.name] = "...", ... }`. Comments go first,
    because the relation traces park whole entries in them. With `stop_at`, a regex,
    nothing from its first match onward is read.
    """
    text = LUA_COMMENT.sub(lambda m: m.group(1) or "", qdb_text(path))
    if stop_at:
        cut = re.search(stop_at, text)
        if cut:
            text = text[:cut.start()]
    layer, pos = {}, 0
    while True:
        m = ENTRY.search(text, pos)
        if not m:
            return layer
        pieces, pos = split_fields(text, m.end() - 1)
        fields = {}
        for piece in pieces:
            keyed = KEYED.match(piece)
            if keyed:
                fields[keyed.group(1)] = keyed.group(2).strip()
        if fields:
            layer.setdefault(int(m.group(1)), {}).update(fields)


def row_layer(path, keys):
    """The raw database underneath the corrections, as a layer of the named fields."""
    layer = {}
    for entity, f in rows(path, QDB_ROOT):
        fields = {key: field(f, index) for key, index in keys.items()}
        layer[entity] = {key: value for key, value in fields.items() if value is not None}
    return layer


def last(layers, entity, key):
    """A plain field as the last layer to set it left it."""
    for layer in reversed(layers):
        if key in layer.get(entity, {}):
            return layer[entity][key]
    return None


def id_lists(raw, slots):
    """`{1, 2}` as one list of ids, or `{{npcs}, {objects}, {items}}` as one per slot."""
    if slots > 1 and "{" in raw:
        pieces, _ = split_fields(raw, raw.index("{"))
    else:
        pieces = [raw]
    lists = [[int(x) for x in re.findall(r"\d+", piece)] for piece in pieces]
    return (lists + [[] for _ in range(slots)])[:slots]


def fold_ids(layers, entity, key, slots=1):
    """A list field after every layer. Each applies `key_remove`, `key`, then `key_add`."""
    value = [[] for _ in range(slots)]
    for layer in layers:
        fields = layer.get(entity, {})
        for suffix in ("_remove", "", "_add"):
            raw = fields.get(key + suffix)
            if raw is None:
                continue
            for slot, ids in enumerate(id_lists(raw, slots)):
                if suffix == "_remove":
                    value[slot] = [i for i in value[slot] if i not in ids]
                elif suffix == "_add":
                    value[slot] += [i for i in ids if i not in value[slot]]
                else:
                    value[slot] = ids
    return value


def forever_dungeons():
    """(area id, name) for each dungeon QuestieDB lists."""
    for m in re.finditer(r'\[(\d+)\]\s*=\s*\{"([^"]+)"', qdb_text(FOREVER_ZONES + "dungeons.lua")):
        yield int(m.group(1)), m.group(2)


def load_zone_symbols():
    """
    (`zoneIDs.NAME` -> area id, area id -> readable name) from the zoneIDs enum.

    The name is the symbol in title case, and the first symbol for an id is the one kept.
    """
    symbols = {m.group(1): int(m.group(2)) for m in re.finditer(
        r"^\s*([A-Z][A-Z0-9_]*)\s*=\s*(\d+)", qdb_text("src/corrections/enum/zones.lua"), re.M)}
    names = {}
    for symbol, area in symbols.items():
        names.setdefault(area, symbol.replace("_", " ").title())
    return symbols, names


def load_forever_zones():
    """(`zoneIDs.NAME` -> area id, area id -> readable name)."""
    symbols, names = load_zone_symbols()
    names.update(forever_dungeons())
    # The map table's comments spell each area the way the game does, apostrophes and all.
    for m in re.finditer(r"^\s*\[(\d+)\]\s*=\s*[1-9]\d*,\s*--\s*(.+?)\s*(?:->.*)?$",
                         qdb_text(FOREVER_ZONES + "areaIdToUiMapId.lua"), re.M):
        names[int(m.group(1))] = m.group(2)
    return symbols, names


def load_forever_areas():
    """Dungeon name -> [area id, sub-area ids...], for the dungeons QuestieDB lists."""
    areas = {name: list(ids) for name, ids in FOREVER_EXTRA_AREAS.items()}
    for area, name in forever_dungeons():
        areas.setdefault(name, []).append(area)
    children = {}
    for m in re.finditer(r"^\s*\[(\d+)\]\s*=\s*(\d+)",
                         qdb_text(FOREVER_ZONES + "subZoneToParentZone.lua"), re.M):
        children.setdefault(int(m.group(2)), []).append(int(m.group(1)))
    for ids in areas.values():
        ids.extend(child for area in list(ids) for child in children.get(area, []))
    return areas


def forever_side(races):
    """Alliance, Horde or None, from a race mask written as a number or as raceIDs names."""
    sides = set()
    for term in (races or "").split("+"):
        term = term.strip().replace("raceIDs.", "")
        if term.isdigit():
            sides.update(side for side, mask in FOREVER_SIDES if int(term) & mask)
        elif term in RACE_SIDES:
            sides.add(RACE_SIDES[term])
        elif "ALLIANCE" in term:
            sides.add("Alliance")
        elif "HORDE" in term:
            sides.add("Horde")
        elif term not in ("", "NONE"):
            sys.exit("unknown race in requiredRaces: %s" % races)
    return sides.pop() if len(sides) == 1 else None


def names_dungeon(text, dungeon):
    """Whether a quest's objectives name the dungeon, give or take a leading The."""
    return re.sub(r"^the\s+", "", dungeon.lower()) in text.lower()


def load_forever(displays):
    """
    (areas, quests by area, unfiled quests) for Forever.

    QuestieDB builds each entity from layers, and a later one overrides: the raw
    database, a generated base, what players' traces saw, then hand-written fixes.

    Unfiled quests are Forever's own with no zone recorded. The quests for four of
    the new dungeons are all like that, so main() also takes one whose objectives
    name the dungeon.
    """
    def layers(kind, fixes, keys):
        return [
            row_layer("data/Forever/forever%sDB.lua" % kind, keys),
            corrections(FOREVER + "generated/foreverBase%s.lua" % kind),
            corrections(FOREVER + "traces/forever%sTraces.lua" % kind),
            corrections(FOREVER + fixes),
        ]

    quests = layers("Quest", "foreverQuestFixes.lua", {
        "name": 1, "startedBy": 2, "requiredLevel": 4, "questLevel": 5,
        "requiredRaces": 6, "objectivesText": 8, "zoneOrSort": 17,
    })
    npcs = layers("Npc", "foreverNPCFixes.lua", {"name": 1, "zoneID": 9})
    items = layers("Item", "foreverItemFixes.lua", {"questRewards": 6})

    symbols, zone_names = load_forever_zones()
    area_maps = load_area_maps(os.path.join(QDB_ROOT, FOREVER_ZONES, "areaIdToUiMapId.lua"))

    def zone_of(raw):
        raw = (raw or "").replace("zoneIDs.", "")
        return symbols.get(raw) or (int(raw) if raw.isdigit() else None)

    def number(raw):
        return int(raw) if raw and raw.isdigit() else None

    rewards = {}
    for item in sorted(set().union(*items)):
        for quest in fold_ids(items, item, "questRewards")[0]:
            rewards.setdefault(quest, []).append(item)

    by_area, unfiled = {}, []
    for quest_id in sorted(set().union(*quests)):
        name = unquote(last(quests, quest_id, "name"))
        if not name:
            continue

        start_id = next(iter(fold_ids(quests, quest_id, "startedBy", 3)[0]), None)
        start_name = unquote(last(npcs, start_id, "name")) or None
        zone = zone_of(last(npcs, start_id, "zoneID")) if start_name else None
        if zone in CONTINENT_AREAS:
            zone = None
        start_zone = zone_names.get(zone)

        objectives = last(quests, quest_id, "objectivesText") or ""
        quest = {
            "id": quest_id,
            "name": name,
            "level": number(last(quests, quest_id, "questLevel")),
            "minLevel": number(last(quests, quest_id, "requiredLevel")),
            "side": forever_side(last(quests, quest_id, "requiredRaces")),
            "startedBy": start_name,
            "startedById": start_id if start_name else None,
            "startedByDisplay": displays.get(start_id) if start_name else None,
            "startZone": start_zone,
            "startZoneMap": area_maps.get(zone) if start_zone else None,
            "rewards": sorted(rewards.get(quest_id, [])),
            "text": " ".join(unquote(s) for s in re.findall(LUA_STRING, objectives)),
        }

        filed = last(quests, quest_id, "zoneOrSort")
        if zone_of(filed):
            by_area.setdefault(zone_of(filed), []).append(quest)
        elif not filed and quest_id not in quests[0]:
            unfiled.append(quest)
    return load_forever_areas(), by_area, unfiled


def load_era_areas():
    """
    Dungeon name -> [areaID, subAreaID...].

    Ids at 10000 and above are QuestieDB's synthetic sub-area entries, and some names
    appear twice because a later expansion revisited the dungeon, so the real Classic
    id is the lowest one below that line.
    """
    text = LUA_COMMENT.sub(lambda m: m.group(1) or "", qdb_text(ERA_ZONES + "dungeons.lua"))
    areas = {}
    for m in re.finditer(r'\[(\d+)\]\s*=\s*\{"([^"]+)",(nil|\{[\d,]*\})', text):
        area_id, name = int(m.group(1)), m.group(2)
        if area_id >= 10000:
            continue
        subs = [int(x) for x in re.findall(r"\d+", m.group(3))]
        if name not in areas or area_id < areas[name][0]:
            areas[name] = [area_id] + subs
    return areas


def load_era(displays):
    """
    (areas, quests by area) for Classic Era.

    Two layers: the raw Classic database, then the Load() half of QuestieDB's Era
    fixes. A quest whose `zoneOrSort` is not an area (a class or profession sort, or
    none) is not filed anywhere.
    """
    def layers(raw, fixes, keys):
        return [
            row_layer("data/Classic/classic%sDB.lua" % raw, keys),
            corrections(ERA + "classic%sFixes.lua" % fixes, stop_at=FACTION_FIXES),
        ]

    quests = layers("Quest", "Quest", {
        "name": 1, "startedBy": 2, "requiredLevel": 4, "questLevel": 5,
        "requiredRaces": 6, "zoneOrSort": 17,
    })
    npcs = layers("Npc", "NPC", {"name": 1, "zoneID": 9})
    items = layers("Item", "Item", {"questRewards": 6})

    symbols, zone_names = load_zone_symbols()
    area_maps = load_area_maps(os.path.join(QDB_ROOT, ERA_ZONES, "areaIdToUiMapId.lua"))

    def zone_of(raw):
        raw = (raw or "").replace("zoneIDs.", "")
        return symbols.get(raw) or (int(raw) if raw.isdigit() else None)

    def number(raw):
        return int(raw) if raw and raw.isdigit() else None

    rewards = {}
    for item in sorted(set().union(*items)):
        for quest in fold_ids(items, item, "questRewards")[0]:
            rewards.setdefault(quest, []).append(item)

    areas = load_era_areas()

    def also_under(quest_id):
        dungeon = ALSO_UNDER.get(quest_id)
        if not dungeon:
            return None
        key = next((k for k in areas if k.lower() == dungeon.lower()), None)
        if not key:
            sys.exit("ALSO_UNDER names a dungeon QuestieDB does not list: %s" % dungeon)
        return areas[key][0]

    by_area = {}
    for quest_id in sorted(set().union(*quests)):
        area = zone_of(last(quests, quest_id, "zoneOrSort"))
        name = unquote(last(quests, quest_id, "name"))
        if not name:
            continue
        filed = [a for a in (area, also_under(quest_id)) if a]
        if not filed:
            continue

        start_id = next(iter(fold_ids(quests, quest_id, "startedBy", 3)[0]), None)
        start_name = unquote(last(npcs, start_id, "name")) or None
        zone = zone_of(last(npcs, start_id, "zoneID")) if start_name else None
        if zone in CONTINENT_AREAS:
            zone = None
        start_zone = zone_names.get(zone)

        quest = {
            "id": quest_id,
            "name": name,
            "level": number(last(quests, quest_id, "questLevel")),
            "minLevel": number(last(quests, quest_id, "requiredLevel")),
            "side": forever_side(last(quests, quest_id, "requiredRaces")),
            "startedBy": start_name,
            "startedById": start_id if start_name else None,
            "startedByDisplay": displays.get(start_id) if start_name else None,
            "startZone": start_zone,
            "startZoneMap": area_maps.get(zone) if start_zone else None,
            "rewards": sorted(rewards.get(quest_id, [])),
        }
        for area in dict.fromkeys(filed):
            by_area.setdefault(area, []).append(quest)
    return areas, by_area


def coverage(quests):
    """(label, count) for each thing a quest row can show, in the order printed."""
    return [
        ("quests", len(quests)),
        ("with a giver", sum(1 for q in quests if q["startedBy"])),
        ("with a start map", sum(1 for q in quests if q["startZoneMap"])),
    ]


def render(dungeon_name, quests):
    out = [
        "--[[",
        "Dungeon quests for %s." % dungeon_name,
        "",
        "Quest data from QuestieDB (https://github.com/Questie/QuestieDB) at commit",
        "%s, with its corrections applied. QuestieDB's" % PINNED_QUESTIEDB,
        "content derives from Questie and the work of its contributors.",
        "",
        "This file is licensed under the GNU General Public License v3.0; see LICENSE in",
        "the repository root.",
        "",
        "Generated by tools/gen_dungeon_quests.py. Do not edit by hand; re-run the tool",
        "instead.",
        "]]",
        "select(2, ...).SetupGlobalFacade()",
        "",
        "QuestService.Register(%s, {" % lua_string(dungeon_name),
    ]
    for q in quests:
        parts = ["id = %d" % q["id"], "name = %s" % lua_string(q["name"])]
        if q["level"]:
            parts.append("level = %d" % q["level"])
        if q["minLevel"]:
            parts.append("minLevel = %d" % q["minLevel"])
        if q["side"]:
            parts.append("side = %s" % lua_string(q["side"]))
        if q["startedBy"]:
            parts.append("startedBy = %s" % lua_string(q["startedBy"]))
        if q["startZone"]:
            parts.append("startZone = %s" % lua_string(q["startZone"]))
        if q["startZoneMap"]:
            parts.append("startZoneMap = %d" % q["startZoneMap"])
        if q["startedById"]:
            parts.append("startedById = %d" % q["startedById"])
        if q["startedByDisplay"]:
            parts.append("startedByDisplay = %d" % q["startedByDisplay"])
        if q["rewards"]:
            parts.append("rewards = { %s }" % ", ".join(str(i) for i in q["rewards"]))
        out.append("\t{")
        out.extend("\t\t%s," % part for part in parts)
        out.append("\t},")
    out.append("})")
    return "\r\n".join(out) + "\r\n"


def main():
    global QDB_ROOT
    ap = argparse.ArgumentParser()
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--flavour", default="era")
    ap.add_argument("--questiedb", default=QDB_ROOT, metavar="DIR",
                    help="QuestieDB checkout at the pinned commit (default: %(default)s)")
    args = ap.parse_args()

    QDB_ROOT = args.questiedb
    require_pin(QDB_ROOT)

    displays = load_npc_displays()
    if args.flavour == "forever":
        areas, by_area, unfiled = load_forever(displays)
    else:
        unfiled = []
        areas, by_area = load_era(displays)

    src_dir = os.path.join(AG_ROOT, "data", "Dungeons", args.flavour)
    out_dir = os.path.join(AG_ROOT, "data", "Quests", args.flavour)
    if not args.dry_run:
        os.makedirs(out_dir, exist_ok=True)

    total, written, skipped, everything = 0, 0, [], []
    for filename in sorted(os.listdir(src_dir)):
        if not filename.endswith(".lua"):
            continue
        text = io.open(os.path.join(src_dir, filename), encoding="utf-8",
                       errors="replace").read()
        m = re.search(r'name = "([^"]+)"', text)
        if not m:
            continue
        dungeon = m.group(1)

        key = DUNGEON_ALIASES.get(dungeon, dungeon)
        if key not in areas:
            key = next((k for k in areas if k.lower() == key.lower()), None)
        named = [q for q in unfiled if names_dungeon(q["text"], dungeon)]
        if not key and not named:
            skipped.append((dungeon, "no QuestieDB dungeon entry"))
            continue

        quests = [q for area in areas.get(key, []) for q in by_area.get(area, [])] + named
        quests.sort(key=lambda q: (q["level"] or 0, q["name"]))
        if not quests:
            skipped.append((dungeon, "QuestieDB lists no quests for area %d" % areas[key][0]))
            continue

        total += len(quests)
        written += 1
        everything += quests
        note = "  (%d by name)" % len(named) if named else ""
        print("%-30s %3d quests%s" % (dungeon, len(quests), note))
        if not args.dry_run:
            path = os.path.join(out_dir, filename)
            io.open(path, "wb").write(render(dungeon, quests).encode("utf-8"))

    print("\n%d dungeons, %d quests%s" % (written, total, " (dry run)" if args.dry_run else ""))
    if args.dry_run:
        for label, count in coverage(everything):
            print("  %-28s %d" % (label, count))
    for dungeon, why in skipped:
        note = " (expected: Season of Discovery)" if dungeon in NO_QUESTIE_ENTRY else ""
        print("  skipped %-28s %s%s" % (dungeon, why, note))


if __name__ == "__main__":
    main()
