-- What lies beyond the round hall under the road (lair.luau): tunnels that lead to a cistern, an engine
-- room and a tall hall with a heap of old things, and on from there, so that one can go round.
-- Call from vise.on_tick or on_unload only.
--
--              heap (0, 23)                  x, y in metres from the middle of the round hall, y the
--         +----( )----+                      way he looks when he comes in; the same as in lair.luau.
--         |     |     |                      Models: model/tunnels.py, and for the tall hall those of
--    engine --- hall --- cistern             model/sewer.py once more.
--
-- These parts are a set of their own: without them the round hall stays what it was, its gates barred.

local Parts = require("@/parts")

local Tunnels = {}

local UP = { 0, 0, 1 }
-- As in model/sewer.py: radius, height of the wall, of the dome over it, of the shaft; the ring of water.
local ROOM, WALL, RISE, HOLE = 7.0, 3.2, 3.0, 0.9
local POOL_IN, POOL_OUT, POOL_DEEP, POOL_EDGE = 4.6, 5.6, 0.36, 0.15
-- As in model/tunnels.py.
local HALF, KNEE, LONG, BEND, TURN = 1.4, 1.4, 3.0, 5.0, math.pi / 6
local BAY, SPRING, CROWN, HIGH, HUB, HEAP, TOP = 4.0, 2.3, 3.9, 3.28, 1.75, 3.3, 4.1
local EDGE = 6.3 -- metres: how far from the middle of a round hall he goes
local NARROW, IN_WALL = 0.55, 0.75 -- how far beside the middle of a tunnel; how near the walls of the other rooms
local POND, BED = -0.12, -0.42 -- the water of the cistern, and what he stands on in it
local QUARTER = math.pi / 2
local HOARD = { 0, 23 } -- the middle of the tall hall
local CISTERN = { 16, -6, 28, 6 } -- x and y from, x and y to
local ENGINE = { -24, -2, -16, 6 }
local BOAT = { 25.2, 0.5, 0.45 } -- x, y, how it is turned

Tunnels.EDGE = EDGE
Tunnels.CENTRES = { HOARD, { 22, 0 }, { -20, 2 } }
-- Where the middle of a part is, seen from what it is made round (MIDDLE in model/sewer.py and
-- model/tunnels.py): its origin lies there, or the game does not find it.
local MIDDLE = {
    sw_wall = { 0, 6.8, 1.45 }, sw_mouth = { 0, 8.1, 1.45 }, sw_bars = { 0, 8.1, 1.45 }, sw_dome = { 0, 4.1, 4.85 },
    sw_pillar = { 0, 6.85, 1.64 }, sw_arch = { 0, 5.2, 5.1 },
    sw_floor = { 0, 3.65, -0.3 }, sw_shaft = { 0, 0, 7.1 }, sw_sky = { 0, 0, 8.1 },
    tn_tube = { 0, 0, 1.35 }, tn_bend = { 0, 4.9, 1.35 }, tn_door = { 0, 6.8, 1.5 }, tn_high = { 0.2, 6.75, 1.6 },
    tn_gate = { 0, 0.05, 1.9 }, tn_bay = { 0, 0.05, 1.9 }, tn_vault = { 0, 0, 3.1 }, tn_column = { 0, 0, 0.95 },
    tn_slabs = { 0, 0, -0.1 }, tn_fan = { 0, 0.45, 1.9 }, tn_glow = { 0, 0.95, 1.75 }, tn_boiler = { 0.44, -0.9, 1.95 },
    tn_fire = { 0, -1.7, 0.75 }, tn_pipes = { 0, -0.25, 1.35 }, tn_steps = { 0, 0.55, -0.2 }, tn_boat = { 0, 0, 0.2 },
    tn_heap = { 0, 1.7, 1.8 }, tn_pile = { 0, 1.7, 1.8 }, tn_crown = { 0, 0, 4.7 },
}

-- A list of pieces for Parts.new, and where the ones that never move are.
function Tunnels.plan()
    local plan = { pieces = {}, fixed = {}, of = {} } -- fixed: piece number -> { turned to the right, x, y, z }; of: numbers by name
    -- `turn`: how it is turned to the right, radians; without it the piece is placed later.
    function plan.piece(model, turn, x, y, z)
        table.insert(plan.pieces, { model = model })
        local number = #plan.pieces
        plan.of[model] = plan.of[model] or {}
        table.insert(plan.of[model], number)
        if turn then
            local m = MIDDLE[(model:gsub("_%d$", ""))] or { 0, 0, 0 }
            local c, k = math.cos(turn), math.sin(turn)
            plan.fixed[number] = { turn, (x or 0) + m[1] * c + m[2] * k, (y or 0) - m[1] * k + m[2] * c, (z or 0) + m[3] }
        end
        return number
    end
    -- `spot`: a place in the rooms, in the world; `way`: a direction.
    function plan.put(set, spot, way)
        for number, p in pairs(plan.fixed) do
            local c, k = math.cos(p[1]), math.sin(p[1])
            set.place(number, spot(p[2], p[3], p[4]), way(c, -k), way(k, c), UP)
        end
    end
    return plan
end

local plan = Tunnels.plan()
local piece = plan.piece
local LAMPS = {} -- { x, y, z, colour, range, power, far = seen from so many metres, kind }
local BLOCKS = {} -- { x, y, r }: what he walks round
local COLUMNS = {}
local TUBES = {} -- the straight tunnels: { x0, y0, x1, y1, along = 1 or 2 }
local BENDS = {} -- { x, y, from, to }: angles to the right of +y

local WARM, CANDLE, DAY, FIRE, DEEP_GREEN = { 255, 205, 150 }, { 255, 185, 120 }, { 150, 185, 205 }, { 255, 140, 60 }, { 60, 200, 130 }
local function lamp(x, y, z, colour, range, power, far, kind)
    table.insert(LAMPS, { x, y, z, colour, range, power, far = far or 14, kind = kind })
end

-- The small ones first: they come first.
local function on_wall(x, y, z, turn, kind) -- a lamp in a cage; the wall is where `turn` points to
    piece("tn_lamp", turn, x, y, z)
    piece("tn_cage", turn, x, y, z)
    lamp(x - 0.55 * math.sin(turn), y - 0.55 * math.cos(turn), z, WARM, 14, 120, nil, kind)
end
on_wall(1.33, 11.5, 1.85, QUARTER)
on_wall(11.5, -1.33, 1.85, math.pi, "bad")
on_wall(-11.5, 1.33, 1.85, 0)
for _, side in ipairs({ 1, -1 }) do
    on_wall(side * 19.33, 9, 1.85, side * QUARTER)
    on_wall(side * 19.33, 15, 1.85, side * QUARTER, side < 0 and "bad" or nil)
    on_wall(side * (13 + 6.33 * math.sin(math.pi / 4)), 18 + 6.33 * math.cos(math.pi / 4), 1.85, side * math.pi / 4)
    on_wall(side * 10, 24.33, 1.85, 0, side > 0 and "bad" or nil)
end
on_wall(28, 0, 2.3, QUARTER)
on_wall(22, 6, 2.3, 0, "bad")
on_wall(22, -6, 2.3, math.pi)
on_wall(-16, 4, 2.3, QUARTER)

local function straight(x, y, turn, count) -- from x, y on
    local dx, dy = math.sin(turn), math.cos(turn)
    local far = count * LONG
    table.insert(TUBES, { math.min(x, x + dx * far), math.min(y, y + dy * far), math.max(x, x + dx * far), math.max(y, y + dy * far), along = math.abs(dx) > 0.5 and 1 or 2 })
    for i = 0, count - 1 do
        -- Its two pipes are on the left. In the ways round they must be on the inner side, as in the bends.
        local look = turn
        if y > 5 and dy > 0.5 and x < -1 then look = math.pi elseif y > 20 then look = -QUARTER end
        piece("tn_tube", look, x + dx * (i + 0.5) * LONG, y + dy * (i + 0.5) * LONG)
    end
end
straight(0, 7, 0, 3)
straight(7, 0, QUARTER, 3)
straight(-7, 0, -QUARTER, 3)
for _, side in ipairs({ 1, -1 }) do
    straight(side * 18, 6, 0, 4)
    for i = 0, 2 do piece("tn_bend", side * (i + 0.5) * TURN, side * 13, 18) end
    table.insert(BENDS, { side * 13, 18, side > 0 and 0 or -QUARTER, side > 0 and QUARTER or 0 })
    straight(side * 13, 23, -side * QUARTER, 2)
end

-- The ways out of the two round halls.
for _, k in ipairs({ 0, 1, 3 }) do piece("tn_door", k * QUARTER, 0, 0) end
for _, k in ipairs({ 1, 2, 3 }) do piece("tn_door", k * QUARTER, HOARD[1], HOARD[2]) end

-- A room made of bays. `walls`: what is in the wall instead of plain bricks, by "x,y" of its foot.
local function bays(room, walls)
    local x0, y0, x1, y1 = unpack(room)
    for x = x0 + BAY / 2, x1, BAY do
        for y = y0 + BAY / 2, y1, BAY do piece("tn_vault", 0, x, y) end
    end
    local function wall(x, y, turn) for _, model in ipairs(walls[x .. "," .. y] or { "tn_bay" }) do piece(model, turn, x, y) end end
    for x = x0 + BAY / 2, x1, BAY do wall(x, y1, 0) wall(x, y0, math.pi) end
    for y = y0 + BAY / 2, y1, BAY do wall(x1, y, QUARTER) wall(x0, y, -QUARTER) end
    for x = x0, x1, BAY do
        for y = y0, y1, BAY do
            piece("tn_column", 0, x, y)
            table.insert(COLUMNS, { x, y })
            table.insert(BLOCKS, { x, y, 0.9 })
        end
    end
end
bays(CISTERN, { ["16,0"] = { "tn_gate" }, ["18,6"] = { "tn_gate" } })
bays(ENGINE, { ["-16,0"] = { "tn_gate" }, ["-18,6"] = { "tn_gate" }, ["-24,0"] = { "tn_fan_1", "tn_fan_2", "tn_glow" },
    ["-22,6"] = { "tn_bay", "tn_boiler_1", "tn_boiler_2", "tn_boiler_3", "tn_fire" },
    ["-18,-2"] = { "tn_bay", "tn_pipes_1", "tn_pipes_2" }, ["-22,-2"] = { "tn_bay", "tn_pipes_1", "tn_pipes_2" } })
for _, x in ipairs({ -22, -18 }) do for _, y in ipairs({ 0, 4 }) do piece("tn_slabs", 0, x, y) end end
piece("tn_steps", QUARTER, 16, 0)
piece("tn_steps", math.pi, 18, 6)
local BLADES, WATER, BOWL = piece("tn_blades"), piece("tn_pond"), piece("sw_water")
local BOAT_PIECE, BOAT_CANDLES, BOAT_FLAMES = piece("tn_boat"), piece("sw_candles"), piece("sw_flames")

for _, k in ipairs({ -1, 1 }) do table.insert(BLOCKS, { BOAT[1] + k * 0.7 * math.sin(BOAT[3]), BOAT[2] + k * 0.7 * math.cos(BOAT[3]), 0.95 }) end
table.insert(BLOCKS, { -22, 5.05, 1.35 }) -- the boiler
table.insert(BLOCKS, { -20.75, 5.45, 0.75 }) -- its coal
table.insert(BLOCKS, { HOARD[1], HOARD[2], HEAP + 0.45 })

-- The tall hall.
for k = 0, 7 do piece("sw_floor", k * math.pi / 4, HOARD[1], HOARD[2]) end
for _, k in ipairs({ 0, 1, 3, 5, 7 }) do for file = 1, 2 do piece("sw_wall_" .. file, k * math.pi / 4, HOARD[1], HOARD[2]) end end
for k = 0, 7 do piece("tn_high", k * math.pi / 4, HOARD[1], HOARD[2], HIGH) end
for k = 0, 7 do piece("sw_dome", k * math.pi / 4, HOARD[1], HOARD[2], HIGH) end
for file = 1, 5 do
    for k = 0, 1 do
        piece("tn_heap_" .. file, k * math.pi, HOARD[1], HOARD[2])
        piece("tn_pile_" .. file, k * math.pi + QUARTER, HOARD[1], HOARD[2])
    end
end
piece("tn_crown", 0, HOARD[1], HOARD[2])
piece("sw_shaft", 0, HOARD[1], HOARD[2], HIGH)
piece("sw_sky", 0, HOARD[1], HOARD[2], HIGH)
for i, c in ipairs({ { -4.55, 4.35 }, { 4.65, 4.2 }, { -5.0, -3.8 }, { 4.35, -4.5 } }) do
    piece("sw_candles", i, HOARD[1] + c[1], HOARD[2] + c[2])
    piece("sw_flames", i, HOARD[1] + c[1], HOARD[2] + c[2])
    table.insert(BLOCKS, { HOARD[1] + c[1], HOARD[2] + c[2], 0.55 })
    lamp(HOARD[1] + c[1], HOARD[2] + c[2], 0.95, CANDLE, 9, 26, nil, "candle")
end
-- Last what the rooms can best do without.
for k = 0, 7 do piece("sw_pillar", (k + 0.5) * math.pi / 4, HOARD[1], HOARD[2]) end
for k = 0, 7 do piece("sw_arch", (k + 0.5) * math.pi / 4, HOARD[1], HOARD[2], HIGH) end

-- What else gives light. Those that are seen through a whole tunnel are lit from far off.
lamp(HOARD[1], HOARD[2], HIGH + WALL + RISE - 1.0, DAY, 22, 620, 32)
lamp(HOARD[1] - 2.2, HOARD[2] - 3.6, 3.2, CANDLE, 15, 170, 32, "candle")
lamp(HOARD[1] + 2.6, HOARD[2] + 3.2, 3.2, CANDLE, 15, 150, 20, "candle")
lamp(-23.4, 0, HUB, DAY, 18, 420, 32, "fan")
lamp(-22, 4.0, 0.8, FIRE, 12, 120, 24, "fire")
lamp(BOAT[1], BOAT[2], 1.1, CANDLE, 14, 170, 30, "candle")
for _, p in ipairs({ { 18, -4 }, { 22, 0 }, { 22, 4 }, { 26, -4 } }) do lamp(p[1], p[2], 0.45, DEEP_GREEN, 8, 24, 16) end

local SPREAD = 9 -- metres between two of the same part while they are made
local Set = Parts.new("tunnels", "Tunnels model, build 2", "tunnels", plan.pieces, SPREAD)

Tunnels.BLOCKS = BLOCKS
Tunnels.stage, Tunnels.want, Tunnels.tick, Tunnels.ready = Set.stage, Set.want, Set.tick, Set.ready
Tunnels.remove, Tunnels.unload = Set.remove, Set.unload

function Tunnels.retry()
    if Set.stage() == "failed" then Set.retry(true) end
end

-- Puts everything there, and shows it.
function Tunnels.open(spot, way)
    plan.put(Set, spot, way)
    Set.show(true)
end

function Tunnels.close() Set.show(false) end

-- How far from the middle the dome is at a height above the floor of a round hall.
local STEEPEST = math.sin(math.acos(HOLE / ROOM))
function Tunnels.dome(z) return ROOM * math.sqrt(math.max(0, 1 - (math.max(0, z - WALL) / RISE * STEEPEST) ^ 2)) end

local function between(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- Where he can walk: boxes, bends, and the tall hall. The boxes of the tunnels reach into the rooms.
local WALK = { { ENGINE[1] + 0.8, ENGINE[2] + 1.0, ENGINE[3] - IN_WALL, ENGINE[4] - IN_WALL }, { CISTERN[1] + IN_WALL, CISTERN[2] + IN_WALL, CISTERN[3] - IN_WALL, CISTERN[4] - IN_WALL } }
local INTO = 1.15 -- metres
for _, t in ipairs(TUBES) do
    if t.along == 1 then table.insert(WALK, { t[1] - INTO, t[2] - NARROW, t[3] + INTO, t[4] + NARROW })
    else table.insert(WALK, { t[1] - NARROW, t[2] - INTO, t[3] + NARROW, t[4] + INTO }) end
end
-- But not further than the end where a bend goes on.
for _, w in ipairs(WALK) do
    if w[4] > 18 and w[2] > 4 and w[2] < 6 and math.abs(w[1]) > 10 then w[4] = 18 end
    if w[2] > 21 and w[3] > 13 then w[3] = 13 end
    if w[2] > 21 and w[1] < -13 then w[1] = -13 end
end

-- The place nearest to x, y where he can be outside the round hall, and how far it is.
function Tunnels.nearest(x, y)
    local best, bx, by = math.huge, x, y
    local function try(px, py)
        local d = (px - x) ^ 2 + (py - y) ^ 2
        if d < best then best, bx, by = d, px, py end
    end
    for _, w in ipairs(WALK) do try(between(x, w[1], w[3]), between(y, w[2], w[4])) end
    for _, b in ipairs(BENDS) do
        local dx, dy = x - b[1], y - b[2]
        local a = between(math.atan2(dx, dy), b[3], b[4])
        local r = between(dx * math.sin(a) + dy * math.cos(a), BEND - NARROW, BEND + NARROW)
        try(b[1] + r * math.sin(a), b[2] + r * math.cos(a))
    end
    local dx, dy = x - HOARD[1], y - HOARD[2]
    local r = math.sqrt(dx * dx + dy * dy)
    local k = r > EDGE and EDGE / r or 1
    try(HOARD[1] + dx * k, HOARD[2] + dy * k)
    return bx, by, math.sqrt(best)
end

-- How deep the ring of water is `r` metres from the middle of a round hall, and how much of a foot is in it.
function Tunnels.ring(r)
    local wet = between(math.min((r - POOL_IN) / POOL_EDGE, (POOL_OUT - r) / POOL_EDGE), 0, 1)
    return -POOL_DEEP * wet, wet
end

local function inside(room, x, y) return x > room[1] and x < room[3] and y > room[2] and y < room[4] end

-- The height of the ground there, and how much of a foot is in water.
function Tunnels.ground(x, y)
    if inside(CISTERN, x, y) then
        -- The landings before the two ways out.
        local d = math.min(math.abs(y) < 1.5 and x - CISTERN[1] or 9, math.abs(x - 18) < 1.5 and CISTERN[4] - y or 9)
        if d < 0.75 then return 0, 0 end
        if d < 1.12 then return -0.2, 1 end
        return BED, 1
    end
    local dx, dy = x - HOARD[1], y - HOARD[2]
    if dx * dx + dy * dy < ROOM * ROOM then return Tunnels.ring(math.sqrt(dx * dx + dy * dy)) end
    return 0, 0
end

-- The name of the room he is in; nil in a tunnel.
function Tunnels.room(x, y)
    if inside(CISTERN, x, y) then return "The cistern" end
    if inside(ENGINE, x, y) then return "The engine room" end
    if (x - HOARD[1]) ^ 2 + (y - HOARD[2]) ^ 2 < EDGE * EDGE then return "The hoard" end
    return nil
end

local function bow(t) return SPRING + (CROWN - SPRING) * math.sqrt(math.max(0, 1 - (t / (BAY / 2)) ^ 2)) end
local OFF = 0.3 -- metres the camera stays away from walls

local function in_tube(l, z)
    local w = HALF - OFF
    return z < KNEE and math.abs(l) < w or z >= KNEE and l * l + (z - KNEE) ^ 2 < w * w
end

-- Whether the camera may be there, z above the floor.
function Tunnels.clear(x, y, z)
    if z < 0.25 then return false end
    for _, t in ipairs(TUBES) do
        local a, l = t.along == 1 and x or y, t.along == 1 and y - t[2] or x - t[1]
        local lo, hi = t[t.along], t[t.along + 2]
        if a > lo - 1 and a < hi + 1 and in_tube(l, z) then return true end
    end
    for _, b in ipairs(BENDS) do
        local dx, dy = x - b[1], y - b[2]
        local a = math.atan2(dx, dy)
        if a > b[3] - 0.05 and a < b[4] + 0.05 and in_tube(math.sqrt(dx * dx + dy * dy) - BEND, z) then return true end
    end
    for _, room in ipairs({ CISTERN, ENGINE }) do
        if x > room[1] + OFF and x < room[3] - OFF and y > room[2] + OFF and y < room[4] - OFF then
            local u, v = (x - room[1]) % BAY - BAY / 2, (y - room[2]) % BAY - BAY / 2
            if z > math.max(bow(u), bow(v)) - OFF then return false end
            for _, c in ipairs(COLUMNS) do if (x - c[1]) ^ 2 + (y - c[2]) ^ 2 < 0.55 ^ 2 then return false end end
            return (x + 22) ^ 2 + (y - 5.05) ^ 2 > 1.1 ^ 2 -- not in the boiler
        end
    end
    local r = math.sqrt((x - HOARD[1]) ^ 2 + (y - HOARD[2]) ^ 2)
    if z > HIGH + WALL + RISE - 0.35 or r > (z < HIGH and ROOM or Tunnels.dome(z - HIGH + 0.25)) - 0.5 then return false end
    return r > HEAP * math.max(0, 1 - z / TOP) + 0.4 and (r > 1.7 or z > 6)
end

-- What moves: the fan, the water, the boat with its candles.
function Tunnels.move(age, spot, way)
    local a = age * 1.7
    local c, k = math.cos(a), math.sin(a)
    local right, up = way(0, 1), UP
    Set.place(BLADES, spot(ENGINE[1] - 0.25, 0, HUB), { right[1] * c, right[2] * c, -k }, way(-1, 0), { right[1] * k, right[2] * k, c })
    Set.place(WATER, spot(22 + 0.22 * math.sin(age * 0.21), 0.22 * math.cos(age * 0.17), POND + 0.01 * math.sin(age * 0.7)), way(1, 0), way(0, 1), UP)
    local flow = -age * 0.05
    Set.place(BOWL, spot(HOARD[1], HOARD[2], 0), way(math.cos(flow), -math.sin(flow)), way(math.sin(flow), math.cos(flow)), UP)
    -- The boat rocks a little and turns to and fro.
    local turn, tilt, dip = BOAT[3] + 0.06 * math.sin(age * 0.31), 0.035 * math.sin(age * 0.9), 0.02 * math.sin(age * 0.63 + 1)
    local s, o = math.sin(turn), math.cos(turn)
    local r, f = way(o * math.cos(tilt), -s * math.cos(tilt), -math.sin(tilt)), way(s * math.cos(dip), o * math.cos(dip), math.sin(dip))
    -- Square to each other.
    local d = r[1] * f[1] + r[2] * f[2] + r[3] * f[3]
    r = { r[1] - f[1] * d, r[2] - f[2] * d, r[3] - f[3] * d }
    local l = math.sqrt(r[1] ^ 2 + r[2] ^ 2 + r[3] ^ 2)
    r = { r[1] / l, r[2] / l, r[3] / l }
    local u = { r[2] * f[3] - r[3] * f[2], r[3] * f[1] - r[1] * f[3], r[1] * f[2] - r[2] * f[1] }
    local base = spot(BOAT[1], BOAT[2], POND + 0.03 + 0.012 * math.sin(age * 0.7))
    local function at(y, z) return { base[1] + f[1] * y + u[1] * z, base[2] + f[2] * y + u[2] * z, base[3] + f[3] * y + u[3] * z } end
    Set.place(BOAT_PIECE, at(0, MIDDLE.tn_boat[3]), r, f, u)
    Set.place(BOAT_CANDLES, at(0.05, 0.22), r, f, u)
    Set.place(BOAT_FLAMES, at(0.05, 0.22), r, f, u)
end

-- How bright a lamp is now, of 1.
local function flicker(kind, age, i)
    if kind == "candle" then return 1 + 0.2 * math.sin(age * 11 + i * 2) * math.sin(age * 7.3 + i) end
    if kind == "fire" then return 0.85 + 0.2 * math.sin(age * 5.1) + 0.12 * math.sin(age * 13.7) end
    if kind == "fan" then return 0.72 + 0.28 * math.sin(age * 1.7 * 5) end -- five blades go by
    if kind == "bad" then -- goes out for a moment, now and then
        local beat = (age + i * 1.7) % 5.3
        return beat < 0.35 and math.sin(beat * 71) > 0 and 0.15 or 1
    end
    return 1
end

-- The lamps that count for somebody at x, y: at most `most` of them, the brightest there first. Each is
-- { x, y, z, colour, range, power }. They fade in and out as he comes and goes.
function Tunnels.lamps(age, x, y, most)
    local list = {}
    for i, l in ipairs(LAMPS) do
        local share = between((l.far - math.sqrt((x - l[1]) ^ 2 + (y - l[2]) ^ 2)) / 3, 0, 1)
        if share > 0 then table.insert(list, { l[1], l[2], l[3], l[4], l[5], l[6] * share * flicker(l.kind, age, i), order = share * l.far - math.sqrt((x - l[1]) ^ 2 + (y - l[2]) ^ 2) }) end
    end
    table.sort(list, function(a, b) return a.order > b.order end)
    for i = #list, most + 1, -1 do list[i] = nil end
    return list
end

return Tunnels
