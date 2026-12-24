-- Host and the Core around it: the Settings pages, strict settings, turning on and off, and leaving
-- a job to another addon (Crafteer below).

-- Values the checks below keep between steps (locals, so other check files never see them).
local gb, started

-- The settings pages in Blizzard's Options (Core/Settings/Settings.lua's model, Core/Settings/SettingsPages.lua).
local Model, Pages = ns.SettingsModel, ns.Test.SettingsPages
local root = SETTINGS.addon
local subpages = {}
for _, c in ipairs(SETTINGS.categories) do if c.parent == root then subpages[#subpages + 1] = c.name end end
check(root and root == Pages.root and root.name == "ForeverGearbox" and root.frame == Pages.about and #subpages == #Model.Groups() + 1
  and subpages[#subpages] == ns.L.OTHER_TITLE and Pages.otherCategory.frame == Pages.other,
  "settings: ForeverGearbox in Options > AddOns, its own first page, a page per group, then Other Addons")
check(#Pages.about.commands >= 1 and Pages.about.commands[1]._text:find("/fgb", 1, true) and Pages.about.addons == nil,
  "settings: the first page lists the chat commands, not the other addons")
local keys, listed, twice = {}, 0, false
local seen = {}
for _, g in ipairs(Model.Groups()) do
  keys[#keys + 1] = g.key
  for _, m in ipairs(g.modules) do listed = listed + 1; twice = twice or seen[m] == true; seen[m] = true end
end
print("  groups: " .. table.concat(keys, ", "))
-- ExtrasLootLogDE (loot.lua, when it ran) is made after login, so it isn't listed.
local late = GB.modules.ExtrasLootLogDE and 1 or 0
check(table.concat(keys, ",") == "character,chat,combat,groups,interface,items,professions"
  and listed == #GB.order - late and not twice, "settings: every module in one group (" .. listed .. "/" .. #GB.order .. "), groups in order")
local function groupOf(name) return Model.GroupOf(GB.modules[name]) end
check(groupOf("ExtrasDrawers") == "interface" and groupOf("QuestLevelWatch") == "character"
  and groupOf("ExtrasThreatPlates") == "combat" and groupOf("ExtrasInstanceLimit") == "groups"
  and groupOf("ExtrasReagentCount") == "professions",
  "settings: Drawers under Interface, the quest feature under Character, plates under Combat, dungeons apart")
local items = Model.Group("items")
local sorted = true
for i = 2, #items.modules do sorted = sorted and (items.modules[i - 1].title <= items.modules[i].title) end
local on, total = Model.Count("items")
check(sorted and total == #items.modules and on <= total, "settings: a group's modules by title, with how many are on (" .. on .. "/" .. total .. ")")

-- A page: each module a header, its Enable checkbox, then its options.
local stock = GB.modules.ExtrasPerformance
local page = Pages.pages.interface
local function find(cat, kind, test)
  for i, e in ipairs(cat.elements) do if e.kind == kind and test(e) then return e, i end end
end
local header, at = find(page, "header", function(e) return e.data.name == stock.title end)
local enable = Pages.inits[stock].enabled
local desc = page.elements[at + 1]
check(header and desc and desc.template == "ForeverGearboxSettingsTextTemplate" and desc.data.text == stock.description
  and desc:GetExtent() > 12 and page.elements[at + 2] == enable and enable.kind == "checkbox",
  "settings: a module's header, its description shown on the page, then its Enable box")
local fps, warn = Pages.inits[stock].fps, Pages.inits[stock].fpsWarn
check(fps and fps.kind == "checkbox" and warn and warn.kind == "slider" and warn.data.options.min ~= nil,
  "settings: its options as a checkbox and a slider")
-- Every option is on the page; the Edit Mode dialog also lists only how the frame is arranged.
local inDialog, count = {}, 0
for _, row in ipairs(ns.Kit.EditMode.Options(stock)) do inDialog[row.option.key] = true; count = count + 1 end
check(Pages.inits[stock].fps ~= nil and Pages.inits[stock].vertical ~= nil and inDialog.vertical and count == 1,
  "settings: all options on the page; Edit Mode also has Vertical, nothing else")
check(fps.parent == enable and fps.modify() == Model.ModuleOn(stock), "settings: an option sits under Enable, greyed out while the module is off")

-- Values go through Host.
local was = stock.db.fps
fps.data.setting.SetValue(not was)
check(stock.db.fps == not was and fps.data.setting.GetValue() == not was, "settings: a checkbox sets its option")
fps.data.setting.SetValue(was)
local limit = stock.db.fpsWarn
warn.data.setting.SetValue(warn.data.options.max + 1000)
check(stock.db.fpsWarn == warn.data.options.max, "settings: a slider value kept within its range")
stock.db.fpsWarn = limit
enable.data.setting.SetValue(false)
check(stock.db.enabled == false and not fps.modify(), "settings: Enable off turns the module off; its options grey out")
enable.data.setting.SetValue(true)
check(stock.db.enabled == true and fps.modify(), "settings: and on again")
COMBAT = true
enable.data.setting.SetValue(false)
check(stock.db.enabled == true, "settings: a change in combat waits")
COMBAT = false
gameEvent("PLAYER_REGEN_ENABLED")
check(stock.db.enabled == false, "settings: and is made when combat ends")
enable.data.setting.SetValue(true)
check(enable.data.setting.name == ns.L.SETTINGS_ENABLE, "settings: the on/off checkbox under the module's header just says Enabled")

-- requires, shown, advanced, dropdowns, buttons, notices.
local feed = GB.modules.ExtrasLootLog
local buyTo, buy = Pages.inits[feed].quality, Pages.inits[feed].items
check(buyTo and buyTo.kind == "dropdown" and buyTo.parent == buy and #buyTo.data.options() > 1,
  "settings: a choice is a dropdown, under the option it needs")
local buyWas = feed.db.items
feed.db.items = false
check(not buyTo.modify(), "settings: greyed out while the option it needs is off")
feed.db.items = true
check(buyTo.modify(), "settings: usable again with it on")
feed.db.items = buyWas
local ammo = GB.modules.ExtrasAmmoCount
check(ammo.defaults.enabled == false and GB.modules.ExtrasPetFood.defaults.enabled == true
  and GB.modules.ExtrasFiveSecondRule.defaults.enabled == true and GB.modules.GearboxManaCost.defaults.enabled == true
  and GB.modules.ExtrasLootLog.defaults.enabled == true,
  "settings: class modules that idle for other classes (Pet Food, Five Second Rule, Mana Cost) on by default; Ammo Count off")
local bagInit = Pages.inits[GB.modules.ExtrasLootLog].bagWarn
check(bagInit and bagInit.data.options.format(0) == ns.L.SLIDER_OFF and bagInit.data.options.format(4) == "4",
  "settings: a slider where 0 turns it off says Off at 0")
local fake = { options = { { key = "a", advanced = true }, { key = "b", requires = "a" } } }
check(ns.Test.Settings.IsAdvancedOption(fake, fake.options[2]), "settings: an option under an advanced one counts as advanced")
local pullInit = Pages.inits[GB.modules.ExtrasPerformance].every
Pages.advanced.SetValue(false)
check(pullInit and not pullInit:IsShown(), "settings: advanced options hidden")
Pages.advanced.SetValue(true)
check(ForeverGearboxDB.advanced == true and pullInit:IsShown(), "settings: Show Advanced Options shows them, and is saved")
Pages.advanced.SetValue(false)
check(ForeverGearboxDB.advanced == nil, "settings: and cleared again")
local trinkets = GB.modules.GearboxTrinkets
local dawnWas = trinkets.db.dawn
trinkets.db.dawn = "off"
check(not Pages.inits[trinkets].dawnSlot:IsShown(), "settings: an option whose shown() says no is hidden")
trinkets.db.dawn = dawnWas
local ql = GB.modules.QuestLevelWatch
check(find(Pages.pages.character, "button", function(e) return e.data.click ~= nil end), "settings: a module's actions are buttons")
local drawers = GB.modules.ExtrasDrawers
local tipText = Pages.inits[drawers].enabled.data.tooltip()
check(not Model.ModuleOn(drawers) or tipText:find(ns.L.DRAWERS_HOWTO, 1, true), "settings: a module's notice in its Enable tooltip while it's on")

-- Other Addons: the last page, the addons Gearbox works with (Core/Settings/OtherAddons.lua).
local Other = ns.OtherAddons
local order = {}
for _, e in ipairs(Other.List()) do order[#order + 1] = e.addon end
check(table.concat(order, ",") == "Auctionator,QuestieDB,Syndicator", "other addons: the helpers, and nothing in the way")
local saveExists = C_AddOns.DoesAddOnExist
C_AddOns.DoesAddOnExist = function(name) return name == "KeepOrToss" end
check(Other.State("KeepOrToss") == "off" and Other.State("Baganator") == "missing"
  and Other.State("Auctionator") == (ns.AddonLoaded("Auctionator") and "loaded" or "missing"),
  "other addons: installed, installed but off, or not installed")
for _, e in ipairs(Other.List()) do
  check(e.name and e.text and ns.L.OTHER_TITLE, "other addons: " .. e.addon .. " has a name and words")
end
C_AddOns.DoesAddOnExist = function(name) return name == "Syndicator" end
Pages.other.Refresh()
local syn = Pages.other.addons[3]
check(#Pages.other.addons == 3 and syn.addon == "Syndicator" and syn.state._text == ns.L.OTHER_OFF and syn.text._text == ns.L.OTHER_SYNDICATOR,
  "other addons: on Gearbox's first page, each with its state and what it adds")
C_AddOns.DoesAddOnExist = saveExists
-- An installed addon a module waits for: listed only then, with the module's own words; the
-- module's page says "another addon" and names none.
LOADED.Crafteer = true
local skill = GB.modules.ExtrasSkillUp
local crafteer
for _, e in ipairs(Other.List()) do if e.addon == "Crafteer" then crafteer = e end end
check(crafteer and crafteer.lines[1] and crafteer.lines[1].module == skill and crafteer.lines[1].left
  and crafteer.lines[1].text == ns.L.OTHER_LINE_LEFT, "other addons: an addon sharing a job, left to it")
-- Who does it is the module's choice: a checkbox listed while it applies.
local leave, notes = nil, 0
for _, row in ipairs(Model.Rows(skill)) do
  if row.leave == "Crafteer" then leave = row end
  if row.kind == "notice" and Model.RowShown(skill, row) then notes = notes + 1 end
end
check(leave and leave.kind == "checkbox" and Model.RowShown(skill, leave) and leave.option.name == ns.L.LEAVE_TO:format("Crafteer")
  and Model.Get(skill, leave) == true and notes == 0, "settings: Leave This to Crafteer, checked, instead of a notice")
Pages.other.Refresh()
local last = Pages.other.addons[4]
check(last and last:IsShown() and last.addon == "Crafteer" and last.state._text == ns.L.OTHER_WAITING, "other addons: shown on the first page as doing it for Gearbox")
check(Model.Set(skill, leave, false) and not ns.LeftTo(skill, "Crafteer"), "settings: unchecked, the job is Gearbox's")
runTimers()
check(skill.enabled and ns.SkillUp.Running(), "choice: Profession Leveling runs beside Crafteer once the player says so")
Pages.other.Refresh()
check(Pages.other.addons[4].state._text == ns.L.OTHER_BOTH, "other addons: then both do it")
Model.Set(skill, leave, true); runTimers()
check(not ns.SkillUp.Running() and ForeverGearboxDB.leaveTo["ExtrasSkillUp@Crafteer"] == nil, "choice: checked again, it waits, and nothing is saved")
LOADED.Crafteer = nil
check(not Model.RowShown(skill, leave), "settings: the choice goes once Crafteer isn't loaded")
_G.disable(skill); _G.enable(skill)
Pages.other.Refresh()
check(not Pages.other.addons[4]:IsShown(), "other addons: gone again once it isn't loaded")

-- /fgb opens Options at Gearbox; a module's page scrolled to it; nothing in combat.
check(realOpenSettings() == true and SETTINGS.opened[1] == root:GetID(), "settings: /fgb opens Gearbox's page")
check(realOpenSettings("ExtrasPerformance") == true and SETTINGS.opened[1] == page:GetID()
  and SETTINGS.opened[2] == stock.title, "settings: opens at a module's page, at the module")
SETTINGS.opened = nil
COMBAT = true; check(realOpenSettings() == false and SETTINGS.opened == nil
  and UIErrorsFrame.errors[#UIErrorsFrame.errors] == ns.L.SETTINGS_NOT_IN_COMBAT, "settings: not opened in combat, and it says why"); COMBAT = false

-- A module made for these checks (Host takes one after login, but starts it only through SetEnabled).
started = 0
gb = GB.NewModule("GearboxHostTest", "test", { enabled = false, size = 3, word = "a" })
gb.OnEnable = function() started = started + 1 end
check(not pcall(function() gb.db.nope = 1 end) and not pcall(function() gb.db.size = "big" end),
  "host: a setting must be one of the defaults, with the default's type")
gb.db.size = 5; check(gb.db.size == 5 and ns.Test.Host.SavedValue(gb, "size") == 5, "host: a setting is saved")
gb.db.size = nil; check(gb.db.size == 3, "host: cleared, it reads its default")

ns.SetEnabled(gb, true)
check(gb.enabled and started == 1 and ForeverGearboxDB.modules.GearboxHostTest.enabled == true, "host: turned on, it starts and is saved")
ns.SetEnabled(gb, false)
check(not gb.enabled and ForeverGearboxDB.modules.GearboxHostTest.enabled == nil, "host: turned off again, the default is saved as nothing")


-- A hook added from OnEnable with a new function each time runs once, the latest function.
do
  local target = { Fn = function() end }
  local m = ns.Register("TestHookTwice", "test", {})
  local runs, last = 0, nil
  m.OnEnable = function(self)
    local mine = {}
    self:Hook(target, "Fn", function() runs = runs + 1; last = mine end)
    m.latest = mine
  end
  for _ = 1, 3 do _G.enable(m); disable(m) end
  _G.enable(m)
  target.Fn()
  check(runs == 1 and last == m.latest, "host: a hook added on every enable runs once, the latest function")
  disable(m); runs = 0; target.Fn()
  check(runs == 0, "host: and not while the module is off")
end

-- Layout: each module's file is in the folder of its settings page (Modules/<Category>/), and so is
-- each file that only adds to a module (it registers none).
do
  local COMPANIONS = {
    BuffReminderButtons = "ExtrasBuffReminder", DrawerEditor = "ExtrasDrawers",
    LootFeedRows = "ExtrasLootLog", LootHistory = "ExtrasLootLog", StockpileWindow = "ExtrasStockpile",
    LevelingAuction = "ExtrasSkillUp", LevelingJob = "ExtrasSkillUp", LevelingPanel = "ExtrasSkillUp",
    LevelingPlan = "ExtrasSkillUp", LevelingPrices = "ExtrasSkillUp", LevelingRecipes = "ExtrasSkillUp",
    LevelingRows = "ExtrasSkillUp", LevelingText = "ExtrasSkillUp", LevelingTrip = "ExtrasSkillUp",
  }
  local wrong = {}
  for line in io.lines(HOME .. "ForeverGearbox.toc") do
    local folder, base = line:match("^Modules\\(%w+)\\(%w+)%.lua%s*$")
    if folder then
      local path = HOME .. line:gsub("\\", "/"):gsub("%s+$", "")
      local src = io.open(path):read("*a")
      local name = src:match('ns%.Register%("(%w+)"') or COMPANIONS[base]
      local m = name and GB.modules[name]
      if not m then
        wrong[#wrong + 1] = base .. " registers nothing and is no known companion"
      elseif (m.category or ""):lower() ~= folder:lower() then
        wrong[#wrong + 1] = base .. " (" .. name .. ") in " .. folder
      end
    end
  end
  check(#wrong == 0, "layout: every module file is in its category's folder" .. (#wrong > 0 and (" (not: " .. table.concat(wrong, ", ") .. ")") or ""))
end

-- An addon a module waits for loads first: it is in the .toc's OptionalDeps.
do
  local deps, missing = {}, {}
  for line in io.lines(HOME .. "ForeverGearbox.toc") do
    local list = line:match("^## OptionalDeps:%s*(.-)%s*$")
    if list then for name in list:gmatch("[^,%s]+") do deps[name] = true end end
  end
  for _, m in ipairs(ns.Modules()) do
    for _, notice in ipairs(type(m.notice) == "table" and m.notice or {}) do
      if type(notice) == "table" and notice.addon and notice.waits and not deps[notice.addon] then
        missing[#missing + 1] = notice.addon .. " (" .. m.name .. ")"
      end
    end
  end
  check(#missing == 0, "toc: every addon a module waits for is in OptionalDeps"
    .. (#missing > 0 and (" (not: " .. table.concat(missing, ", ") .. ")") or ""))
end

-- Kit timers are made while a file loads: turning a module off and on again makes no new ones.
do
  local grew = {}
  for _, m in ipairs(ns.Modules()) do
    local was = m.enabled
    if was then
      local before = #(m._timers or {})
      _G.disable(m); _G.enable(m); _G.disable(m); _G.enable(m)
      if #(m._timers or {}) ~= before then grew[#grew + 1] = m.name end
    end
  end
  runTimers()
  check(#grew == 0, "host: no module makes Kit timers in OnEnable" .. (#grew > 0 and (" (" .. table.concat(grew, ", ") .. ")") or ""))
end
