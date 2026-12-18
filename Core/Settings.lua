-- What the settings pages (Core/SettingsPages.lua) show, worked out from what each module
-- declares. No frames here, so the checks can test it whole. Loaded after every module.
--
--   Model.Groups()            the groups in sidebar order: { key, name, modules } (modules by title)
--   Model.GroupOf(module)     its group key: its `category`, or "interface" for an unknown one
--   Model.Count(group)        modules on, modules in the group
--   Model.Rows(module)        what its folded-open part lists, in order (see below)
--   Model.RowShown(m, row)    whether a row is listed now
--   Model.RowUsable(m, row)   whether its control can be used now (greyed out otherwise)
--   Model.Get/Set(m, row[, v]) an option row's value, through Host (ns.SetOption)
--   Model.SliderText(option, v) a slider's value as text (`zero`, else `format`)
--
-- A row is { kind, ... }:
--   description               the module's description
--   notice   text, description, shown   an orange line: the module's `notice` rows while it is on. A notice about
--                             another addon (`addon` = its folder, `waits` when the module waits for
--                             it) names no addon here: the row says "another addon" and points to
--                             Other Addons, which shows the notice's own words (Core/OtherAddons.lua)
--   checkbox / dropdown / slider   option, depth: a boolean, `choices`, or `min`/`max`; depth is
--                             how many `requires` it sits under. A checkbox with `leave` (an addon's
--                             folder) is "Leave This to <addon>": not a module setting but the
--                             player's choice of who does the job (ns.LeftTo), listed while it applies
--   button   action           a `module.actions` entry
--
-- An option marked `advanced` (or under one) is listed only with Show Advanced Options (account-
-- wide, ForeverGearboxDB.advanced). `shown(db)` hides an option while it answers false. Options
-- and buttons are greyed out while the module is off, and an option while the one it `requires`
-- is off. `section` isn't used here; `editMode = true` also lists an option in the module's Edit
-- Mode dialog (Core/Mover.lua): only how the frame is arranged (rows, growth, orientation), as
-- Blizzard's own Edit Mode settings; style and content stay on the page alone.
local _, ns = ...
local L = ns.L

local Model = {}
ns.SettingsModel = Model

-- Alphabetical in English (Nameplates and Professions their own, as there are several of each).
local GROUPS = {
    { "automation", L.CATEGORY_AUTOMATION },
    { "character", L.CATEGORY_CHARACTER },
    { "chat", L.CATEGORY_CHAT },
    { "interface", L.CATEGORY_INTERFACE },
    { "items", L.CATEGORY_ITEMS },
    { "map", L.CATEGORY_MAP },
    { "nameplates", L.CATEGORY_NAMEPLATES },
    { "professions", L.CATEGORY_PROFESSIONS },
    { "quests", L.CATEGORY_QUESTS },
    { "units", L.CATEGORY_UNITS },
}
local KNOWN = {}
for _, g in ipairs(GROUPS) do KNOWN[g[1]] = g[2] end

local groups -- built once at ADDON_LOADED: a module made after login isn't listed
local rowsOf = {} -- module name -> its rows

local function isOn(value)
    return value ~= nil and value ~= false and value ~= "off" and value ~= "none" and value ~= 0
end

local function titleOf(module)
    return module.title or module.name
end

local function byTitle(a, b)
    return titleOf(a) < titleOf(b)
end

function Model.GroupOf(module)
    return KNOWN[module.category] and module.category or "interface"
end

function Model.GroupName(key)
    return KNOWN[key] or key
end

function Model.Build()
    if groups then return end
    local lists = {}
    for _, module in ipairs(ns.Modules()) do
        local key = Model.GroupOf(module)
        lists[key] = lists[key] or {}
        table.insert(lists[key], module)
    end
    groups = {}
    for _, g in ipairs(GROUPS) do
        local list = lists[g[1]]
        if list then
            table.sort(list, byTitle)
            groups[#groups + 1] = { key = g[1], name = g[2], modules = list }
        end
    end
end

function Model.Groups()
    Model.Build()
    return groups
end

function Model.Group(key)
    for _, g in ipairs(Model.Groups()) do
        if g.key == key then return g end
    end
end

local function moduleOn(module)
    return module.db.enabled == true
end
Model.ModuleOn = moduleOn

function Model.Count(key)
    local group, on = Model.Group(key), 0
    if not group then return 0, 0 end
    for _, module in ipairs(group.modules) do
        if moduleOn(module) then on = on + 1 end
    end
    return on, #group.modules
end

-- Advanced options --------------------------------------------------------------------------------

local function showAdvanced()
    return ns.DB().advanced == true
end
ns.ShowAdvanced = showAdvanced
Model.ShowAdvanced = showAdvanced

function Model.SetShowAdvanced(on)
    ns.DB().advanced = on and true or nil
end

local function optionByKey(module, key)
    for _, option in ipairs(module.options or {}) do
        if option.key == key then return option end
    end
end

-- Whether an option is advanced: marked so, or under (requires) one that is.
local function isAdvanced(module, option)
    local seen = {}
    while option and not seen[option] do
        if option.advanced then return true end
        seen[option] = true
        option = option.requires and optionByKey(module, option.requires)
    end
    return false
end
ns.IsAdvancedOption = isAdvanced

local function depthOf(module, option)
    local depth, seen = 0, {}
    while option and option.requires and not seen[option] do
        seen[option] = true
        option = optionByKey(module, option.requires)
        if option then depth = depth + 1 end
    end
    return depth
end

-- Rows ----------------------------------------------------------------------------------------------

-- The control an option gets, or nil for one we can't show (a table, a missing default).
local function kindOf(module, option)
    local default = option.key ~= nil and module.defaults[option.key]
    if default == nil or type(default) == "table" then return nil end
    if option.choices then return "dropdown" end
    if option.min and option.max and type(default) == "number" then return "slider" end
    if type(default) == "boolean" then return "checkbox" end
    return nil
end

local function safe(fn, ...)
    local ok, result = pcall(fn, ...)
    return not ok or result ~= false
end

function Model.Rows(module)
    local rows = rowsOf[module.name]
    if rows then return rows end
    rows = { { kind = "description" } }
    -- Another addon that does this module's job: a "Leave This to <addon>" checkbox while it applies
    -- (Core/Core.lua ns.LeftTo); a mere note (`choice = false`) stays a notice that names no addon.
    local function leaveRow(addon, applies, waits, detail, detailDescription)
        local title = ns.AddonTitle(addon)
        rows[#rows + 1] = { kind = "checkbox", leave = addon, addon = addon, waits = waits,
            detail = detail, detailDescription = detailDescription, applies = applies,
            option = { key = "leave:" .. addon, name = L.LEAVE_TO:format(title), description = L.LEAVE_TO_DESC:format(title),
                shown = function() return safe(applies) end } }
    end
    local notices = module.notice
    if type(notices) == "table" then
        if notices.text then notices = { notices } end
        for _, row in ipairs(notices) do
            if type(row) == "table" and row.text then
                local test = row.shown
                local applies = function() return not test or safe(test) end
                if row.addon and row.choice ~= false then
                    leaveRow(row.addon, applies, row.waits == true, row.text, row.description)
                else
                    local new = { kind = "notice", text = row.text, description = row.description,
                        shown = function() return moduleOn(module) and applies() end }
                    if row.addon then
                        new.addon, new.waits, new.applies = row.addon, row.waits == true, applies
                        new.detail, new.detailDescription = row.text, row.description
                        new.text = row.waits and L.NOTICE_WAITS or L.NOTICE_TOO
                        new.description = L.NOTICE_SEE
                    end
                    rows[#rows + 1] = new
                end
            end
        end
    end
    for _, option in ipairs(module.options or {}) do
        local kind = kindOf(module, option)
        if kind then
            rows[#rows + 1] = { kind = kind, option = option, depth = depthOf(module, option),
                advanced = isAdvanced(module, option) }
        end
    end
    for _, action in ipairs(module.actions or {}) do
        if type(action) == "table" and action.fn then
            rows[#rows + 1] = { kind = "button", action = action }
        end
    end
    rowsOf[module.name] = rows
    return rows
end

function Model.RowShown(module, row)
    if row.kind == "notice" then return safe(row.shown) end
    if row.option then
        if row.advanced and not showAdvanced() then return false end
        if row.option.shown and not safe(row.option.shown, module.db) then return false end
    end
    return true
end

function Model.RowUsable(module, row)
    if row.kind == "description" or row.kind == "notice" then return true end
    if not moduleOn(module) then return false end
    local option, seen = row.option, {}
    while option and option.requires and not seen[option] do
        seen[option] = true
        if not isOn(module.db[option.requires]) then return false end
        option = optionByKey(module, option.requires)
    end
    return true
end

function Model.Get(module, row)
    if row.leave then return ns.LeftTo(module, row.leave) end
    return module.db[row.option.key]
end

-- A slider's value on its steps and within its range.
function Model.SliderValue(option, value)
    if type(value) ~= "number" then return nil end
    local step = option.step or 1
    value = option.min + math.floor((value - option.min) / step + 0.5) * step
    value = math.max(option.min, math.min(option.max, value))
    if step >= 1 then value = math.floor(value + 0.5) end
    return value
end

-- Changes an option row's value; false when nothing changed.
function Model.Set(module, row, value)
    if row.leave then
        if (value and true or false) == ns.LeftTo(module, row.leave) then return false end
        ns.SetLeftTo(module, row.leave, value)
        return true
    end
    if row.kind == "slider" then value = Model.SliderValue(row.option, value) end
    if value == nil or value == module.db[row.option.key] then return false end
    ns.SetOption(module, row.option.key, value)
    return true
end

-- A slider's value as text: `zero` names what 0 means ("Off", "No Limit", ...), else `format`.
function Model.SliderText(option, value)
    if value == 0 and option.zero then return option.zero end
    if type(option.format) == "function" then
        local ok, text = pcall(option.format, value)
        if ok then return tostring(text) end
    elseif option.format then
        local ok, text = pcall(string.format, option.format, value)
        if ok then return text end
    end
    return tostring(math.floor(value * 100 + 0.5) / 100)
end
