-- Core/Core.lua helpers and cross-file glue (ClampInt, Replaces, compartment, seen-modules).
-- Replaces the compartment handlers and the seenModules table; later files see that.

check(ns.ClampInt(7.6, 0, 5) == 5 and ns.ClampInt(-1, 0, 5) == 0 and ns.ClampInt(2.4, 0, 5) == 2, "core: ClampInt rounds into range")
check(ns.ClampInt(0/0, 0, 5) == nil and ns.ClampInt("3", 0, 5) == nil and ns.ClampInt(nil, 0, 5) == nil, "core: ClampInt refuses NaN, text and nil")
runs = 0
check(ns.ImportOnce("TestAddon", function() runs = runs + 1; return false end) == false and ForeverGearboxDB.imported.TestAddon == nil,
  "core: an import with nothing to take yet isn't marked done")
check(ns.ImportOnce("TestAddon", function() runs = runs + 1 end) == true and ns.ImportOnce("TestAddon", function() runs = runs + 1 end) == false
  and runs == 2, "core: an import runs again until it takes, then never")
ForeverGearboxDB.imported.TestAddon = nil

-- Stockpile.Watch: a watcher that breaks goes to the error handler, and the others still hear.
heard, broke, caught = {}, false, nil
Stockpile.Watch(function() if not broke then broke = true; error("watcher broke") end end)
Stockpile.Watch(function(change) heard[#heard + 1] = change end)
savedHandler = geterrorhandler
geterrorhandler = function() return function(e) caught = e end end
disable(sp)
geterrorhandler = savedHandler
check(caught and tostring(caught):find("watcher broke") and heard[#heard] == Stockpile.CHANGE.DISABLED,
  "core: a failing Stockpile watcher is reported and the others still hear DISABLED")
enable(sp)
check(heard[#heard] == Stockpile.CHANGE.STATE, "core: turning Stockpile on tells watchers its state changed")

-- ns.Replaces: idle while the old addon is loaded, the notice follows it, the import runs once.
oldMod, imports = { name = "TestOldModule" }, 0
LOADED.TestOldAddon = true
rep = ns.Replaces(oldMod, { addon = "TestOldAddon", notice = { "OLD", "OLD_DESC" }, notices = { { text = "EXTRA" } },
  import = function() imports = imports + 1 end })
check(#oldMod.notice == 2 and oldMod.notice[1].text == "OLD" and oldMod.notice[2].text == "EXTRA", "core: Replaces sets the notice list")
check(oldMod.notice[1].shown() == true and rep.On() == true and rep.Enable() == false and imports == 1,
  "core: Replaces stays idle while the old addon is loaded, after taking its settings")
LOADED.TestOldAddon = nil
check(rep.On() == false and oldMod.notice[1].shown() == false and rep.Enable() == true and imports == 1,
  "core: and starts once it's gone, without importing again")
-- The player's choice: not left to the old addon, the module runs while it is loaded.
LOADED.TestOldAddon = true
check(ns.LeftTo(oldMod, "TestOldAddon") == true, "core: a replaced addon gets the job until the player says otherwise")
ns.SetLeftTo(oldMod, "TestOldAddon", false)
check(rep.On() == false and oldMod.notice[1].shown() == true and rep.Enable() == true and ForeverGearboxDB.leaveTo["TestOldModule@TestOldAddon"] == false,
  "core: not left to it, the module runs beside it, and the choice is saved")
ns.SetLeftTo(oldMod, "TestOldAddon", true)
check(ForeverGearboxDB.leaveTo["TestOldModule@TestOldAddon"] == nil and rep.Enable() == false, "core: back to the default, nothing saved")
LOADED.TestOldAddon = nil
ForeverGearboxDB.imported.TestOldAddon = nil
switchedOn = false
LOADED.TestOldAddon = true
rep2 = ns.Replaces({ name = "TestOldModule2" }, { addon = "TestOldAddon", notice = { "OLD", "OLD_DESC" }, isOn = function() return switchedOn end })
check(rep2.Enable() == true and rep2.On() == false, "core: with isOn it always starts, and only counts the old addon while it's on")
switchedOn = true; check(rep2.On() == true, "core: isOn on: the old addon counts")
LOADED.TestOldAddon = nil

-- The compartment: the .toc's globals go to whatever handlers a module set.
clicked, entered = nil, nil
ns.SetCompartment({ click = function(button) clicked = button end, tooltip = function(tip) entered = tip end })
ForeverGearbox_OnCompartmentClick(nil, "LeftButton"); ForeverGearbox_OnCompartmentEnter(nil, UIParent)
ForeverGearbox_OnCompartmentLeave()
check(clicked == "LeftButton" and entered == GameTooltip, "core: compartment click and tooltip reach the module's handlers")


-- Every English text has a German one: deDE.lua sets every key enUS.lua does (some, like names,
-- to the same text).
english, german = { L = {} }, {}
assert(loadfile(HOME .. "Locales/enUS.lua"))("ForeverGearbox", english)
savedLocale = GetLocale; GetLocale = function() return "deDE" end
assert(loadfile(HOME .. "Locales/deDE.lua"))("ForeverGearbox",
  { L = setmetatable({}, { __newindex = function(_, k) german[k] = true end }) })
GetLocale = savedLocale
missing = {}
for k in pairs(english.L) do if not german[k] then missing[#missing + 1] = k end end
extra = {}
for k in pairs(german) do if english.L[k] == nil then extra[#extra + 1] = k end end
table.sort(missing); table.sort(extra)
check(#extra == 0, "locales: no German text for a key English doesn't have" .. (#extra > 0 and (" (" .. table.concat(extra, ", ") .. ")") or ""))
check(#missing == 0, "locales: every English text has a German one" .. (#missing > 0 and (" (missing: " .. table.concat(missing, ", ") .. ")") or ""))


-- /fgb profile: times every module event while on; nothing kept while off. Reports the slowest frame
-- we made, frames over 5 ms, each call's figures, and what starting up cost.
do
  local Kit = ns.Kit
  local said = {}
  local say = ns.Say
  ns.Say = function(_, text) said[#said + 1] = text end
  check(not Kit.PerfOn() and Kit.Timed(nil, "x", function(a) return a + 1 end, 1) == 2, "profile: off, a call just runs")
  SlashCmdList.FOREVERGEARBOX("profile")
  check(Kit.PerfOn() and said[1] == ns.L.PERF_TIMING_ON, "profile: /fgb profile starts timing, no debug switch needed")
  local startup
  for _, line in ipairs(said) do if line:find(ns.L.PERF_STARTUP_FILES, 1, true) then startup = line end end
  check(startup ~= nil, "profile: says what loading files and starting modules cost (" .. tostring(said[2]) .. ")")
  gameEvent("BAG_UPDATE_DELAYED")
  -- A slow call (6 ms by the clock) in a frame of its own.
  local clock = debugprofilestop; local fake = 0
  debugprofilestop = function() return fake end
  now = now + 1
  Kit.Timed({ name = "Slow" }, "work", function() fake = fake + 6 end)
  now = now + 1
  Kit.Timed({ name = "Slow" }, "work", function() fake = fake + 1 end)
  debugprofilestop = clock
  said = {}
  SlashCmdList.FOREVERGEARBOX("perf")
  ns.Say = say
  local found, head, slow
  for _, line in ipairs(said) do
    if line:find("BAG_UPDATE_DELAYED", 1, true) then found = line end
    if line:find("Slow: work", 1, true) and not line:find("(", 1, true) then slow = line end
  end
  head = said[1] or ""
  check(not Kit.PerfOn() and found and found:find(" ms ", 1, true), "profile: again, the slowest calls by module and event (" .. tostring(found) .. ")")
  check(head:find("6.0 ms (Slow: work)", 1, true) and head:find(": 1. ", 1, true) and slow and slow:find("2 calls, 1 over 5 ms", 1, true),
    "profile: the slowest frame, frames over 5 ms, calls over 5 ms (" .. head .. " / " .. tostring(slow) .. ")")
end

-- Edit Mode dialog: a module's options marked editMode, as the settings model's rows.
do
  local real = ns.Kit.EditMode.Options
  local feed = GB.modules.ExtrasLootLog
  local keys = {}
  for _, row in ipairs(real(feed)) do keys[row.option.key] = row.kind end
  check(keys.lines == "slider" and keys.side == "dropdown" and keys.growUp == "checkbox" and keys.look == nil and keys.items == nil,
    "edit mode: Loot Feed's dialog lists how it is arranged (Lines, Fade Toward, Grow Upward), not its style or what it shows")
  check(#real(GB.modules.ExtrasBuffReminder) == 0, "edit mode: a module with no such options gets just Scale and Reset")
end

-- Edit Mode dialog, through the real Kit.EditMode: a click on Loot Feed's box opens it beside it.
do
  local EM = ns.Kit.EditMode
  local feedFrame = EDITREG.ExtrasLootLog and EDITREG.ExtrasLootLog.frame
  EventRegistry:TriggerEvent("EditMode.Enter")
  EM.Select(feedFrame)
  local d = EM.Dialog()
  local rows = 0
  for _, f in ipairs(FRAMES) do if f._parent == d and f._shown and rawget(f, "update") then rows = rows + 1 end end
  check(d and d._shown and d.title._text == ns.L.LOOTFEED_TITLE and rows == 1 + #EM.Options(GB.modules.ExtrasLootLog),
    "edit mode: clicking our box opens a dialog with its name, Scale and its options (" .. rows .. " rows)")
  -- Keys belong to the dialog while a frame is picked: arrows nudge (Shift 10), Escape lets go.
  local feed = GB.modules.ExtrasLootLog
  feed.db.x, feed.db.y = 100, 50
  check(d._keyboard ~= false and d._scripts.OnKeyDown ~= nil, "edit mode: the dialog takes the keyboard while a frame is picked")
  d._scripts.OnKeyDown(d, "LEFT")
  check(feed.db.x == 99 and feed.db.y == 50, "edit mode: the left arrow moves the picked frame 1 px")
  d._scripts.OnKeyDown(d, "LSHIFT"); d._scripts.OnKeyDown(d, "UP"); d._scripts.OnKeyUp(d, "LSHIFT")
  check(feed.db.y == 60, "edit mode: with Shift held, 10 px")
  d._scripts.OnKeyDown(d, "ESCAPE")
  check(not d._shown, "edit mode: Escape lets go of the frame (Edit Mode stays open)")
  d._scripts.OnKeyDown(d, "RIGHT")
  check(feed.db.x == 99, "edit mode: with nothing picked an arrow moves nothing")
  EM.Select(feedFrame)
  EM.Select(nil)
  check(not d._shown, "edit mode: and closes when nothing is picked")
  -- Another addon's box (or one of Blizzard's frames) clicked: ours lets go. A click in the dialog,
  -- or on the empty world, keeps it.
  local other = CreateFrame("Frame", nil, UIParent)
  local inDialog = CreateFrame("Frame", nil, d)
  local was = GetMouseFoci
  EM.Select(feedFrame)
  GetMouseFoci = function() return { inDialog } end
  gameEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
  local kept = d._shown
  GetMouseFoci = function() return {} end
  gameEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
  kept = kept and d._shown
  GetMouseFoci = function() return { other } end
  gameEvent("GLOBAL_MOUSE_DOWN", "LeftButton")
  check(kept and not d._shown, "edit mode: a click on another addon's box lets go of ours; in our dialog or the empty world it stays")
  GetMouseFoci = was
  -- Our boxes are as bright as Blizzard's: dimmed (by any addon) or hidden, ours follow.
  local selection = CreateFrame("Frame", nil, UIParent)
  selection.Center = selection:CreateTexture()
  selection.Center:SetAlpha(0.4)
  selection:Show()
  EditModeManagerFrame = { registeredSystemFrames = { { Selection = selection } } }
  EventRegistry:TriggerEvent("EditMode.Exit")
  EventRegistry:TriggerEvent("EditMode.Enter")
  local dimmed = math.abs(EM.Glow() - 0.4) < 0.001
  selection.Center:SetAlpha(0)
  for _, f in ipairs(FRAMES) do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, 1) end end
  local boxes, dark = 0, 0
  for _, f in ipairs(FRAMES) do
    local tint = rawget(f, "tint")
    if tint and rawget(f, "text") then boxes = boxes + 1; if tint._alpha == 0 then dark = dark + 1 end end
  end
  check(dimmed and EM.Glow() == 0 and boxes > 0 and dark == boxes,
    "edit mode: our boxes follow Blizzard's boxes' brightness (dimmed, then hidden: " .. dark .. "/" .. boxes .. ")")
  selection.Center:SetAlpha(1)
  for _, f in ipairs(FRAMES) do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, 1) end end
  EditModeManagerFrame = nil
  feed.db.x, feed.db.y = nil, nil
  EventRegistry:TriggerEvent("EditMode.Exit")
end

