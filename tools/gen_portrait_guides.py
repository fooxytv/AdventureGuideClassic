#!/usr/bin/env python3
"""
Retail model matches -> data/PortraitGuides.lua, the portrait guides.

For each boss still on placeholder art, the retail Encounter Journal portrait
of a creature sharing its model: the studio's guide overlay draws it over the
shot to line the model up against, and `make_bossportrait.py auto --guides`
frames a candidate like it.

    python tools/gen_portrait_guides.py <matches.json>
    python tools/gen_portrait_guides.py <matches.json> --out <scratch>.lua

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
import json
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
from make_bossportrait import GUIDES_PATH, read_portrait_guides, read_text  # noqa: E402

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


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("matches", help="the matching run's matches.json")
    ap.add_argument("--out", default=GUIDES_PATH,
                    help="write here instead of data/PortraitGuides.lua")
    args = ap.parse_args()
    generate(args.matches, args.out)


if __name__ == "__main__":
    main()
