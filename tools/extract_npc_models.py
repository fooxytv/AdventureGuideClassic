"""
Extracts an NPC id -> creature display id map from the CMaNGOS world databases, and
writes it as a TSV for tools/gen_dungeon_quests.py and tools/gen_creature_models.py
to read.

    python tools/extract_npc_models.py [path/to/ClassicDB_*.sql.gz]
    python tools/extract_npc_models.py --append path/to/TBCDB_*.sql.gz

Build-time only, and run rarely: the output is checked in as tools/npc_models.tsv
so a normal quest-data regeneration needs neither the dumps nor the network.

Why this source. Questie knows which NPC starts a quest and which NPC you have to
kill for it, but it carries no display ids, and the Classic client ships Creature.db2
empty -- so nothing on the machine can turn an NPC id into a model. CMaNGOS's
creature_template is 1.12.1 data, which is exactly the era the addon supports, and its
ModelId columns are CreatureDisplayInfo ids: the same thing PlayerModel:SetDisplayInfo
takes and the same space as data/CreatureModels.lua already uses for bosses.

    https://github.com/cmangos/classic-db  (GPL-2.0)
    https://github.com/cmangos/tbc-db      (GPL-2.0)

Only Entry, Name and ModelId1 are taken. The alternative models (ModelId2-4) are the
random variants a spawn can pick; showing the first is what a player recognises.
(--append falls back to them when the first is unset, which one creature needs.)

The two runs. Without --append the table is rebuilt from the Classic dump, every
creature in it. With --append the table is kept as it stands and gains a row for each
quest giver it lacks, from a second dump -- Burning Crusade's, whose givers the Classic
database has never heard of. Two things are deliberate there:

  * No existing row changes. The Burning Crusade database gives about 160 Classic
    creatures a newer model, and the Classic row stays: it is the one the Era client
    is known to draw.
  * Only quest givers are added, the `startedById` of data/Quests, not the 8,000
    creatures the dump has that the table lacks. gen_creature_models.py reads this
    table as the Classic database and matches bosses to it by name, so every row
    added is a chance for a boss's name to stop picking out one creature.

An id is not a creature: Forever numbers its own in ranges these databases use. So a
row added here is only a candidate, and gen_dungeon_quests.py takes a display from it
only when the name beside it is the giver's.

The --append dump is read by its own CREATE TABLE, since the columns moved between
the two databases (ModelId1 became DisplayId1, behind a new HeroicEntry), and takes
the first of the four models that is set.
"""

import glob
import gzip
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
DEFAULT_DUMP = os.path.join(HERE, "ClassicDB_1_12_1_z2815.sql.gz")
OUT = os.path.join(HERE, "npc_models.tsv")
QUESTS = os.path.join(os.path.dirname(HERE), "data", "Quests")

ENTRY, NAME, MODEL_ID_1 = 0, 1, 5
INSERT = "INSERT INTO `creature_template` VALUES "
CREATE = "CREATE TABLE `creature_template` ("
# What the model columns have been called, first choice first.
MODEL_COLUMNS = (("ModelId1", "ModelId2", "ModelId3", "ModelId4"),
                 ("DisplayId1", "DisplayId2", "DisplayId3", "DisplayId4"))
APPENDED = ("# Quest givers it lacks were added by --append from the CMaNGOS\n"
            "# TBC 2.4.3 world database (GPL-2.0).\n")


def split_tuples(payload):
    """
    Yields each (...) group from a SQL VALUES payload as a list of raw fields.

    Written by hand rather than with a regex because the rows contain quoted names
    with commas and escaped quotes in them ("Kurzen's Agent", 'Dun Garok Rifleman'),
    and a regex that splits on commas quietly corrupts exactly those rows.
    """
    field, fields, in_quote, escaped, depth = [], [], False, False, 0
    for char in payload:
        if escaped:
            field.append(char)
            escaped = False
        elif char == "\\":
            field.append(char)
            escaped = True
        elif in_quote:
            if char == "'":
                in_quote = False
            else:
                field.append(char)
        elif char == "'":
            in_quote = True
        elif char == "(":
            depth += 1
            if depth == 1:
                field, fields = [], []
        elif char == ")":
            depth -= 1
            if depth == 0:
                fields.append("".join(field))
                yield fields
                field, fields = [], []
        elif char == "," and depth == 1:
            fields.append("".join(field))
            field = []
        else:
            field.append(char)


def open_dump(dump):
    opener = gzip.open if dump.endswith(".gz") else open
    return opener(dump, "rt", encoding="utf-8", errors="replace")


def unescape(name):
    return name.replace("\\'", "'").replace('\\"', '"')


def read_by_schema(lines):
    """
    {entry: (name, display)} from a dump's lines, finding Entry, Name and the model
    columns in its own CREATE TABLE rather than by position.

    The display is the first of the four models that is set. A creature with none,
    or with no name, is left out, as the Classic run leaves it out.
    """
    columns, in_create, rows = [], False, {}
    for line in lines:
        if line.startswith(CREATE):
            columns, in_create = [], True
        elif in_create:
            column = re.match(r"\s*`(\w+)`", line)
            if column:
                columns.append(column.group(1))
            else:
                in_create = False
        elif line.startswith(INSERT):
            models = next((names for names in MODEL_COLUMNS if names[0] in columns), None)
            if not models or "Entry" not in columns or "Name" not in columns:
                sys.exit("no creature_template columns to read the rows by: %s"
                         % ", ".join(columns[:12]))
            entry_at, name_at = columns.index("Entry"), columns.index("Name")
            model_at = [columns.index(name) for name in models if name in columns]
            for fields in split_tuples(line[len(INSERT):]):
                if len(fields) != len(columns):
                    continue
                try:
                    entry = int(fields[entry_at])
                    display = next((int(fields[at]) for at in model_at if int(fields[at])), 0)
                except ValueError:
                    continue
                name = unescape(fields[name_at])
                if display > 0 and name:
                    rows[entry] = (name, display)
    return rows


def quest_givers(quests_dir=None):
    """Every NPC id the generated quest files name as a giver, in any flavour."""
    wanted = set()
    for path in glob.glob(os.path.join(quests_dir or QUESTS, "*", "*.lua")):
        with open(path, encoding="utf-8", errors="replace") as handle:
            wanted.update(int(npc) for npc in re.findall(r"startedById = (\d+)", handle.read()))
    return wanted


def append_rows(lines, found, wanted):
    """
    The table's lines with a row added for each id in `wanted` that `found` knows and
    the table does not, and how many that was.

    Rows already there are passed through untouched, whatever `found` says of them,
    and the new ones go in id order among them. The header gains its note once.
    """
    header = [line for line in lines if line.startswith("#")]
    rows = {int(line.split("\t", 1)[0]): line for line in lines if not line.startswith("#")}
    added = 0
    for entry in sorted(wanted):
        if entry in found and entry not in rows:
            name, display = found[entry]
            rows[entry] = "%d\t%d\t%s\n" % (entry, display, name)
            added += 1
    if added and APPENDED not in "".join(header):
        header.append(APPENDED)
    return header + [rows[entry] for entry in sorted(rows)], added


def append(dump):
    with open_dump(dump) as handle:
        found = read_by_schema(handle)
    with open(OUT, encoding="utf-8", newline="") as handle:
        lines = handle.readlines()
    wanted = quest_givers()
    lines, added = append_rows(lines, found, wanted)
    with open(OUT, "w", encoding="utf-8", newline="\n") as out:
        out.writelines(lines)

    print("wrote %s" % OUT)
    print("  %d creatures with a display id in %s" % (len(found), os.path.basename(dump)))
    print("  %d quest givers in data/Quests, %d rows added" % (len(wanted), added))


def main():
    if sys.argv[1:2] == ["--append"]:
        if len(sys.argv) != 3 or not os.path.exists(sys.argv[2]):
            sys.exit("usage: extract_npc_models.py --append path/to/TBCDB_*.sql.gz\n"
                     "The dump is in Full_DB/ of https://github.com/cmangos/tbc-db")
        return append(sys.argv[2])

    dump = sys.argv[1] if len(sys.argv) > 1 else DEFAULT_DUMP
    if not os.path.exists(dump):
        sys.exit(
            "cannot find %s\n"
            "Download it first:\n"
            "  curl -sSLo %s \\\n"
            "    https://raw.githubusercontent.com/cmangos/classic-db/master/"
            "Full_DB/ClassicDB_1_12_1_z2815.sql.gz" % (dump, dump)
        )

    rows, skipped = {}, 0
    with open_dump(dump) as handle:
        for line in handle:
            if not line.startswith(INSERT):
                continue
            for fields in split_tuples(line[len(INSERT):]):
                if len(fields) <= MODEL_ID_1:
                    skipped += 1
                    continue
                try:
                    entry = int(fields[ENTRY])
                    display = int(fields[MODEL_ID_1])
                except ValueError:
                    skipped += 1
                    continue
                name = unescape(fields[NAME])
                # A display of 0 means the server picks one of the alternates; with no
                # spawn to ask, there is nothing to show, so leave it out entirely
                # rather than write a row that renders an empty frame.
                if display > 0 and name:
                    rows[entry] = (name, display)

    with open(OUT, "w", encoding="utf-8", newline="\n") as out:
        out.write("# npc id\tdisplay id\tname\n")
        out.write("# Generated by tools/extract_npc_models.py from the CMaNGOS\n")
        out.write("# Classic 1.12.1 world database (GPL-2.0).\n")
        for entry in sorted(rows):
            name, display = rows[entry]
            out.write("%d\t%d\t%s\n" % (entry, display, name))

    print("wrote %s" % OUT)
    print("  %d npcs with a display id%s"
          % (len(rows), (", %d rows skipped" % skipped) if skipped else ""))
    for probe in (6, 197, 823):
        if probe in rows:
            print("  [%d] %s -> display %d" % (probe, rows[probe][0], rows[probe][1]))


if __name__ == "__main__":
    main()
