-- Draws webs and marks on the VISE HUD, and the spider as thick lines when there is no 3D model.
-- Sketch.build runs in vise.on_tick because it calls natives; Sketch.hud only draws.
-- Lines have no depth: the spider shows through walls.

local Gait = require("@/gait")

local Sketch = {}

local MAX_THICKNESS = 64
local LEG_EDGE = { 0.45, 0.30, 0.20 }
local LEG_FILL = { 0.10, 0.07, 0.06 }
local BODY = { 0.16, 0.11, 0.09 }
local BACK = { 0.62, 0.12, 0.08 }
local EYE = { 1.0, 0.15, 0.10 }

local strokes = {} -- { x1, y1, x2, y2, width_in_screen_heights, color }
local dots = {} -- { x, y, size_in_screen_heights, color }
local out_x, out_y = buffer.create(8), buffer.create(8)

local function finite(n)
    return type(n) == "number" and n - n == 0
end

-- Screen place (0..1) of a world point, or nil when it is off screen.
local function project(p)
    local ok, seen = pcall(vise.native.call, "GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD",
        "v3,buf,buf->b", p[1], p[2], p[3], out_x, out_y)
    if not ok or seen ~= true then return nil end
    local x, y = buffer.readf32(out_x, 0), buffer.readf32(out_y, 0)
    if not (finite(x) and finite(y)) then return nil end
    return x, y
end

-- Height of the body's cross-section rings: { forward, half width, half height, up }.
local HEAD = { { 0.95, 0.22, 0.16, 0.0 }, { 0.65, 0.42, 0.30, 0.03 }, { 0.2, 0.52, 0.34, 0.05 }, { -0.25, 0.3, 0.22, 0.05 } }
local ABDOMEN = { { -0.35, 0.28, 0.24, 0.1 }, { -0.8, 0.72, 0.6, 0.22 }, { -1.35, 0.85, 0.7, 0.28 }, { -1.9, 0.62, 0.5, 0.2 }, { -2.3, 0.15, 0.14, 0.1 } }

function Sketch.clear()
    strokes, dots = {}, {}
end

-- `camera`: where the picture is taken from, `fov`: vertical, in degrees. `strands`: threads
-- { points, width (metres), color }, drawn behind the spider; `marks`: dots { at, size, color }.
-- `bare`: without the spider itself.
function Sketch.build(s, camera, fov, strands, marks, bare)
    local new_strokes, new_dots = {}, {}
    local half_view = math.tan(math.rad(fov) / 2) * 2

    local function size_at(p, metres)
        return metres / (math.max(0.5, Gait.len(Gait.sub(p, camera))) * half_view)
    end
    local function stroke(a, b, metres, color)
        local x1, y1 = project(a)
        if x1 == nil then return end
        local x2, y2 = project(b)
        if x2 == nil then return end
        table.insert(new_strokes, { x1, y1, x2, y2, size_at(a, metres), color })
    end

    -- Each point is projected once, then joined around the ring and to the ring before it.
    local function hull(rings, sides)
        local last = nil
        for _, ring in ipairs(rings) do
            local row = {}
            for i = 1, sides do
                local a = (i - 0.5) / sides * 2 * math.pi
                local p = Gait.to_world(s, math.cos(a) * ring[2], ring[1], ring[4] + math.sin(a) * ring[3])
                local x, y = project(p)
                -- The top of the abdomen carries a red mark.
                row[i] = { x, y, size_at(p, 0.3), (rings == ABDOMEN and math.sin(a) > 0.9) and BACK or BODY }
            end
            for i = 1, sides do
                local p, q = row[i], row[i % sides + 1]
                if p[1] and q[1] then table.insert(new_strokes, { p[1], p[2], q[1], q[2], p[3], BODY }) end
                local r = last and last[i]
                if r and r[1] and p[1] then table.insert(new_strokes, { r[1], r[2], p[1], p[2], p[3], p[4] }) end
            end
            last = row
        end
    end

    for _, strand in ipairs(strands or {}) do
        local x1, y1 = nil, nil
        for _, p in ipairs(strand.points) do
            local x2, y2 = project(p)
            if x1 and x2 then table.insert(new_strokes, { x1, y1, x2, y2, size_at(p, strand.width), strand.color }) end
            x1, y1 = x2, y2
        end
    end
    for _, mark in ipairs(marks or {}) do
        local x, y = project(mark.at)
        if x then table.insert(new_dots, { x, y, size_at(mark.at, mark.size), mark.color }) end
    end

    strokes, dots = new_strokes, new_dots
    if bare then return end

    for _, leg in ipairs(s.legs) do
        stroke(leg.hip, leg.knee, 0.26, LEG_EDGE)
        stroke(leg.knee, leg.tip, 0.17, LEG_EDGE)
        stroke(leg.hip, leg.knee, 0.17, LEG_FILL)
        stroke(leg.knee, leg.tip, 0.09, LEG_FILL)
    end
    hull(ABDOMEN, 10)
    hull(HEAD, 8)

    -- Fangs and eyes only when the camera sees the face.
    if Gait.dot(Gait.sub(camera, s.pos), s.fwd) > 0 then
        for side = -1, 1, 2 do
            stroke(Gait.to_world(s, side * 0.13, 0.95, -0.08), Gait.to_world(s, side * 0.09, 1.1, -0.42), 0.1, LEG_EDGE)
            for i, eye in ipairs({ { 0.08, 0.98, 0.1 }, { 0.2, 0.9, 0.14 }, { 0.1, 0.9, 0.24 }, { 0.26, 0.78, 0.26 } }) do
                local p = Gait.to_world(s, side * eye[1], eye[2], eye[3])
                local x, y = project(p)
                if x then table.insert(new_dots, { x, y, size_at(p, i == 1 and 0.12 or 0.08), EYE }) end
            end
        end
    end
end

function Sketch.hud()
    local w, h = vise.ui.viewport_size()
    if w <= 0 or h <= 0 then return end
    for _, l in ipairs(strokes) do
        local c = l[6]
        vise.ui.draw_line(l[1] * w, l[2] * h, l[3] * w, l[4] * h, c[1], c[2], c[3], 1,
            math.max(1, math.min(MAX_THICKNESS, l[5] * h)))
    end
    for _, d in ipairs(dots) do
        local size, c = math.max(2, d[3] * h), d[4]
        vise.ui.draw_rect(d[1] * w - size / 2, d[2] * h - size / 2, size, size, c[1], c[2], c[3], 1, size / 2)
    end
end

return Sketch
