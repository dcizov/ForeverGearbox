-- Helpers the check files share (loaded by run.lua after the stubs, before the addon).

-- Whether a module's notice with this text is shown.
function noticeShown(m, text)
  for _, n in ipairs(m.notice or {}) do if n.text == text then return n.shown == nil or n.shown() and true or false end end
end

-- A module's option entry by setting key.
function option(m, key) for _, o in ipairs(m.options or {}) do if o.key == key then return o end end end

-- Runs the queued timers due by time t (the fake clock's `now`, stubs/game.lua), in time order,
-- and leaves the clock at t; later ones stay queued.
function runUntil(t)
  for _ = 1, 10000 do
    table.sort(timers, function(a, b) return a.t < b.t end)
    local x = timers[1]
    if not x or x.t > t then break end
    table.remove(timers, 1); now = math.max(now, x.t); if not x.cancelled then x.fn() end
  end
  now = math.max(now, t)
end

-- A deep copy of a value (tables copied all the way down; no cycles).
function deepcopy(v)
  if type(v) ~= "table" then return v end
  local c = {}
  for k, x in pairs(v) do c[k] = deepcopy(x) end
  return c
end

-- The first frame made so far that pred(frame) accepts.
function find(pred) for _, f in ipairs(FRAMES) do if pred(f) then return f end end end

-- The game's functions as they are now, for restoreGame: global functions, and those in the API's
-- tables (C_Item, Settings, ...: names in CamelCase; the UPPER_CASE state tables are left alone).
function snapshotGame()
  local snap = { hooks = #HOOKS, places = {} }
  local function keep(t, k, v) snap.places[#snap.places + 1] = { t = t, k = k, v = v } end
  for name, v in pairs(_G) do
    if type(v) == "function" then
      keep(_G, name, v)
    elseif type(v) == "table" and type(name) == "string" and name:match("^%u.*%l") and not getmetatable(v) then
      local api = false
      for k, fn in pairs(v) do if type(fn) == "function" then keep(v, k, fn); api = true end end
      if api then keep(_G, name, v) end
    end
  end
  return snap
end

-- Puts back every function a check file replaced or removed since `snap`. Hooks made meanwhile stay:
-- a module hooks a function once and counts on it. Functions the file added stay too.
function restoreGame(snap)
  local hooks = {}
  for i = snap.hooks + 1, #HOOKS do
    local h = HOOKS[i]
    hooks[h.t] = hooks[h.t] or {}
    hooks[h.t][h.m] = hooks[h.t][h.m] or {}
    table.insert(hooks[h.t][h.m], h.f)
  end
  for _, p in ipairs(snap.places) do
    local since = hooks[p.t] and hooks[p.t][p.k]
    if p.t[p.k] ~= p.v or since then
      local v = p.v
      for _, f in ipairs(since or {}) do v = hooked(v, f) end
      p.t[p.k] = v
    end
  end
end
