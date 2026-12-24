-- Gathering Skill: the skill a herb or vein needs under its name, colored for you; levels the game
-- refuses with ("Requires Herbalism 215") are kept for Forever's own nodes.
local gs = GB.modules.GearboxGatherSkill
local G = ns.Test.GatherSkill
local L = ns.L
local Kit = ns.Kit
check(gs and gs.category == "professions" and gs.enabled, "gather: registered, on")

local lines
local tip = { AddLine = function(_, text, r, g, b) lines[#lines + 1] = { text = text, r = r, g = g, b = b } end }
local function hover(name)
  lines = {}
  local saved = GameTooltip
  GameTooltip = tip
  G.Tooltip(tip, { lines = { { leftText = name } } })
  GameTooltip = saved
  return lines[1]
end

local SKILLS = {}
local oldInfo = C_TradeSkillUI.GetProfessionInfoBySkillLineID
C_TradeSkillUI.GetProfessionInfoBySkillLineID = function(line)
  if SKILLS[line] then return { skillLevel = SKILLS[line], skillModifier = 0, professionName = line == 182 and "Herbalism" or "Mining" } end
end

local line = hover("Mageroyal")
check(line and line.text == L.GATHER_LINE:format(L.GATHER_HERBALISM, 50) and line.r == 0.5,
  "gather: a herb's level, gray without the profession")
SKILLS[182] = 40; line = hover("Mageroyal")
check(line.text == L.GATHER_LINE_YOURS:format(L.GATHER_HERBALISM, 50, 40) and line.r == Kit.Colors.red[1] and line.g == Kit.Colors.red[2],
  "gather: red while your skill is too low")
SKILLS[182] = 60; check(hover("Mageroyal").g == 0.5, "gather: orange right above it")
SKILLS[182] = 80; check(hover("Mageroyal").g == 1 and hover("Mageroyal").r == 1, "gather: yellow from +25")
SKILLS[182] = 110; check(hover("Mageroyal").g == 0.75, "gather: green from +50")
SKILLS[182] = 150; check(hover("Mageroyal").r == 0.5 and hover("Mageroyal").g == 0.5, "gather: gray from +100")
check(hover("Copper Vein").text == L.GATHER_LINE:format(L.GATHER_MINING, 1), "gather: veins too")
check(hover("Kobold Camp Fire") == nil, "gather: nothing for other objects")

-- A node of Forever's own: unknown until the game refuses it.
check(hover("Frostpetal") == nil, "gather: an unknown node shows nothing")
G.Error("UI_ERROR_MESSAGE", 50, "Requires Herbalism 215")
check(G.Node("Frostpetal") and G.Node("Frostpetal")[2] == 215 and ForeverGearboxDB.gatherSkills.Frostpetal,
  "gather: the refusal teaches the node's level, account-wide")
check(hover("Frostpetal").text == L.GATHER_LINE_YOURS:format(L.GATHER_HERBALISM, 215, 150), "gather: then it shows")
-- A refusal long after the tooltip, or about something else, teaches nothing.
hover("Copper Vein"); now = now + 30
G.Error("UI_ERROR_MESSAGE", 50, "Requires Mining 300")
check(G.Node("Copper Vein")[2] == 1, "gather: a refusal long after the tooltip is about something else")
hover("Copper Vein"); G.Error("UI_ERROR_MESSAGE", 50, "Requires Lockpicking 100")
check(G.Node("Copper Vein")[2] == 1, "gather: only Herbalism and Mining")

ForeverGearboxDB.gatherSkills = nil
C_TradeSkillUI.GetProfessionInfoBySkillLineID = oldInfo
