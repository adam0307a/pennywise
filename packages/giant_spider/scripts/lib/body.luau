-- The 3D spider: 26 objects of 12 models (model/build.py), placed on the Gait state every frame.
-- Call from vise.on_tick or on_unload only.

local Gait = require("@/gait")
local Parts = require("@/parts")
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local ABDOMEN_AT = { 0, -0.42, 0.10 } -- right, forward, up; as in model/shapes.py
local TAIL_RATE = 7 -- how fast the abdomen follows the body round

local PIECES = { { model = "gs_eyes", part = "head" } }
local LEG_PIECES = {} -- leg -> { upper piece, lower piece }
for leg = 1, 8 do
    LEG_PIECES[leg] = { #PIECES + 1, #PIECES + 2 }
    table.insert(PIECES, { model = "gs_femur" })
    table.insert(PIECES, { model = "gs_tibia" })
end
for i = 1, 5 do table.insert(PIECES, { model = "gs_head_" .. i, part = "head" }) end
for i = 1, 4 do table.insert(PIECES, { model = "gs_abdomen_" .. i, part = "abdomen" }) end

local Body = Parts.new("3D model", "3D model, build 3", "giant_spider", PIECES, 5)
Body.angles = Parts.angles

local tail = nil -- the direction the abdomen points in
local sides = {} -- leg -> its last sideways direction

-- Puts every piece where the spider `s` is now. False when there is no body to show.
function Body.put(s, dt)
    if not Body.ready(dt) then
        tail, sides = nil, {}
        return false
    end
    Body.show(true)

    -- The abdomen swings after the body, and breathes a little.
    tail = tail and norm(add(tail, sub(s.fwd, tail), 1 - math.exp(-TAIL_RATE * dt))) or s.fwd
    if dot(tail, s.fwd) < 0.8 then tail = norm(add(tail, s.fwd, 0.8)) end
    local f = norm(add(tail, s.up, 0.05 + 0.025 * math.sin(s.time * 1.7)))
    local r = norm(cross(f, s.up))
    local u = cross(r, f)
    local hang = Gait.to_world(s, ABDOMEN_AT[1], ABDOMEN_AT[2], ABDOMEN_AT[3])

    for i, p in ipairs(PIECES) do
        if p.part == "head" then Body.place(i, s.pos, s.right, s.fwd, s.up) end
        if p.part == "abdomen" then Body.place(i, hang, r, f, u) end
    end
    for i, leg in ipairs(s.legs) do
        -- Both parts turn about the same axis, square to the plane the leg bends in.
        local side = cross(sub(leg.tip, leg.hip), s.up)
        side = len(side) > 0.05 and norm(side) or sides[i] or s.right
        sides[i] = side
        for k, bone in ipairs({ { leg.hip, leg.knee }, { leg.knee, leg.tip } }) do
            local along = norm(sub(bone[2], bone[1]))
            local across = norm(add(side, along, -dot(side, along)))
            Body.place(LEG_PIECES[i][k], bone[1], across, along, cross(across, along))
        end
    end
    return true
end

return Body
