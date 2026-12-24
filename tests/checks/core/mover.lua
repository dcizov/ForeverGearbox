-- Edit Mode boxes (Core/Mover.lua) without the dialog: placing a frame, reading where it is, and the
-- arrow keys' nudge (Shift: 10 at a time; never in combat).
local EM = ns.Kit.EditMode
local M = ns.Test.Mover

local f = CreateFrame("Frame")
f._scale = 2
EM.Place(f, 100, -40)
local p = f._point
check(p and p[1] == "CENTER" and p[2] == UIParent and p[3] == "CENTER" and p[4] == 50 and p[5] == -20,
  "mover: a frame is placed at its offset from the screen's center, in its own scale")

local oldCenter = UIParent._center
UIParent._center = { 500, 300 }
f._center = { 620, 250 }
local x, y = M.Offset(f)
check(x == 120 and y == -50, "mover: where a frame is, as an offset from the screen's center")
local unplaced = CreateFrame("Frame")
check(M.Offset(unplaced) == nil, "mover: nowhere for a frame not on screen yet")

local applied = 0
local info = { module = { db = { x = 10, y = 20 } }, frame = f, apply = function() applied = applied + 1 end }
check(M.Nudge(info, "LEFT") and info.module.db.x == 9 and info.module.db.y == 20 and applied == 1,
  "mover: an arrow key moves the box one step and the module places it")
local oldShift = IsShiftKeyDown
function IsShiftKeyDown() return true end
check(M.Nudge(info, "UP") and info.module.db.y == 30, "mover: with Shift, ten steps")
IsShiftKeyDown = oldShift
info.module.db.x, info.module.db.y = nil, nil
check(M.Nudge(info, "RIGHT") and info.module.db.x == 121 and info.module.db.y == -50,
  "mover: a box never moved starts from where its frame is")
check(not M.Nudge(info, "SPACE") and not M.Nudge(nil, "LEFT"), "mover: other keys, or no box, move nothing")
COMBAT = true
check(not M.Nudge(info, "LEFT") and info.module.db.x == 121, "mover: nothing moves in combat")
COMBAT = false
UIParent._center = oldCenter
