-- Drawer Macros: macros converted, the secure open snippet, combat, layout, turning it off.

dr = GB.modules.ExtrasDrawers
check(dr and dr.category == "interface" and option(dr, "perRow") and option(dr, "hideUnusable") and #dr.notice == 2, "drawers module registered with options and notices")
runTimers()
check(MACROS[121][3]:find("/click FGBDrawer1$") and not MACROS[121][3]:find("PLMR"), "Aspects now clicks FGBDrawer1: " .. MACROS[121][3]:gsub("\n", " | "))
check(MACROS[126][3]:find("/click FGBDrawer5$"), "Traps & CC clicks FGBDrawer5")
check(MACROS[123][3] == "#showtooltip\n/cast Feed Pet", "plain macro untouched")
h1 = _G.FGBDrawer1
check(h1 and h1._attr._onclick, "handler 1 has its open snippet")
box1 = h1._refs.box
shown = 0; for _, b in ipairs(box1.buttons) do if b._shown ~= false and b._attr and b._attr.type then shown = shown + 1 end end
check(shown == 4, "Aspects drawer has 4 buttons (" .. shown .. ")")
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
check(WRAPS == 5 * 16, "every drawer button wrapped for close-after-click")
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
-- perRow = 2: the four Aspects buttons form a 2x2 grid.
dr.db.perRow = 2; dr.OnOptionChanged(dr, "perRow")
F = ns.Flyout; side = F.PADDING * 2 + 2 * F.BUTTON + F.GAP
check(box1._w == side and box1._h == side, "2 per row lays Aspects out 2x2 (" .. tostring(box1._w) .. "x" .. tostring(box1._h) .. ")")
check(box1.background and box1.background._template == "TooltipBackdropTemplate", "drawer box drawn on the tooltip backdrop")
check(box1.buttons[1]._template == F.TEMPLATE and box1.buttons[1]._w == F.BUTTON, "drawer buttons are full-size action buttons")
-- The editor under the macro window.
D = ns.Drawers
MacroFrame = mock("MacroFrame"); MacroFrame._shown = true
MacroFrameText = mock("MacroFrameText"); MacroFrameText._shown = true
SAVED = 0; MacroFrame.SaveMacro = function() SAVED = SAVED + 1 end
CLEARED = 0; function ClearCursor() CLEARED = CLEARED + 1 end
MacroFrameText:SetText("#drawer\n#/cast spell:13165\n/click FGBDrawer1")
D.CreateEditor()
for _, f in ipairs(FRAMES) do if f._parent == MacroFrame then strip = f end end
editorSlots = {}; for _, f in ipairs(FRAMES) do if f._parent == strip and f._template == "ActionButtonTemplate" then editorSlots[#editorSlots + 1] = f end end
check(strip and strip._shown and #editorSlots == 16 and editorSlots[1]._shown and not editorSlots[2]._shown, "editor: a strip under a drawer macro, one button per line")
local cursor
function GetCursorInfo() if cursor then return unpack(cursor) end end
cursor = { "item", 6948 }; strip._scripts.OnReceiveDrag(strip)
check(MacroFrameText._text == "#drawer\n#/cast spell:13165\n#/use item:6948\n/click FGBDrawer1" and SAVED == 1 and CLEARED == 1,
  "editor: an item dropped on the strip is added at the end and saved: " .. MacroFrameText._text:gsub("\n", " | "))
D.RefreshEditor()
cursor = { "spell", 5, "spell", 1494 }; editorSlots[1]._scripts.OnReceiveDrag(editorSlots[1])
check(MacroFrameText._text:find("^#drawer\n#/cast spell:1494\n#/cast spell:13165"), "editor: a spell dropped on a button goes in its place")
cursor = { "macro", 123 }; MACROS[123] = MACROS[123] or { "Feed", 1, "/cast Feed Pet" }
D.RefreshEditor(); strip._scripts.OnReceiveDrag(strip)
check(MacroFrameText._text:find("#/macro " .. MACROS[123][1] .. "\n/click"), "editor: a macro adds #/macro and its name")
cursor = nil; D.RefreshEditor()
editorSlots[2]._scripts.OnClick(editorSlots[2], "RightButton")
check(not MacroFrameText._text:find("13165"), "editor: right-click takes a button out")
D.RefreshEditor()
editorSlots[1]._scripts.OnDragStart(editorSlots[1]); editorSlots[2]._mouse = true; editorSlots[1]._scripts.OnDragStop(editorSlots[1]); editorSlots[2]._mouse = false
check(MacroFrameText._text:find("^#drawer\n#/use item:6948\n#/cast spell:1494"), "editor: dragging a button moves it")
D.RefreshEditor()
editorSlots[1]._scripts.OnDragStart(editorSlots[1]); editorSlots[1]._scripts.OnDragStop(editorSlots[1])
check(not MacroFrameText._text:find("6948"), "editor: dragging a button off takes it out")
local long = "#drawer\n#/cast spell:1494" .. string.rep("\n#/use Some Very Long Item Name Here", 6)
MacroFrameText:SetText(long); D.RefreshEditor()
cursor = { "item", 6948 }; strip._scripts.OnReceiveDrag(strip); cursor = nil
check(MacroFrameText._text == long, "editor: nothing added past the 255 characters a macro holds")
MacroFrameText:SetText("#showtooltip\n/cast Feed Pet"); D.RefreshEditor()
check(not strip._shown, "editor: hidden for a macro that isn't a drawer")
function GetCursorInfo() end
-- Off: macros lose our click, so Plumber could take them back.
disable(dr)
check(not MACROS[121][3]:find("/click"), "turning off removes our /click lines")
