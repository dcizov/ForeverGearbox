-- Pet Food.
local m = GB.modules.ExtrasPetFood
check(m and m.category == "character" and m.enabled and m.title, "pet food: registered, on its page, on and titled")

local overlay = find(function(f) return f._parent == PetFrameHappiness end)
check(overlay and overlay._scripts.OnClick, "pet food: click layer over the happiness icon")
overlay._scripts.OnClick(overlay)
local petbar = find(function(f) local b = rawget(f, "buttons"); return b and #b == 12 and b[1]._attr and b[1]._attr.type == "macro" end)
check(petbar and petbar._shown and petbar.buttons[1]._attr.macrotext == "/cast Feed Pet\n/use item:4540"
  and petbar.buttons[2]._attr.macrotext == "/cast Feed Pet\n/use item:117" and not petbar.buttons[3]._shown,
  "pet food: two foods, each once, cast Feed Pet then use the food")
check(petbar.buttons[1]._attr.useOnKeyDown == false, "a food button acts on the release even with cast on key down on")
check(petbar.buttons[1]._template == ns.Flyout.TEMPLATE and petbar.buttons[1]._w == 45 and petbar.opener, "pet food: action-bar-sized buttons, the open border round the happiness icon")
petbar._mouse = true; fire("GLOBAL_MOUSE_DOWN", "LeftButton"); check(petbar._shown, "pet food: a click on the row keeps it open")
petbar._mouse = false; overlay._mouse = false; fire("GLOBAL_MOUSE_DOWN", "LeftButton"); check(not petbar._shown, "pet food: a click elsewhere closes it")
overlay._scripts.OnClick(overlay)
overlay._scripts.OnClick(overlay); check(not petbar._shown, "pet food: click again closes")
COMBAT = true; overlay._scripts.OnClick(overlay); COMBAT = false
check(not petbar._shown and UIErrorsFrame.errors[#UIErrorsFrame.errors] == ns.L.PETFOOD_IN_COMBAT, "pet food: refuses in combat, in red error text")
