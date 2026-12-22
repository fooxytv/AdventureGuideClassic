# LFGModern

Gives the Looking For Group window on WoW Forever the layout of retail's Premade
Groups: pick a category, then find a group or start one.

On top of what the stock window does, it shows where each player is, class-coloured
role icons, a playstyle you can set and filter by, and a find-group button next to
group quests in the quest tracker.

`/lfgmodern` opens it. `/lfgmodern stock` opens Blizzard's own window (for the Who
list).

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
./ci/scripts/lint.sh
```

The tests run against a fake client. They cover the addon's own logic and wiring,
not how anything looks or whether the server accepts it. That needs the game.

`./ci/scripts/deploy.sh forever` packages the addon and copies it into the game's
AddOns folder, read from `.env` (`wow_addons_dir_forever=...`).
