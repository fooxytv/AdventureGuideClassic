#!/usr/bin/env python3
"""
Retail model matches -> data/PortraitGuides.lua, the portrait guides.

For each boss still on placeholder art, the retail Encounter Journal portrait
of a creature sharing its model: the studio's guide overlay draws it over the
shot to line the model up against, and `make_bossportrait.py auto --guides`
frames a candidate like it.

    python tools/gen_portrait_guides.py <matches.json>
    python tools/gen_portrait_guides.py <matches.json> --out <scratch>.lua

Two more outputs share the tool, both from the retail portraits rather than the
matches (see tools/README.md, *Guide catalog*):

    python tools/gen_portrait_guides.py --catalog <ej-boss.csv> [--names <JournalEncounterCreature.csv>]
        -> data/PortraitGuideCatalog.lua, every retail portrait the studio's
           picker offers for any boss (CATALOG_MAX_FILE_ID says which)
    python tools/gen_portrait_guides.py --average <folder of UI-EJ-BOSS-*.blp>
        -> images/PortraitGuideAverage.png, the generic fallback guide

`matches.json` is the matching run's output (a scratch report, not in the
repo): keyed by encounterID, each boss with its retail candidates, how each
was matched, and the portrait's file id and name. The best candidate per boss
is kept, by kind of match (MATCH_RANK); between two of one kind, the one the
run listed first.

Entries already in the output for encounters the matches do not cover are
kept verbatim, comment and all. Plunder is why: he already has a portrait, so
the matching run leaves him out, and his guide is a seed added by hand. An
entry whose trailing comment contains "override" is kept verbatim too, even
where the matches cover its encounter: that is how a hand-picked guide
outlasts a regenerate. The rest is rewritten every time, so running it twice
on one input changes nothing.
"""
import argparse
import csv
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from make_bossportrait import (AG_ROOT, CATALOG_PATH, GUIDES_PATH, HEIGHT, WIDTH,  # noqa: E402
                               find_guide_image, open_any, read_portrait_catalog,
                               read_portrait_guides, read_text)
from PIL import Image  # noqa: E402

# The matching run's kinds, and the `match` value each is written as. A kind
# not listed refuses rather than guess: a new one needs a place in MATCH_RANK.
MATCH_KINDS = {
    "same display": "display",
    "same name": "name",
    "same model+skin": "skin",
    "same model": "model",
    # Retail's remake of the model ours uses: the same creature, redrawn.
    "same model (retail HD remake)": "model",
    "same race body (humanoid)": "race",
    "same creature family (model path)": "family",
}

# Best first, as the matching run's report orders them. A plain same-model
# match beats a remake of the model, though both are written "model".
MATCH_RANK = ("same display", "same name", "same model+skin", "same model",
              "same model (retail HD remake)", "same race body (humanoid)",
              "same creature family (model path)")

# The sample shape the matching was first specified with spells the kinds bare.
SHORT_KINDS = {"display": "same display", "name": "same name", "skin": "same model+skin",
               "model": "same model", "race": "same race body (humanoid)",
               "family": "same creature family (model path)"}

PREFIX = "UI-EJ-BOSS-"

HEADER = """select(2, ...).SetupGlobalFacade()

--[[
\tRetail portraits to line a new cut up against, per encounterID, shown by the
\tportrait studio's guide overlay (ui/PortraitGuide.lua).

\tGENERATED FILE -- written by tools/gen_portrait_guides.py from a wago.tools
\tmodel match. Do not hand-edit except to add or override an entry; a regenerate
\trewrites every entry the match covers and keeps the rest as written. To keep
\ta hand entry for an encounter the match does cover, end its line with a
\tcomment containing "override", e.g. -- Bjork, override: frames him better.

\tfile   the retail portrait's file id
\tboss   the retail boss that shares the model
\tname   that boss's UI-EJ-BOSS-<...> portrait name
\tmatch  how the model was matched, best first: "display" (same display id),
\t       "name" (same boss name), "skin" (same model and skin), "model" (same
\t       model, or retail's remake of it), "race" (same humanoid race body:
\t       gear and face differ) or "family" (the same kind of creature only:
\t       a pose guide at best)
]]
PortraitGuides = {
"""

# One entry's line, for its comment: the values are read by read_portrait_guides.
ENTRY_RE = re.compile(r"^\t\[(\d+)\] = \{.*\},[ \t]*(?:--[ \t]*([^\r\n]*?))?[ \t\r]*$", re.M)


def lua_string(text):
    return '"%s"' % text.replace("\\", "\\\\").replace('"', '\\"')


def portrait_name(file_name, retail_boss):
    """UI-EJ-BOSS-<...> from the listfile's lower-cased path.

    The listfile spells every path in lower case, while the art is filed under
    the creature's name with its punctuation dropped (UI-EJ-BOSS-Skycapn
    Kragg), so the creature's name gives the capitals back when it fits.
    """
    stem = os.path.splitext(os.path.basename(file_name.replace("\\", "/")))[0]
    if stem.lower().startswith(PREFIX.lower()):
        stem = stem[len(PREFIX):]
    spelled = re.sub(r"[^A-Za-z0-9 -]", "", retail_boss or "")
    return PREFIX + (spelled if spelled.lower() == stem.lower() else stem)


def best_guide(record):
    """{file, boss, name, match} for one boss's best candidate, or None."""
    ranked = []
    for order, cand in enumerate(record.get("candidates") or []):
        kind = SHORT_KINDS.get(cand["kind"], cand["kind"])
        if kind not in MATCH_KINDS:
            sys.exit("unknown match kind %r for %s -- give it a place in "
                     "MATCH_KINDS and MATCH_RANK" % (cand["kind"], record_boss(record)))
        ranked.append((MATCH_RANK.index(kind), order, kind, cand))
    if not ranked:
        return None
    _, _, kind, cand = min(ranked, key=lambda r: r[:2])
    retail = (cand.get("retailCreature") or cand.get("retailEncounter")
              or cand.get("retail_boss"))
    file_name = cand.get("fileName") or cand.get("file_name")
    return {"file": int(cand.get("fileID") or cand.get("file_id")), "boss": retail,
            "name": portrait_name(file_name, retail), "match": MATCH_KINDS[kind]}


def record_boss(record):
    return record.get("name") or record.get("boss")


def from_matches(matches):
    """{encounterID: (guide, comment, None)} for every boss the matches give
    one; None because the line is written fresh (see `existing`)."""
    found = {}
    for key, record in matches.items():
        if not key.isdigit():
            continue          # "noEncounterID:<boss>": nothing to key it on
        guide = best_guide(record)
        if guide:
            found[int(key)] = (guide, "%s (%s)" % (record_boss(record), record["instance"]),
                               None)
    return found


def existing(path):
    """{encounterID: (guide, comment, line)} already in the output; {} when
    none. `line` is the entry's own line as written, kept verbatim on output;
    None for an entry spread over several lines."""
    if not os.path.exists(path):
        return {}
    guides = read_portrait_guides(path)
    found = {int(m.group(1)): (m.group(2) or "", m.group(0).rstrip(" \t\r"))
             for m in ENTRY_RE.finditer(read_text(path))}
    return {eid: (guide,) + found.get(eid, ("", None)) for eid, guide in guides.items()}


def is_override(entry):
    """Whether an existing entry is a hand override: "override" in its comment."""
    return "override" in (entry[1] or "").lower()


def render(entries):
    """The whole file, CRLF, one entry per line in encounterID order.

    An entry carrying its own line (one kept from before) is written as that
    line, so a hand entry survives exactly as typed, even one missing a field.
    """
    lines = []
    for eid in sorted(entries):
        guide, comment, kept = entries[eid]
        if kept:
            lines.append(kept)
            continue
        missing = [k for k in ("file", "boss", "name", "match") if k not in guide]
        if missing:
            sys.exit("the guide for encounter %d has no %s and is not on one line "
                     "to keep as written -- complete it or put it on one line"
                     % (eid, ", ".join(missing)))
        line = "\t[%d] = { file = %d, boss = %s, name = %s, match = %s }," % (
            eid, guide["file"], lua_string(guide["boss"]), lua_string(guide["name"]),
            lua_string(guide["match"]))
        lines.append(line + (" -- %s" % comment if comment else ""))
    text = HEADER + "".join(line + "\n" for line in lines) + "}\n"
    return text.replace("\n", "\r\n")


def generate(matches_path, out_path):
    """Write `out_path` from `matches_path`; True if it changed."""
    with open(matches_path, encoding="utf-8") as fh:
        matches = json.load(fh)
    entries = existing(out_path)
    fresh = {eid: entry for eid, entry in from_matches(matches).items()
             if not (eid in entries and is_override(entries[eid]))}
    kept = len(set(entries) - set(fresh))
    entries.update(fresh)
    text = render(entries)
    if os.path.exists(out_path) and read_text(out_path) == text:
        print("%s unchanged: %d guides" % (out_path, len(entries)))
        return False
    with open(out_path, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    print("%s: %d guides, %d from the matches, %d kept from before"
          % (out_path, len(entries), len(fresh), kept))
    return True


# The catalog: which retail portraits the in-game picker offers.
#
# File ids are handed out in the order the art was added, and the Classic-line
# clients are built from recent builds but ship old art. The ids known to load
# there are 607761 (Rotgrip), 607805 (Verdan) and 607729 (Obsidian Sentinel),
# all Cataclysm-era art; the one id known not to load, 5875512 (Sneed), is
# Battle for Azeroth-era. So the cut is a million: Cataclysm and Mists-era art
# below it, later art above. That is a first cut by id from four data points,
# not a check of any client's files; nothing between 608000 and a million has
# been seen to load. A portrait that does not load is a blank guide, not an
# error.
CATALOG_MAX_FILE_ID = 1000000

# The art every journal entry without a portrait shows; not a boss.
PLACEHOLDER_STEM = "default"

CATALOG_HEADER = """select(2, ...).SetupGlobalFacade()

--[[
\tEvery retail Encounter Journal portrait the portrait studio's guide picker
\toffers for any boss, sorted by boss.

\tGENERATED FILE -- written by tools/gen_portrait_guides.py --catalog from the
\tcommunity listfile and retail's JournalEncounterCreature table. Do not edit.

\tOnly portraits likely to exist on the Classic-line clients are listed: file ids
\tbelow %d (CATALOG_MAX_FILE_ID in the generator). Ids are allocated in the
\torder the art was added and the clients ship old art; the ids known to load
\tthere (607729, 607761, 607805) are below it and the one known not to (5875512)
\tis far above; that is four data points, not a check of any client's files. The
\tplaceholder art is left out.

\tfile   the retail portrait's file id
\tname   its UI-EJ-BOSS-<...> portrait name
\tboss   the creature it shows, from the journal; else derived from the file name
]]
PortraitGuideCatalog = {
"""


def catalog_entries(listfile_lines, names_lines=(), max_file_id=CATALOG_MAX_FILE_ID):
    """[{file, name, boss}] for every boss portrait in the listfile below
    `max_file_id`, sorted by boss then file id.

    `listfile_lines` are `id;path` lines; `names_lines` the lines of
    JournalEncounterCreature as CSV, which names the creature a file shows (the
    lowest OrderIndex when several share it). With none, the file name does.
    """
    creature = {}
    for row in csv.DictReader(names_lines):
        try:
            file_id, order = int(row["FileDataID"]), int(row["OrderIndex"] or 0)
        except (KeyError, ValueError):
            continue
        if file_id and row["Name_lang"] and (file_id not in creature
                                             or order < creature[file_id][0]):
            creature[file_id] = (order, row["Name_lang"])
    found = []
    for line in listfile_lines:
        file_id, _, path = line.strip().partition(";")
        if not file_id.isdigit() or int(file_id) >= max_file_id:
            continue
        path = path.replace("\\", "/")
        folder, _, base = path.rpartition("/")
        stem, dot, ext = base.rpartition(".")
        if (folder.lower() != "interface/encounterjournal" or ext.lower() != "blp"
                or not stem.lower().startswith(PREFIX.lower())):
            continue
        short = stem[len(PREFIX):]
        if short.lower() == PLACEHOLDER_STEM:
            continue
        file_id = int(file_id)
        boss = creature[file_id][1] if file_id in creature else \
            short.replace("-", " ").replace("_", " ").title()
        found.append({"file": file_id, "name": portrait_name(path, boss), "boss": boss})
    return sorted(found, key=lambda e: (e["boss"].lower(), e["file"]))


def render_catalog(entries, max_file_id=CATALOG_MAX_FILE_ID):
    """The whole catalog file, CRLF, one entry per line."""
    lines = ["\t{ file = %d, name = %s, boss = %s }," % (
        e["file"], lua_string(e["name"]), lua_string(e["boss"])) for e in entries]
    text = CATALOG_HEADER % max_file_id + "".join(line + "\n" for line in lines) + "}\n"
    return text.replace("\n", "\r\n")


def generate_catalog(listfile_path, names_path, out_path, max_file_id=CATALOG_MAX_FILE_ID):
    """Write the catalog to `out_path`; True if it changed."""
    with open(listfile_path, encoding="utf-8") as fh:
        listfile = fh.read().splitlines()
    names = []
    if names_path:
        with open(names_path, encoding="utf-8") as fh:
            names = fh.read().splitlines()
    entries = catalog_entries(listfile, names, max_file_id)
    text = render_catalog(entries, max_file_id)
    if os.path.exists(out_path) and read_text(out_path) == text:
        print("%s unchanged: %d portraits" % (out_path, len(entries)))
        return False
    with open(out_path, "w", encoding="utf-8", newline="") as fh:
        fh.write(text)
    print("%s: %d portraits below file id %d" % (out_path, len(entries), max_file_id))
    return True


AVERAGE_PATH = os.path.join(AG_ROOT, "images", "PortraitGuideAverage.png")
# The guide is drawn about 3.6x the 128x64 it is cut from, so it is made at 4x
# (512x256, still 2:1) to keep its lines crisp rather than stretched.
AVERAGE_SCALE = 4
_SUPER = 2                       # the lines are drawn at 8x and averaged down
# (share of portraits covering, line alpha, line width in 512x256 pixels)
AVERAGE_LINES = ((0.10, 110, 2), (0.90, 150, 2), (0.50, 255, 3))
AVERAGE_FILL = 30                # alpha inside the 50% line


def average_portrait(folder, catalog):
    """(image, count): a white guide, AVERAGE_SCALE x 128x64, drawn as the
    contours of how many of the catalog portraits found in `folder` (by name,
    as the cutter looks one up) cover each pixel.

    A portrait is sized to 128x64 the way like_crop does, so long as it is 2:1;
    one that is not, or is not in the folder, is left out. A crisp line marks
    where half the portraits reach (a typical boss), a fainter one where 90%
    do (what every boss fills) and another where 10% do (the outer reach), with
    a very light fill inside the first so it still reads as a shape. A plain
    average was too soft a blob to size a boss against.
    """
    total, used = [0] * (WIDTH * HEIGHT), 0
    for entry in catalog:
        found = find_guide_image(folder, entry)
        if not found:
            continue
        im = open_any(found)
        if im.size != (WIDTH, HEIGHT):
            if im.width != 2 * im.height:
                continue
            im = im.resize((WIDTH, HEIGHT), Image.LANCZOS)
        total = [t + a for t, a in zip(total, im.getchannel("A").tobytes())]
        used += 1
    if not used:
        sys.exit("none of the %d catalog portraits is in %s" % (len(catalog), folder))
    coverage = Image.new("L", (WIDTH, HEIGHT))
    coverage.frombytes(bytes(int(t / used + 0.5) for t in total))
    # smooth so the lines are not jagged, then up to the drawing size
    from PIL import ImageChops, ImageFilter
    big = AVERAGE_SCALE * _SUPER
    coverage = coverage.filter(ImageFilter.GaussianBlur(1.5))
    coverage = coverage.resize((WIDTH * big, HEIGHT * big), Image.BICUBIC)
    alpha = Image.new("L", coverage.size, 0)
    for share, strength, width in AVERAGE_LINES:
        mask = coverage.point(lambda v, t=share * 255: 255 if v >= t else 0)
        k = width * _SUPER + 1
        edge = ImageChops.subtract(mask, mask.filter(ImageFilter.MinFilter(k | 1)))
        if share == 0.50:
            alpha = ImageChops.lighter(alpha, mask.point(lambda v: AVERAGE_FILL if v else 0))
        alpha = ImageChops.lighter(alpha, edge.point(lambda v, s=strength: s if v else 0))
    alpha = alpha.resize((WIDTH * AVERAGE_SCALE, HEIGHT * AVERAGE_SCALE), Image.BOX)
    out = Image.new("RGBA", alpha.size, (255, 255, 255, 255))
    out.putalpha(alpha)
    return out, used


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("matches", nargs="?", help="the matching run's matches.json")
    ap.add_argument("--out", default=None,
                    help="write here instead of data/PortraitGuides.lua (or, with "
                         "--catalog, data/PortraitGuideCatalog.lua; with --average, "
                         "images/PortraitGuideAverage.png)")
    ap.add_argument("--catalog", metavar="LISTFILE",
                    help="write the picker's catalog from a listfile of id;path lines "
                         "(the ej-boss.csv cut of the community listfile)")
    ap.add_argument("--names", metavar="CSV",
                    help="with --catalog: retail's JournalEncounterCreature.csv, naming "
                         "each portrait's creature")
    ap.add_argument("--average", metavar="DIR",
                    help="write the average silhouette of the catalog portraits found "
                         "in DIR (UI-EJ-BOSS-*.blp or .png)")
    ap.add_argument("--catalog-file", metavar="LUA", default=CATALOG_PATH,
                    help="with --average: the catalog naming the portraits")
    args = ap.parse_args()
    if args.catalog:
        generate_catalog(args.catalog, args.names, args.out or CATALOG_PATH)
    elif args.average:
        catalog = list(read_portrait_catalog(args.catalog_file).values())
        im, used = average_portrait(args.average, catalog)
        out = args.out or AVERAGE_PATH
        im.save(out)
        print("%s: the average of %d of %d catalog portraits" % (out, used, len(catalog)))
    elif args.matches:
        generate(args.matches, args.out or GUIDES_PATH)
    else:
        ap.error("give a matches.json, --catalog or --average")


if __name__ == "__main__":
    main()
