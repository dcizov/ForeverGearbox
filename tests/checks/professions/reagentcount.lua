-- Reagent Count.
local m = GB.modules.ExtrasReagentCount
check(m and m.category == "professions" and m.enabled and m.title, "reagent count: registered, on its page, on and titled")

local TT = {}
local oldAdd = GB.ItemTooltip.AddInfo
GB.ItemTooltip.AddInfo = function(t, label, text, color, align) TT[#TT+1] = { label, text, color } end
TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 44 })
check(TT[1] and TT[1][1] == "Linen Cloth" and TT[1][2] == "7/2" and TT[1][3] == "white", "reagents: have/need, white when enough")
check(TT[2] and TT[2][1] == "You can make 3.", "reagents: how many you can make")
TT = {}; BAGS[2589] = 1; TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 44 })
check(TT[1][3] == "red" and #TT == 1, "reagents: red when short, no make line")
TT = {}; TOOLTIPBY.ExtrasReagentCount(GameTooltip, { id = 3030 }); check(#TT == 0, "reagents: nothing on plain items")
GB.ItemTooltip.AddInfo = oldAdd
