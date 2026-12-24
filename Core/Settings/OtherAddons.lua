-- Other Addons: its own settings page (Core/Settings/SettingsPages.lua), the one place ForeverGearbox names
-- other addons:
--   * helpers: the addons ForeverGearbox reads from, always listed, each with what it adds in a line
--     and whether it is installed;
--   * waiting: an installed addon a module waits for, only while that applies: for each module, left
--     to it or ForeverGearbox doing it too. Who does it is the module's "Leave This to <addon>"
--     checkbox, listed on its page while that applies.
-- No frames here, so the checks can test it whole.
--
--   ns.OtherAddons.List()   { { addon, name, text, icon, state, helper, lines = { { module, text,
--                           description, left, waits } } } }: left = the job is left to that addon: helpers in the order below, then the addons
--                           in the way by name; state "loaded", "off" (installed, not loaded) or
--                           "missing"; icon the addon's own (its .toc IconTexture) or nil
--   ns.OtherAddons.State(addon)
local _, ns = ...
local L = ns.L

local Other = {}
ns.OtherAddons = Other

-- { folder, name, what it adds }
local HELPERS = {
    { "Auctionator", L.OTHER_AUCTIONATOR_NAME, L.OTHER_AUCTIONATOR },
    { "QuestieDB", L.OTHER_QUESTIE_NAME, L.OTHER_QUESTIE },
    { "Syndicator", L.OTHER_SYNDICATOR_NAME, L.OTHER_SYNDICATOR },
}
Other.HELPERS = HELPERS -- for the checks

-- How an addon in the way is named: its .toc Title without colour codes, else its folder.
local function titleOf(addon) return ns.AddonTitle(addon) end

function Other.State(addon)
    local api = C_AddOns
    if api.IsAddOnLoaded(addon) then return "loaded" end
    if api.DoesAddOnExist and api.DoesAddOnExist(addon) then return "off" end
    return "missing"
end

local function iconOf(addon, state)
    local icon = state ~= "missing" and C_AddOns.GetAddOnMetadata(addon, "IconTexture") or nil
    return type(icon) == "string" and icon ~= "" and icon or nil
end

-- addon -> a line per module whose job it does too, while that applies: left to it (the module's
-- Leave This to <addon> checked), Gearbox doing it too, or a note (`choice = false`) in its own words.
local function inTheWay()
    local Model, byAddon = ns.SettingsModel, {}
    for _, module in ipairs(ns.Modules()) do
        for _, row in ipairs(Model.Rows(module)) do
            -- An applies() rule that errors counts as not applying; reported once, not on every refresh.
            local ok, applies = false, false
            if row.addon and row.applies then ok, applies = ns.Kit.CallOnce(row.applies) end
            if ok and applies and Model.ModuleOn(module) then
                local lines = byAddon[row.addon] or {}
                byAddon[row.addon] = lines
                local line = { module = module, waits = row.waits }
                if row.leave then
                    line.left = ns.LeftTo(module, row.addon)
                    line.text = line.left and L.OTHER_LINE_LEFT or L.OTHER_LINE_BOTH
                else
                    line.text, line.description = row.detail, row.detailDescription
                end
                lines[#lines + 1] = line
            end
        end
    end
    return byAddon
end

function Other.List()
    local out, helper, byAddon = {}, {}, inTheWay()
    for _, e in ipairs(HELPERS) do
        local state = Other.State(e[1])
        helper[e[1]] = true
        out[#out + 1] = { addon = e[1], name = e[2], text = e[3], state = state, helper = true,
            icon = iconOf(e[1], state), lines = byAddon[e[1]] or {} }
    end
    local others = {}
    for addon, lines in pairs(byAddon) do
        if not helper[addon] then
            local state = Other.State(addon)
            others[#others + 1] = { addon = addon, name = titleOf(addon), state = state, icon = iconOf(addon, state), lines = lines }
        end
    end
    table.sort(others, function(a, b) return a.name < b.name end)
    for _, e in ipairs(others) do out[#out + 1] = e end
    return out
end
