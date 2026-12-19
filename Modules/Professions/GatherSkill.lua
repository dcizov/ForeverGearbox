-- Gathering Skill (module GearboxGatherSkill): the skill a herb or mineral vein needs, as a line
-- under its name in the world tooltip ("Herbalism 150"), colored by what it is to you: red while
-- your skill is below it, then orange, yellow, green and gray as gathering skill-ups get rarer
-- (+25, +50, +100). Your own skill follows in brackets when you have the profession.
--
-- Which skill a node needs is not in the client's tables (the nodes are the server's; the Lock
-- table has the levels but no names), so:
--   * NODES: the Classic nodes by their English names. Each level is one of Forever's herbalism
--     or mining lock levels (Lock table, build 1.60.1.71542).
--   * learned: Forever has nodes of its own (herbalism locks at 25, 75, 130, 140, 215; mining at
--     25, 50, 100, 300, 310). Trying one above your skill makes the game say "Requires Herbalism
--     215" (ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI, UI_ERROR_MESSAGE); that level is kept for the node
--     whose tooltip was shown last, account-wide (ForeverGearboxDB.gatherSkills), and also
--     corrects NODES. In other client languages only learned nodes show.
-- Minimap tooltips are left alone: their text is secret on Forever.
--
-- Tooltips through Host's TooltipPostCall for Enum.TooltipDataType.Object (world objects); the
-- skill from C_TradeSkillUI.GetProfessionInfoBySkillLineID (182 Herbalism, 186 Mining) with its
-- racial or gear bonus, as Profession Leveling reads it.
local _, ns = ...
local L = ns.L
local Kit = ns.Kit

local module = ns.Register("GearboxGatherSkill", L.GATHER_DESC, {
    enabled = true,
})
if not module then
    return
end

module.title = L.GATHER_TITLE
module.category = "professions"

local HERBALISM, MINING = 182, 186 -- skill lines
local NAMES = { [HERBALISM] = L.GATHER_HERBALISM, [MINING] = L.GATHER_MINING }

local H, M = HERBALISM, MINING
local NODES = {
    ["Peacebloom"] = { H, 1 }, ["Silverleaf"] = { H, 1 }, ["Earthroot"] = { H, 15 }, ["Mageroyal"] = { H, 50 },
    ["Briarthorn"] = { H, 70 }, ["Stranglekelp"] = { H, 85 }, ["Bruiseweed"] = { H, 100 },
    ["Wild Steelbloom"] = { H, 115 }, ["Grave Moss"] = { H, 120 }, ["Kingsblood"] = { H, 125 },
    ["Liferoot"] = { H, 150 }, ["Fadeleaf"] = { H, 160 }, ["Goldthorn"] = { H, 170 },
    ["Khadgar's Whisker"] = { H, 185 }, ["Wintersbite"] = { H, 195 }, ["Firebloom"] = { H, 205 },
    ["Purple Lotus"] = { H, 210 }, ["Arthas' Tears"] = { H, 220 }, ["Sungrass"] = { H, 230 },
    ["Blindweed"] = { H, 235 }, ["Ghost Mushroom"] = { H, 245 }, ["Gromsblood"] = { H, 250 },
    ["Golden Sansam"] = { H, 260 }, ["Dreamfoil"] = { H, 270 }, ["Mountain Silversage"] = { H, 280 },
    ["Plaguebloom"] = { H, 285 }, ["Icecap"] = { H, 290 }, ["Black Lotus"] = { H, 300 },
    ["Copper Vein"] = { M, 1 }, ["Tin Vein"] = { M, 65 }, ["Incendicite Mineral Vein"] = { M, 65 },
    ["Silver Vein"] = { M, 75 }, ["Ooze Covered Silver Vein"] = { M, 75 }, ["Lesser Bloodstone Deposit"] = { M, 75 },
    ["Iron Deposit"] = { M, 125 }, ["Indurium Mineral Vein"] = { M, 150 }, ["Gold Vein"] = { M, 155 },
    ["Ooze Covered Gold Vein"] = { M, 155 }, ["Mithril Deposit"] = { M, 175 }, ["Ooze Covered Mithril Deposit"] = { M, 175 },
    ["Truesilver Deposit"] = { M, 230 }, ["Ooze Covered Truesilver Deposit"] = { M, 230 }, ["Dark Iron Deposit"] = { M, 230 },
    ["Small Thorium Vein"] = { M, 245 }, ["Ooze Covered Thorium Vein"] = { M, 245 }, ["Rich Thorium Vein"] = { M, 275 },
    ["Ooze Covered Rich Thorium Vein"] = { M, 275 }, ["Hakkari Thorium Vein"] = { M, 275 },
    ["Small Obsidian Chunk"] = { M, 305 }, ["Large Obsidian Chunk"] = { M, 305 },
}

-- Gathering's skill-up colors: the game's recipe difficulty colors (optimal, medium, easy, trivial).
local ORANGE, YELLOW, GREEN, GRAY = { 1, 0.5, 0.25 }, { 1, 1, 0 }, { 0.25, 0.75, 0.25 }, { 0.5, 0.5, 0.5 }
local SEEN_FOR = 10 -- seconds a node's tooltip counts as the one the next refusal is about

local lastNode, lastAt -- the node name whose tooltip showed last, and when

local function learned()
    local db = ns.DB()
    if type(db.gatherSkills) ~= "table" then db.gatherSkills = {} end
    return db.gatherSkills
end

-- { line, level } for a node name, or nil.
local function nodeOf(name)
    local own = learned()[name]
    if type(own) == "table" and NAMES[own[1]] and Kit.IsNumber(own[2]) then return own end
    return NODES[name]
end

-- Your skill in a gathering profession (bonus included), or nil without it.
local function skillIn(line)
    local t = C_TradeSkillUI
    local info = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(line)
    if type(info) ~= "table" or not Kit.IsNumber(info.skillLevel) or info.skillLevel <= 0 then return nil end
    return info.skillLevel + (Kit.IsNumber(info.skillModifier) and info.skillModifier or 0)
end

local function colorFor(have, need)
    if not have then return GRAY end
    if have < need then return Kit.Colors.red end
    if have < need + 25 then return ORANGE end
    if have < need + 50 then return YELLOW end
    if have < need + 100 then return GREEN end
    return GRAY
end

local function onObjectTooltip(tooltip, data)
    if tooltip ~= GameTooltip or type(data) ~= "table" or type(data.lines) ~= "table" then return end
    local first = data.lines[1]
    local name = first and first.leftText
    if not Kit.IsText(name, true) then return end
    lastNode, lastAt = name, GetTime() -- also an unknown one: a refusal may teach it
    local node = nodeOf(name)
    if not node then return end
    local line, need = node[1], node[2]
    local have = skillIn(line)
    local text = have and L.GATHER_LINE_YOURS:format(NAMES[line], need, have) or L.GATHER_LINE:format(NAMES[line], need)
    local c = colorFor(have, need)
    tooltip:AddLine(text, c[1], c[2], c[3])
end

-- The game's "Requires %s %d" as a pattern: the skill's name and the level.
local refusal
local function refusalPattern()
    if refusal then return refusal end
    local text = Kit.IsText(ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI, true) and ERR_USE_LOCKED_WITH_SPELL_KNOWN_SI or "Requires %s %d"
    local pattern = text:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    -- "%s" / "%d", also numbered ("%1$s") as some languages write them
    pattern = pattern:gsub("%%%d?%$?s", "(.+)"):gsub("%%%d?%$?d", "(%%d+)")
    refusal = "^" .. pattern .. "$"
    return refusal
end

-- A refusal right after a node's tooltip: that node needs that much.
local function onError(_, _, message)
    if not (lastNode and lastAt and GetTime() - lastAt <= SEEN_FOR) or not Kit.IsText(message, true) then return end
    local skill, level = message:match(refusalPattern())
    level = tonumber(level)
    if not (skill and level) then return end
    local line
    for id, name in pairs(NAMES) do
        local t = C_TradeSkillUI
        local info = t and t.GetProfessionInfoBySkillLineID and t.GetProfessionInfoBySkillLineID(id)
        local gameName = type(info) == "table" and Kit.IsText(info.professionName, true) and info.professionName
        if skill == name or skill == gameName then line = id end
    end
    if not line then return end
    learned()[lastNode] = { line, level }
    Kit.Log(module, "learned", { node = lastNode, skill = line, level = level }) -- Troubleshooting Log
    lastNode = nil
end
ns.GatherSkill = { Tooltip = onObjectTooltip, Node = nodeOf, Error = onError } -- for the checks

module.OnEnable = function(self)
    if Enum.TooltipDataType and Enum.TooltipDataType.Object then
        self:TooltipPostCall(Enum.TooltipDataType.Object, onObjectTooltip)
    end
    self:On("UI_ERROR_MESSAGE", onError)
end

module.OnDisable = function()
    lastNode, lastAt = nil, nil
end
