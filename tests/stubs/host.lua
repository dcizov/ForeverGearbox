-- Test glue around ForeverGearbox's own Host (Core/Host.lua) and Kit. Loaded by run.lua after
-- stubs/game.lua. The addon runs on its own code, as in game.
--
-- Section 1 fakes what the game gives that game.lua doesn't: the Settings API (recorded in
-- SETTINGS so checks can read the pages), EventRegistry, TooltipDataProcessor.
-- Section 3 (wrapKit, hostReady) runs from run.lua while the addon loads: it records what modules
-- hand the Kit (Edit Mode frames, item marks, map layers, tooltip lines) and gives the checks
-- their helpers (GB.modules, fire, enable, disable, opened).
--
-- Limits, compared with the game:
--   - fire() delivers to every handler of an event; OnUnit's unit filter isn't applied.
--   - Item marks: WALKS[module] holds each set's test as fn(icon, link, place), setting icon._mark;
--     the bag and merchant hooks in Core/ItemMarks.lua aren't driven.
--   - Map layers: MAPPINS(mapID) runs every shown layer's fill; Core/MapLayer.lua's pins aren't.
--   - Edit Mode: EDITREG[module] = { frame, apply, sample }; no boxes are dragged.
--   - Tooltips: TOOLTIPBY[module] is the function the module gave OnItemInfo; checks call it.

-- 1. Game APIs ------------------------------------------------------------------------------------

SETTINGS = { categories = {} } -- every category made, in order; SETTINGS.addon = the registered one
local function category(name, parent)
  local c = { name = name, parent = parent, elements = {} }
  function c:GetID() return name end
  table.insert(SETTINGS.categories, c)
  return c
end
local function element(cat, init) table.insert(cat.elements, init); return init end
local function initializer(kind, data)
  local i = { kind = kind, data = data, shown = {} }
  function i:AddShownPredicate(fn) table.insert(self.shown, fn) end
  function i:SetParentInitializer(parent, modify) self.parent, self.modify = parent, modify end
  function i:AddModifyPredicate(fn) self.modify = fn end
  function i:IsShown() for _, fn in ipairs(self.shown) do if not fn() then return false end end return true end
  return i
end
Settings = {
  VarType = { Boolean = "boolean", String = "string", Number = "number" },
  RegisterVerticalLayoutCategory = function(name) return category(name) end,
  RegisterVerticalLayoutSubcategory = function(parent, name) return category(name, parent) end,
  RegisterCanvasLayoutCategory = function(frame, name) local c = category(name); c.frame = frame; return c end,
  RegisterCanvasLayoutSubcategory = function(parent, frame, name) local c = category(name, parent); c.frame = frame; return c end,
  RegisterAddOnCategory = function(cat) SETTINGS.addon = cat end,
  RegisterProxySetting = function(cat, variable, kind, name, default, get, set)
    return { variable = variable, kind = kind, name = name, default = default, GetValue = get, SetValue = set }
  end,
  RegisterInitializer = function(cat, init) element(cat, init) end,
  CreateElementInitializer = function(template, data)
    local i = initializer("element", data); i.template = template
    function i:GetData() return self.data end
    return i
  end,
  CreateCheckbox = function(cat, setting, tooltip) return element(cat, initializer("checkbox", { setting = setting, tooltip = tooltip })) end,
  CreateColorSwatch = function(cat, setting, tooltip) return element(cat, initializer("color", { setting = setting, tooltip = tooltip })) end,
  CreateSlider = function(cat, setting, options, tooltip) return element(cat, initializer("slider", { setting = setting, options = options, tooltip = tooltip })) end,
  CreateDropdown = function(cat, setting, options, tooltip) return element(cat, initializer("dropdown", { setting = setting, options = options, tooltip = tooltip })) end,
  CreateSliderOptions = function(min, max, step)
    return { min = min, max = max, step = step, SetLabelFormatter = function(self, _, fn) self.format = fn end }
  end,
  CreateControlTextContainer = function()
    local data = {}
    return { Add = function(_, value, label) table.insert(data, { value = value, label = label }) end, GetData = function() return data end }
  end,
  OpenToCategory = function(id, scrollTo) SETTINGS.opened = { id, scrollTo } end,
}
function CreateSettingsListSectionHeaderInitializer(name, tooltip) return initializer("header", { name = name, tooltip = tooltip }) end
function CreateSettingsButtonInitializer(name, buttonText, click, tooltip) return initializer("button", { name = name, buttonText = buttonText, click = click, tooltip = tooltip }) end
MinimalSliderWithSteppersMixin = { Label = { Right = 2 }, Event = { OnValueChanged = 1, OnInteractStart = 2, OnInteractEnd = 3 } }
EventRegistry = { callbacks = {} }
function EventRegistry:RegisterCallback(event, fn) self.callbacks[event] = self.callbacks[event] or {}; table.insert(self.callbacks[event], fn) end
function EventRegistry:TriggerEvent(event, ...) for _, fn in ipairs(self.callbacks[event] or {}) do fn(...) end end
TooltipDataProcessor = { AddTooltipPostCall = function() end }
Enum.TooltipDataType = Enum.TooltipDataType or { Item = 0 }
SlashCmdList = SlashCmdList or {}

-- 3. Glue -----------------------------------------------------------------------------------------

GB = { modules = {}, order = {} }
EDITREG, WALKS, TOOLTIPBY, MAPLAYERS = {}, {}, {}, {}
walkFn = nil -- the last item-mark test made
opened = nil -- the module name ns.OpenSettings was last called with (true for the addon's page)
KEYDOWN = nil -- the Skip Key held: "shift", "ctrl" or "alt"

-- Called by run.lua once Core/ is loaded and before any module file: records what modules give
-- the Kit, then calls the real one.
function wrapKit()
  local Kit = ns.Kit
  local register = Kit.EditMode.Register
  Kit.EditMode.Register = function(m, frame, label, apply, onChange)
    EDITREG[m.name] = { frame = frame, apply = apply, sample = onChange }
    return register(m, frame, label, apply, onChange)
  end
  local newMarks = Kit.NewItemMarks
  Kit.NewItemMarks = function(test, m, look)
    local fn = function(icon, link, where) icon._mark = test(link, where) and true or false end
    WALKS[m.name] = WALKS[m.name] or {}
    table.insert(WALKS[m.name], fn)
    walkFn = fn
    return newMarks(test, m, look)
  end
  local newLayer = Kit.NewMapLayer
  Kit.NewMapLayer = function(fill, m, filter)
    local rec = { fill = fill, module = m, filter = filter, on = false }
    table.insert(MAPLAYERS, rec)
    local layer = newLayer(fill, m, filter)
    return {
      Enable = function() rec.on = true; return layer.Enable() end,
      Disable = function() rec.on = false; return layer.Disable() end,
      Refresh = function() return layer.Refresh() end,
    }
  end
  local addInfo = Kit.ItemTooltip.AddInfo
  Kit.ItemTooltip.AddInfo = function(tooltip, label, text, ...)
    note("TOOLTIP " .. tostring(label) .. ": " .. tostring(text))
    return addInfo(tooltip, label, text, ...)
  end
  Kit.IsKeyDown = function(key) return key ~= nil and key ~= "none" and KEYDOWN == key end
  GB.ItemTooltip = Kit.ItemTooltip
end

-- Called by run.lua after every file loaded, and by GB.NewModule.
function hostReady()
  for _, m in ipairs(ns.Modules()) do
    if not GB.modules[m.name] then
      GB.modules[m.name] = m
      table.insert(GB.order, m.name)
      m.OnItemInfo = function(self, fn)
        TOOLTIPBY[self.name] = fn
        return getmetatable(self).__index.OnItemInfo(self, fn)
      end
    end
  end
  realOpenSettings = realOpenSettings or ns.OpenSettings -- checks/host.lua tests the real one
  ns.OpenSettings = function(name) opened = name or true; return true end
end

-- A module made after login: Host keeps it, but neither starts it nor lists it in Settings.
function GB.NewModule(name, desc, defaults)
  local m = ns.Register(name, desc, defaults)
  hostReady()
  return m
end

-- The icons every shown layer puts on a map: { x, y, icon = info }.
function MAPPINS(mapID)
  local pins = {}
  for _, rec in ipairs(MAPLAYERS) do
    local shown = rec.on and rec.module.enabled and not (rec.filter and rec.module.db[rec.filter.key] == false)
    if shown then
      rec.fill(mapID, function(x, y, info) pins[#pins + 1] = { x = x, y = y, icon = info } end)
    end
  end
  return pins
end

-- A module turned on (OnEnable runs again even when it already is, as checks expect) and off
-- (Host drops its handlers, timers and Kit leftovers). fire() is an event as the game sends it.
function enable(m) m.enabled = true; if m.OnEnable then m:OnEnable() end end
function disable(m) ns.HostTest.Stop(m) end
function fire(e, ...) ns.HostTest.Dispatch(e, ...) end
