-- Hanging on a thread: swinging on a shot web, and going down on a thread. Pure logic.
--
-- A web is { stick, n (where it sticks, and that surface's normal), anchor (what it pulls
-- towards), len, goal (length it is reeled in to), pos, vel, thread }. `pos` is the player's origin; the caller keeps the player there.

local Gait = require("@/gait")
local Climb = require("@/climb")
local add, sub, dot, len, norm = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm

local Web = {}

Web.RANGE = 70

local UP = { 0, 0, 1 }
local GRAVITY = 9.8
local STAND = 1.0 -- the player's origin above the soles
local REEL, PULL, PAY_OUT = 16, 14, 6 -- metres a second: by itself, on the key, letting out
local STEER, THREAD_STEER = 9, 4
local DRAG, THREAD_DRAG = 0.06, 1.2
local FASTEST = 42
local SHORTEST = 1.4
local CLEARANCE = 3 -- the lowest point of the swing stays this far above the ground
local TILTS = { 0, 20, 38, 55 } -- degrees up from the aim, tried in turn

-- Where a web shot along `dir` sticks. Aimed at the sky or at the ground ahead, it looks for
-- something higher up first.
function Web.aim(ray, from, dir)
    local ground, ground_n = nil, nil
    local flat = Gait.along(dir, UP) or { 0, 1, 0 }
    local pitch = math.asin(math.max(-1, math.min(1, dir[3])))
    for _, tilt in ipairs(TILTS) do
        local a = pitch + math.rad(tilt)
        if a > math.rad(85) then break end
        local d = add({ flat[1] * math.cos(a), flat[2] * math.cos(a), 0 }, UP, math.sin(a))
        local p, n = ray(from, add(from, d, Web.RANGE))
        if p and len(sub(p, from)) > 3 then
            if n[3] < 0.7 or p[3] > from[3] + 1 then return p, n end
            if ground == nil then ground, ground_n = p, n end
        end
    end
    return ground, ground_n
end

-- The thread pulls towards a place a little off the wall, so that nobody swings inside it.
local function off_wall(p, n)
    return math.abs(n[3]) < 0.7 and add(p, n, 1) or p
end

function Web.swing(ray, stick, n, pos, velocity)
    local anchor = off_wall(stick, n)
    local dist = len(sub(anchor, pos))
    local ground = ray(pos, add(pos, UP, -80))
    local goal = 5
    if ground then goal = math.max(goal, anchor[3] - ground[3] - CLEARANCE) end
    return { stick = stick, anchor = anchor, n = n, len = dist, goal = math.min(goal, dist * 0.9), pos = pos, vel = velocity, thread = false }
end

function Web.thread(stick, n, pos, velocity)
    local anchor = off_wall(stick, n)
    local dist = math.max(SHORTEST, len(sub(anchor, pos)))
    return { stick = stick, anchor = anchor, n = n, len = dist, goal = dist, pos = pos, vel = velocity, thread = true }
end

-- One frame. `steer`: level direction or nil, `pull` and `pay_out`: keys held.
-- Returns "hang", "floor" (a thread reached the ground), or "wall" and the Climb it holds on to.
function Web.step(w, ray, steer, pull, pay_out, dt)
    local before = w.len
    if w.goal < w.len then w.len = math.max(w.goal, w.len - REEL * dt) end
    if pull then w.len = math.max(SHORTEST, w.len - PULL * dt) end
    if pay_out then w.len = w.len + PAY_OUT * dt end
    w.goal = math.min(w.goal, w.len)
    if pay_out then w.goal = w.len end

    -- Reeled in all the way: hold on where the web sticks.
    if w.thread and pull and w.len <= SHORTEST + 0.01 and w.n[3] <= 0.7 then
        return "wall", Climb.at(w.stick, w.n, steer)
    end

    local v = add(w.vel, UP, -GRAVITY * dt)
    if steer then v = add(v, steer, (w.thread and THREAD_STEER or STEER) * dt) end
    local keep = math.exp(-(w.thread and THREAD_DRAG or DRAG) * dt)
    v = { v[1] * keep, v[2] * keep, v[3] * keep }

    local p = add(w.pos, v, dt)
    local to = sub(w.anchor, p)
    if len(to) > w.len then
        -- The web is tight: nothing moves away from the anchor, and reeling in pulls along.
        local dir = norm(to)
        p = add(p, dir, len(to) - w.len)
        local reel = math.max(0, before - w.len) / dt
        v = add(v, dir, math.max(0, reel - dot(v, dir)))
    end
    local speed = len(v)
    if speed > FASTEST then v = { v[1] * FASTEST / speed, v[2] * FASTEST / speed, v[3] * FASTEST / speed } end

    local way = sub(p, w.pos)
    local held = Climb.from_air(ray, w.pos, { way[1] / dt, way[2] / dt, way[3] / dt }, dt)
    if held then return "wall", held end
    if len(way) > 1e-4 then
        local hit, n = ray(w.pos, add(p, norm(way), 0.6))
        if hit then -- brushes along something
            local along = add(way, n, -math.min(0, dot(way, n)))
            p = add(w.pos, along)
            if ray(w.pos, add(p, n, 0.01)) then p = w.pos end
            v = add(v, n, -math.min(0, dot(v, n)))
        end
    end
    local floor, up = ray(add(p, UP, 0.2), add(p, UP, -STAND))
    local landed = false
    if floor and up[3] > 0.6 then
        p = { p[1], p[2], floor[3] + STAND }
        v = { v[1], v[2], math.max(0, v[3]) }
        landed = true
    end
    w.pos, w.vel = p, v
    if landed and w.thread then return "floor" end
    return "hang"
end

-- Up for the hanging body: the sky, leaning towards the thread.
function Web.up(w)
    return norm(add(norm(sub(w.anchor, w.pos)), UP, 2))
end

return Web
