-- ns.Syndicator: what the Syndicator addon counts on your characters, for any module. It only reads.
-- Without Syndicator, or before it is ready, the answer is nil.
--
--   Syndicator.Elsewhere(itemID)    { mail, alts }: how many wait in this character's mail, and in the
--                                   bags, bank and mail of the others (connected realms, your
--                                   faction); nil when none do
--
-- Globals read: Syndicator.
local _, ns = ...
local Kit = ns.Kit

local Syndicator = {}
ns.Syndicator = Syndicator

local function count(v) return Kit.IsNumber(v) and v or 0 end

function Syndicator.Elsewhere(itemID)
    local addon = rawget(_G, "Syndicator")
    local api = type(addon) == "table" and addon.API
    if not (Kit.IsNumber(itemID) and type(api) == "table" and type(api.GetInventoryInfoByItemID) == "function") then return nil end
    if type(api.IsReady) == "function" and not api.IsReady() then return nil end
    local ok, info = pcall(api.GetInventoryInfoByItemID, itemID, true, true)
    if not (ok and type(info) == "table" and type(info.characters) == "table") then return nil end
    local me = type(api.GetCurrentCharacter) == "function" and api.GetCurrentCharacter() or nil
    local mine = me and type(api.GetByCharacterFullName) == "function" and api.GetByCharacterFullName(me)
    local details = type(mine) == "table" and type(mine.details) == "table" and mine.details or {}
    local mail, alts = 0, 0
    for _, c in ipairs(info.characters) do
        if c.character == details.character and c.realmNormalized == details.realmNormalized then
            mail = mail + count(c.mail)
        else
            alts = alts + count(c.bags) + count(c.bank) + count(c.mail)
        end
    end
    if mail == 0 and alts == 0 then return nil end
    return { mail = mail, alts = alts }
end
