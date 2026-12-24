-- Host: the module registry ForeverGearbox runs on. A module is one feature, turned on and off on
-- its own, with its settings and its events (DEVELOPING.md lists a module's fields and methods).
--
-- Settings: `module.db` reads a saved value or, when the player never changed it, the default.
-- Writing takes only keys named in the defaults, each with the default's type (nil resets it).
-- Saved in ForeverGearboxDB.modules[name], or per character in ForeverGearboxCharDB.modules[name]
-- for the keys in `module.perCharacter`. A table default is copied into the saved data the first
-- time it is read, so changes inside it stay.
--
-- Lifecycle: files load and register; ADDON_LOADED gives the saved variables; PLAYER_LOGIN checks
-- saved option values, then turns on every module the player has on, unless its job is left to
-- another addon (ns.TakenOver). Turning a module on or off waits for the end of combat, since
-- several own secure frames.
--
-- Events, hooks and timers a module adds apply only while it is on: On/OnUnit handlers are
-- dropped and timers cancelled when it turns off; hooks can't be removed, so they do nothing then
-- (one per module and target, however often it turns on).
local ADDON, ns = ...
local Kit = ns.Kit

local modules, byName = {}, {}
local loaded = false -- saved variables assigned (ADDON_LOADED)
local started = false -- PLAYER_LOGIN done

-- Calls one of a module's functions protected: its error is reported, the caller carries on.
local function call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, result = Kit.Call(fn, ...)
    if not ok then return nil end
    return result
end

local function copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = copy(v) end
    return out
end

-- Settings ----------------------------------------------------------------------------------------

local pending = {} -- name -> values written before the saved variables were there

local function store(module, key)
    if not loaded then
        pending[module.name] = pending[module.name] or {}
        return pending[module.name]
    end
    local root = module.perCharacter and module.perCharacter[key] and ns.CharDB().modules or ns.DB().modules
    local saved = root[module.name]
    if type(saved) ~= "table" then
        saved = {}
        root[module.name] = saved
    end
    return saved
end

local function newSettings(module)
    local defaults = module.defaults
    return setmetatable({}, {
        __index = function(_, key)
            local default = defaults[key]
            if default == nil then return nil end
            local saved = store(module, key)
            local value = saved[key]
            if value == nil and type(default) == "table" then
                value = copy(default)
                saved[key] = value
            end
            if value == nil then return default end
            return value
        end,
        __newindex = function(_, key, value)
            local default = defaults[key]
            if default == nil then
                error(module.name .. ": db has no \"" .. tostring(key) .. "\"; a setting is one of the defaults", 2)
            end
            if value ~= nil and type(value) ~= type(default) then
                error(module.name .. ": db." .. key .. " takes a " .. type(default), 2)
            end
            if type(value) == "number" and value ~= value then
                error(module.name .. ": db." .. key .. " is NaN", 2)
            end
            store(module, key)[key] = value
        end,
    })
end

-- The value a module's setting has saved, without its default (for imports and checks).
---@param module GearboxModule
---@param key string
---@return any
local function savedValue(module, key)
    return store(module, key)[key]
end

-- Events ------------------------------------------------------------------------------------------

local handlers = {} -- event -> list of { module, fn }; replaced, never changed in place
local dispatcher = CreateFrame("Frame")
dispatcher:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then return end
    for i = 1, #list do
        local entry = list[i]
        if entry[1].enabled then Kit.Timed(entry[1], event, call, entry[2], event, ...) end
    end
end)

local unitFrames = {} -- "EVENT|unit|unit2" -> frame with its own handler list

local function addHandler(list, module, fn)
    local out = {}
    for i = 1, #(list or {}) do
        local entry = list[i]
        if entry[1] == module and entry[2] == fn then return nil end
        out[i] = entry
    end
    out[#out + 1] = { module, fn }
    return out
end

local function removeHandlers(list, module)
    local out = {}
    for i = 1, #(list or {}) do
        local entry = list[i]
        if entry[1] ~= module then out[#out + 1] = entry end
    end
    return out
end

---A module made by ns.Register. Its methods are below; Host sets `enabled` and reads the rest.
---@class GearboxModule
---@field name string the module id
---@field description string
---@field defaults table
---@field db table its settings: writes take only keys in `defaults`, of the default's type; reading another key gives nil
---@field enabled boolean whether it is running now
---@field title? string
---@field category? string
---@field options? table[]
---@field notice? table[]
---@field actions? table[]
---@field colorRows? table[]
---@field perCharacter? table<string, boolean> setting keys saved per character
---@field OnEnable? fun(self: GearboxModule)
---@field OnDisable? fun(self: GearboxModule)
---@field OnOptionChanged? fun(self: GearboxModule, key: string, value: any)
---@field IsAvailable? fun(self: GearboxModule): boolean
local Module = {}
Module.__index = Module

-- fn(event, ...) for `event` while the module is on. Add from OnEnable.
---@param event string
---@param fn fun(event: string, ...)
---@return boolean registered
function Module:On(event, fn)
    if not self.enabled or not Kit.HasEvent(event) then return false end
    local list = addHandler(handlers[event], self, fn)
    if not list then return true end
    if not handlers[event] or #handlers[event] == 0 then dispatcher:RegisterEvent(event) end
    handlers[event] = list
    return true
end

-- A unit event for one or two units: fn(event, unit, ...). units is a list, even for one unit.
---@param event string
---@param units string[] one or two unit tokens, e.g. { "player" } or { "player", "pet" }
---@param fn fun(event: string, unit: string, ...)
---@return boolean registered
function Module:OnUnit(event, units, fn)
    assert(type(units) == "table" and units[1], "module:OnUnit(event, { unit, unit2 }, fn)")
    if not self.enabled or not Kit.HasEvent(event) then return false end
    local key = event .. "|" .. units[1] .. "|" .. (units[2] or "")
    local frame = unitFrames[key]
    if not frame then
        frame = CreateFrame("Frame")
        frame.list = {}
        frame:SetScript("OnEvent", function(f, e, ...)
            local list = f.list
            for i = 1, #list do
                local entry = list[i]
                if entry[1].enabled then Kit.Timed(entry[1], e, call, entry[2], e, ...) end
            end
        end)
        unitFrames[key] = frame
    end
    local list = addHandler(frame.list, self, fn)
    if not list then return true end
    if #frame.list == 0 then frame:RegisterUnitEvent(event, units[1], units[2]) end
    frame.list = list
    return true
end

local function offAll(module)
    for event, list in pairs(handlers) do
        local out = removeHandlers(list, module)
        if #out ~= #list then
            handlers[event] = out
            if #out == 0 then dispatcher:UnregisterEvent(event) end
        end
    end
    for _, frame in pairs(unitFrames) do
        local out = removeHandlers(frame.list, module)
        if #out ~= #frame.list then
            frame.list = out
            if #out == 0 then frame:UnregisterAllEvents() end
        end
    end
end

-- Hooks -------------------------------------------------------------------------------------------
-- hooksecurefunc and HookScript can't be undone, so each (target, method) is hooked once per module
-- and does nothing while the module is off. Hooking it again replaces the module's function: a
-- module that passes a new function from each OnEnable (an inline closure) still runs it once.

local hooked = setmetatable({}, { __mode = "k" }) -- target -> { [method .. module] = { fn } }

local function hookOnce(module, target, method, fn, install)
    local done = hooked[target]
    if not done then
        done = {}
        hooked[target] = done
    end
    local key = tostring(method) .. tostring(module)
    local slot = done[key]
    if slot then
        slot.fn = fn
        return
    end
    slot = { fn = fn }
    done[key] = slot
    local what = type(method) == "string" and method or "tooltip"
    install(function(...)
        if module.enabled then Kit.Timed(module, what, call, slot.fn, ...) end
    end)
end

-- module:Hook("GlobalFunction", fn) or module:Hook(object, "Method", fn). Does nothing when the
-- function isn't on this client.
---@param target string|table a global function's name, or an object
---@param method string|function the object's method name, or fn for a global
---@param fn? function
function Module:Hook(target, method, fn)
    if type(target) == "string" then
        target, method, fn = _G, target, method
    end
    if type(target) ~= "table" or type(target[method]) ~= "function" then return end
    hookOnce(self, target, method, fn, function(hook)
        if target == _G then
            hooksecurefunc(method, hook)
        else
            hooksecurefunc(target, method, hook)
        end
    end)
end

---@param frame Frame
---@param script string
---@param fn function
function Module:HookScript(frame, script, fn)
    if not frame then return end
    hookOnce(self, frame, "script:" .. script, fn, function(hook)
        frame:HookScript(script, hook)
    end)
end

-- Tooltip post calls run in the order they were added. Other addons add theirs at their login
-- (Syndicator's Inventory lines), after this file loads, so one post call per kind is added
-- here, at load, and runs every module's in turn: our lines come before theirs.
local postCalls = {}
local function postCallList(kind)
    local list = postCalls[kind]
    if list then return list end
    list = {}
    postCalls[kind] = list
    TooltipDataProcessor.AddTooltipPostCall(kind, function(tooltip, data)
        if tooltip and tooltip.IsForbidden and tooltip:IsForbidden() then return end
        ns.Kit.ItemTooltip.Start(tooltip)
        for _, hook in ipairs(list) do hook(tooltip, data) end
    end)
    return list
end
if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    for _, kind in ipairs({ Enum.TooltipDataType.Item, Enum.TooltipDataType.Unit }) do
        if kind then postCallList(kind) end
    end
end

-- fn(tooltip, data) after the game fills in a tooltip of `kind` (Enum.TooltipDataType).
---@param kind integer Enum.TooltipDataType
---@param fn fun(tooltip: GameTooltip, data: table)
function Module:TooltipPostCall(kind, fn)
    if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and kind) then return end
    hookOnce(self, TooltipDataProcessor, kind, fn, function(hook)
        local list = postCallList(kind)
        list[#list + 1] = hook
    end)
end

-- fn(tooltip, data) on every item tooltip, while the module is on.
---@param fn fun(tooltip: GameTooltip, data: table)
function Module:OnItemInfo(fn)
    if Enum and Enum.TooltipDataType then
        self:TooltipPostCall(Enum.TooltipDataType.Item, fn)
    end
end

-- A chat line the module shows by itself, unless the player turned its Chat Messages off.
---@param message string
function Module:Print(message)
    if self.db.chat ~= false then
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99" .. (self.title or self.name) .. ":|r " .. message)
    end
end

-- Registering -------------------------------------------------------------------------------------

-- Makes a module while its file loads. `defaults` holds its settings; `enabled` is false unless
-- given. Returns the module, never nil: a bad or reused name is an error here. One
-- registered after PLAYER_LOGIN isn't started by itself, nor on the Settings pages.
---@param name string the module id: a saved-data key, never renamed
---@param description string
---@param defaults table its settings and their defaults; `enabled` is false unless given
---@return GearboxModule
function ns.Register(name, description, defaults)
    assert(type(name) == "string" and not byName[name], "ns.Register: a new module name")
    local own = copy(defaults)
    if own.enabled == nil then own.enabled = false end
    local module = setmetatable({
        name = name,
        description = description,
        defaults = own,
        enabled = false,
    }, Module)
    module.db = newSettings(module)
    modules[#modules + 1] = module
    byName[name] = module
    return module
end

---@return GearboxModule[]
function ns.Modules()
    return modules
end

---@param name string
---@return GearboxModule|nil
function ns.Module(name)
    return byName[name]
end

-- Other addons ------------------------------------------------------------------------------------

local resync -- defined under "On and off"

-- Who does a job another addon also does: the player's choice. A module's notice about another
-- addon (`addon`, `waits`) is also a "Leave This to <addon>" checkbox on the module, listed while
-- that notice applies (Core/Settings/Settings.lua). Checked, the module waits; unchecked, it does
-- the job too. Unset, it keeps what the notice says: an addon it `waits` for gets the job, one it
-- only overlaps doesn't. Saved account-wide in ForeverGearboxDB.leaveTo["<module>@<addon>"].
-- A notice with `choice = false` is only a note (no checkbox; the module runs).
--   ns.LeftTo(module, addon)            whether the job is left to that addon
--   ns.SetLeftTo(module, addon, on)     sets it and restarts the module

local function leaveDefault(module, addon)
    for _, notice in ipairs(type(module.notice) == "table" and module.notice or {}) do
        if type(notice) == "table" and notice.addon == addon then return notice.waits == true end
    end
    return false
end
ns.LeaveDefault = leaveDefault

---@param module GearboxModule
---@param addon string
---@return boolean
function ns.LeftTo(module, addon)
    local saved = ns.DB().leaveTo[module.name .. "@" .. addon]
    if saved == nil then return leaveDefault(module, addon) end
    return saved == true
end

---@param module GearboxModule
---@param addon string
---@param on boolean
function ns.SetLeftTo(module, addon, on)
    on = on and true or false
    local key = module.name .. "@" .. addon
    if on == leaveDefault(module, addon) then
        ns.DB().leaveTo[key] = nil
    else
        ns.DB().leaveTo[key] = on
    end
    resync(module)
end

-- Whether another addon does this module's job now and the player left it to that addon: a notice
-- the module overlaps with (not one it `waits` for: ns.Replaces and the module's own checks handle
-- those).
---@param module GearboxModule
---@return boolean
function ns.TakenOver(module)
    for _, notice in ipairs(type(module.notice) == "table" and module.notice or {}) do
        if type(notice) == "table" and notice.addon and not notice.waits and notice.choice ~= false
            and ns.LeftTo(module, notice.addon) then
            -- A shown() that errors is reported once and counts as not applying: the module keeps running.
            local ok, applies = true, true
            if notice.shown then ok, applies = Kit.CallOnce(notice.shown) end
            if ok and applies then return true end
        end
    end
    return false
end

-- On and off --------------------------------------------------------------------------------------

local function wanted(module)
    return module.db.enabled == true and not ns.TakenOver(module)
        and (module.IsAvailable == nil or call(module.IsAvailable, module) ~= false)
end

local function start(module)
    if module.enabled then return end
    module.enabled = true
    local clock = debugprofilestop
    local at = clock and clock()
    call(module.OnEnable, module)
    if at then Kit.NoteStartup(module.name, clock() - at) end
end

local function stop(module)
    if not module.enabled then return end
    -- Off first: OnDisable's own refreshes must already see the module as off.
    module.enabled = false
    module._stops = (module._stops or 0) + 1 -- Kit.After's calls from before this stop don't run
    call(module.OnDisable, module)
    offAll(module)
    for _, timer in ipairs(module._timers or {}) do timer:Cancel() end
    for _, cleanup in ipairs(module._cleanup or {}) do call(cleanup) end
end

-- What the Kit made for a module (marks, map layers, Edit Mode boxes) to undo when it turns off.
---@param module GearboxModule
---@param fn function
function ns.OnModuleStop(module, fn)
    module._cleanup = module._cleanup or {}
    module._cleanup[#module._cleanup + 1] = fn
end

-- Brings a module in line with its setting: on when the player wants it and nothing stands in.
local function sync(module)
    if not started then return end
    Kit.AfterCombat(function()
        if wanted(module) then start(module) else stop(module) end
    end)
end

-- Stops a module and starts it again if it is still wanted (a choice of who does its job changed).
-- After combat, as a module starting or stopping may touch protected frames.
---@param module GearboxModule
resync = function(module)
    if not started or byName[module.name] ~= module then return end
    Kit.AfterCombat(function()
        stop(module)
        if wanted(module) then start(module) end
    end)
end

-- Turns a module on or off for good (the Settings page's checkbox).
---@param module GearboxModule
---@param on boolean
function ns.SetEnabled(module, on)
    on = on and true or false
    if on == module.defaults.enabled then
        module.db.enabled = nil -- back to the default, so a later default change reaches it
    else
        module.db.enabled = on
    end
    sync(module)
end

-- Changes one setting as the Settings page does, and tells the module.
---@param module GearboxModule
---@param key string
---@param value any
function ns.SetOption(module, key, value)
    module.db[key] = value
    if module.enabled and module.OnOptionChanged then
        call(module.OnOptionChanged, module, key, module.db[key])
    end
end

-- Saved option values a module no longer accepts go back to the default: a choice that is gone,
-- a slider value out of range.
local function checkSaved(module)
    for _, option in ipairs(module.options or {}) do
        local key = option.key
        local value = key and savedValue(module, key)
        if value ~= nil then
            if option.choices then
                local ok = false
                for _, choice in ipairs(option.choices) do ok = ok or choice[1] == value end
                if not ok then module.db[key] = nil end
            elseif option.min and option.max then
                if type(value) ~= "number" then
                    module.db[key] = nil
                elseif value < option.min or value > option.max then
                    module.db[key] = math.max(option.min, math.min(option.max, value))
                end
            elseif type(value) ~= type(module.defaults[key]) then
                module.db[key] = nil
            end
        end
    end
end

-- For the offline tests (tests/stubs/host.lua) only: deliver an event to the modules' handlers as
-- the game would (unit filters aside), and turn one module off at once.
ns.Test.Host = {
    SavedValue = savedValue,
    CheckSaved = checkSaved,
    Dispatch = function(event, ...)
        for _, entry in ipairs(handlers[event] or {}) do
            if entry[1].enabled then call(entry[2], event, ...) end
        end
        for key, frame in pairs(unitFrames) do
            if key:match("^([^|]+)") == event then
                for _, entry in ipairs(frame.list) do
                    if entry[1].enabled then call(entry[2], event, ...) end
                end
            end
        end
    end,
    Stop = stop,
}

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event, name)
    if event == "ADDON_LOADED" then
        if name ~= ADDON then return end
        self:UnregisterEvent("ADDON_LOADED")
        loaded = true
        ns.DB()
        ns.CharDB()
        -- Anything a file wrote before the saved variables were there.
        for moduleName, values in pairs(pending) do
            local module = byName[moduleName]
            for key, value in pairs(values) do
                if savedValue(module, key) == nil then store(module, key)[key] = value end
            end
        end
        pending = {}
        return
    end
    self:UnregisterEvent("PLAYER_LOGIN")
    started = true
    for _, module in ipairs(modules) do
        checkSaved(module)
        sync(module)
    end
end)
