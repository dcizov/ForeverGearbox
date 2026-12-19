-- Offline test suite for ForeverGearbox.
--
-- Running: from the addon root,
--
--   luajit tests/run.lua [path to the AddOns folder]
--
-- The path defaults to the folder containing this addon. Nothing else needs to be installed: the
-- addon runs on its own Host and Kit (Core/), as in game. Every check prints PASS or FAIL; the
-- last line is ALL PASSED or SOME FAILED, and the exit code is 1 on any failure.
--
-- How it works:
--   1. stubs/game.lua fakes the WoW API as plain globals (frames, timers, spells, items, units,
--      mail, loot...). The addon reads the game from _G, so globals are the stub interface.
--   2. stubs/host.lua fakes the rest of the game the Core needs (Settings, EventRegistry).
--      It also records what modules hand the Kit (Edit Mode, item marks, map layers, tooltips).
--   3. This file loads every .lua the .toc lists, in .toc order, as the client would, turns every
--      module but the LATE ones on in the saved variables, and fires ADDON_LOADED and
--      PLAYER_LOGIN, at which Host starts them.
--   4. Each file in checks/ runs in the order listed at the bottom, under pcall, so one broken
--      file is reported as a failure and the rest still run.
--
-- Checks share state through globals set here and in the stubs (module handles, fire, enable,
-- runTimers, the stub tables). State carries over from file to file, so order matters: a check
-- file must set up whatever it relies on rather than assume a clean world.
--
-- Adding a check file: create checks/<name>.lua starting with a one-line header comment, call
-- check(condition, "description") for each assertion, and add "<name>" to the list at the bottom
-- of this file. Drive the game with fire("EVENT", ...) for module events, gameEvent(...) for raw
-- frame OnEvent scripts, and runTimers() to advance the fake clock. Extend the stubs when a
-- module needs an API they don't fake yet.

TESTS = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"   -- this folder, wherever it's run from
ADDONS = arg[1] or (TESTS .. "../..")
log = {} -- every note() line, for checks that assert on chat/print output
function note(s) log[#log+1] = s; print(s) end
function check(ok, what) print((ok and "PASS " or "FAIL ") .. what); if not ok then FAILED = true end end

dofile(TESTS .. "stubs/game.lua")
dofile(TESTS .. "stubs/host.lua")

-- Load the addon ----------------------------------------------------------------------------
-- Saved variables of the standalone Stockpile addon, so the login checks can test its import.
StockpileDB = { settings = { autoBuy = true, summary = true, spendLimit = 0, pos = { "CENTER", "CENTER", 0, 0 } },
  chars = { ["Player-6942-009F6795"] = { name = "Ivayi - Realm", class = "HUNTER", items = { [3030] = 1000 } },
            ["Player-1-OTHER"] = { name = "Other - Realm", class = "HUNTER", items = { [159] = 20 } } } }
ns = {}
HOME = ADDONS .. "/ForeverGearbox/"
local wrapped = false
for line in io.lines(HOME .. "ForeverGearbox.toc") do
  local file = line:match("^%s*([^#%s][^\r]-%.lua)%s*$")
  if file then
    -- The Kit is complete once Core/ is loaded; record what the modules give it from then on.
    if not wrapped and not file:match("^Core") and ns.Kit then wrapKit(); wrapped = true end
    assert(loadfile(HOME .. file:gsub("\\", "/")))("ForeverGearbox", ns)
  end
end
hostReady()
-- Fires an event at every stub frame's OnEvent script (raw frames, not module:On handlers).
function gameEvent(e, ...) for _, f in ipairs(FRAMES) do if f._scripts.OnEvent then f._scripts.OnEvent(f, e, ...) end end end
Stockpile = ns.Stockpile
check(GB.modules.ExtrasStockpile, "Stockpile registered")
sp = GB.modules.ExtrasStockpile
check(sp.category == "items", "categories")
-- Whether a module's notice with this text is shown; shared by several check files.
function noticeShown(m, text)
  for _, n in ipairs(m.notice or {}) do if n.text == text then return n.shown == nil or n.shown() and true or false end end
end
-- A module's option entry by setting key.
function option(m, key) for _, o in ipairs(m.options or {}) do if o.key == key then return o end end end
check(option(sp, "autoBuy") and option(sp, "spendLimit") and option(sp, "chat"), "stockpile options copied (" .. #sp.options .. ")")
check(#sp.actions == 3 and sp.notice == nil, "actions (list, buy, shopping list), and no warning about other addons")

function deepcopy(v) if type(v) ~= "table" then return v end local c = {} for k, x in pairs(v) do c[k] = deepcopy(x) end return c end
-- Modules left off at login: addon_takeovers.lua sets up their world first and enables them itself;
-- the Troubleshooting Log is off unless the player turns it on (troubleshoot.lua).
LATE = { ExtrasAmmoCount = true, ExtrasButtonBag = true, GearboxTroubleshoot = true }
-- The player's choice, saved before the client loads the addon; Host starts them at login.
for _, name in ipairs(GB.order) do if not LATE[name] then GB.modules[name].db.enabled = true end end
gameEvent("ADDON_LOADED", "ForeverGearbox")
gameEvent("PLAYER_LOGIN")
local off = {}
-- A module for other classes (IsAvailable false for the test's hunter) stays off.
for _, name in ipairs(GB.order) do
  local m = GB.modules[name]
  if not LATE[name] and not m.enabled and not (m.IsAvailable and m:IsAvailable() == false) then off[#off + 1] = name end
end
check(#off == 0, "every module started at login" .. (#off > 0 and (" (not: " .. table.concat(off, ", ") .. ")") or ""))

-- The check files, in run order. Each runs under pcall: one that errors counts as a failure and
-- the rest still run. Add new files here.
local parts = { "login", "stockpile", "drawers", "replacements", "loot", "addon_takeovers", "ammo", "core", "buffs", "mail", "performance", "instances", "questlevel", "threatplates", "host", "chat", "leveling", "version", "trinkets", "spellranks", "execute", "gather", "profcooldowns", "lootmethod", "dotkill", "troubleshoot" }
for _, part in ipairs(parts) do
  local ok, err = pcall(dofile, TESTS .. "checks/" .. part .. ".lua")
  check(ok, "checks/" .. part .. ".lua ran to the end" .. (ok and "" or (": " .. tostring(err))))
end

print(FAILED and "SOME FAILED" or "ALL PASSED")
os.exit(FAILED and 1 or 0)
