-- Walking on walls and ceilings. Pure logic: the caller passes ray(a, b) -> point, normal | nil,
-- with the normal facing back along the ray.
--
-- A climb is the point `at` on a surface, its normal `n` and the forward direction `f`. Each
-- step looks for a surface ahead (inner corner), under the next place, and round the edge.

local Gait = require("@/gait")
local add, sub, dot, len, norm, along = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.along

local Climb = {}

Climb.SPEED, Climb.FAST = 6, 10

local UP = { 0, 0, 1 }
local CHEST = 0.9 -- rays start this far off the surface
local AHEAD = 1.3 -- a surface this close ahead is climbed onto
local FLOOR = 0.75 -- a surface facing up more than this is walked on by the game itself
local WALL = 0.7 -- and one facing up less than this can be climbed
local EDGE_DEPTHS = { 0.6, 0.15, 1.2 } -- how far behind an edge to look; small for thin walls
local CAMERA_TURN = 1.2 -- turning the camera this far (radians) steers by it again
local PIECE = 0.6 -- metres
local MISSES_MOST = 5 -- frames without a surface before letting go

local function new(at, n, f)
    return { at = at, n = n, f = f, velocity = { 0, 0, 0 }, jump = true, misses = 0 }
end

-- Holds on at a known place.
function Climb.at(at, n, dir)
    return new(at, n, along(UP, n) or (dir and along(dir, n)) or { 0, 1, 0 })
end

-- Direction along the surface for the movement keys. `look` and `right` are the camera's,
-- level. What points into a wall goes up it, what points away goes down: the keys mean the
-- same before and after a corner, and forward is always where the camera looks on a ceiling.
function Climb.wish(n, look, right, forward_key, right_key)
    local uphill = add(UP, n, -n[3]) -- short on gentle slopes, 1 on a wall
    local function fold(v)
        local into = dot(v, n)
        local t = add(add(v, n, -into), uphill, -into)
        if len(t) < 1e-3 then return { 0, 0, 0 } end
        return norm(t)
    end
    local w = add(add({ 0, 0, 0 }, fold(look), forward_key), fold(right), right_key)
    if len(w) < 1e-3 then return nil end
    return norm(w)
end

-- Round a corner the spider goes on the way it was going for as long as the same keys are held:
-- by the camera alone, forward on a ceiling would lead straight back to the wall it came from.
-- `wish` is what Climb.wish gives, `keys` any value that tells which keys are held.
function Climb.steer(c, wish, keys, yaw)
    local kept = c.kept and wish and along(c.kept, c.n)
    if kept and keys == c.keys and dot(kept, wish) < 0.7 then
        local turned = (yaw - c.yaw + math.pi) % (2 * math.pi) - math.pi
        if math.abs(turned) < CAMERA_TURN then return kept end
    end
    c.kept, c.keys, c.yaw = nil, keys, yaw
    return wish
end

-- A wall in the way of a spider walking along `dir`. `more`: look this much further, for a spider
-- so fast that it would be in the wall by the next frame.
function Climb.from_floor(ray, feet, dir, more)
    more = more or 0
    local chest = add(feet, UP, CHEST)
    local p, n = ray(chest, add(chest, dir, AHEAD + more))
    if p == nil or math.abs(n[3]) > WALL or dot(n, dir) > -0.5 then return nil end
    -- On stairs the next hit, higher up, is much further away.
    local head = add(feet, UP, CHEST + 0.8)
    local q = ray(head, add(head, dir, AHEAD + 0.5 + more))
    if q == nil or len(sub(q, head)) - len(sub(p, chest)) > 0.5 then return nil end
    return new(p, n, along(add(UP, dir, 0.01), n))
end

-- The far side of an edge the spider is about to walk over. `more` as above.
function Climb.over_edge(ray, feet, dir, more)
    more = more or 0
    local out = add(feet, dir, 0.7 + more)
    if ray(add(out, UP, 0.5), add(out, UP, -2.5)) then return nil end
    local below = add(add(feet, dir, 1 + more), UP, -0.6)
    local p, n = ray(below, add(below, dir, -1.8 - more))
    if p == nil or math.abs(n[3]) > WALL or dot(n, dir) < 0.5 then return nil end
    return new(p, n, along(add(dir, UP, -1), n))
end

-- A wall or ceiling the spider flies into.
function Climb.from_air(ray, pos, velocity, dt)
    local speed = len(velocity)
    if speed < 2 then return nil end
    local dir = norm(velocity)
    local p, n = ray(pos, add(pos, dir, AHEAD + speed * dt * 1.5))
    if p == nil or n[3] > WALL or dot(n, dir) > -0.2 then return nil end
    return new(p, n, along(UP, n) or along(dir, n) or { 0, 1, 0 })
end

-- `v` turned the way that turns the normal `from` into `to`.
local function turn(v, from, to)
    local axis, cos = Gait.cross(from, to), dot(from, to)
    if cos < -0.9 then return nil end
    local side = Gait.cross(axis, v)
    return add(add(v, side), Gait.cross(axis, side), 1 / (1 + cos))
end

local function switch(c, p, n, f, wish)
    c.kept = turn(wish, c.n, n)
    c.at, c.n, c.f, c.jump, c.misses = p, n, along(f, n) or c.f, true, 0
end

-- Moves along `wish` (nil: stay). Returns "climb", "floor" when the spider came onto a surface
-- to walk on, or "lost" when nothing is under it any more.
function Climb.step(c, ray, wish, speed, dt)
    c.jump = false
    c.velocity = { 0, 0, 0 }
    local moved = false
    if wish then
        local dist = speed * dt
        c.f = wish
        local chest = add(c.at, c.n, CHEST)
        local p, n = ray(chest, add(chest, wish, AHEAD + dist))
        if p and dot(n, wish) < -0.35 then
            switch(c, p, n, c.n, wish)
            moved = true
        else
            local next_at = add(c.at, wish, dist)
            p, n = ray(add(next_at, c.n, CHEST), add(next_at, c.n, -0.7))
            if p and dot(n, c.n) > 0.3 then
                -- Ledges and window frames: glide over the step.
                c.jump = len(sub(p, next_at)) > 0.08
                c.at, c.misses = p, 0
                c.n = norm(add(c.n, sub(n, c.n), 1 - math.exp(-15 * dt)))
                moved = true
            else
                for _, depth in ipairs(EDGE_DEPTHS) do
                    local past = add(add(next_at, wish, 0.35), c.n, -depth)
                    p, n = ray(past, add(past, wish, -1.8))
                    if p and dot(n, wish) > 0.35 then
                        switch(c, p, n, { -c.n[1], -c.n[2], -c.n[3] }, wish)
                        moved = true
                        break
                    end
                end
            end
        end
        if moved then c.velocity = add({ 0, 0, 0 }, c.jump and c.kept or along(wish, c.n) or c.f, speed) end
    end
    if not moved then
        if ray(add(c.at, c.n, CHEST), add(c.at, c.n, -0.7)) then
            c.misses = 0
        else
            c.misses = c.misses + 1
            if c.misses >= MISSES_MOST then return "lost" end
        end
    end
    if c.n[3] > FLOOR then return "floor" end
    return "climb"
end

-- The same for a fast spider: in pieces short enough to miss no edge.
function Climb.run(c, ray, wish, speed, dt)
    local pieces = math.max(1, math.ceil(speed * dt / PIECE))
    local state, jump = "climb", false
    for _ = 1, pieces do
        local n = c.n
        state = Climb.step(c, ray, wish and along(wish, c.n) or wish, speed, dt / pieces)
        jump = jump or c.jump
        -- Round a corner the keys mean another direction, which the caller works out.
        if state ~= "climb" or c.misses > 0 or wish == nil or dot(n, c.n) < 0.7 then break end
    end
    c.jump = jump
    return state
end

-- Where the (upright, invisible) player is kept: clear of the surface, further from a ceiling.
function Climb.hold(c)
    return add(c.at, c.n, 1 + 0.2 * math.max(0, -c.n[3]))
end

-- Speed for a leap off the surface along `dir`: always away from it.
function Climb.leap(c, dir, speed)
    local v = add({ 0, 0, 0 }, dir, speed)
    v = add(v, c.n, math.max(0, 6 - dot(v, c.n)))
    if c.n[3] > -0.5 then v[3] = v[3] + 4 end
    return v
end

-- Foothold for Gait: on something in the way, else under the place, else round the edge.
function Climb.probe(ray)
    return function(from, n, p)
        local chest, over = add(from, n, 1), add(p, n, 1)
        local hit = ray(chest, over)
        if hit then return hit end
        hit = ray(over, add(p, n, -1.7))
        if hit then return hit end
        local under = add(p, n, -0.8)
        return (ray(under, add(from, n, -0.8)))
    end
end

return Climb
