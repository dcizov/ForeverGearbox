# ForeverGearbox: requirements and change log

Target: WoW Forever only (Interface 16001). See `SPEC.md` for scope. This log starts with version
0.2.0; nothing in 0.2.0 has been checked in game as a whole yet (`TESTING.md` is the checklist).

## Requirements

| ID | Requirement | Where |
|----|-------------|-------|
| R1 | Works with no other addon installed; Auctionator, QuestieDB, Questie and Syndicator only add to it | Core/Auctionator.lua, Core/QuestieDB.lua |
| R2 | Each feature is a module that can be turned on and off without a reload; settings saved per account (some per character) | Core/Host.lua |
| R3 | Settings in Blizzard's Options window: first page, a page per group, Other Addons page last | Core/Settings.lua, Core/SettingsPages.lua |
| R4 | Every visible text in `Locales/`, English complete, German translated (Ihr/Euch) | Locales/ |
| R5 | No warnings in game about another addon's overlapping feature; a module waits only where both running would break things, and the player can choose who does the job | ns.Replaces, ns.LeftTo |
| R6 | No code, data or art from other addons, and no mention of where an idea came from | everywhere |
| R7 | Taint-safe: no writes to Blizzard frames or tables, protected frames changed only out of combat, no combat log | everywhere |
| R8 | Players with the addon tell each other when a newer version is out (guild, group, whispers), once per session | Core/Version.lua |
| R9 | Profession Leveling plans the cheapest or fastest route to a skill and a trip to trainer, merchants and auction house with the map pin moved stop by stop | Modules/Professions/ |
| R10 | Stockpile buys exactly what is missing at merchants within a spending limit; Ammo Count refills through it | Modules/Items/Stockpile*.lua, AmmoCount.lua |
| R11 | Instant Loot takes only what fits and leaves group-roll items; Loot Feed shows loot, money, currency, reputation, experience and skill-ups with a session history | Modules/Automation/FastLoot.lua, Modules/Items/LootFeed*.lua |
| R12 | Our frames are placed in Edit Mode; positions saved in our own data | Core/Mover.lua |

## Change log

### 2026-12-18: Fresh notes and spec
- The old notes and spec moved to `dev/`, which git ignores; this file and `SPEC.md` start over.
- Removed every comment, test name and doc line saying a feature, layout or idea came from another
  addon. Names of other addons remain only where the code reads them (their saved settings to copy
  once, whether they are loaded) and on the Other Addons page.
- Removed the last plain warnings about other addons (Stockpile's "another addon buys at merchants
  too", Loot Feed's "another loot window is on"); notices that say why a module waits stay.
- Not verified in game.
