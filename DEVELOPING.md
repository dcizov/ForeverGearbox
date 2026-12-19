# Developing ForeverGearbox

ForeverGearbox is a standalone QoL addon for WoW Forever (Interface 16001). Every feature is a
module of its own Host (`Core/Host.lua`): its settings are on our pages in Blizzard's Options window,
saved in `ForeverGearboxDB` (and `ForeverGearboxCharDB` for per-character keys). It needs no other
addon; a few only add to it (Auctionator's prices, QuestieDB's NPCs).

`SPEC.md` is the scope (read it before adding anything), `NOTES.md` the requirements (R-numbers)
and change log. This file explains how the code is built and how to work on it.

## Layout

| Path | What it holds |
|------|---------------|
| `ForeverGearbox.toc` | Load order: `Locales/`, `Core/`, `Modules/<group>/`, then `Core/Settings.lua`, `Core/SettingsPages.lua` |
| `Locales/enUS.lua`, `deDE.lua` | Every visible text, by key, read as `ns.L.KEY`. English is complete; German overrides it |
| `Core/Core.lua` | The shared namespace `ns`. Its header lists every field files share |
| `Core/Kit.lua` | `ns.Kit`: value checks, timers, Coalesce, AfterCombat, option helpers, item tooltip lines |
| `Core/Host.lua` | Modules: `ns.Register`, `module.db`, events and hooks, turning on and off, takeover |
| `Core/Mover.lua` | `Kit.EditMode`: our own boxes in Blizzard's Edit Mode to move and scale a module's frame |
| `Core/ItemMarks.lua` | `Kit.NewItemMarks`: icons on bag and merchant buttons (Stockpile) |
| `Core/Version.lua` | Tells players with ForeverGearbox each other's version; says when a newer one is out |
| `Core/Settings.lua` | What the settings pages list, worked out from what modules declare (no frames) |
| `Core/SettingsPages.lua` | Gearbox's pages in Blizzard's Options (Settings API); `/fgb`, `/gearbox`; `/fgb profile` (timing, Kit.Timed) |
| `Core/Flyout.lua` | Shared flyout: a line of small action buttons on Blizzard's flyout strip (drawers, Pet Food, Trinkets menu) |
| `Core/Chat.lua` | What the chat modules share (`ns.Chat`) |
| `Modules/<group>/*.lua` | One module per file. Paired files say how they split the work in their header |
| `tests/` | Offline test suite (see below) |

Files share only what `Core/Core.lua` lists on `ns`. Everything else stays `local` to its file.

## Modules

- `ns.Register(name, description, defaults)` returns the module (never nil; module files still
  check, harmlessly). `enabled` defaults to false unless `defaults` says otherwise. Names are saved
  data keys: never rename one (`ExtrasLootLog` is Loot Feed), or players lose their settings.
- Fields: `title`, `category` (the window's group: character, chat, combat, groups, interface,
  items, professions; not tied to the file's folder),
  `options`, `actions`, `colorRows`, `notice`, `perCharacter`, and the callbacks `OnEnable`,
  `OnDisable`, `OnOptionChanged(self, key, value)`, `IsAvailable`. Set them while the file loads:
  the settings pages are built at ADDON_LOADED.
- Options: `{ key, name, description }` plus `choices` (a dropdown), `min`/`max`/`step`/`format` (a
  slider; `zero` = the text its 0 shows, such as L.SLIDER_OFF), else a checkbox. `requires = key` nests it under another option; `shown = fn(db)` hides
  it; `advanced = true` lists it (and the options under it) only while Show Advanced Options is on;
  `editMode = true` also lists it in the module's Edit Mode dialog (a click on its box; Core/Mover.lua)
  for options about the frame's look and layout.
- Color rows: `colorRows = { { key, name, default, get, set }, ... }` with colors as "RRGGBB";
  each becomes Blizzard's color swatch row under Enable (Threat Plates has the example).
  Mark as advanced what most players never change: exact sizes, sides, per-alert tuning. A module's
  options are listed only while the module is on. `section` and `editMode` are not drawn yet.
- `module.db` holds the settings, reading the default for anything unsaved. It accepts only keys
  named in `defaults`, with each value of the default's type, so a typo errors at once.
- `module:On(event, fn)`, `OnUnit(event, units, fn)`, `Hook(...)`, `HookScript(frame, script, fn)`,
  `OnItemInfo(fn)`: handlers run only while the module is on. Register them in `OnEnable`; Host
  drops them when it turns off. `module:Print(text)` follows the module's Chat Messages option.
- Make Kit timers, item marks and map layers while the file loads, not in `OnEnable`.
- A module is on when the player wants it, its job isn't left to another addon (`ns.TakenOver`), and
  `IsAvailable` doesn't say false. Host marks it off before calling `OnDisable`.

## Adding a module

1. Read `SPEC.md`: is it in scope? Then create `Modules/<group>/MyThing.lua`, starting from a small
   module such as `Modules/Interface/ErrorText.lua`:

   ```lua
   -- My Thing: one or two lines on what it does, which frames/events it touches, and its settings.
   local _, ns = ...
   local L = ns.L

   local module = ns.Register("GearboxMyThing", L.MYTHING_DESC, { enabled = true, size = 12 })
   if not module then return end

   module.title = L.MYTHING_TITLE
   module.category = "interface"

   module.options = {
       { key = "size", name = L.MYTHING_SIZE, min = 8, max = 32, step = 1 },
   }

   module.OnEnable = function(self)
       self:On("PLAYER_TARGET_CHANGED", function() --[[ ... ]] end)
   end

   module.OnDisable = function(self)
       -- Put back anything the module changed.
   end
   ```

2. Add the file to `ForeverGearbox.toc` under its group (before `Core/Settings.lua`).
3. Add every text key to `Locales/enUS.lua` and `Locales/deDE.lua` (the tests check both have it).
4. Add checks to a file in `tests/checks/`, or make a new one and list it in `tests/run.lua`.
5. Run the tests, then try it in game. `/reload` picks up Lua changes. A new file needs a full
   restart of the client.

Rules the existing modules follow:

- Never replace Blizzard functions or write to Blizzard's frames and tables. Hook them, and keep
  state and overlays in frames of our own.
- Don't touch protected frames or attributes in combat. Check `InCombatLockdown()` and wait for
  `PLAYER_REGEN_ENABLED` (`Kit.AfterCombat`).
- `OnDisable` puts back everything the module changed.
- A module that guesses what the game hides (a kill, a cost, a threat state, something learned)
  notes the guess and how it turned out with `Kit.Log(module, list, entry)` or
  `Kit.LogCount(module, key)`: they do nothing unless the player turned on the Troubleshooting
  Log. Plain values only, never a secret value and never another player's name or chat; list what
  it notes in the file's header.
- When a module replaces another addon, use `ns.Replaces` so it stays idle while that addon is
  loaded, and `ns.ImportOnce` to take over its settings once.
- Don't add warnings about another addon's feature that merely overlaps ours; report overlaps to
  the developer instead. A notice about another addon only explains why a module waits for it.

## Tests

The tests run outside the game with LuaJIT, on the addon's own Core. Nothing else needs to be
installed.

```bash
luajit tests/run.lua
```

- `tests/stubs/game.lua` fakes the WoW API: frames, events, items, units. It only covers what the
  checks need, so extend it when a new module calls something it lacks.
- `tests/stubs/host.lua` fakes the Settings API and records what modules
  hand the Kit (Edit Mode frames, item marks, map layers, tooltip functions) for the checks.
- `tests/checks/*.lua` hold the checks. Each line prints PASS or FAIL. The last line says
  `ALL PASSED` or `SOME FAILED`, and the exit code is 1 on failure.

The tests prove logic, not looks. Anything visual, such as anchors, art and fonts, still needs a
look in game.

## Game sources

UI facts in comments refer to Blizzard's interface code for WoW Forever. Browse it in
Gethe/wow-ui-source, on the branch for the Forever client, when you need to check a frame name,
template or event payload.
