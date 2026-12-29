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
-- Show Advanced Options: one per feature that has advanced options, under its other options.
do
  local pf, feedM = GB.modules.ExtrasPerformance, GB.modules.ExtrasLootLog
  local box, feedBox = Pages.advanced[pf], Pages.advanced[feedM]
  local lines = Pages.inits[feedM].lines
  local pfWas, feedWas = pf.db.enabled, feedM.db.enabled
  pf.db.enabled, feedM.db.enabled = true, true
  box.data.setting.SetValue(false); feedBox.data.setting.SetValue(false)
  check(not pullInit:IsShown() and not lines:IsShown(), "settings: advanced options hidden")
  box.data.setting.SetValue(true)
  check(ForeverGearboxDB.advanced.ExtrasPerformance == true and pullInit:IsShown(), "settings: a feature's Show Advanced Options shows them, and is saved")
  check(not lines:IsShown() and feedBox.data.setting.GetValue() == false, "settings: and leaves other features alone")
  box.data.setting.SetValue(false)
  check(ForeverGearboxDB.advanced.ExtrasPerformance == nil and not pullInit:IsShown(), "settings: and cleared again")
  local at = {}
  for i, e in ipairs(Pages.pages.interface.elements) do at[e] = i end
  check(box.parent == Pages.inits[pf].enabled and at[box] > at[pullInit] and at[box] < at[Pages.resets[pf]],
    "settings: it stands under the feature's options, before Reset")
  local shown = box:IsShown(); pf.db.enabled = false
  check(shown and not box:IsShown(), "settings: gone while the feature is off")
  pf.db.enabled, feedM.db.enabled = pfWas, feedWas
  local count, right = 0, true
  for _, g in ipairs(Model.Groups()) do for _, m in ipairs(g.modules) do
    if Pages.advanced[m] then count = count + 1 end
    right = right and (Pages.advanced[m] ~= nil) == Model.AnyAdvanced(m)
  end end
  check(right and count == 9, "settings: only the features with advanced options have one (" .. count .. ")")
  -- The one switch there was before: on, every feature with advanced options keeps showing them.
  local was = ForeverGearboxDB.advanced
  ForeverGearboxDB.advanced = true
  check(Model.ShowAdvanced(pf) and Model.ShowAdvanced(feedM) and ForeverGearboxDB.advanced.GearboxTrinkets == nil, "settings: the old switch for all, on, is kept for each feature")
  ForeverGearboxDB.advanced = nil
  check(not Model.ShowAdvanced(pf), "settings: and off stays off")
  ForeverGearboxDB.advanced = was
end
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

-- Search: the header and Enable are found by the module's title and its options' names.
do
  local function has(init, word)
    for _, t in ipairs(init.tags or {}) do if t:find(word:upper(), 1, true) then return true end end
    return false
  end
  check(has(header, stock.title) and has(enable, stock.title) and has(header, fps.data.setting.name) and has(enable, warn.data.setting.name),
    "settings: a search for a module, or one of its options, finds its header and Enable")
end

-- Off: only the header, the description and Enable are left; a button and a color row go too.
do
  local tp = GB.modules.ExtrasThreatPlates
  local why = find(Pages.pages.combat, "button", function(e) return e.data.name == ns.L.THREATPLATES_WHY_NAME end)
  local color = find(Pages.pages.combat, "color", function() return true end)
  local tpWas, advWas = tp.db.enabled, Model.ShowAdvanced(tp)
  Model.SetShowAdvanced(tp, true); local pfM = GB.modules.ExtrasPerformance; local pfAdv = Model.ShowAdvanced(pfM); Model.SetShowAdvanced(pfM, true)
  tp.db.enabled, stock.db.enabled = true, true
  local on = fps:IsShown() and why:IsShown() and color:IsShown()
  tp.db.enabled, stock.db.enabled = false, false
  check(on and not fps:IsShown() and not why:IsShown() and not color:IsShown() and enable:IsShown(),
    "settings: a module's options, buttons and colors are listed only while it is on")
  tp.db.enabled, stock.db.enabled = tpWas, true
  -- Turned off in combat, the page is read again once that is done.
  local setting = enable.data.setting
  local before = setting.notified or 0
  COMBAT = true; setting.SetValue(false); COMBAT = false
  check((setting.notified or 0) == before, "settings: nothing to read again while the change waits")
  gameEvent("PLAYER_REGEN_ENABLED")
  check((setting.notified or 0) > before and not fps:IsShown(), "settings: a change made after combat shows on the page")
  setting.SetValue(true)
  -- Changed and changed back in one fight. As Blizzard's SettingMixin:ApplyValue: a value equal to the
  -- one the setting reads never reaches the setter.
  local function click(s, value) if s.GetValue() ~= value then s.SetValue(value) end end
  COMBAT = true; click(setting, false)
  check(setting.GetValue() == false and stock.db.enabled, "settings: in combat a setting reads as set, the change waits")
  click(setting, true); COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
  check(setting.GetValue() == true and stock.db.enabled and stock.enabled, "settings: turned off and on again in one fight stays on")
  COMBAT = true; click(setting, false); click(setting, true); click(setting, false); COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
  check(setting.GetValue() == false and not stock.enabled, "settings: the last choice of a fight counts")
  click(setting, true)
  local tint = color.data.setting; local tintWas = tint.GetValue()
  COMBAT = true; click(tint, "FF123456"); click(tint, tintWas); COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
  check(tint.GetValue() == tintWas, "settings: a color changed back in one fight stays as it was")
  Model.SetShowAdvanced(tp, advWas); Model.SetShowAdvanced(pfM, pfAdv)
end

-- Sections: subheadings in a module with many options, its other rows first; none in a short one.
do
  local rows, order, sectionOf, mixed = Model.Rows(feed), {}, nil, false
  for _, row in ipairs(rows) do
    if row.kind == "section" then order[#order + 1] = row.text; sectionOf = row.text
    elseif row.option and row.option.section ~= sectionOf then mixed = true end
  end
  check(table.concat(order, "|") == ns.L.LOOTFEED_SECTION_SHOW .. "|" .. ns.L.LOOTFEED_SECTION_LOOK and not mixed,
    "settings: Loot Feed's options under two subheadings")
  local ammoOrder = {}
  for _, row in ipairs(Model.Rows(ammo)) do
    ammoOrder[#ammoOrder + 1] = row.kind == "section" and "#" or row.option and not row.leave and row.option.key or nil
  end
  check(table.concat(ammoOrder, " ") == "size colors showSpace # warnAt sound soundKey soundWhen # buy buyTo buyAmount chat",
    "settings: options of one section stand together, those without one first")
  local short = true
  for _, row in ipairs(Model.Rows(GB.modules.ExtrasCastBar)) do short = short and row.kind ~= "section" end
  check(short, "settings: no subheadings in a short module")
  local sub = find(Pages.pages.items, "element", function(e) return e.data.text == ns.L.LOOTFEED_SECTION_SHOW end)
  local feedWas = feed.db.enabled
  feed.db.enabled = true; local shown = sub:IsShown()
  feed.db.enabled = false
  check(shown and not sub:IsShown(), "settings: a subheading goes with its options")
  feed.db.enabled = feedWas
end

-- Reset and Undo, a module's last row.
do
  local tp = GB.modules.ExtrasThreatPlates
  local reset, back = Pages.resets[stock], Pages.undos[stock]
  local saved = {}
  for _, row in ipairs(Model.Rows(stock)) do if row.option then saved[row.option.key] = stock.db[row.option.key]; stock.db[row.option.key] = nil end end
  stock.db.x = 123
  check(not reset:IsShown() and not back:IsShown(), "settings: no Reset while every option is at its default")
  Model.Set(stock, { kind = "checkbox", option = { key = "fps" } }, not stock.defaults.fps)
  check(reset:IsShown() and not back:IsShown(), "settings: Reset once an option was changed")
  local told, changed = fps.data.setting.notified or 0, nil
  local onChange = stock.OnOptionChanged
  stock.OnOptionChanged = function(_, key, value) changed = key .. tostring(value) end
  reset.data.click()
  check(stock.db.fps == stock.defaults.fps and ns.Test.Host.SavedValue(stock, "fps") == nil and changed == "fps" .. tostring(stock.defaults.fps)
    and stock.db.x == 123 and stock.db.enabled, "settings: Reset clears the options and tells the module; its place and on/off stay")
  check((fps.data.setting.notified or 0) > told and not reset:IsShown() and back:IsShown(), "settings: the page shows it, with Undo in Reset's place")
  back.data.click()
  check(stock.db.fps == not stock.defaults.fps and not back:IsShown() and reset:IsShown(), "settings: Undo brings the options back")
  stock.OnOptionChanged = onChange
  reset.data.click()
  warn.data.setting.SetValue(warn.data.options.min)
  check(not back:IsShown(), "settings: no Undo once an option changed after the reset")
  stock.db.x = nil
  for _, row in ipairs(Model.Rows(stock)) do if row.option then stock.db[row.option.key] = saved[row.option.key] end end
  -- Colors: back to the default palette's, and back again.
  local colors, palette = tp.db.colors, tp.db.palette
  tp.db.colors = {}; tp.db.palette = "traffic"
  local row = tp.colorRows[1]
  local last, first = Pages.colors[tp], true
  for _, setting in pairs(Pages.settings) do if setting.order and not tContains(last, setting) then first = false end end
  for _, setting in ipairs(last) do first = first and setting.order == 1 end
  check(#last > 0 and first, "settings page: Defaults sets the colors after the options")
  Model.SetColor(tp, row, "123456")
  Model.Reset(tp)
  check(tp.db.palette == "blue" and row.get() == row.default and not Model.Changed(tp), "settings: Reset puts colors back too")
  Model.Undo(tp)
  check(tp.db.palette == "traffic" and row.get() == "123456", "settings: and Undo brings them back")
  tp.db.colors = colors; tp.db.palette = palette
  local none = true
  for m in pairs(Pages.resets) do none = none and (#(m.options or {}) > 0 or m.colorRows ~= nil) end
  check(none and Pages.resets[GB.modules.ExtrasPetFood] == nil, "settings: no Reset in a module without options")
end

-- New: marked until seen, and not on a first install.
do
  local db = ns.DB()
  local since, seen, welcomed = db.newSince, db.newSeen, db.welcomed
  local function module(name, added, optionAdded)
    return { name = name, added = added, options = { { key = "a" }, { key = "b", added = optionAdded } } }
  end
  db.newSince, db.newSeen, db.welcomed = nil, nil, true
  local a = module("TestNewA", nil, "0.5.0")
  check(Model.NewMark(a) == "options" and Model.NewMark(a, a.options[2]) == "option" and Model.NewMark(a, a.options[1]) == nil
    and db.newSince == "0.4.0", "new: an option added since the player's version is marked, and its module")
  local b = module("TestNewB", "0.10.0", "0.10.0")
  check(Model.NewMark(b) == "module" and Model.NewMark(b, b.options[2]) == nil, "new: a new module has one mark, not one per option")
  Model.MarkSeen(a)
  check(db.newSeen.TestNewA == "0.5.0" and Model.NewMark(a) == "options", "new: seen is saved; the mark stays for the session")
  local c = module("TestNewC", nil, "0.5.0"); db.newSeen.TestNewC = "0.5.0"
  local d = module("TestNewD", nil, "0.6.0"); db.newSeen.TestNewD = "0.5.0"
  check(Model.NewMark(c) == nil and Model.NewMark(d) == "options", "new: gone at the next login, until something newer comes")
  db.newSince, db.newSeen, db.welcomed = nil, nil, nil
  local e = module("TestNewE", nil, "0.5.0")
  check(Model.NewMark(e) == nil and db.newSince == "0.5.0", "new: nothing is marked on a first install")
  db.newSince, db.newSeen, db.welcomed = since, seen, welcomed
  -- The description coming into view is what counts as seen.
  local calls, real = 0, Model.MarkSeen
  Model.MarkSeen = function(m) if m == stock then calls = calls + 1 end end
  local frame = { Text = { SetText = function() end, SetFontObject = function(self, f) self.font = f end } }
  ForeverGearboxSettingsTextMixin.Init(frame, Pages.descriptions[stock])
  Model.MarkSeen = real
  check(calls == 1 and frame.Text.font == "GameFontHighlightSmall", "new: a module is seen once its description is drawn")
  check(Pages.about.intro._text:find(ns.L.SETTINGS_SHARED, 1, true), "settings: the first page says what all characters share")
end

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
    BuffReminderButtons = "ExtrasBuffReminder", BuffReminderOwn = "ExtrasBuffReminder", DrawerEditor = "ExtrasDrawers", DrawerPresets = "ExtrasDrawers",
    LootFeedRows = "ExtrasLootLog", LootHistory = "ExtrasLootLog", StockpileWindow = "ExtrasStockpile",
    TrinketsBar = "GearboxTrinkets",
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
