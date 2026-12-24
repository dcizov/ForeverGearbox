-- Mana Cost Preview: only a spell under the mouse (the game's player frame shows a cast's cost).
local mc = GB.modules.GearboxManaCost
check(mc and mc.category == "combat" and mc.defaults.hover == nil, "mana cost: registered, no option left")
MANA_NOW, MANA_MAX = 500, 1000
function UnitPower() return MANA_NOW end
function UnitPowerMax() return MANA_MAX end
POWER = 0; enable(mc)
Enum.TooltipDataType.Spell = Enum.TooltipDataType.Spell or 1
-- Its frame on the mana bar is made the first time it shows something: the newest one there.
local function newest()
  for i = #FRAMES, 1, -1 do if FRAMES[i]._parent == mana and FRAMES[i]._children and FRAMES[i]._children[1] then return FRAMES[i] end end
end
local made = newest()
fire("UNIT_SPELLCAST_START", "player", "g", 2643)
local mcFrame = newest() ~= made and newest() or nil
check(mcFrame == nil or not mcFrame._children[1]._shown, "mana cost: nothing while casting: the game shows that")
ns.Test.ManaCost.Spell(GameTooltip, { id = 2643 })
mcFrame = mcFrame or newest()
local shade = mcFrame and mcFrame._children[1]
check(shade and shade._shown and math.abs(shade._w - 100) < 1e-6 and shade._point[4] == 400,
  "mana cost: a spell under the mouse: the 100 mana it uses shaded at the end of the fill")
check(shade and #(mcFrame._children) == 1 and shade._vertex[1] == 0 and math.abs(shade._vertex[3] - 1) < 1e-6,
  "mana cost: Blizzard's own mana prediction look: one fill in its blue, no edge line")
MANA_NOW = 50; fire("UNIT_POWER_FREQUENT", "player")
check(shade._shown and shade._point[4] == 0 and math.abs(shade._w - 50) < 1e-6 and shade._vertex[2] < 0.5,
  "mana cost: not enough mana turns the whole fill red")
MANA_NOW = 500
ns.Test.ManaCost.Hide(); check(not shade._shown, "mana cost: gone with the tooltip")
ns.Test.ManaCost.Spell(GameTooltip, { id = 75 }); check(not shade._shown, "mana cost: nothing for a free spell")
POWER = 2; ns.Test.ManaCost.Spell(GameTooltip, { id = 2643 }); check(not shade._shown, "mana cost: nothing off mana")
POWER = 0; ns.Test.ManaCost.Hide(); ns.Test.ManaCost.Spell(GameTooltip, { id = 2643 }); disable(mc)
check(not shade._shown and not mcFrame._shown, "mana cost: off hides it")
