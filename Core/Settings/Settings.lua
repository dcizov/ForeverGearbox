-- What the settings pages (Core/Settings/SettingsPages.lua) show, worked out from what each module
-- declares. No frames here, so the checks can test it whole. Loaded after every module.
--
--   Model.Groups()            the groups in sidebar order: { key, name, modules } (modules by title)
--   Model.GroupOf(module)     its group key: its `category`, or "interface" for an unknown one
--   Model.Count(group)        modules on, modules in the group
--   Model.Rows(module)        what its folded-open part lists, in order (see below)
--   Model.RowShown(m, row)    whether a row is listed now
--   Model.HasAdvanced(m)      whether Show Advanced Options changes anything for the module now
--   Model.RowUsable(m, row)   whether its control can be used now (greyed out otherwise)
--   Model.Get/Set(m, row[, v]) an option row's value, through Host (ns.SetOption)
--   Model.SliderText(option, v) a slider's value as text (`zero`, else `format`)
--   Model.SearchWords(module) what a search finds the module by: its title, its options' and buttons' names
--   Model.Changed(module)     whether an option or color differs from its default
--   Model.Reset(module)       puts those back to their defaults; Model.Undo(module) takes that back
--   Model.CanUndo(module)     until one of its options changes again, or the UI reloads
--   Model.NewMark(module[, option]) "module" or "options" / "option" while it is new to the player, else nil
--   Model.MarkSeen(module)    the player saw it: no marks from the next login on
--
-- A row is { kind, ... }:
--   description               the module's description
--   notice   text, description, shown   an orange line: the module's `notice` rows while it is on. A notice about
--                             another addon (`addon` = its folder, `waits` when the module waits for
--                             it) names no addon here: the row says "another addon" and points to
--                             Other Addons, which shows the notice's own words (Core/Settings/OtherAddons.lua)
--   checkbox / dropdown / slider   option, depth: a boolean, `choices`, or `min`/`max`; depth is
--                             how many `requires` it sits under. A checkbox with `leave` (an addon's
--                             folder) is "Leave This to <addon>": not a module setting but the
--                             player's choice of who does the job (ns.LeftTo), listed while it applies
--   button   action           a `module.actions` entry
--   section  text, rows       a subheading over `rows`, the options with that `section`; only in a
--                             module with many options (SECTIONS_FROM), after its other rows
--
-- New: a module's or option's `added` is the version it came in ("0.5.0"). It is marked until the
-- player has seen the module on its page (ForeverGearboxDB.newSeen[module], the newest `added` seen);
-- what came before newSince (a first install: everything there is) is never marked.
--
-- An option marked `advanced` (or under one) is listed only with the module's Show Advanced
-- Options (account-wide, ForeverGearboxDB.advanced[module]). `shown(db)` hides an option while it answers false. Options
-- and buttons are listed only while the module is on, and an option is greyed out while the one it
-- `requires` is off. `editMode = true` also lists an option in the module's Edit
-- Mode dialog (Core/Mover.lua): only how the frame is arranged (rows, growth, orientation), as
-- Blizzard's own Edit Mode settings; style and content stay on the page alone.
local _, ns = ...
local L = ns.L

local Model = {}
ns.SettingsModel = Model

-- Alphabetical in English.
local GROUPS = {
    { "character", L.CATEGORY_CHARACTER },
    { "chat", L.CATEGORY_CHAT },
    { "combat", L.CATEGORY_COMBAT },
    { "groups", L.CATEGORY_GROUPS },
    { "interface", L.CATEGORY_INTERFACE },
    { "items", L.CATEGORY_ITEMS },
    { "professions", L.CATEGORY_PROFESSIONS },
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

-- Whether the module has anything marked `advanced`: it gets a Show Advanced Options then.
local function anyAdvanced(module)
    for _, list in ipairs({ module.options or {}, module.colorRows or {} }) do
        for _, row in ipairs(list) do
            if row.advanced then return true end
        end
    end
    return false
end
Model.AnyAdvanced = anyAdvanced

-- Module name -> true. Until 2026-12-25 one switch (true) for all: every module keeps showing its own then.
local function advancedShown()
    local db = ns.DB()
    if type(db.advanced) ~= "table" then
        local all = db.advanced == true
        db.advanced = {}
        for _, module in ipairs(all and ns.Modules() or {}) do
            if anyAdvanced(module) then db.advanced[module.name] = true end
        end
    end
    return db.advanced
end

local function showAdvanced(module)
    return advancedShown()[module.name] == true
end
Model.ShowAdvanced = showAdvanced

function Model.SetShowAdvanced(module, on)
    advancedShown()[module.name] = on and true or nil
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
ns.Test.Settings = { IsAdvancedOption = isAdvanced }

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

-- A module's shown/usable rule: true unless it says false. One that errors counts as true (the row
-- stays on its page) and its error is reported once, not on every refresh.
local function safe(fn, ...)
    local ok, result = ns.Kit.CallOnce(fn, ...)
    return not ok or result ~= false
end

-- From this many options on, a module's sections get subheadings; fewer read well as one list.
local SECTIONS_FROM = 8

-- `rows` with each section's options together under a subheading, after everything without one.
local function bySection(rows, options)
    if options < SECTIONS_FROM then return rows end
    local out, sections, byName = {}, {}, {}
    for _, row in ipairs(rows) do
        local name = row.option and row.option.section
        if name then
            local section = byName[name]
            if not section then
                section = { kind = "section", text = name, rows = {} }
                byName[name] = section
                sections[#sections + 1] = section
            end
            section.rows[#section.rows + 1] = row
        else
            out[#out + 1] = row
        end
    end
    for _, section in ipairs(sections) do
        out[#out + 1] = section
        for _, row in ipairs(section.rows) do out[#out + 1] = row end
    end
    return out
end

function Model.Rows(module)
    local rows = rowsOf[module.name]
    if rows then return rows end
    rows = { { kind = "description" } }
    -- Another addon that does this module's job: a "Leave This to <addon>" checkbox while it applies
    -- (Core/Host.lua ns.LeftTo); a mere note (`choice = false`) stays a notice that names no addon.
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
    local options = 0
    for _, option in ipairs(module.options or {}) do
        local kind = kindOf(module, option)
        if kind then
            options = options + 1
            rows[#rows + 1] = { kind = kind, option = option, depth = depthOf(module, option),
                advanced = isAdvanced(module, option) }
        end
    end
    for _, action in ipairs(module.actions or {}) do
        if type(action) == "table" and action.fn then
            rows[#rows + 1] = { kind = "button", action = action }
        end
    end
    rows = bySection(rows, options)
    rowsOf[module.name] = rows
    return rows
end

function Model.RowShown(module, row)
    if row.kind == "notice" then return safe(row.shown) end
    if row.kind == "section" then
        for _, under in ipairs(row.rows) do
            if Model.RowShown(module, under) then return true end
        end
        return false
    end
    if (row.option or row.action) and not moduleOn(module) then return false end
    if row.option then
        if row.advanced and not showAdvanced(module) then return false end
        if row.option.shown and not safe(row.option.shown, module.db) then return false end
    end
    return true
end

-- Whether Show Advanced Options changes what is listed for the module now.
function Model.HasAdvanced(module)
    if not moduleOn(module) then return false end
    for _, row in ipairs(Model.Rows(module)) do
        if row.advanced and (not row.option.shown or safe(row.option.shown, module.db)) then return true end
    end
    for _, color in ipairs(module.colorRows or {}) do
        if color.advanced then return true end
    end
    return false
end

function Model.RowUsable(module, row)
    if row.kind == "description" or row.kind == "notice" or row.kind == "section" then return true end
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

local undo = {} -- module name -> what Model.Reset changed: { options = { key = value }, colors = { [row] = "RRGGBB" } }

-- Changes an option row's value; false when nothing changed.
function Model.Set(module, row, value)
    if row.leave then
        if (value and true or false) == ns.LeftTo(module, row.leave) then return false end
        ns.SetLeftTo(module, row.leave, value)
        return true
    end
    if row.kind == "slider" then value = Model.SliderValue(row.option, value) end
    if value == nil or value == module.db[row.option.key] then return false end
    undo[module.name] = nil
    ns.SetOption(module, row.option.key, value)
    return true
end

-- A color row's value ("RRGGBB").
function Model.SetColor(module, color, value)
    undo[module.name] = nil
    color.set(value)
end

-- What differs from the defaults: option keys -> value, color rows -> value; and whether anything does.
-- On/off, who does the job, lists and places on screen aren't options, so they never count.
local function changes(module)
    local options, colors, any = {}, {}, false
    for _, row in ipairs(Model.Rows(module)) do
        local key = row.option and not row.leave and row.option.key
        if key and module.db[key] ~= module.defaults[key] then options[key], any = module.db[key], true end
    end
    for _, color in ipairs(module.colorRows or {}) do
        if color.get() ~= color.default then colors[color], any = color.get(), true end
    end
    return { options = options, colors = colors }, any
end

function Model.Changed(module)
    local _, any = changes(module)
    return any
end

function Model.Reset(module)
    local was, any = changes(module)
    if not any then return false end
    for key in pairs(was.options) do ns.SetOption(module, key, nil) end -- nothing saved: later defaults reach it
    -- After the options: a palette among them sets what a color's default is.
    for color in pairs(was.colors) do color.set(color.default) end
    undo[module.name] = was
    return true
end

function Model.CanUndo(module)
    return undo[module.name] ~= nil
end

function Model.Undo(module)
    local was = undo[module.name]
    if not was then return false end
    undo[module.name] = nil
    for key, value in pairs(was.options) do ns.SetOption(module, key, value) end
    for color, value in pairs(was.colors) do color.set(value) end
    return true
end

-- Search ------------------------------------------------------------------------------------------

function Model.SearchWords(module)
    local words = { titleOf(module) }
    for _, row in ipairs(Model.Rows(module)) do
        if row.option and not row.leave then
            words[#words + 1] = row.option.name
        elseif row.action then
            words[#words + 1] = row.action.name or row.action.button
        end
    end
    for _, color in ipairs(module.colorRows or {}) do words[#words + 1] = color.name end
    return words
end

-- New ---------------------------------------------------------------------------------------------

local MARKS_SINCE = "0.4.0" -- the last version without marks: what a player from then on has seen

local function later(a, b)
    if not (a and b) then return a or b end
    return ns.Version.Newer(b, a) and b or a
end

-- The newest `added` in a module, or nil.
local function newestIn(module)
    local newest = module.added
    for _, option in ipairs(module.options or {}) do newest = later(newest, option.added) end
    return newest
end

local seenAtLogin = {} -- module name -> the version seen up to when first asked: marks stay all session

local function seenUpTo(module)
    local seen = seenAtLogin[module.name]
    if seen then return seen end
    local db = ns.DB()
    if type(db.newSince) ~= "string" then
        local since = MARKS_SINCE
        -- `welcomed` is set at the first login, so without it this is a first install: nothing is new.
        if not db.welcomed then
            for _, m in ipairs(ns.Modules()) do since = later(since, newestIn(m)) end
        end
        db.newSince = since
    end
    seen = later(db.newSince, type(db.newSeen) == "table" and db.newSeen[module.name] or nil)
    seenAtLogin[module.name] = seen
    return seen
end

function Model.NewMark(module, option)
    local function new(added) return added ~= nil and ns.Version.Newer(added, seenUpTo(module)) end
    if new(module.added) then return not option and "module" or nil end -- all of it is new: one mark says so
    if option then return new(option.added) and "option" or nil end
    for _, o in ipairs(module.options or {}) do
        if new(o.added) then return "options" end
    end
end

function Model.MarkSeen(module)
    if not Model.NewMark(module) then return end
    local db = ns.DB()
    if type(db.newSeen) ~= "table" then db.newSeen = {} end
    db.newSeen[module.name] = newestIn(module)
end

-- A slider's value as text: `zero` names what 0 means ("Off", "No Limit", ...), else `format`.
function Model.SliderText(option, value)
    if value == 0 and option.zero then return option.zero end
    if option.format then return option.format:format(value) end
    return tostring(math.floor(value * 100 + 0.5) / 100)
end
