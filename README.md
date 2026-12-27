# AdventureGuideClassic

Adventure Guide for World of Warcraft Classic — the retail Encounter Journal, brought to
the Classic-line clients. Dungeon and raid encounters with their abilities, loot, maps
and quests, filtered to whichever version you are playing.

Supports Classic Era (including Season of Discovery), Burning Crusade Classic and
WoW: Forever.

## Group Finder (Forever)

The download also holds a second, optional addon, **Adventure Guide: Group Finder**:
it gives the Looking For Group window on WoW: Forever the layout of retail's Premade
Groups. Turn it on or off in the game's addon list; it does not need Adventure Guide
to run. Open it with `/agcgroup` or `/lfgmodern`.

It is the LFGModern addon, shipped here. If the
standalone LFGModern is enabled too, the Group Finder turns itself off and says so in
chat. The source is in `modules/GroupFinder/`; `SYNC.md` there says how it is kept up
to date.

## Credits

**TomCat** ([TomCat's Tours](https://www.tomcatstours.com)) built the original structure
this addon is still built on, and wrote the `GlobalFacade` library under `lib/TomCats/`
that every file in the project loads through. Much of the encounter data, the widget
system and the journal's UI scaffolding are his work — the per-file headers say which.
The addon would not exist in this shape without him.

`lib/TomCats/` is licensed separately: a non-exclusive licence granted to FooxyTV for use
within this addon. See the headers in those files.

Programming and ongoing development by **FooxyTV** (simon@fooxy.tv).
