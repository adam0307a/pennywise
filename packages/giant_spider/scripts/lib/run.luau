-- Running on the ground faster than the game lets a human run. Asking the game for speed does not
-- work: it walks on at its own pace, and speed given to the player throws them up at every kerb.
-- So the spider is moved here, along the ground, like on a wall; the caller holds the player there.
-- Pure logic: `ray` as in climb.luau, but it should hit vehicles too.

local Gait = require("@/gait")
local add, sub, dot, len, norm = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm

local Run = {}

Run.JOG, Run.SPRINT = 3.5, 6.5 -- metres a second at 100 %

local UP = { 0, 0, 1 }
local STEP = 1.6 -- the spider goes over what is this high, a car too, and down as deep
local HIGH = STEP + 0.1
local PIECE = 0.5 -- metres looked at in one go
local ROOM = 0.5 -- kept free up to a wall
local LOOK = 1.5 -- metres looked ahead for one
local AWAY = 0.1 -- metres moved off a wall at a time
local RUSH = 5 -- at full speed after a fifth of a second
local STILL = 1 -- slower than this it stands, metres a second
local STUCK_SECONDS = 0.15
local SPRINT_KEPT = 0.7 -- sprinting may be tapped, not held
local GLIDE = 0.08 -- a step higher than this is glided over

-- Whether nothing too high is right ahead.
function Run.clear(ray, feet, dir)
    local high = add(feet, UP, HIGH)
    local p, n = ray(high, add(high, dir, LOOK))
    return p == nil or dot(n, dir) > -0.7
end

-- Starts at a place on the ground with a speed; nil when there is no ground.
function Run.new(ray, feet, velocity)
    local p = ray(add(feet, UP, 0.5), add(feet, UP, -0.8))
    if p == nil then return nil end
    local v = { velocity[1], velocity[2], 0 }
    return { at = p, wanted = v, velocity = v, step = 0, sprint = 0, stuck = 0 }
end

-- Whether something too high is in the way for the next `dt`. If so turns the run along it, and
-- moves a little away from it when it is too close.
local function blocked(r, ray, dt)
    local speed = len(r.wanted)
    if speed < 1e-3 then return false end
    local way = norm(r.wanted)
    local high = add(r.at, UP, HIGH)
    local p, n = ray(high, add(high, way, speed * dt + LOOK))
    if p == nil then return false end
    local side = { n[1], n[2], 0 }
    side = len(side) < 0.1 and { -way[1], -way[2], 0 } or norm(side)
    local into = math.min(0, dot(r.wanted, side))
    local near = ROOM - dot(sub(high, p), side)
    if near - into * dt <= 0 then return false end
    r.wanted = add(r.wanted, side, -into)
    if near > 0 then r.at = add(r.at, side, math.min(near, AWAY)) end
    return true
end

-- One frame. `dir`: where the keys ask to go, level, or nil. `pace`: times the usual speed.
-- Returns "run", "stop" when it stands and the game can have the player back, or "fall" when the
-- ground ends. r.velocity is the speed really reached, r.step how far the ground jumped up.
function Run.step(r, ray, dir, pace, sprint, dt)
    r.sprint = sprint and SPRINT_KEPT or math.max(0, r.sprint - dt)
    local top = (r.sprint > 0 and Run.SPRINT or Run.JOG) * pace
    local goal = add({ 0, 0, 0 }, dir or UP, dir and top or 0)
    local change, most = sub(goal, r.wanted), RUSH * math.max(top, len(r.wanted)) * dt
    r.wanted = len(change) <= most and goal or add(r.wanted, change, most / len(change))

    local from = r.at
    r.step = 0
    local pieces = math.max(1, math.ceil(len(r.wanted) * dt / PIECE))
    for _ = 1, pieces do
        -- A second look when the first turned it along a wall: there may be another one.
        if not blocked(r, ray, dt / pieces) or not blocked(r, ray, dt / pieces) then
            local next_at = add(r.at, r.wanted, dt / pieces)
            local q, m = ray(add(next_at, UP, HIGH), add(next_at, UP, -STEP))
            if q == nil then
                r.at, r.velocity = next_at, r.wanted
                return "fall"
            end
            local slope = -dot(m, sub(next_at, r.at)) / math.max(0.3, m[3])
            local jump = q[3] - r.at[3] - slope
            if math.abs(jump) > GLIDE then r.step = r.step + jump end
            r.at = q
        end
    end
    r.velocity = { (r.at[1] - from[1]) / dt, (r.at[2] - from[2]) / dt, 0 }

    local still = len(r.velocity) < STILL
    r.stuck = still and r.stuck + dt or 0
    if still and dir == nil or r.stuck > STUCK_SECONDS then return "stop" end
    return "run"
end

return Run
