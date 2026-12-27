# LFGModern

Gives the Looking For Group window on WoW Forever the layout of retail's Premade
Groups: pick a category, then find a group or start one.

On top of what the stock window does, it shows where each player is, class-coloured
role icons, a playstyle you can set and filter by, and a find-group button next to
group quests in the quest tracker.

`/lfgmodern` opens it. `/lfgmodern stock` opens Blizzard's own window (for the Who
list). `/lfgmodern options` opens its options page.

## Signing up

Forever has no sign-ups: you whisper a leader. When the leader also has
LFGModern, the two copies talk to each other with hidden addon messages
instead. Select their listing and **Send Message** becomes **Sign Up**: pick
your roles, add a note, and the leader sees you in Requests with your class,
level, roles and zone already filled in. Their Invite or Decline shows on the
listing. Nothing is whispered or printed in chat, and a player without the
addon notices nothing: with them everything works as it always has.

When that leader invites you, the game's invite window comes with your roles
already ticked. To skip the window and join at once, turn on **Accept invites
from groups I signed up to** in the options (or `/lfgmodern autoaccept`).
Invites from anyone else still ask.

As a leader, tick **Auto Accept** when you start a group and players who sign
up are invited at once, while the group has room. Whispers still wait for you.
The two level boxes beside it say who Auto Accept takes: they start at what
your listing suggests and can be typed over, and anyone outside them waits for
you to invite or decline.

What happens at five players follows what you listed. A group listed for a
raid becomes a raid as soon as the first player joins, and Auto Accept fills it
to the raid's size. A group listed for a five-player dungeon is full at five:
Invite is greyed, and no raid is offered. For anything else, you are asked
before a full party is converted to a raid.

Auto Accept goes by the level a sign-up says. Once the player has joined, the
game shows their real level, and if that is outside your range you are asked
whether to remove them. The option **Remove players Auto Accept invited at the
wrong level** removes them without asking, and asks after all if the game
would not allow it. A player who gained a level since signing up is left
alone, and players you invite yourself are never checked.

A sign-up also carries the player's item level, shown in its own column on your
list of requests, as on retail. The game says nothing of the gear of a player
who whispers, so for them the column is empty.

On the search screen the addon's eye before a leader's name means their copy
has answered, so that listing can be signed up to. The addon asks the leaders
on the list as results come in, with hidden messages: one a second, the first
twenty listings, nobody twice in five minutes. A leader with Auto Accept on
also says which levels it invites, shown in the listing's tooltip. The sign-up
window only offers the roles your class can play.

The server takes a listing down after a while. When it does, you are asked
whether to list it again. List Again puts back Auto Accept, its levels and the
people who were waiting. It is only offered for a listing made in this window.

## Languages

The game's own words (Tank, Cancel, Invite) follow the client's language. The
addon's own text is English, with German, French, Spanish and Russian in
`locales/`. Those four are machine translations nobody has checked yet:
corrections are welcome. A string is `KEY = "text"` on one line, with the same
`%s` and `%d` as the English where the key is used.

## Screenshots

| | |
|---|---|
| ![Categories](docs/screenshots/1-categories.png) | ![Search results](docs/screenshots/2-search-results.png) |
| ![Your group](docs/screenshots/3-your-group.png) | ![A request, with its tooltip](docs/screenshots/4-request-tooltip.png) |

## Releasing

A pushed tag publishes to CurseForge and Wago Addons
(`.github/workflows/release.yaml`): `v1.2.3` as a release, a tag with `beta` or
`alpha` in it as that. The tag sets the version in the package. It needs two
repository secrets, `CURSEFORGE_TOKEN` and `WAGO_TOKEN`.

## Layout

| Path | What |
|---|---|
| `LFGModern.toc`, `Main.xml` | Load order |
| `Compat.lua` | Which client this is |
| `locales/` | The addon's own text in other languages |
| `services/` | Logic with no frames: listings, search results, quests |
| `Core.lua` | Shared state; takes over the game's "open group finder" calls |
| `ui/` | The window, its three screens, and the quest tracker button |
| `ci/` | Tests and scripts |

## Checks

From the repo root:

```
lua ci/tests/model_test.lua
lua ci/tests/ui_smoke_test.lua
python ci/scripts/check_globals.py
python ci/scripts/check_locales.py
./ci/scripts/lint.sh
```

The tests run against a fake client. They cover the addon's own logic and wiring,
not how anything looks or whether the server accepts it. That needs the game.

`./ci/scripts/deploy.sh forever` packages the addon and copies it into the game's
AddOns folder, read from `.env` (`wow_addons_dir_forever=...`).
