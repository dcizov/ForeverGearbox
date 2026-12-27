-- ns.QuestieDB: our small reader of the QuestieDB addon, for any module (optional; today Profession
-- Leveling reads which merchants sell an item and where they stand). Read only, never written.
-- Without QuestieDB every function answers nil and the route uses only the merchants the player met.
--
--   QuestieDB.Lib()                     the library, or nil (missing, or not on our contract)
--   QuestieDB.Read(kind, id, fields)    one entity's fields keyed by name ("Item", "Npc", "Quest",
--                                       "Object"), or nil
--   QuestieDB.MapOfArea(areaID)         the uiMapID an area is drawn on, or nil
--   QuestieDB.DropRates(itemID)         { [npcID] = percent } from its drop tables, or nil
--   QuestieDB.QuestDrops(questID)       the quest's item objectives creatures drop:
--                                       { { itemID, index, npcs = { [npcID] = true } } }
--   QuestieDB.NpcID(guid)               a creature's NPC ID from its GUID, or nil
--   QuestieDB.Trainers(skillLine)       NPC IDs of that profession's trainers, or nil. Only with the
--                                       Questie addon itself: its hand-kept lists (its Townsfolk
--                                       module's professionTrainers, keyed by skill line, reached
--                                       through its public QuestieLoader:ImportModule).
--                                       QuestieDB alone has no such list. This is Questie's inside,
--                                       with no contract: an update may move it, and the answer is
--                                       nil then.
--
-- Contract 1 (entity reads `Kind.GetAll(id, fields)` returning values in field order, and
-- `Support.Get(name)` for whole tables). Reached through GetLibQuestieDB(contract, addonName), which
-- QuestieDB asks consumers to use, else the older LibQuestieDB global with RequireContract. Every
-- call is protected. Support tables some are kept as Lua source text (`return { ... }`), run with no
-- globals so all they can do is build a table. QuestieDB's data can't change without a /reload, so
-- answers are cached for the session. The big tables (zones, drops) are read on first use.
local ADDON, ns = ...
local Kit = ns.Kit

local QuestieDB = {}
ns.QuestieDB = QuestieDB

local CONTRACT = 1
local lib -- the library once found; false once found but not on our contract
-- Answers kept for the session, nil until first asked for.
local zoneMaps       -- [areaID] = uiMapID, or false
local dropTables     -- [itemID] = { [npcID] = percent }
local questDrops = {} -- [questID] = QuestDrops' answer, or false for none

function QuestieDB.Lib()
    if lib == nil then
        local found
        local get = rawget(_G, "GetLibQuestieDB")
        local global = rawget(_G, "LibQuestieDB")
        if type(get) == "function" then
            local ok, result = pcall(get, CONTRACT, ADDON)
            found = ok and result or false
        elseif type(global) == "table" and type(global.RequireContract) == "function" then
            local ok, fits = pcall(global.RequireContract, CONTRACT, ADDON)
            found = ok and fits and global or false
        end
        -- Not there at all: asked again next time (it can't appear later in the game, but the
        -- checks put a fake one in place after login).
        if found ~= nil then
            local usable = found and type(found.Item) == "table" and type(found.Npc) == "table"
            lib = usable and found or false
        end
    end
    return lib or nil
end

function QuestieDB.Read(kind, id, fields)
    local found = QuestieDB.Lib()
    local entity = found and found[kind]
    if not (entity and type(entity.GetAll) == "function") then return nil end
    local ok, values = pcall(entity.GetAll, id, fields)
    if not (ok and type(values) == "table") then return nil end
    local out = {}
    for i, field in ipairs(fields) do out[field] = values[i] end
    return out
end

local function tableFrom(value)
    if type(value) == "table" then return value end
    if type(value) ~= "string" or not loadstring then return nil end
    local chunk = loadstring(value)
    if not chunk then return nil end
    setfenv(chunk, {})
    local ok, result = pcall(chunk)
    return ok and type(result) == "table" and result or nil
end

local function support(name)
    local found = QuestieDB.Lib()
    local s = found and type(found.Support) == "table" and found.Support
    if not (s and type(s.Get) == "function") then return nil end
    local ok, module = pcall(s.Get, name)
    return ok and type(module) == "table" and module or nil
end

function QuestieDB.MapOfArea(areaID)
    if not zoneMaps then
        if not QuestieDB.Lib() then return nil end
        local zones = {}
        local zoneDB = support("ZoneDB")
        local private = zoneDB and type(zoneDB.private) == "table" and zoneDB.private
        if private then
            for _, list in ipairs({ tableFrom(private.areaIdToUiMapId) or {}, tableFrom(private.areaIdToUiMapIdOverride) or {} }) do
                for area, map in pairs(list) do
                    if Kit.IsNumber(area) and Kit.IsNumber(map) then zones[area] = map ~= 0 and map or false end
                end
            end
        end
        zoneMaps = zones
    end
    return zoneMaps[areaID] or nil
end

-- Drop tables: { [itemID] = { [npcID] = percent } }, Wowhead's first, then CMaNGOS's for items
-- Wowhead lacks. The first call reads the whole table (a large one): call it out of combat.
function QuestieDB.DropRates(itemID)
    if not dropTables then
        if not QuestieDB.Lib() then return nil end
        local drops = {}
        local module = support("QuestieClassicItemDrops") or support("DropDB")
        for _, key in ipairs({ "wowheadData", "cmangosData" }) do
            for item, rates in pairs(module and tableFrom(module[key]) or {}) do
                if type(item) == "number" and type(rates) == "table" and not drops[item] then drops[item] = rates end
            end
        end
        dropTables = drops
    end
    local rates = dropTables[itemID]
    if type(rates) ~= "table" then return nil end
    local out
    for npc, chance in pairs(rates) do
        if type(npc) == "number" and type(chance) == "number" then
            out = out or {}
            out[npc] = chance
        end
    end
    return out
end

-- QuestieDB's objectives are { creatures, objects, items, reputation, killCredit, spells }; an item
-- objective is { itemID, text, count }. `index` is its place among the quest's item objectives,
-- which matches the quest log's item objectives in order.
function QuestieDB.QuestDrops(questID)
    local cached = questDrops[questID]
    if cached ~= nil then return cached or nil end
    local quest = QuestieDB.Read("Quest", questID, { "objectives" })
    if not quest then
        if QuestieDB.Lib() then questDrops[questID] = false end
        return nil
    end
    local out = {}
    local items = type(quest.objectives) == "table" and quest.objectives[3]
    for index, objective in ipairs(type(items) == "table" and items or {}) do
        local itemID = type(objective) == "table" and objective[1]
        local item = Kit.IsNumber(itemID) and QuestieDB.Read("Item", itemID, { "npcDrops" })
        local npcs
        for _, npc in ipairs(item and type(item.npcDrops) == "table" and item.npcDrops or {}) do
            if type(npc) == "number" then
                npcs = npcs or {}
                npcs[npc] = true
            end
        end
        if npcs then out[#out + 1] = { itemID = itemID, index = index, npcs = npcs } end
    end
    questDrops[questID] = out
    return out
end

function QuestieDB.Trainers(skillLine)
    local loader = rawget(_G, "QuestieLoader")
    if not (Kit.IsNumber(skillLine) and type(loader) == "table" and type(loader.ImportModule) == "function") then
        return nil
    end
    local ok, townsfolk = pcall(loader.ImportModule, loader, "Townsfolk")
    local lists = ok and type(townsfolk) == "table" and townsfolk.professionTrainers
    local ids = type(lists) == "table" and lists[skillLine]
    if type(ids) ~= "table" then return nil end
    local out = {}
    for _, id in ipairs(ids) do if Kit.IsNumber(id) then out[#out + 1] = id end end
    return #out > 0 and out or nil
end

-- "Creature-0-1234-0-56-299-0000ABCDEF" -> 299. Pets and vehicles too; players have none.
function QuestieDB.NpcID(guid)
    if not Kit.IsText(guid, true) then return nil end
    local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
    if kind == "Creature" or kind == "Vehicle" then return tonumber(id) end
    return nil
end
