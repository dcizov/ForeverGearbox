-- Offline test suite for ForeverGearbox.
--
-- Running: from the addon root,
--
--   luajit tests/run.lua [--only name,name,...] [path to the AddOns folder]
--
-- The path defaults to the folder containing this addon. --only runs just those check files (by
-- their name in checks/, without .lua), in the order of the list at the bottom, with login always
-- first (what the others assume of the world is set up there) and the files one builds on (NEEDS). Nothing else needs to be installed: the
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
-- Checks share state through globals set here, in the stubs and in helpers.lua (module handles,
-- fire, enable, runTimers, the stub tables). After each file the game functions it replaced are put
-- back (restoreGame in helpers.lua), and any change it made to a protected frame in combat is a
-- failure (BLOCKED in stubs/game.lua). Other state carries over from file to file, so a check file
-- sets up whatever it relies on rather than assume a clean world, and runs on its own after login
-- (--only); one that builds on another says so in NEEDS.
--
-- Adding a check file: create checks/<page>/<name>.lua starting with a one-line header comment, call
-- check(condition, "description") for each assertion, and add "<page>/<name>" to the list at the bottom
-- of this file. Drive the game with fire("EVENT", ...) for module events, gameEvent(...) for raw
-- frame OnEvent scripts, and runTimers() to advance the fake clock. Extend the stubs when a
-- module needs an API they don't fake yet.

TESTS = (arg[0]:match("^(.*)[/\\]") or ".") .. "/"   -- this folder, wherever it's run from
local only -- set of check names from --only, nil for all
local folder
do
  local i = 1
  while arg[i] do
    local a = arg[i]
    local list = a:match("^%-%-only=(.+)$")
    if a == "--only" then i = i + 1; list = arg[i] end
    if list then
      only = { login = true }
      for name in list:gmatch("[^,%s]+") do only[name:gsub("%.lua$", "")] = true end
    elseif a:sub(1, 2) == "--" then
      error("unknown option " .. a .. " (luajit tests/run.lua [--only name,name] [AddOns folder])")
    else
      folder = a
    end
    i = i + 1
  end
end
ADDONS = folder or (TESTS .. "../..")
log = {} -- every note() line, for checks that assert on chat/print output
function note(s) log[#log+1] = s; print(s) end
function check(ok, what) print((ok and "PASS " or "FAIL ") .. what); if not ok then FAILED = true end end

dofile(TESTS .. "stubs/game.lua")
dofile(TESTS .. "stubs/host.lua")
dofile(TESTS .. "helpers.lua")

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
-- Changes to protected frames in combat, which the game would refuse, since the last call.
local function checkBlocked(where)
  if #BLOCKED > 0 then check(false, where .. ": protected frames changed in combat: " .. table.concat(BLOCKED, "; ")) end
  wipe(BLOCKED)
end
-- Fires an event at every stub frame's OnEvent script (raw frames, not module:On handlers).
function gameEvent(e, ...)
  local args, n = { ... }, select("#", ...)
  entering(e, function()
    for _, f in ipairs(FRAMES) do if f._scripts.OnEvent then f._scripts.OnEvent(f, e, unpack(args, 1, n)) end end
  end)
end
Stockpile = ns.Stockpile
check(GB.modules.ExtrasStockpile, "Stockpile registered")
sp = GB.modules.ExtrasStockpile
check(sp.category == "items", "categories")
check(option(sp, "autoBuy") and option(sp, "spendLimit") and option(sp, "chat"), "stockpile options copied (" .. #sp.options .. ")")
check(#sp.actions == 3 and sp.notice == nil, "actions (list, buy, shopping list), and no warning about other addons")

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
checkBlocked("login")
check(#off == 0, "every module started at login" .. (#off > 0 and (" (not: " .. table.concat(off, ", ") .. ")") or ""))

-- The check files (checks/<page>/<name>.lua, by settings page; core/ for the Core), in run order.
-- Each runs under pcall: one that errors counts as a failure and
-- the rest still run. Add new files here.
local parts = { "core/login", "items/stockpile", "interface/drawers", "character/petfood", "professions/reagentcount", "chat/leavechannel", "interface/castbar", "combat/fivesecond", "combat/manacost", "combat/interrupt", "interface/errortext", "groups/autoneed", "items/loot", "core/addon_takeovers", "items/ammo", "core/core", "character/buffs", "character/buffkey", "character/elixirs", "character/ownreminders", "items/mail", "interface/performance", "groups/instances", "character/questlevel", "combat/threatplates", "core/host", "chat/chat", "professions/leveling", "professions/leveling_trip", "professions/leveling_sources", "professions/leveling_prices", "core/mover", "core/version", "character/trinkets", "character/spellranks", "character/soulstone", "groups/playernotes", "character/stance", "character/grouphelp", "combat/execute", "professions/gather", "professions/profcooldowns", "groups/lootmethod", "combat/dotkill", "interface/troubleshoot" }
-- What a check file builds on from an earlier one (--only runs those too): addon_takeovers.lua
-- turns on Ammo Count and Button Bag and makes the minimap they and the Minimap Button sit on.
local NEEDS = { ammo = { "addon_takeovers" }, troubleshoot = { "addon_takeovers" } }
local function nameOf(part) return part:match("[^/]+$") end
local known = {}
for _, part in ipairs(parts) do known[nameOf(part)] = true end
for name in pairs(only or {}) do
  if not known[name] then error("--only: no check file " .. name .. " in the list at the bottom of tests/run.lua") end
  for _, before in ipairs(NEEDS[name] or {}) do only[before] = true end
end
for _, part in ipairs(parts) do
  if only and not only[nameOf(part)] then goto skip end
  local game = snapshotGame()
  local ok, err = pcall(dofile, TESTS .. "checks/" .. part .. ".lua")
  check(ok, "checks/" .. part .. ".lua ran to the end" .. (ok and "" or (": " .. tostring(err))))
  checkBlocked("checks/" .. part .. ".lua")
  restoreGame(game)
  ::skip::
end

print(FAILED and "SOME FAILED" or "ALL PASSED")
os.exit(FAILED and 1 or 0)
