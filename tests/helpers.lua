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
