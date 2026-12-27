-- Auto Need.
local m = GB.modules.ExtrasAutoNeed
check(m and m.category == "groups" and m.enabled and m.title, "auto need: registered, on its page, on and titled")

fire("START_LOOT_ROLL", 1); fire("START_LOOT_ROLL", 2); fire("START_LOOT_ROLL", 3); fire("START_LOOT_ROLL", 1)
check(#ROLLS == 2 and ROLLS[1][1] == 1 and ROLLS[1][2] == 1 and ROLLS[2][1] == 3, "auto need: Need on the pet and the mount, not the cloth, once each")
LOOT[4] = 1973; fire("START_LOOT_ROLL", 4); check(#ROLLS == 3, "auto need: Need on a toy")
CONFIRMED = {}; ConfirmLootRoll = function(id, kind) CONFIRMED[#CONFIRMED + 1] = { id, kind } end
fire("CONFIRM_LOOT_ROLL", 4, 1); fire("CONFIRM_LOOT_ROLL", 2, 1)
check(#CONFIRMED == 0, "auto need: the bind-on-pickup popup is left to the player")
PlayerHasToy = function(id) return id == 1973 end
LOOT[5] = 1973; fire("START_LOOT_ROLL", 5); check(#ROLLS == 3, "auto need: not a toy you already have")
PlayerHasToy = function() return false end
local an = GB.modules.ExtrasAutoNeed
LOOT[6] = 8492; GetActiveLootRollIDs = function() return { 6 } end
disable(an); enable(an); runTimers()
check(#ROLLS == 4 and ROLLS[4][1] == 6, "auto need: rolls on a roll already open when it starts")
GetActiveLootRollIDs = function() end
