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

-- Kit.Call: the error is reported while the failing function is still on the stack.
do
  local onStack = false
  local function theCulprit() local x = nil; return x.field end
  savedHandler = geterrorhandler
  geterrorhandler = function() return function()
    for level = 1, 30 do
      local info = debug.getinfo(level, "f")
      if not info then break end
      if info.func == theCulprit then onStack = true end
    end
  end end
  local ok, err = ns.Kit.Call(theCulprit)
  geterrorhandler = savedHandler
  check(ok == false and tostring(err):find("nil value") and onStack,
    "core: Kit.Call reports an error with the stack of the line that failed")
end

-- Kit.CallOnce: a rule asked on every refresh reports its error the first time only.
local reports = 0
savedHandler = geterrorhandler
geterrorhandler = function() return function() reports = reports + 1 end end
local function badRule() error("rule broke") end
local ok1 = ns.Kit.CallOnce(badRule)
local ok2 = ns.Kit.CallOnce(badRule)
local ok3, value = ns.Kit.CallOnce(function(a, b) return a + b end, 2, 3)
-- ns.TakenOver: a notice whose shown() errors is reported once and leaves the module running.
local fake = { name = "TestTakenOver", notice = { { addon = "SomeAddon", shown = function() error("shown broke") end } } }
ns.DB().leaveTo["TestTakenOver@SomeAddon"] = true
local taken1, taken2 = ns.TakenOver(fake), ns.TakenOver(fake)
ns.DB().leaveTo["TestTakenOver@SomeAddon"] = nil
geterrorhandler = savedHandler
check(not ok1 and not ok2 and ok3 and value == 5 and reports == 2 and not taken1 and not taken2,
  "core: Kit.CallOnce reports each rule's error once; a failing notice leaves the module running")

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
ns.SetCompartment({ active = function() return true end, click = function(button) clicked = button end, tooltip = function(tip) entered = tip end })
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


-- Counts and units in both languages (the rules: DEVELOPING.md, "Texts").
do
  local other = { L = setmetatable({}, { __index = function() return nil end }) }
  GetLocale = function() return "deDE" end
  assert(loadfile(HOME .. "Locales/deDE.lua"))("ForeverGearbox", other)
  GetLocale = savedLocale
  local notPlural = { this = true, is = true, was = true, has = true, its = true, yours = true, less = true }
  -- "%d items", "%d extra crafts": a counted word that doesn't change for 1.
  local function fixedPlural(text)
    for rest in text:gmatch("%%d()") do
      local first, second = text:sub(rest):match("^ (%a+) ?(%a*)")
      for _, word in ipairs({ first or "", second or "" }) do
        if word:find("%as$") and not notPlural[word] then return word end
      end
    end
  end
  -- One short form for each unit; the number on a small icon is as short as the game's own ("5m").
  local units = {
    en = { sec = true, min = true, hr = true, ms = true, yd = true },
    de = { ["Sek."] = true, ["Min."] = true, ["Std."] = true, ms = true, m = true },
  }
  local otherForms = { en = { "s", "secs?", "seconds?", "m", "mins", "minutes?", "h", "hrs", "hours?", "d", "yds", "yards?", "sec%.", "min%.", "hr%." },
    de = { "s", "Sek", "Sekunden?", "Min", "Minuten?", "h", "Std", "Stunden?", "Tg%.?", "sec", "min" } }
  local onIcon = { BUFFREM_MINUTES = true }
  local function wrongUnit(text, lang)
    for unit in text:gmatch("%%%.?%d*[df] ?([%a]+%.?)") do
      if not units[lang][unit] then
        for _, form in ipairs(otherForms[lang]) do
          if unit:find("^" .. form .. "$") and not units[lang][unit:gsub("%.$", "")] then return unit end
        end
      end
    end
  end
  check(fixedPlural("%d items") and fixedPlural("Only %d bag slots free") and not fixedPlural("%d |4item:items;")
    and not fixedPlural("entry %d of %d this hour"), "locales: the plural check finds a fixed plural")
  check(wrongUnit("%d seconds", "en") and wrongUnit("%d h %d min", "en") and wrongUnit("%d Sekunden", "de") and wrongUnit("%d Min", "de")
    and not wrongUnit("%d sec: here", "en") and not wrongUnit("%d hr %d min.", "en") and not wrongUnit("%d Std. %d Min.", "de"),
    "locales: the unit check finds another form")
  local plurals, unitsWrong, broken = {}, {}, {}
  for key, text in pairs(english.L) do
    local de = other.L[key] or ""
    if fixedPlural(text) then plurals[#plurals + 1] = key end
    -- "%d mal" doesn't change with the number.
    if text:find("|4", 1, true) and not de:find("|4", 1, true) and not de:find("%d mal", 1, true) then plurals[#plurals + 1] = key .. " (deDE)" end
    if not onIcon[key] and wrongUnit(text, "en") then unitsWrong[#unitsWrong + 1] = key end
    if not onIcon[key] and wrongUnit(de, "de") then unitsWrong[#unitsWrong + 1] = key .. " (deDE)" end
    for _, t in ipairs({ text, de }) do
      local _, starts = t:gsub("|4", "")
      local _, whole = t:gsub("|4[^:;|]+:[^:;|]+;", "")
      if starts ~= whole then broken[#broken + 1] = key end
    end
  end
  table.sort(plurals); table.sort(unitsWrong)
  check(#plurals == 0, "locales: counted words have a singular (|4one:many;)" .. (#plurals > 0 and ": " .. table.concat(plurals, ", ") or ""))
  check(#unitsWrong == 0, "locales: one short form for each unit" .. (#unitsWrong > 0 and ": " .. table.concat(unitsWrong, ", ") or ""))
  check(#broken == 0, "locales: every |4 has both forms and its ;" .. (#broken > 0 and ": " .. table.concat(broken, ", ") or ""))
  check(asRead(english.L.SPELLRANKS_DONE:format("X", 1, 2, 1)):find("on 1 button.", 1, true)
    and asRead(english.L.SPELLRANKS_DONE:format("X", 1, 2, 3)):find("on 3 buttons.", 1, true), "locales: 1 button, 3 buttons")
end

-- Chat lines: the addon named first, commands and names colored, and what can wait held back in
-- combat and during a loading screen.
do
  local Kit = ns.Kit
  local function raw() return RAWCHAT[#RAWCHAT] end
  local quiet = { title = "Quiet Test", name = "QuietTest", enabled = true, db = {} }
  ns.Say(quiet, "Type /fgb, then /dotkill test and/or go on.")
  check(raw() == "|cff33ff99Gearbox Quiet Test:|r Type |cffffd100/fgb|r, then |cffffd100/dotkill test|r and/or go on.",
    "chat: a module's line names the addon, its commands are gold (" .. raw() .. ")")
  ns.Say(nil, "(type /fgb)")
  check(raw() == "|cff33ff99ForeverGearbox:|r (type |cffffd100/fgb|r)", "chat: the addon's own line")
  local icon = "|TInterface/Icons/coin:0|t"
  ns.Say(nil, icon); check(raw():sub(-#icon) == icon, "chat: a texture's path is no command")
  quiet.Print = GB.modules.ExtrasStockpile.Print
  quiet:Print("Hello."); check(raw() == "|cff33ff99Gearbox Quiet Test:|r Hello.", "chat: a module's own lines look the same")
  local lines = #RAWCHAT
  quiet.db.chat = false; quiet:Print("Hello."); check(#RAWCHAT == lines, "chat: Chat Messages off, nothing")
  check(Kit.Gold("X") == "|cffffd100X|r" and Kit.ItemText(3030) == "|Hitem:3030|h" and Kit.ClassText("Ann", nil) == Kit.Gold("Ann"),
    "chat: names in gold, items as links")
  local colors = RAID_CLASS_COLORS
  RAID_CLASS_COLORS = { MAGE = { WrapTextInColorCode = function(_, s) return "<mage>" .. s end } }
  check(Kit.ClassText("Ann", "MAGE") == "<mage>Ann", "chat: a character in the class color")
  RAID_CLASS_COLORS = colors

  local ran = {}
  local function add(n) return function() ran[#ran + 1] = n end end
  Kit.WhenQuiet(quiet, add(1)); check(#ran == 1, "quiet: at once when nothing is going on")
  COMBAT = true
  Kit.WhenQuiet(quiet, add(2)); Kit.WhenQuiet(nil, add(3)); check(#ran == 1, "quiet: waits in combat")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); check(#ran == 1, "quiet: and a moment after it")
  COMBAT = true; runUntil(now + 4); check(#ran == 1, "quiet: a new fight in that moment: waits on")
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); runUntil(now + 4)
  check(#ran == 3 and ran[2] == 2 and ran[3] == 3, "quiet: then said, in order, once")
  gameEvent("LOADING_SCREEN_ENABLED"); Kit.WhenQuiet(quiet, add(4)); check(#ran == 3, "quiet: waits for a loading screen")
  gameEvent("LOADING_SCREEN_DISABLED"); runUntil(now + 4); check(#ran == 4, "quiet: said after it")
  COMBAT = true; Kit.WhenQuiet(quiet, add(5)); quiet.enabled = false
  COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED"); runUntil(now + 4); check(#ran == 4, "quiet: dropped when the module turned off")
end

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
  check(head:find("6.0 ms (Slow: work)", 1, true) and head:find(": 1. ", 1, true) and slow and asRead(slow):find("2 calls, 1 over 5 ms", 1, true),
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
  ns.Test.Mover.Select(feedFrame)
  local d = ns.Test.Mover.Dialog()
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
  ns.Test.Mover.Select(feedFrame)
  ns.Test.Mover.Select(nil)
  check(not d._shown, "edit mode: and closes when nothing is picked")
  -- Another addon's box (or one of Blizzard's frames) clicked: ours lets go. A click in the dialog,
  -- or on the empty world, keeps it.
  local other = CreateFrame("Frame", nil, UIParent)
  local inDialog = CreateFrame("Frame", nil, d)
  local was = GetMouseFoci
  ns.Test.Mover.Select(feedFrame)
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
  EditModeManagerFrame = EDIT_MANAGER
  EDIT_MANAGER.registeredSystemFrames = { { Selection = selection } }
  EventRegistry:TriggerEvent("EditMode.Exit")
  EventRegistry:TriggerEvent("EditMode.Enter")
  local dimmed = math.abs(ns.Test.Mover.Glow() - 0.4) < 0.001
  selection.Center:SetAlpha(0)
  for _, f in ipairs(FRAMES) do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, 1) end end
  local boxes, dark = 0, 0
  for _, f in ipairs(FRAMES) do
    local center = rawget(f, "_look") and rawget(f, "Center")
    if center and rawget(f, "text") then boxes = boxes + 1; if center._alpha == 0 then dark = dark + 1 end end
  end
  check(dimmed and ns.Test.Mover.Glow() == 0 and boxes > 0 and dark == boxes,
    "edit mode: our boxes follow Blizzard's boxes' brightness (dimmed, then hidden: " .. dark .. "/" .. boxes .. ")")
  selection.Center:SetAlpha(1)
  for _, f in ipairs(FRAMES) do if f._scripts.OnUpdate then f._scripts.OnUpdate(f, 1) end end
  EditModeManagerFrame, EDIT_MANAGER.registeredSystemFrames = nil, nil
  feed.db.x, feed.db.y = nil, nil
  EventRegistry:TriggerEvent("EditMode.Exit")
end


-- The Core.lua header lists everything the files share on ns, and every ns.Test table.
do
  local header, listed, testListed = {}, {}, ""
  for line in io.lines(HOME .. "Core/Core.lua") do
    if not line:match("^%-%-") then break end
    header[#header + 1] = line
    local name = line:match("^%-%-%s+ns%.([%w_]+)")
    if name then listed[name] = true end
  end
  testListed = table.concat(header, "\n"):match("ns%.Test%s+(.-)\n%-%-\n") or ""
  local missing, missingTest = {}, {}
  for line in io.lines(HOME .. "ForeverGearbox.toc") do
    local file = line:match("^([%w\\_]+%.lua)%s*$")
    if file then
      local src = io.open(HOME .. file:gsub("\\", "/")):read("*a")
      for _, pattern in ipairs({ "\nns%.([%w_]+)%s*=[^=]", "\nfunction ns%.([%w_]+)%s*%(" }) do
        for name in ("\n" .. src):gmatch(pattern) do
          if name ~= "Test" and not listed[name] then missing[#missing + 1] = name .. " (" .. file .. ")" end
        end
      end
      for name in src:gmatch("ns%.Test%.([%w_]+)%s*=[^=]") do
        if not testListed:find("%f[%w]" .. name .. "%f[%W]") then missingTest[#missingTest + 1] = name end
      end
    end
  end
  check(#missing == 0, "core: the Core.lua header lists every ns field the files define"
    .. (#missing > 0 and (" (not: " .. table.concat(missing, ", ") .. ")") or ""))
  check(#missingTest == 0, "core: the Core.lua header names every ns.Test table"
    .. (#missingTest > 0 and (" (not: " .. table.concat(missingTest, ", ") .. ")") or ""))
end

-- Kit.Timed hands back every value, timing or not.
do
  local function many() return 1, 2, 3, 4, nil, 6 end
  local off = { ns.Kit.Timed(nil, "many", many) }
  ns.Kit.PerfStart()
  local on = { ns.Kit.Timed(nil, "many", many) }
  ns.Kit.PerfStop(); ns.Kit.LogResume()
  check(off[4] == 4 and off[6] == 6 and on[4] == 4 and on[6] == 6, "core: Kit.Timed keeps all of fn's values while profiling")
end

-- Kit.After: several calls wait at once; one from before the module turned off never runs.
do
  local ran = 0
  ns.Kit.After(sp, 1, function() ran = ran + 1 end)
  ns.Kit.After(sp, 1, function() ran = ran + 1 end)
  runTimers()
  local both = ran
  ns.Kit.After(sp, 1, function() ran = ran + 10 end)
  disable(sp); enable(sp); runTimers()
  check(both == 2 and ran == 2, "core: Kit.After runs every pending call, but none from before a stop")
end

-- Kit.Debounce: a burst cut short by the module turning off doesn't make the next one run early.
do
  local runs = 0
  local queue = ns.Kit.Debounce(sp, 1, 5, function() runs = runs + 1 end)
  queue()
  now = now + 10 -- the old burst began long ago...
  disable(sp); enable(sp) -- ...and Host cancelled its timer
  queue()
  local due
  for _, t in ipairs(timers) do if not t.cancelled then due = math.max(due or 0, t.t) end end
  check(due and due - now >= 1 - 1e-9, "core: Kit.Debounce starts a new burst after its module turned off")
  runTimers()
  check(runs == 1, "core: and then runs once")
end

-- A field a file puts on a shared table (ns.X, or a local alias of it) is read by the addon itself;
-- one only the checks read belongs on ns.Test.
do
  local sources, all = {}, {}
  for line in io.lines(HOME .. "ForeverGearbox.toc") do
    local file = line:match("^([%w\\_]+%.lua)%s*$")
    if file then
      local src = io.open(HOME .. file:gsub("\\", "/")):read("*a")
      sources[#sources + 1] = { file = file, src = src }
      all[#all + 1] = src
    end
  end
  all = table.concat(all, "\n")
  local function uses(field)
    local n = 0
    for _ in all:gmatch("[%.:]" .. field .. "%f[^%w_]") do n = n + 1 end
    return n
  end
  local unread = {}
  for _, f in ipairs(sources) do
    local alias = {}
    for name, owner in f.src:gmatch("\nlocal ([%w_]+) = ns%.([%w_]+)%s") do
      if owner ~= "Test" and owner ~= "L" then alias[name] = owner end
    end
    local function consider(owner, field)
      if owner and owner ~= "Test" and uses(field) < 2 then unread[#unread + 1] = owner .. "." .. field .. " (" .. f.file .. ")" end
    end
    for lhs, field in ("\n" .. f.src):gmatch("\n([%w_%.]+)%.([%w_]+)%s*=[^=]") do
      consider(lhs:match("^ns%.([%w_]+)$") or alias[lhs], field)
    end
    for lhs, field in ("\n" .. f.src):gmatch("\nfunction ([%w_%.]+)[%.:]([%w_]+)%s*%(") do
      consider(lhs:match("^ns%.([%w_]+)$") or alias[lhs], field)
    end
  end
  check(#unread == 0, "core: every field on a shared table is read by the addon itself"
    .. (#unread > 0 and (" (only by the checks, or by nothing: " .. table.concat(unread, ", ") .. ")") or ""))
end

-- Tables every file can count on are read directly: the generated data and Settings' model load
-- before anything uses them, and the game's own C_ namespaces are there on Forever.
do
  local stubbed = {}
  for name in io.open(HOME .. "tests/stubs/game.lua"):read("*a"):gmatch("\n(C_%w+) = ") do stubbed[name] = true end
  local probes = {}
  for line in io.lines(HOME .. "ForeverGearbox.toc") do
    local file = line:match("^((%w+)\\[%w\\_]+%.lua)%s*$")
    if file and (file:match("^Core") or file:match("^Modules")) then
      local n = 0
      for text in io.lines(HOME .. file:gsub("\\", "/")) do
        n = n + 1
        for _, name in ipairs({ "DotDurations", "RecipeSources", "VendorPrices", "AuctionHouses", "Modules", "SettingsModel" }) do
          if text:find("ns%." .. name .. " and") or text:find("%(ns%." .. name .. " or {}%)") then probes[#probes + 1] = file .. ":" .. n end
        end
        for space in text:gmatch("(C_%w+) and C_%w+%.") do
          if stubbed[space] and text:find(space .. " and " .. space .. "%.") then probes[#probes + 1] = file .. ":" .. n end
        end
      end
    end
  end
  check(#probes == 0, "core: shared data and the game's namespaces are read without checking they exist"
    .. (#probes > 0 and (" (" .. table.concat(probes, ", ") .. ")") or ""))
end


-- The fake game itself: what it refuses in combat, and what the runner puts back after each file.
do
  local holder, target = CreateFrame("Frame", nil, UIParent), CreateFrame("Frame", nil, UIParent)
  local secure = CreateFrame("Button", nil, holder, "SecureActionButtonTemplate")
  local plain = CreateFrame("Frame", nil, UIParent)
  secure:SetPoint("CENTER", target, "CENTER")
  local _, explicit = secure:IsProtected()
  local held, heldExplicit = holder:IsProtected()
  check(explicit and held and not heldExplicit and target:IsProtected() and not plain:IsProtected(),
    "fake game: a secure frame is protected, and so are its parent and its anchor; others aren't")
  secure:Show(); holder:Show()
  COMBAT = true
  secure:Hide(); holder:Hide(); target:SetPoint("TOP"); secure:SetAttribute("type", "item"); plain:Show()
  local refused = #BLOCKED
  local named = (BLOCKED[1] or ""):find("Hide on SecureActionButtonTemplate at core.lua:", 1, true)
  COMBAT = false
  wipe(BLOCKED)
  check(refused == 4 and named and secure:IsShown() and holder:IsShown() and not target._point
    and not secure:GetAttribute("type") and plain:IsShown(),
    "fake game: in combat protected frames refuse changes, each noted with its place (" .. refused .. ")")
  secure:ClearAllPoints()
  check(not target:IsProtected(), "fake game: an anchor let go is no longer protected")
  local during
  local watcher = CreateFrame("Frame")
  watcher:SetScript("OnEvent", function() during = InCombatLockdown() end)
  COMBAT = true; gameEvent("PLAYER_REGEN_DISABLED")
  check(during == false and InCombatLockdown(), "fake game: the lockdown starts after PLAYER_REGEN_DISABLED")
  COMBAT = false
  watcher:SetScript("OnEvent", nil)
  secure:Hide(); holder:Hide(); plain:Hide()
end
do
  local realFn, realTable, realCount = GetMoney, C_Item, C_Item.GetItemCount
  local game, calls = snapshotGame(), 0
  hooksecurefunc("GetMoney", function() calls = calls + 1 end)
  GetMoney = function() return -1 end
  C_Item.GetItemCount = function() return -1 end
  C_Item = { GetItemCount = function() return -2 end }
  restoreGame(game)
  local money = GetMoney()
  check(money == MONEY and calls == 1 and C_Item == realTable and C_Item.GetItemCount == realCount,
    "fake game: replaced functions and tables are put back, hooks made meanwhile stay")
  table.remove(HOOKS)
  GetMoney = realFn
end
