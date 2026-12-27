#!/usr/bin/env python3
"""
QuestieDB -> Adventure Guide Classic dungeon quest tool.

Generates `data/Quests/<flavour>/<Dungeon>.lua`, one QuestService.Register call per
dungeon, from one QuestieDB checkout (https://github.com/Questie/QuestieDB). Every
flavour comes from it, each as layers where a later one overrides: Era is the raw
Classic database then QuestieDB's Era corrections; TBC is the raw Burning Crusade
database, the Era corrections for what it kept, then the TBC ones; Forever is the raw
database, a generated base, what players' traces saw, then hand-written fixes.

The checkout must be at PINNED_QUESTIEDB, the commit every generated file names in its
header. The tool reads `<checkout>/.git/HEAD` as a file to check that, and stops if it
differs; it never runs anything in the checkout. To move the pin, change the constant,
check that commit out, regenerate every flavour and review the diff.

Join key: the dungeon's AreaTable id == the quest's `zoneOrSort` (field 17).
Our own instance files supply the dungeon names; QuestieDB's dungeon list supplies
the area ids.

Burning Crusade needs one more step. QuestieDB files most Outland dungeon quests under
the complex -- Hellfire Citadel, Coilfang Reservoir -- and not under the wing they are
done in, so a quest filed under a complex goes to each dungeon its own data places it
in: where it is given or handed in, or where what it asks for is killed or dropped.
`--dry-run` lists the ones that end up in no dungeon.

Rewards are not in the quest table. They are in the *item* table, where field 6
(`questRewards`) lists the quests an item is a reward for, so this inverts that.

Usage:
    python tools/gen_dungeon_quests.py --questiedb <dir>                    # data/Quests/era/*.lua
    python tools/gen_dungeon_quests.py --questiedb <dir> --flavour tbc      # data/Quests/tbc/*.lua
    python tools/gen_dungeon_quests.py --questiedb <dir> --flavour forever  # data/Quests/forever/*.lua
    python tools/gen_dungeon_quests.py --questiedb <dir> --dry-run          # report coverage, write nothing
"""
import argparse
import copy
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
# npc id -> the name npc_models.tsv has for a creature the client has since renamed.
# A display is otherwise taken only when the two names agree; see Source.display.
RENAMED = {
    10776: "Finkle Einhorn",    # Pip Quickwit, in Blackrock Spire
}

# QuestieDB names a few dungeons differently from us.
DUNGEON_ALIASES = {
    "Stormwind Stockade": "The Stockade",
    "Magister's Terrace": "Magisters' Terrace",
}

# Season of Discovery instances. QuestieDB lists them only under ids of 10000 and above,
# which the Era dungeon list leaves out, so they have no entry here.
# Named so a missing match reads as expected rather than as a fault.
NO_QUESTIE_ENTRY = {"Demon Fall Canyon", "Karazhan Crypts"}

# Quests done inside a dungeon that QuestieDB's Era corrections file somewhere else, so
# the join on `zoneOrSort` no longer finds them. Quest id -> the dungeon, by QuestieDB's
# name for it, to show the quest under as well. Applied after the corrections. Each entry
# is a maintainer's ruling; add one only for a quest that is really done in the dungeon.
# A quest done in more than one dungeon names them all, as a tuple.
ALSO_UNDER = {
    7463: "Dire Maul",                  # Arcane Refreshment: refiled to the mage class sort
    4146: "The Temple of Atal'Hakkar",  # Zapper Fuel: refiled to Un'Goro Crater
}

# The same for Burning Crusade, which reads this table and not Era's. These are quests
# QuestieDB files under the zone they are given in, or a class or profession sort, with
# nothing in their data that says which dungeon: the item wanted has no drop recorded, or
# the quest is the hand-in after an event inside. For a quest filed under a complex the
# ruling is the whole answer, and place_in_wings leaves it alone.
TBC_ALSO_UNDER = {
    9494: "The Shattered Halls",                         # Fel Embers
    9587: "Hellfire Ramparts",                           # Dark Tidings (Alliance)
    9588: "Hellfire Ramparts",                           # Dark Tidings (Horde)
    9637: ("The Shattered Halls", "Sethekk Halls"),      # Kalynna's Request
    9832: ("The Steamvault", "The Arcatraz"),            # The Second and Third Fragments
    9837: "The Black Morass",                            # Return to Khadgar
    10168: "Auchenai Crypts",                            # What the Soul Sees
    10257: "The Botanica",                               # Capturing the Keystone
    10665: "The Mechanar",                               # Fresh From the Mechanar
    10666: "Shadow Labyrinth",                           # The Lexicon Demonica
    10667: "The Steamvault",                             # Underworld Loam
    10670: "The Shattered Halls",                        # Tear of the Earthmother
    10706: "The Arcatraz",                               # A Mysterious Portent
    10884: "The Shattered Halls",                        # Trial of the Naaru: Mercy
    10885: ("The Steamvault", "Shadow Labyrinth"),       # Trial of the Naaru: Strength
    10886: "The Arcatraz",                               # Trial of the Naaru: Tenacity
    10897: "The Botanica",                               # Master of Potions
    10902: "The Black Morass",                           # Master of Elixirs
    11001: "Sethekk Halls",                              # Vanquish the Raven God
}

# Burning Crusade quests the rules above place wrongly, left out of every dungeon.
TBC_LEFT_OUT = {
    # I See Dead Draenei: the start of an outdoor chain, spoken to "outside of the
    # Auchenai Crypts". Nothing in its data is inside; only that sentence placed it.
    10227,
    # Nice Hat...: QuestieDB has the quest twice. 12515 carries no race and so shows to
    # everyone; with this one beside it an Alliance player gets the same row twice.
    12513,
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
    lines = io.open(full, encoding="utf-8", errors="replace").read().splitlines()
    # The data is one long-string table, `[[return {` to `}]]`, a row to a line. A file
    # without that opening is rows from its first line, which is what the tests write.
    start = next((i + 1 for i, line in enumerate(lines) if ROWS_OPEN.search(line)), 0)
    unread = []
    for number, line in enumerate(lines[start:], start + 1):
        stripped = line.strip()
        if stripped.startswith("}]]"):
            break
        if not stripped or stripped.startswith("--"):
            continue
        row = read_row(line)
        if row:
            yield row
        else:
            unread.append((number, stripped))
    # Every other line in the table is a row this tool did not understand. Dropping it
    # would lose a quest, an NPC or an item without a word, so stop instead.
    if unread:
        sys.exit("%s: %d line(s) in the table are not rows this tool can read, the first "
                 "at line %d: %s" % (full, len(unread), unread[0][0], unread[0][1][:160]))


ROWS_OPEN = re.compile(r"\[\[return \{\s*$")
ROW = re.compile(r"\s*\[(\d+)\] = \{")
ROW_END = re.compile(r"\s*,?\s*(--.*)?$")


def read_row(line):
    """(id, fields) for one `[id] = {...},` line, with or without a comment after it."""
    m = ROW.match(line)
    if not m:
        return None
    try:
        pieces, end = split_fields(line, m.end() - 1)
    except SystemExit:
        return None
    if not ROW_END.match(line, end):
        return None
    return int(m.group(1)), pieces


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
    """NPC id -> (display id, the creature's name there), from tools/npc_models.tsv."""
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
            displays[int(parts[0])] = (display, parts[2] if len(parts) > 2 else "")
    return displays


def lua_string(value):
    return '"%s"' % value.replace("\\", "\\\\").replace('"', '\\"')


# --- The QuestieDB checkout: layers of corrections over a raw database ---------

# The fields read from each raw database, by their 1-based position in a row
# (QuestieDB's src/meta/*.lua). A corrections layer names its fields, so needs no index.
QUEST_KEYS = {
    "name": 1, "startedBy": 2, "finishedBy": 3, "requiredLevel": 4, "questLevel": 5,
    "requiredRaces": 6, "objectivesText": 8, "triggerEnd": 9, "objectives": 10,
    "preQuestGroup": 12, "preQuestSingle": 13, "zoneOrSort": 17,
}
NPC_KEYS = {"name": 1, "spawns": 7, "zoneID": 9, "friendlyToFaction": 13}
OBJECT_KEYS = {"name": 1, "spawns": 4, "zoneID": 5}
ITEM_KEYS = {"name": 1, "npcDrops": 2, "objectDrops": 3, "questRewards": 6}

ERA = "src/corrections/Era/"
ERA_ZONES = "support/Zones/"
# Each Era fixes file is a Load() returning one table, then a LoadFactionFixes() with a
# table per faction. Our files are not per-faction, so only the first half is folded.
# The second half is read for one thing: which faction each of a quest's givers serves.
FACTION_FIXES = r"function \w+:LoadFactionFixes"
FACTION_TABLE = r"local \w+%s\s*=\s*\{"
SIDES = ("Alliance", "Horde")
# An NPC's `friendlyToFaction`: "AH", or none at all, says nothing about who it serves.
FRIENDLY_SIDES = {"A": "Alliance", "H": "Horde"}

TBC = "src/corrections/Tbc/"
# Burning Crusade adds a race to each side: Draenei and Blood Elves.
TBC_SIDES = (
    ("Alliance", RACES_ALLIANCE | 1024),
    ("Horde", RACES_HORDE | 512),
)
# The areas QuestieDB files most Outland dungeon quests under: not the dungeon but the
# complex it is a wing of, which one `zoneOrSort` cannot tell apart. A quest filed
# under one of these goes to the dungeons its own data places it in (see done_in).
TBC_COMPLEXES = {
    1941,        # Caverns of Time
    3535, 3563,  # Hellfire Citadel
    3688, 3917,  # Auchindoun
    3842, 3845,  # Tempest Keep
    3905,        # Coilfang Reservoir
    4095,        # Magisters' Terrace, by the area around its door
}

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
    "DRAENEI": "Alliance", "BLOOD_ELF": "Horde",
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
    return entries(text)


def faction_corrections(path, start_at=FACTION_FIXES):
    """
    {"Alliance": layer, "Horde": layer} from the per-faction half of an Era fixes file:
    the `local ...Horde = {` and `local ...Alliance = {` tables after `start_at`. A
    side the file has no table for is an empty layer.
    """
    text = LUA_COMMENT.sub(lambda m: m.group(1) or "", qdb_text(path))
    cut = re.search(start_at, text)
    halves = {}
    for side in SIDES:
        opening = cut and re.compile(FACTION_TABLE % side).search(text, cut.start())
        if not opening:
            halves[side] = {}
            continue
        _, end = split_fields(text, opening.end() - 1)
        halves[side] = entries(text[opening.end():end])
    return halves


def entries(text):
    """id -> {key: raw value} for each `[id] = { [xKeys.key] = value, ... }` in text."""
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


def inherited(layer, raw):
    """
    An older expansion's corrections as a later one takes them: only for what its own
    raw database still has. A correction cannot bring back an entity the expansion
    removed, unless it names it, which makes it a whole entity of its own.
    """
    return {entity: fields for entity, fields in layer.items()
            if entity in raw or "name" in fields}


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


SPAWN_ZONE = re.compile(r"\[\s*([\w.]+)\s*\]\s*=\s*\{((?:\s*\{[^{}]*\}\s*,?)*)\s*\}")
SPAWN_POINT = re.compile(r"\{\s*(-?\d+(?:\.\d+)?)\s*,\s*(-?\d+(?:\.\d+)?)")


def parse_spawns(raw, symbols):
    """
    `{[17] = {{46.3, 73.9}}, [zoneIDs.WESTFALL] = {{37.4, 50.6}}}` as
    {area id: [(x, y), ...]}, in percent of the zone map. A third number in a spawn
    is its phase and is dropped; a zone symbol the enum does not have is skipped.
    """
    spawns = {}
    for m in SPAWN_ZONE.finditer(raw or ""):
        key = m.group(1).replace("zoneIDs.", "")
        area = int(key) if key.isdigit() else symbols.get(key)
        if area is None:
            continue
        points = [(float(x), float(y)) for x, y in SPAWN_POINT.findall(m.group(2))]
        spawns.setdefault(area, []).extend(points)
    return spawns


def fold_spawns(layers, entity, symbols):
    """Spawns after every layer. Each applies `spawns_remove`, `spawns`, then `spawns_add`."""
    value = {}
    for layer in layers:
        fields = layer.get(entity, {})
        for area, points in parse_spawns(fields.get("spawns_remove"), symbols).items():
            value[area] = [p for p in value.get(area, []) if p not in points]
        if "spawns" in fields:
            value = parse_spawns(fields["spawns"], symbols)
        for area, points in parse_spawns(fields.get("spawns_add"), symbols).items():
            have = value.setdefault(area, [])
            have.extend(p for p in points if p not in have)
    return value


def is_point(point):
    """Both numbers in 0..100. QuestieDB writes {-1, -1} for a spawn inside an instance."""
    return all(0 <= value <= 100 for value in point)


def pick_point(spawns, own_zone, area_maps):
    """
    (zone, (x, y)), (zone, None) or (None, None): where to say an NPC or object is.

    With a zone of its own, the first real spawn there or no point at all -- never one
    from another zone, which would be drawn on the wrong map. Without one, the
    lowest-numbered spawn zone that has a map and a real spawn. A continent is never
    picked.
    """
    if own_zone:
        return own_zone, next((p for p in spawns.get(own_zone, []) if is_point(p)), None)
    for zone in sorted(spawns):
        if zone in CONTINENT_AREAS or not area_maps.get(zone):
            continue
        point = next((p for p in spawns[zone] if is_point(p)), None)
        if point:
            return zone, point
    return None, None


def fmt_coord(value):
    """A map percentage to at most two places, without trailing zeros: 35.0 -> "35"."""
    return ("%.2f" % value).rstrip("0").rstrip(".")


def objective_text(raw):
    """`{"A.","B."}` as "A. B.", or None when there is nothing to say."""
    parts = [unquote(s).replace("\\n", " ").strip() for s in re.findall(LUA_STRING, raw or "")]
    return " ".join(part for part in parts if part) or None


def objective_ids(raw):
    """
    (NPC ids, object ids, item ids) a quest's `objectives` asks for. The field is six
    slots: creatures, objects, items, reputation, kill credit and spells. Each of the
    first three is a list of `{id, text, icon}`; kill credit is `{{ids}, id, text}`
    and counts as NPCs. The texts go first, since "Kill 4" is not an id.
    """
    if not raw or "{" not in raw:
        return [], [], []
    slots, _ = split_fields(raw, raw.index("{"))
    slots = [re.sub(LUA_STRING, "", slot) for slot in slots] + [""] * 5

    def firsts(slot):
        return [int(n) for n in re.findall(r"\{\s*(\d+)", slot)]

    credit = [int(n) for n in re.findall(r"\d+", slots[4])]
    return list(dict.fromkeys(firsts(slots[0]) + credit)), firsts(slots[1]), firsts(slots[2])


def mark_inside(quests, dungeon_areas):
    """
    Set `startsInside` on each quest whose starter is in one of the dungeon's own areas,
    and drop its `startAt`: QuestieDB records no real coordinates inside an instance.
    The same for each further starter, and `endsInside` and `endAt` for the turn-in.
    The zone and its map stay on both ends; only the point goes.
    """
    for quest in quests:
        for start in [quest] + (quest.get("otherStarts") or []):
            if start.get("_startArea") in dungeon_areas:
                start["startsInside"] = True
                start.pop("startAt", None)
        if quest.get("_endArea") in dungeon_areas:
            quest["endsInside"] = True
            quest.pop("endAt", None)


class Source(object):
    """
    One flavour's layers and zone tables, and the quest entry they add up to.

    `quests`, `npcs`, `objects` and `items` are each a list of layers, later ones
    overriding. `symbols` is `zoneIDs.NAME` -> area id, `zone_names` area id -> name,
    `area_maps` area id -> uiMapID, `displays` NPC id -> (display id, name). `faction_quests`
    is {"Alliance": layers, "Horde": layers}, what QuestieDB changes for one faction
    only; it is never folded into the entry, only asked who a giver serves. `sides` is
    the race mask of each faction, which differs by flavour.
    """

    def __init__(self, quests, npcs, objects, items, symbols, zone_names, area_maps, displays,
                 faction_quests=None, sides=None):
        self.quests, self.npcs, self.objects, self.items = quests, npcs, objects, items
        self.symbols, self.zone_names, self.area_maps = symbols, zone_names, area_maps
        self.displays = displays
        self.faction_quests = faction_quests or {}
        self.sides = sides or FOREVER_SIDES
        self.rewards = {}
        for item in sorted(set().union(*items)):
            for quest in fold_ids(items, item, "questRewards")[0]:
                self.rewards.setdefault(quest, []).append(item)

    def zone_of(self, raw):
        raw = (raw or "").replace("zoneIDs.", "")
        return self.symbols.get(raw) or (int(raw) if raw.isdigit() else None)

    def quest_ids(self):
        return sorted(set().union(*self.quests))

    def quest_name(self, quest_id):
        return unquote(last(self.quests, quest_id, "name"))

    def place(self, layers, entity):
        """
        (area, zone name, map id, point) for an NPC or object, each None when unknown.

        The area is its own zone, or failing that where pick_point finds it. A
        continent is no zone at all. The point is given only beside a map id, because
        a percentage means nothing without the map it is a percentage of.
        """
        own = self.zone_of(last(layers, entity, "zoneID"))
        if own in CONTINENT_AREAS:
            return None, None, None, None
        area, point = pick_point(fold_spawns(layers, entity, self.symbols), own, self.area_maps)
        name = self.zone_names.get(area)
        zone_map = (self.area_maps.get(area) if name else None) or None
        return area, name, zone_map, point if zone_map else None

    def areas_of(self, layers, entity):
        """Every area an NPC or object is in: its own zone and each zone it spawns in."""
        own = self.zone_of(last(layers, entity, "zoneID"))
        return set(fold_spawns(layers, entity, self.symbols)) | ({own} if own else set())

    def done_in(self, quest_id):
        """
        Every area a quest's own data places it in: where the NPCs and objects that
        start and finish it are, where what it asks for is killed, used or dropped,
        and where its trigger is.
        """
        quests = self.quests
        npcs, things, _ = fold_ids(quests, quest_id, "startedBy", 3)
        for slot, ids in zip((npcs, things), fold_ids(quests, quest_id, "finishedBy", 2)):
            slot += ids
        wanted = objective_ids(last(quests, quest_id, "objectives"))
        npcs += wanted[0]
        things += wanted[1]
        for item in wanted[2]:
            npcs += fold_ids(self.items, item, "npcDrops")[0]
            things += fold_ids(self.items, item, "objectDrops")[0]
        areas = set(parse_spawns(last(quests, quest_id, "triggerEnd"), self.symbols))
        for layers, ids in ((self.npcs, npcs), (self.objects, things)):
            for entity in ids:
                areas |= self.areas_of(layers, entity)
        return areas

    def first_named(self, layers, ids):
        """(id, name) of the first of these the layers can name, or (None, None)."""
        for entity in ids:
            name = unquote(last(layers, entity, "name"))
            if name:
                return entity, name
        return None, None

    def display(self, npc, name):
        """
        {"startedByDisplay": id} for an NPC the display table knows by this name.

        The id alone is not enough. Forever numbers its own creatures in ranges the
        Classic and Burning Crusade databases already use, so an id can be somebody
        else's there, and a confident wrong model is worse than none. Where the names
        differ the display is left out and `_displayOf` says whose it was, for the
        run to report; like `_startArea` it is never rendered. RENAMED holds the few
        that are one creature under two names.
        """
        display, known_as = self.displays.get(npc) or (None, None)
        if display and known_as.lower() != name.lower() and RENAMED.get(npc) != known_as:
            return {"startedByDisplay": None, "_displayOf": known_as}
        return {"startedByDisplay": display}

    def named_quests(self, quest_id, key):
        """[(id, name)] for a prerequisite list, leaving out any quest we cannot name."""
        named = []
        for other in fold_ids(self.quests, quest_id, key)[0]:
            name = self.quest_name(other)
            if name and other != quest_id and (other, name) not in named:
                named.append((other, name))
        return named

    def starters_for(self, quest_id, side):
        """The NPCs that start a quest for one faction: the shared list, then that faction's fix."""
        layers = self.quests + self.faction_quests.get(side, [])
        return fold_ids(layers, quest_id, "startedBy", 3)[0]

    def starter_side(self, quest_id, npc):
        """
        Alliance, Horde or None: the one faction this NPC gives this quest to.

        QuestieDB's per-faction fixes decide where they give the quest to one faction
        through this NPC and not the other. Failing that, an NPC friendly to one
        faction only serves that one. None is both, or not known.
        """
        serves = [side for side in SIDES if npc in self.starters_for(quest_id, side)]
        if len(serves) == 1:
            return serves[0]
        return FRIENDLY_SIDES.get(unquote(last(self.npcs, npc, "friendlyToFaction")))

    def other_starts(self, quest_id, first, npc_ids):
        """
        An entry for each NPC that starts the quest besides `first`, in the order
        QuestieDB lists them, then any a per-faction fix adds. One we cannot name is
        left out. Zone, map and point follow the same rules as the first starter's.
        """
        every = list(npc_ids)
        for side in SIDES:
            every += self.starters_for(quest_id, side)
        others = []
        for npc in dict.fromkeys(every):
            name = unquote(last(self.npcs, npc, "name"))
            if npc == first or not name:
                continue
            area, zone, zone_map, point = self.place(self.npcs, npc)
            other = {"startedBy": name, "startedById": npc,
                     "startZone": zone, "startZoneMap": zone_map,
                     "startSide": self.starter_side(quest_id, npc), "_startArea": area}
            other.update(self.display(npc, name))
            if point:
                other["startAt"] = point
            others.append(other)
        return others

    def quest(self, quest_id):
        """
        The entry for one quest. Keys the generated file does not write are still
        present, as None or empty, so render() and coverage() need not ask twice.
        `_startArea` and `text` are for this tool only and are never rendered.
        """
        def number(raw):
            return int(raw) if raw and raw.isdigit() else None

        quests = self.quests
        objectives = last(quests, quest_id, "objectivesText")
        quest = {
            "id": quest_id,
            "name": self.quest_name(quest_id),
            "level": number(last(quests, quest_id, "questLevel")),
            "minLevel": number(last(quests, quest_id, "requiredLevel")),
            "side": forever_side(last(quests, quest_id, "requiredRaces"), self.sides),
            "startedBy": None, "startedById": None, "startedByDisplay": None,
            "startZone": None, "startZoneMap": None,
            "rewards": sorted(self.rewards.get(quest_id, [])),
            "objective": objective_text(objectives),
            "text": " ".join(unquote(s) for s in re.findall(LUA_STRING, objectives or "")),
            "requires": self.named_quests(quest_id, "preQuestSingle"),
            "requiresAll": self.named_quests(quest_id, "preQuestGroup"),
        }

        # Starter: the first NPC, else the first object, else the first item. Only the
        # first NPC is asked for, as before; an object or item is the first we can name.
        # The NPCs after the first go in `otherStarts`, each with the faction it serves,
        # because the first of several is often the other faction's.
        npc_ids, object_ids, item_ids = fold_ids(quests, quest_id, "startedBy", 3)
        npc, npc_name = self.first_named(self.npcs, npc_ids[:1])
        thing, thing_name = self.first_named(self.objects, object_ids)
        item, item_name = self.first_named(self.items, item_ids)
        where = None
        if npc_name:
            quest.update(self.display(npc, npc_name))
            quest.update(startedBy=npc_name, startedById=npc,
                         startSide=self.starter_side(quest_id, npc),
                         otherStarts=self.other_starts(quest_id, npc, npc_ids))
            where = self.place(self.npcs, npc)
        elif thing_name:
            quest.update(startedBy=thing_name, startKind="object")
            where = self.place(self.objects, thing)
        elif item_name:
            quest.update(startedBy=item_name, startKind="item")
        if where:
            area, zone, zone_map, point = where
            quest.update(_startArea=area, startZone=zone, startZoneMap=zone_map)
            if point:
                quest["startAt"] = point

        # Turn-in: the first NPC we can name, else the first object.
        npc_ids, object_ids = fold_ids(quests, quest_id, "finishedBy", 2)
        npc, npc_name = self.first_named(self.npcs, npc_ids)
        thing, thing_name = self.first_named(self.objects, object_ids)
        where = None
        if npc_name:
            quest["endedBy"] = npc_name
            where = self.place(self.npcs, npc)
        elif thing_name:
            quest.update(endedBy=thing_name, endKind="object")
            where = self.place(self.objects, thing)
        if where:
            area, zone, zone_map, point = where
            quest.update(_endArea=area, endZone=zone, endZoneMap=zone_map)
            if point:
                quest["endAt"] = point
        return quest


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


def forever_side(races, masks=FOREVER_SIDES):
    """Alliance, Horde or None, from a race mask written as a number or as raceIDs names."""
    sides = set()
    for term in (races or "").split("+"):
        term = term.strip().replace("raceIDs.", "")
        if term.isdigit():
            sides.update(side for side, mask in masks if int(term) & mask)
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

    symbols, zone_names = load_forever_zones()
    source = Source(
        quests=layers("Quest", "foreverQuestFixes.lua", QUEST_KEYS),
        npcs=layers("Npc", "foreverNPCFixes.lua", NPC_KEYS),
        objects=layers("Object", "foreverObjectFixes.lua", OBJECT_KEYS),
        items=layers("Item", "foreverItemFixes.lua", ITEM_KEYS),
        symbols=symbols, zone_names=zone_names, displays=displays,
        area_maps=load_area_maps(os.path.join(QDB_ROOT, FOREVER_ZONES, "areaIdToUiMapId.lua")),
    )

    by_area, unfiled = {}, []
    for quest_id in source.quest_ids():
        if not source.quest_name(quest_id):
            continue
        filed = last(source.quests, quest_id, "zoneOrSort")
        if source.zone_of(filed):
            by_area.setdefault(source.zone_of(filed), []).append(source.quest(quest_id))
        elif not filed and quest_id not in source.quests[0]:
            unfiled.append(source.quest(quest_id))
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

    symbols, zone_names = load_zone_symbols()
    source = Source(
        quests=layers("Quest", "Quest", QUEST_KEYS),
        npcs=layers("Npc", "NPC", NPC_KEYS),
        objects=layers("Object", "Object", OBJECT_KEYS),
        items=layers("Item", "Item", ITEM_KEYS),
        symbols=symbols, zone_names=zone_names, displays=displays,
        area_maps=load_area_maps(os.path.join(QDB_ROOT, ERA_ZONES, "areaIdToUiMapId.lua")),
        faction_quests={side: [layer] for side, layer in
                        faction_corrections(ERA + "classicQuestFixes.lua").items()},
    )
    areas = load_era_areas()
    return areas, file_by_area(source, areas)


def load_tbc(displays):
    """
    (areas, quests by area) for Burning Crusade.

    Three layers, as QuestieDB builds that flavour: the raw TBC database, the Load()
    half of the Era fixes for whatever TBC still has (see inherited), then the Load()
    half of the TBC fixes. The per-faction halves of both quest files say who a giver
    serves, TBC's over Era's. Zones and dungeons are the tables Era reads, which
    carry Outland too.
    """
    def layers(raw, fixes, keys):
        base = row_layer("data/TBC/tbc%sDB.lua" % raw, keys)
        era = corrections(ERA + "classic%sFixes.lua" % fixes, stop_at=FACTION_FIXES)
        return [
            base,
            inherited(era, base),
            corrections(TBC + "tbc%sFixes.lua" % fixes, stop_at=FACTION_FIXES),
        ]

    era_sides = faction_corrections(ERA + "classicQuestFixes.lua")
    tbc_sides = faction_corrections(TBC + "tbcQuestFixes.lua")
    symbols, zone_names = load_zone_symbols()
    source = Source(
        quests=layers("Quest", "Quest", QUEST_KEYS),
        npcs=layers("Npc", "NPC", NPC_KEYS),
        objects=layers("Object", "Object", OBJECT_KEYS),
        items=layers("Item", "Item", ITEM_KEYS),
        symbols=symbols, zone_names=zone_names, displays=displays,
        area_maps=load_area_maps(os.path.join(QDB_ROOT, ERA_ZONES, "areaIdToUiMapId.lua")),
        faction_quests={side: [era_sides[side], tbc_sides[side]] for side in SIDES},
        sides=TBC_SIDES,
    )
    areas = load_era_areas()
    by_area = file_by_area(source, areas, TBC_ALSO_UNDER, TBC_LEFT_OUT)
    return areas, by_area, place_in_wings(source, areas, by_area, TBC_COMPLEXES, TBC_ALSO_UNDER)


def place_in_wings(source, areas, by_area, complexes, ruled=()):
    """
    Add each quest filed under a complex to the dungeons it is done in, and return the
    quests that are done in none we can tell.

    The quest's own data decides (see Source.done_in). Only when that places it in no
    dungeon at all do its objectives get a say, by naming one, which is how Forever's
    unfiled quests are placed too. A quest done in two dungeons is under both, as an
    entry of its own in each, because mark_inside writes on the entry. A quest nobody
    gives and nobody takes is a marker the game keeps for itself, and is placed nowhere.

    A quest in `ruled` has been put where it belongs by hand (see TBC_ALSO_UNDER) and is
    left there: not moved again, and not unplaced. QuestieDB's dungeon list carries the
    raids too, so a quest done only in a raid goes to the raid's area, where none of
    our dungeon files looks; it is not unplaced either. Each copy made here is marked
    `_fromComplex` so done_elsewhere can name those.
    """
    home = {area: ids[0] for ids in areas.values() for area in ids}
    filed = [(area, quest) for area in sorted(complexes) for quest in by_area.get(area, [])]
    unplaced = []
    for area, quest in filed:
        if quest["id"] in ruled:
            continue
        if not quest["startedBy"] and not quest.get("endedBy"):
            unplaced.append(quest)
            continue
        found = [home[a] for a in sorted(source.done_in(quest["id"])) if a in home]
        if not found:
            found = [ids[0] for name, ids in areas.items() if names_dungeon(quest["text"], name)]
        if not found:
            unplaced.append(quest)
        for dungeon in dict.fromkeys(found):
            if dungeon != area:
                moved = copy.deepcopy(quest)
                moved["_fromComplex"] = True
                by_area.setdefault(dungeon, []).append(moved)
    return unplaced


def done_elsewhere(by_area, ours, shown):
    """
    The quests place_in_wings moved out of a complex only into instances we have no
    dungeon file for -- the raids -- one entry each. `ours` is every area of the
    dungeons we do have files for and `shown` the ids of the quests those show.
    """
    found = {}
    for area in sorted(by_area):
        if area in ours:
            continue
        for quest in by_area[area]:
            if quest.get("_fromComplex") and quest["id"] not in shown:
                found.setdefault(quest["id"], quest)
    return list(found.values())


def refused_displays(quests):
    """
    [(npc id, giver, the display table's name for that id)] for each giver whose model
    Source.display left out because the two names differ, by id and once each.
    """
    refused = {}
    for quest in quests:
        for start in [quest] + (quest.get("otherStarts") or []):
            if start.get("_displayOf"):
                refused[start["startedById"]] = (start["startedBy"], start["_displayOf"])
    return [(npc,) + refused[npc] for npc in sorted(refused)]


def file_by_area(source, areas, also=None, left_out=()):
    """
    Area id -> the entries for the quests filed there, and under each dungeon `also`
    names for them: ALSO_UNDER unless the flavour has a table of its own. A quest whose
    `zoneOrSort` is not an area and has no ruling is filed nowhere, and neither is one
    in `left_out`. A quest filed in two places is an entry of its own in each, because
    mark_inside writes on the entry.
    """
    also = ALSO_UNDER if also is None else also

    def also_under(quest_id):
        dungeons = also.get(quest_id) or ()
        found = []
        for dungeon in ((dungeons,) if isinstance(dungeons, str) else dungeons):
            key = next((k for k in areas if k.lower() == dungeon.lower()), None)
            if not key:
                sys.exit("ALSO_UNDER names a dungeon QuestieDB does not list: %s" % dungeon)
            found.append(areas[key][0])
        return found

    by_area = {}
    for quest_id in source.quest_ids():
        if quest_id in left_out or not source.quest_name(quest_id):
            continue
        area = source.zone_of(last(source.quests, quest_id, "zoneOrSort"))
        filed = [a for a in [area] + also_under(quest_id) if a]
        if not filed:
            continue
        quest = source.quest(quest_id)
        for area in dict.fromkeys(filed):
            by_area.setdefault(area, []).append(copy.deepcopy(quest))
    return by_area


def coverage(quests):
    """(label, count) for each thing a quest row can show, in the order printed."""
    return [
        ("quests", len(quests)),
        ("with a giver", sum(1 for q in quests if q["startedBy"])),
        ("with a start map", sum(1 for q in quests if q["startZoneMap"])),
        ("with a start point", sum(1 for q in quests if q.get("startAt"))),
        ("with an objective", sum(1 for q in quests if q.get("objective"))),
        ("with a turn-in", sum(1 for q in quests if q.get("endedBy"))),
        ("with a turn-in point", sum(1 for q in quests if q.get("endAt"))),
        ("with a prerequisite", sum(1 for q in quests
                                    if q.get("requires") or q.get("requiresAll"))),
        ("started inside", sum(1 for q in quests if q.get("startsInside"))),
        ("started by an object or item", sum(1 for q in quests if q.get("startKind"))),
        ("giver serves one faction", sum(1 for q in quests if q.get("startSide"))),
        ("with other givers", sum(1 for q in quests if q.get("otherStarts"))),
        ("handed in inside", sum(1 for q in quests if q.get("endsInside"))),
    ]


def lua_point(point):
    return "{ %s, %s }" % (fmt_coord(point[0]), fmt_coord(point[1]))


def lua_other_start(start):
    """One further starter as a one-line table, with the keys the top level uses."""
    parts = ["startedBy = %s" % lua_string(start["startedBy"])]
    if start.get("startZone"):
        parts.append("startZone = %s" % lua_string(start["startZone"]))
    if start.get("startZoneMap"):
        parts.append("startZoneMap = %d" % start["startZoneMap"])
    if start.get("startedById"):
        parts.append("startedById = %d" % start["startedById"])
    if start.get("startedByDisplay"):
        parts.append("startedByDisplay = %d" % start["startedByDisplay"])
    if start.get("startsInside"):
        parts.append("startsInside = true")
    elif start.get("startAt") and start.get("startZoneMap"):
        parts.append("startAt = %s" % lua_point(start["startAt"]))
    if start.get("startSide"):
        parts.append("startSide = %s" % lua_string(start["startSide"]))
    return "{ %s }" % ", ".join(parts)


def lua_quest_list(named):
    return "{ %s }" % ", ".join("{ id = %d, name = %s }" % (quest_id, lua_string(name))
                                for quest_id, name in named)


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
        # Quest help. Each is written only when the source has it, and a point only
        # beside the map id it is a percentage of.
        if q.get("startKind"):
            parts.append("startKind = %s" % lua_string(q["startKind"]))
        if q.get("startsInside"):
            parts.append("startsInside = true")
        elif q.get("startAt") and q["startZoneMap"]:
            parts.append("startAt = %s" % lua_point(q["startAt"]))
        if q.get("startSide"):
            parts.append("startSide = %s" % lua_string(q["startSide"]))
        if q.get("otherStarts"):
            parts.append("otherStarts = {\r\n%s\r\n\t\t}" % "\r\n".join(
                "\t\t\t%s," % lua_other_start(start) for start in q["otherStarts"]))
        if q.get("objective"):
            parts.append("objective = %s" % lua_string(q["objective"]))
        if q.get("endedBy"):
            parts.append("endedBy = %s" % lua_string(q["endedBy"]))
            if q.get("endKind"):
                parts.append("endKind = %s" % lua_string(q["endKind"]))
            if q.get("endZone"):
                parts.append("endZone = %s" % lua_string(q["endZone"]))
            if q.get("endZoneMap"):
                parts.append("endZoneMap = %d" % q["endZoneMap"])
            if q.get("endsInside"):
                parts.append("endsInside = true")
            elif q.get("endAt") and q.get("endZoneMap"):
                parts.append("endAt = %s" % lua_point(q["endAt"]))
        if q.get("requires"):
            parts.append("requires = %s" % lua_quest_list(q["requires"]))
        if q.get("requiresAll"):
            parts.append("requiresAll = %s" % lua_quest_list(q["requiresAll"]))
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
    if args.flavour not in ("era", "tbc", "forever"):
        sys.exit("unknown flavour %s: era, tbc or forever" % args.flavour)

    QDB_ROOT = args.questiedb
    require_pin(QDB_ROOT)

    displays = load_npc_displays()
    unfiled, unplaced = [], []
    if args.flavour == "forever":
        areas, by_area, unfiled = load_forever(displays)
    elif args.flavour == "tbc":
        areas, by_area, unplaced = load_tbc(displays)
    else:
        areas, by_area = load_era(displays)

    src_dir = os.path.join(AG_ROOT, "data", "Dungeons", args.flavour)
    out_dir = os.path.join(AG_ROOT, "data", "Quests", args.flavour)
    if not args.dry_run:
        os.makedirs(out_dir, exist_ok=True)

    total, written, skipped, everything, ours = 0, 0, [], [], set()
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
        ours.update(areas.get(key, []))

        quests = [q for area in areas.get(key, []) for q in by_area.get(area, [])] + named
        quests.sort(key=lambda q: (q["level"] or 0, q["name"]))
        if not quests:
            skipped.append((dungeon, "QuestieDB lists no quests for area %d" % areas[key][0]))
            continue
        mark_inside(quests, areas.get(key, []))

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
    refused = refused_displays(everything)
    if refused:
        print("  %d givers get no model: tools/npc_models.tsv has their id under another "
              "name" % len(refused))
        for npc, giver, known_as in refused:
            print("    %-6d %s, there %s" % (npc, giver, known_as))
    if unplaced:
        print("  %d quests filed under a dungeon complex are done in no dungeon the data "
              "names" % len(unplaced))
        if args.dry_run:
            for quest in unplaced:
                print("    %-6d %s" % (quest["id"], quest["name"]))
    elsewhere = done_elsewhere(by_area, ours, {q["id"] for q in everything})
    if elsewhere:
        print("  %d quests filed under a dungeon complex are done only in an instance we "
              "have no dungeon file for" % len(elsewhere))
        if args.dry_run:
            for quest in elsewhere:
                print("    %-6d %s" % (quest["id"], quest["name"]))


if __name__ == "__main__":
    main()
