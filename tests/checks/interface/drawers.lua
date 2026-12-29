-- Drawer Macros: macros converted, the secure open snippet, combat, layout, turning it off.

-- Values the checks below keep between steps (locals, so other check files never see them).
local L = ns.L
local D, F, box1, box2, dr, editorSlots, edits, h1, made, n2, root, run, shown

dr = GB.modules.ExtrasDrawers
check(dr and dr.category == "interface" and not option(dr, "perRow") and option(dr, "hideUnusable") and #dr.notice == 2, "drawers module registered with options and notices")
runTimers()
check(MACROS[121][3]:find("/click FGBDrawer1$") and not MACROS[121][3]:find("PLMR"), "Aspects now clicks FGBDrawer1: " .. MACROS[121][3]:gsub("\n", " | "))
check(MACROS[126][3]:find("/click FGBDrawer5$"), "Traps & CC clicks FGBDrawer5")
check(MACROS[123][3] == "#showtooltip\n/cast Feed Pet", "plain macro untouched")
h1 = _G.FGBDrawer1
check(h1 and h1._attr._onclick, "handler 1 has its open snippet")
box1 = h1._refs.box
shown = 0; for _, b in ipairs(box1.buttons) do if b._shown ~= false and b._attr and b._attr.type then shown = shown + 1 end end
check(shown == 4, "Aspects drawer has 4 buttons (" .. shown .. ")")
check(#box1.buttons == 4, "only the buttons a drawer needs are made (" .. #box1.buttons .. ")")
check(box1.buttons[1]._attr.type == "spell" and box1.buttons[1]._attr.spell == "Aspect of the Hawk", "spell button casts by name (highest rank)")
check(box1.buttons[1]._attr.useOnKeyDown == false, "a drawer button acts on the release even with cast on key down on")
box2 = _G.FGBDrawer2._refs.box
check(box2.buttons[1]._attr.type == "macro" and box2.buttons[1]._attr.macro == "Mana - F++", "macro entry runs Mana - F++")
-- Health - F++ doesn't exist and item 211527 isn't in bags: hidden; 6948 neither.
BAGS[6948] = 1; MACROS[2] = { "Health - F++", 1, "/use Healing Potion" }
edits = EDITS; fire("BAG_UPDATE_DELAYED"); fire("UPDATE_MACROS"); runTimers()
n2 = 0; for _, b in ipairs(box2.buttons) do if b._attr and b._attr.type then n2 = n2 + 1 end end
check(n2 == 3, "Consume drawer: 2 macros + hearthstone once they exist (" .. n2 .. ")")
check(EDITS == edits, "no macro edits when nothing changed")
made = 0; for n = 1, 5 do made = made + #_G["FGBDrawer" .. n]._refs.box.buttons end
check(made > 0 and WRAPS == made, "every drawer button wrapped for close-after-click (" .. WRAPS .. "/" .. made .. ")")
check(box1.buttons[1]._pre:find("closeAfterClick"), "close snippet reads the option")
-- Run the open snippet as the restricted environment would.
root = h1._refs.root
function run(snippet, self, owner) local f = assert(loadstring("local self, owner = ...\n" .. snippet)); return f(self, owner) end
run(h1._attr._onclick, h1)
check(root._shown and box1._shown and box1._point[3] == "BOTTOMLEFT" and box1._point[4] == 500 and box1._point[5] == 208, "opens at the mouse (500, 208)")
run(_G.FGBDrawer3._attr._onclick, _G.FGBDrawer3)
check(not box1._shown and _G.FGBDrawer3._refs.box._shown, "opening another drawer closes the first")
run(_G.FGBDrawer3._attr._onclick, _G.FGBDrawer3)
check(not root._shown, "same macro again closes it")
check(root._attr.closeAfterClick == true and select(2, run(box1.buttons[1]._pre, box1.buttons[1], root)) == true, "close after click on")
dr.db.closeAfterClick = false; dr.OnOptionChanged(dr, "closeAfterClick")
check(select(2, run(box1.buttons[1]._pre, box1.buttons[1], root)) == nil, "close after click off")
-- Combat: macro edits are queued and applied once combat ends.
COMBAT = true; MACROS[127] = { "New", 1, "#drawer\n#/cast spell:1494" }; fire("UPDATE_MACROS"); runTimers()
check(not MACROS[127][3]:find("/click"), "no edit in combat")
COMBAT = false; gameEvent("PLAYER_REGEN_ENABLED")
check(MACROS[127][3]:find("/click FGBDrawer6$"), "new #drawer macro set up after combat")
-- Bag changes: rebuilt only when an item of a drawer came or ran out.
do
  local builds, count = 0, GetNumMacros
  GetNumMacros = function() builds = builds + 1; return count() end
  BAGS[4306] = 5; fire("BAG_UPDATE_DELAYED"); runTimers()
  check(builds == 0, "drawers: an item no drawer has rebuilds nothing")
  BAGS[6948] = nil; fire("BAG_UPDATE_DELAYED"); runTimers()
  n2 = 0; for _, b in ipairs(box2.buttons) do if b._attr and b._attr.type then n2 = n2 + 1 end end
  check(builds > 0 and n2 == 2, "drawers: a drawer's item gone, its button goes (" .. n2 .. ")")
  BAGS[6948] = 1; fire("BAG_UPDATE_DELAYED"); runTimers()
  n2 = 0; for _, b in ipairs(box2.buttons) do if b._attr and b._attr.type then n2 = n2 + 1 end end
  check(n2 == 3, "drawers: and back with it")
  GetNumMacros, BAGS[4306] = count, nil
end
-- Cooldowns and usability: listened for only while a drawer is open.
do
  local watcher = find(function(f) return f._parent == root and f._scripts.OnEvent and f._scripts.OnHide end)
  local on = {}
  watcher.RegisterEvent = function(_, e) on[e] = true end
  watcher.UnregisterAllEvents = function() on = {} end
  local reads, known = 0, C_Spell.IsSpellUsable
  C_Spell.IsSpellUsable = function(id) reads = reads + 1; return known(id) end
  run(h1._attr._onclick, h1); watcher._scripts.OnShow(watcher)
  check(on.SPELL_UPDATE_USABLE and on.SPELL_UPDATE_COOLDOWN and on.BAG_UPDATE_COOLDOWN, "drawers: an open drawer follows cooldowns and usability")
  reads = 0; watcher._scripts.OnEvent(watcher, "SPELL_UPDATE_USABLE")
  check(reads == 4, "drawers: and redraws its buttons on a change (" .. reads .. ")")
  run(h1._attr._onclick, h1); watcher._scripts.OnHide(watcher)
  check(not root._shown and next(on) == nil, "drawers: closed, it listens for none of them")
  C_Spell.IsSpellUsable = known
end
-- One line of action-bar-sized buttons on the action bars' frame art: the four Aspects side by side.
F = ns.Flyout
check(box1._w == F.LEFT + 4 * F.BUTTON + 3 * F.GAP + F.RIGHT and box1._h == F.TOP + F.BUTTON + F.BOTTOM,
  "Aspects in one line (" .. tostring(box1._w) .. "x" .. tostring(box1._h) .. ")")
check(box1.background and box1.background.art and box1.background.dividers,
  "drawer box drawn on the action bars' frame art (hidden where the client lacks it)")
-- With the art: the frame atlas, and a divider in each of the three gaps, centred on it.
local noAtlas = C_Texture
C_Texture = { GetAtlasInfo = function() return {} end }
local strip = F.Strip(CreateFrame("Frame")); F.SetDirection(strip, "RIGHT", F.BUTTON); F.SetCount(strip, 4)
local d1 = strip.dividers[1]
check(strip.art._atlas == "UI-HUD-ActionBar-Frame" and #strip.dividers == 3 and d1.a._atlas == "UI-HUD-ActionBar-Frame-Divider-ThreeSlice-EdgeTop"
  and d1.a._point[4] == F.LEFT + F.BUTTON + F.GAP / 2, "the frame art and the bar's dividers between buttons")
C_Texture = { GetAtlasInfo = function(name) if name:find("%-c60$") then return {} end end }
F.SetCount(strip, 2)
check(d1.a._atlas == "UI-HUD-ActionBar-Frame-Divider-ThreeSlice-EdgeTop-c60" and d1.a._shown and not strip.dividers[2].a._shown,
  "Forever's -c60 art where the plain name is missing; unused dividers hidden")
C_Texture = noAtlas
check(box1.buttons[1]._template == F.TEMPLATE and box1.buttons[1]._w == F.BUTTON, "drawer buttons are action-bar-sized")
-- The editor under the macro window.
D = ns.Drawers
MacroFrame = mock("MacroFrame"); MacroFrame._shown = true
MacroFrameText = mock("MacroFrameText"); MacroFrameText._shown = true
-- The selected macro is 130 (character macros start after 120); the window shows a saved macro's
-- new text by itself (UPDATE_MACROS), as Blizzard's does. SaveMacro must never be called.
MacroFrame.macroBase = 120; MacroFrame.GetSelectedIndex = function() return 10 end
MacroFrame.SaveMacro = function() error("editor called Blizzard's SaveMacro") end
SAVED = 0
do local edit = EditMacro
  function EditMacro(i, name, icon, body)
    local r = edit(i, name, icon, body)
    if i == 130 then SAVED = SAVED + 1; MacroFrameText._text = MACROS[130][3] end
    return r
  end
end
MACROS[130] = { "Editing", 1, "#drawer\n#/cast spell:13165\n/click FGBDrawer1" }
CLEARED = 0; function ClearCursor() CLEARED = CLEARED + 1 end
MacroFrameText:SetText("#drawer\n#/cast spell:13165\n/click FGBDrawer1")
fire("ADDON_LOADED", "Blizzard_MacroUI")
for _, f in ipairs(FRAMES) do if f._parent == MacroFrame then strip = f end end
editorSlots = {}; for _, f in ipairs(FRAMES) do if f._parent == strip and f._template == "ActionButtonTemplate" then editorSlots[#editorSlots + 1] = f end end
check(strip and strip._shown and #editorSlots == 16 and editorSlots[1]._shown and not editorSlots[2]._shown, "editor: a strip under a drawer macro, one button per line")
local cursor
function GetCursorInfo() if cursor then return unpack(cursor) end end
cursor = { "item", 6948 }; strip._scripts.OnReceiveDrag(strip)
check(MacroFrameText._text == "#drawer\n#/cast spell:13165\n#/use item:6948\n/click FGBDrawer1" and SAVED == 1 and CLEARED == 1,
  "editor: an item dropped on the strip is added at the end and saved: " .. MacroFrameText._text:gsub("\n", " | "))
ns.Test.DrawerEditor.Refresh()
cursor = { "spell", 5, "spell", 1494 }; editorSlots[1]._scripts.OnReceiveDrag(editorSlots[1])
check(MacroFrameText._text:find("^#drawer\n#/cast spell:1494\n#/cast spell:13165"), "editor: a spell dropped on a button goes in its place")
cursor = { "macro", 123 }; MACROS[123] = MACROS[123] or { "Feed", 1, "/cast Feed Pet" }
ns.Test.DrawerEditor.Refresh(); strip._scripts.OnReceiveDrag(strip)
check(MacroFrameText._text:find("#/macro " .. MACROS[123][1] .. "\n/click"), "editor: a macro adds #/macro and its name")
cursor = nil; ns.Test.DrawerEditor.Refresh()
editorSlots[2]._scripts.OnClick(editorSlots[2], "RightButton")
check(not MacroFrameText._text:find("13165"), "editor: right-click takes a button out")
ns.Test.DrawerEditor.Refresh()
editorSlots[1]._scripts.OnDragStart(editorSlots[1]); editorSlots[2]._mouse = true; editorSlots[1]._scripts.OnDragStop(editorSlots[1]); editorSlots[2]._mouse = false
check(MacroFrameText._text:find("^#drawer\n#/use item:6948\n#/cast spell:1494"), "editor: dragging a button moves it")
ns.Test.DrawerEditor.Refresh()
editorSlots[1]._scripts.OnDragStart(editorSlots[1]); editorSlots[1]._scripts.OnDragStop(editorSlots[1])
check(not MacroFrameText._text:find("6948"), "editor: dragging a button off takes it out")
local long = "#drawer\n#/cast spell:1494" .. string.rep("\n#/use Some Very Long Item Name Here", 6)
MacroFrameText:SetText(long); ns.Test.DrawerEditor.Refresh()
cursor = { "item", 6948 }; strip._scripts.OnReceiveDrag(strip); cursor = nil
check(MacroFrameText._text == long, "editor: nothing added past the 255 characters a macro holds")
MacroFrameText:SetText("#showtooltip\n/cast Feed Pet"); ns.Test.DrawerEditor.Refresh()
check(not strip._shown, "editor: hidden for a macro that isn't a drawer")
function GetCursorInfo() end
do -- a drawer open while it is built again: its buttons show what they now are
  runTimers()
  local body, button = MACROS[121][3], box1.buttons[1]
  root:Show(); box1:Show(); button:Show()
  button.icon:SetTexture("stale")
  fire("UPDATE_MACROS"); runTimers()
  check(MACROS[121][3] == body and button.icon._texture ~= "stale", "an open drawer is redrawn once it was built again (" .. tostring(button.icon._texture) .. ")")
  box1:Hide(); root:Hide()
end
-- Off: macros lose our click, so Plumber could take them back.
MacroFrameText:SetText("#drawer\n#/cast spell:13165"); ns.Test.DrawerEditor.Refresh()
local wasShown = strip._shown
disable(dr)
MacroFrameText._scripts.OnTextChanged(MacroFrameText); MacroFrameText._scripts.OnShow(MacroFrameText)
check(wasShown and not strip._shown, "editor: gone with Drawer Macros off, whatever the macro window does")
enable(dr)
do
  local strips = 0
  for _, f in ipairs(FRAMES) do if f._parent == MacroFrame then strips = strips + 1 end end
  check(strip._shown and strips == 1, "editor: back when it is on again, the same strip")
end
disable(dr)
check(not MACROS[121][3]:find("/click"), "turning off removes our /click lines")
check(not MACROS[127][3]:find("/click"), "turning off removes it from #drawer macros too")
-- Left to Plumber: Plumber reads only #plumber:drawer, so #drawer macros stay ours.
LOADED.Plumber = true
enable(dr); ns.SetLeftTo(dr, "Plumber", true); runTimers()
check(ns.LeftTo(dr, "Plumber") and not MACROS[121][3]:find("/click FGB") and MACROS[127][3]:find("/click FGBDrawer1$"),
  "left to Plumber: its #plumber:drawer macros lose our click; a #drawer macro still opens ours")
do -- Plumber's own click stays in what is left to it, and goes from what is ours
  local W = ns.Drawers.WithClick
  local body = "#plumber:drawer\n#/cast spell:1\n/click PLMR3\n/click FGBDrawer1"
  check(W(body, nil) == "#plumber:drawer\n#/cast spell:1\n/click PLMR3" and W(body, 2) == "#plumber:drawer\n#/cast spell:1\n/click FGBDrawer2",
    "left to Plumber: its own click line stays")
end
ns.SetLeftTo(dr, "Plumber", false); runTimers()
check(MACROS[121][3]:find("/click FGBDrawer"), "taken back from Plumber: its macros are ours again")
LOADED.Plumber = nil; ns.DB().leaveTo["ExtrasDrawers@Plumber"] = nil
-- Which way a flyout opens: up near the bottom, down near the top, sideways (toward the middle) between.
do
  local gw, gh = UIParent.GetWidth, UIParent.GetHeight
  UIParent.GetWidth = function() return 1200 end; UIParent.GetHeight = function() return 900 end
  local function at(x, y) local f = mock(); f.GetCenter = function() return x, y end; return f end
  check(F.DirectionFor(at(100, 100)) == "UP" and F.DirectionFor(at(100, 800)) == "DOWN"
    and F.DirectionFor(at(400, 450)) == "RIGHT" and F.DirectionFor(at(900, 450)) == "LEFT"
    and F.DirectionFor(at(nil, nil)) == "UP", "flyouts open up, down or sideways by where the opener sits")
  UIParent.GetWidth, UIParent.GetHeight = gw, gh
end
-- Our item tooltip lines come as one block after an empty line.
do
  local tip = mock(); local lines = { "Rune of the Guard Captain" }
  tip.NumLines = function() return #lines end
  tip.AddLine = function(_, t) lines[#lines + 1] = t end
  tip.AddDoubleLine = function(_, a) lines[#lines + 1] = a end
  ns.Kit.ItemTooltip.Start(tip)
  ns.Kit.ItemTooltip.AddInfo(tip, "Stockpile", "3/20")
  ns.Kit.ItemTooltip.AddInfo(tip, "Can make", "", "gold", "inline")
  check(#lines == 4 and lines[2] == " " and lines[3] == "Stockpile", "item tooltip: one empty line before our block, none between our lines")
end
-- The editor in combat: nothing saved, and it says why. After it, the same drag works.
do
  MACROS[130][3] = "#drawer\n#/cast spell:13165\n#/use item:6948"; MacroFrameText._text = MACROS[130][3]
  local saved, cursorWas = SAVED, GetCursorInfo
  GetCursorInfo = function() end
  ns.Test.DrawerEditor.Refresh()
  local function drag() editorSlots[1]._scripts.OnDragStart(editorSlots[1]); editorSlots[1]._scripts.OnDragStop(editorSlots[1]) end
  COMBAT = true; drag(); COMBAT = false
  check(SAVED == saved and UIErrorsFrame.errors[#UIErrorsFrame.errors] == ns.L.DRAWERS_EDITOR_IN_COMBAT, "editor: refuses in combat, in red error text")
  drag(); check(SAVED == saved + 1, "editor: out of combat the same drag is saved")
  GetCursorInfo = cursorWas
end
-- The ready-made drawers of each class.
do
  local P, Dr = ns.Test.DrawerPresets, ns.Drawers
  local macrosWas, knownWas, bagsWas, sideWas = MACROS, KNOWN, BAGS, UnitFactionGroup
  local count, classes, bad, names = 0, 0, {}, {}
  for class, list in pairs(P.Presets) do
    classes = classes + 1
    for _, preset in ipairs(list) do
      for _, side in ipairs({ "Alliance", "Horde" }) do
        UnitFactionGroup = function() return side end
        local lines = P.Contents(preset)
        local body = Dr.WithClick("#drawer\n#" .. table.concat(lines, "\n#"), 99)
        local seen = {}
        for _, line in ipairs(lines) do
          if seen[line] then bad[#bad + 1] = class .. " twice " .. line end
          seen[line] = true
        end
        if #lines == 0 or #lines > Dr.MAX_BUTTONS or #body > Dr.MAX_BODY then bad[#bad + 1] = class .. " " .. preset.name .. " " .. #body end
      end
      if #preset.name > 16 or names[class .. preset.name] then bad[#bad + 1] = "name " .. preset.name end
      names[class .. preset.name] = true
      count = count + 1
    end
  end
  check(classes == 9 and #bad == 0, "ready-made drawers: all nine classes, each fits a macro and its name (" .. count .. "; " .. table.concat(bad, ", ") .. ")")
  UnitFactionGroup = function() return "Alliance" end
  local ally = table.concat(P.Contents(P.Presets.MAGE[1]), " ")
  UnitFactionGroup = function() return "Horde" end
  local horde = table.concat(P.Contents(P.Presets.MAGE[1]), " ")
  check(ally:find("spell:3561") and not ally:find("spell:3567") and horde:find("spell:3567") and not horde:find("spell:3561")
    and ally:find("spell:1297659") and horde:find("spell:1297659"), "ready-made drawers: a Mage's portals are their side's")
  UnitFactionGroup = sideWas

  check(#dr.actions == 2 and dr.actions[1].name:find(L.DRAWERS_SET_ASPECTS) and dr.actions[2].name:find(L.DRAWERS_SET_TRAPS),
    "ready-made drawers: the page lists your class's only")
  local function total() local n = 0; for _ in pairs(MACROS) do n = n + 1 end; return n end
  local function refused() return UIErrorsFrame.errors[#UIErrorsFrame.errors] end
  MACROS = { [1] = { L.DRAWERS_SET_ASPECTS, 1, "#drawer\n#/cast spell:5118" }, [121] = { L.DRAWERS_SET_TRAPS, 1, "/cast Freezing Trap" } }
  KNOWN = {}
  enable(dr); runTimers()
  dr.actions[1].fn()
  check(total() == 2 and refused() == L.DRAWERS_SET_NO_SPELLS:format(L.DRAWERS_SET_ASPECTS), "ready-made drawers: none while you know nothing of it")
  KNOWN = { [5118] = true, [13163] = true }
  PICKED = nil; dr.actions[1].fn()
  local at = PICKED
  check(at == 122 and MACROS[at][1] == L.DRAWERS_SET_ASPECTS and MACROS[at][3]:find("^#drawer\n#/cast spell:13165\n") and MACROS[at][3]:find("/click FGBDrawer%d+$"),
    "ready-made drawers: a click makes a character macro that already works, on the cursor")
  local function shownSpells()
    local n, out = tonumber(MACROS[at][3]:match("FGBDrawer(%d+)$")), {}
    for _, b in ipairs(_G["FGBDrawer" .. n]._refs.box.buttons) do if b._attr.type then out[#out + 1] = b.action.id end end
    return table.concat(out, ",")
  end
  check(shownSpells() == "13163,5118", "ready-made drawers: only the spells you know (" .. shownSpells() .. ")")
  PICKED = nil; dr.actions[1].fn()
  check(PICKED == at and total() == 3, "ready-made drawers: a second click only picks it up")
  dr.actions[2].fn()
  check(total() == 3, "ready-made drawers: your own macro of that name is no drawer, and nothing is made without a spell")
  -- A spell learned later; and one whose rank 1 is gone from the spellbook for a higher rank.
  KNOWN[13159] = true; fire("SPELLS_CHANGED"); runTimers()
  check(shownSpells() == "13163,5118,13159", "ready-made drawers: a spell learned later shows up (" .. shownSpells() .. ")")
  local bookWas, nameWas = BOOK, SPELLNAMES[13165]
  SPELLNAMES[13165] = "Aspect of the Hawk"; BOOK = { { id = 14319, name = "Aspect of the Hawk", sub = "Rank 3" } }
  fire("SPELLS_CHANGED"); runTimers()
  check(shownSpells() == "13165,13163,5118,13159", "ready-made drawers: a higher rank counts as knowing the spell (" .. shownSpells() .. ")")
  -- What that button shows is the rank it casts, not the macro's rank 1. The two other modules that read
  -- ranks on these events are off meanwhile, so only the drawers ask.
  local others, subtextWas = {}, C_Spell.GetSpellSubtext
  for _, id in ipairs({ "GearboxSpellRanks", "ExtrasBuffReminder" }) do
    local m = GB.modules[id]
    if m.enabled then others[#others + 1] = m; disable(m) end
  end
  C_Spell.GetSpellSubtext = function() end
  local function hawk()
    local n = tonumber(MACROS[at][3]:match("FGBDrawer(%d+)$"))
    local box = _G["FGBDrawer" .. n]._refs.box
    for _, b in ipairs(box.buttons) do if b._attr.type and b.action.id == 13165 then return b, box end end
  end
  do
    local usableWas, cooldownWas, tipWas = C_Spell.IsSpellUsable, C_Spell.GetSpellCooldown, GameTooltip.SetSpellByID
    local tip, asked, cooled = nil, {}, {}
    GameTooltip.SetSpellByID = function(_, id) tip = id end
    C_Spell.IsSpellUsable = function(id) asked[id] = true; return usableWas(id) end
    C_Spell.GetSpellCooldown = function(id) cooled[id] = true; return cooldownWas(id) end
    local button, box = hawk()
    button._scripts.OnEnter(button)
    check(tip == 14319, "drawers: the tooltip is the highest rank's (" .. tostring(tip) .. ")")
    for _, b in ipairs(box.buttons) do b:Show() end
    box:Hide(); box:Show(); box._scripts.OnShow(box)
    check(asked[14319] and not asked[13165] and cooled[14319] and not cooled[13165], "drawers: mana and cooldown are the highest rank's")
    check(asked[5118], "drawers: a spell the spellbook doesn't list keeps its own ID")
    check(button._attr.spell == "Aspect of the Hawk", "drawers: and it still casts by name")
    -- A new rank learned: the same button follows.
    BOOK = { { id = 14319, name = "Aspect of the Hawk", sub = "Rank 3" }, { id = 14320, name = "Aspect of the Hawk", sub = "Rank 4" } }
    fire("SPELLS_CHANGED"); runTimers()
    button = hawk(); button._scripts.OnEnter(button)
    check(tip == 14320, "drawers: a new rank learned, the tooltip follows (" .. tostring(tip) .. ")")
    -- Rank text not loaded at first: asked for once, and right when it arrives.
    local cachedWas, loadWas, subWas = C_Spell.IsSpellDataCached, C_Spell.RequestLoadSpellData, C_Spell.GetSpellSubtext
    local requests, ready = 0, false
    C_Spell.IsSpellDataCached = function(id) return id ~= 14320 or ready end
    C_Spell.RequestLoadSpellData = function(id) if id == 14320 then requests = requests + 1 end end
    C_Spell.GetSpellSubtext = function(id) return id == 14320 and ready and "Rank 4" or "" end
    BOOK[2].sub = nil
    fire("SPELLS_CHANGED"); runTimers(); fire("SPELLS_CHANGED"); runTimers()
    local asks = requests
    ready = true; fire("SPELL_DATA_LOAD_RESULT", 14320, true); runTimers()
    button = hawk(); tip = nil; button._scripts.OnEnter(button)
    check(asks == 1 and requests == 1 and tip == 14320, "drawers: a rank not loaded yet is asked for, and shown once it is (" .. asks .. ", " .. tostring(tip) .. ")")
    C_Spell.IsSpellDataCached, C_Spell.RequestLoadSpellData, C_Spell.GetSpellSubtext = cachedWas, loadWas, subWas
    C_Spell.IsSpellUsable, C_Spell.GetSpellCooldown, GameTooltip.SetSpellByID = usableWas, cooldownWas, tipWas
  end
  -- An unknown spell is left out, without the client's fallbacks for old names (the stubs have no IsPlayerSpell).
  do
    KNOWN[13159] = nil
    fire("SPELLS_CHANGED"); runTimers()
    check(shownSpells() == "13165,13163,5118", "drawers: known spells are told without IsPlayerSpell (" .. shownSpells() .. ")")
    KNOWN[13159] = true
  end
  C_Spell.GetSpellSubtext = subtextWas
  BOOK, SPELLNAMES[13165] = bookWas, nameWas
  for _, m in ipairs(others) do enable(m) end
  -- Poisons are items: made only with one in the bags.
  BAGS = {}; P.Take(P.Presets.ROGUE[1])
  check(total() == 3 and refused() == L.DRAWERS_SET_NO_ITEMS:format(L.DRAWERS_SET_POISONS), "ready-made drawers: no poisons carried, no macro")
  BAGS[2892] = 4; P.Take(P.Presets.ROGUE[1])
  check(total() == 4 and MACROS[PICKED][3]:find("#/use item:2892"), "ready-made drawers: poisons, once you carry one")
  -- No room, in combat, module off: nothing made.
  local before = MACROS
  MACROS = {}; for i = 121, 150 do MACROS[i] = { "m" .. i, 1, "/dance" } end
  PICKED = nil; dr.actions[1].fn()
  check(total() == 30 and PICKED == nil and refused() == L.DRAWERS_SET_FULL, "ready-made drawers: says when there is no room")
  MACROS = {}
  COMBAT = true; dr.actions[1].fn(); COMBAT = false
  check(total() == 0 and PICKED == nil, "ready-made drawers: nothing in combat")
  MACROS = before
  disable(dr); dr.actions[1].fn()
  check(PICKED == nil and not MACROS[at][3]:find("/click"), "ready-made drawers: nothing while Drawer Macros is off")
  MACROS, KNOWN, BAGS = macrosWas, knownWas, bagsWas
  enable(dr); runTimers()
end
