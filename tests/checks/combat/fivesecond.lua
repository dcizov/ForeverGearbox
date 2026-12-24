-- Five Second Rule.
local m = GB.modules.ExtrasFiveSecondRule
check(m and m.category == "combat" and m.enabled and m.title, "five second rule: registered, on its page, on and titled")

POWER = 0; MANABAR = mana; fire("UNIT_DISPLAYPOWER", "player")
local fsr = find(function(f) return f._parent == mana end)
check(fsr and fsr._alpha == 1, "five second rule: overlay on the mana bar while mana")
fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2643)
check(fsr._children[1]._shown, "five second rule: spark after a mana spell")
fsr._children[1]._shown = false; fire("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 75)
check(not fsr._children[1]._shown, "five second rule: nothing for a free spell")
POWER = 2; fire("UNIT_DISPLAYPOWER", "player"); check(fsr._alpha == 0, "five second rule: hidden off mana")
