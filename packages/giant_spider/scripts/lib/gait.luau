-- Procedural spider: body pose, foot placement and leg IK, on a surface facing any way.
-- Pure math, no game calls: the caller passes probe(from, n, p) -> point | nil, which finds
-- where a foot meant for p can stand (n: away from the surface, from: under the body).
-- Written in the subset shared by Luau and Lua 5.1 so the tests can run outside the game.
--
-- World axes: +X east, +Y north, +Z up. Right = forward x normal.

local Gait = {}

Gait.BODY_HEIGHT = 1.3 -- body centre above the surface, metres
Gait.HIP_RADIUS = 0.55
Gait.FOOT_RADIUS = 2.4 -- about 5 m from foot to foot
Gait.FEMUR = 1.6
Gait.TIBIA = 2.1
Gait.STEP_HEIGHT = 0.55

local REACH = Gait.FEMUR + Gait.TIBIA
local STEP_DISTANCE = 0.6 -- a foot this far from its place wants to step
local SETTLE_DISTANCE = 0.25 -- the same, while standing still
local SNAP_DISTANCE = 5 -- further than this the player was teleported
local LEFT_BEHIND = 2 -- a foot this far above or below the surface must step
local TURN_RATE, TILT_RATE, GLIDE_RATE = 9, 9, 8
local LEG_ANGLES = { 32, 68, 108, 146 } -- degrees from straight ahead, front to back

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function add(a, b, k)
    k = k or 1
    return { a[1] + b[1] * k, a[2] + b[2] * k, a[3] + b[3] * k }
end

local function sub(a, b)
    return { a[1] - b[1], a[2] - b[2], a[3] - b[3] }
end

local function dot(a, b)
    return a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
end

local function len(a)
    return math.sqrt(dot(a, a))
end

local function norm(a)
    local l = len(a)
    if l < 1e-6 then return { 0, 0, 1 } end
    return { a[1] / l, a[2] / l, a[3] / l }
end

local function cross(a, b)
    return {
        a[2] * b[3] - a[3] * b[2],
        a[3] * b[1] - a[1] * b[3],
        a[1] * b[2] - a[2] * b[1],
    }
end

local function mix(a, b, t)
    return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

-- `v` turned about the unit vector `axis`.
local function rotate(v, axis, angle)
    local c, s = math.cos(angle), math.sin(angle)
    return add(add({ v[1] * c, v[2] * c, v[3] * c }, cross(axis, v), s), axis, dot(axis, v) * (1 - c))
end

-- Direction of `v` along the surface with normal `n`; nil when it points straight in or out.
local function along(v, n)
    local t = add(v, n, -dot(v, n))
    if len(t) < 1e-3 then return nil end
    return norm(t)
end

Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross, Gait.along = add, sub, dot, len, norm, cross, along

-- Knee position for a two-bone leg. The knee bends towards `up`. The second result is the
-- foot, pulled in when the target is out of reach, so the bones never stretch.
function Gait.solve_leg(hip, foot, up)
    local to = sub(foot, hip)
    local dist = len(to)
    local dir = norm(to)
    local d = clamp(dist, math.abs(Gait.FEMUR - Gait.TIBIA) + 0.01, REACH - 0.01)
    local forth = (Gait.FEMUR ^ 2 - Gait.TIBIA ^ 2 + d * d) / (2 * d)
    local out = math.sqrt(math.max(0, Gait.FEMUR ^ 2 - forth * forth))
    local bend = add(up, dir, -dot(up, dir))
    if len(bend) < 1e-3 then
        bend = cross(dir, { 1, 0, 0 })
        if len(bend) < 1e-3 then bend = cross(dir, { 0, 1, 0 }) end
    end
    return add(add(hip, dir, forth), norm(bend), out), add(hip, dir, d)
end

-- Body point from local metres: right, forward, up.
function Gait.to_world(s, right, forward, up)
    return add(add(add(s.pos, s.right, right), s.fwd, forward), s.up, up)
end

-- Turns the surface frame (n, f, r) towards the wanted one. Tilting carries the forward
-- direction along, so a spider that walks at a wall ends up facing up it.
local function ease_frame(s, dt, n, f)
    local angle = math.acos(clamp(dot(s.n, n), -1, 1))
    if angle > 1e-4 then
        local axis = cross(s.n, n)
        if len(axis) < 1e-3 then axis = s.r else axis = norm(axis) end
        angle = angle * (1 - math.exp(-TILT_RATE * dt))
        s.n = norm(rotate(s.n, axis, angle))
        s.f = rotate(s.f, axis, angle)
    end
    s.f = along(s.f, s.n) or s.f
    local want = along(f, s.n)
    if want then
        local turn = math.atan2(dot(cross(s.f, want), s.n), dot(s.f, want))
        s.f = norm(rotate(s.f, s.n, turn * (1 - math.exp(-TURN_RATE * dt))))
    end
    s.r = norm(cross(s.f, s.n))
end

-- Body axes: the surface frame plus the lean.
local function set_axes(s)
    s.fwd = norm(add(s.f, s.n, s.pitch))
    s.up = norm(cross(add(s.r, s.n, s.roll), s.fwd))
    s.right = norm(cross(s.fwd, s.up))
end

-- Where a foot belongs on a flat surface through `at`.
local function rest_place(s, leg, at)
    return add(add(at, s.r, leg.rx), s.f, leg.ry)
end

-- Where the foot really goes, and how far along the surface that is from its place: a foot
-- on a wall ahead or round an edge is off its place for good and must not keep stepping.
local function foothold(s, leg, at, probe)
    local place = rest_place(s, leg, at)
    local p = probe(at, s.n, place)
    if p == nil then return place, 0, 0 end
    local d = sub(p, place)
    return p, dot(d, s.r), dot(d, s.f)
end

local function plant_all(s, probe)
    for _, leg in ipairs(s.legs) do
        leg.foot, leg.miss_r, leg.miss_f = foothold(s, leg, s.at, probe)
        leg.swing = nil
    end
end

-- `at`: the point on the surface under the body, `n`: its normal, `f`: forward.
function Gait.new(at, n, f, probe)
    local s = {
        at = at, slip = { 0, 0, 0 }, -- `at` while it glides after a change of surface
        n = n, f = along(f, n) or { 0, 1, 0 }, pitch = 0, roll = 0,
        lift = Gait.BODY_HEIGHT, -- body centre above `at`
        pos = add(at, n, Gait.BODY_HEIGHT),
        legs = {}, last_group = 2, airborne = false, time = 0,
    }
    s.r = norm(cross(s.f, s.n))
    for side = -1, 1, 2 do
        for i, degrees in ipairs(LEG_ANGLES) do
            local a = math.rad(degrees)
            table.insert(s.legs, {
                hx = side * math.sin(a) * Gait.HIP_RADIUS, hy = math.cos(a) * Gait.HIP_RADIUS,
                rx = side * math.sin(a) * Gait.FOOT_RADIUS, ry = math.cos(a) * Gait.FOOT_RADIUS,
                -- Neighbours, and the two legs of a pair, are always in opposite groups.
                group = (i + (side == 1 and 1 or 0)) % 2 + 1,
            })
        end
    end
    set_axes(s)
    plant_all(s, probe)
    Gait.pose(s)
    return s
end

-- Fills hip, knee and tip of every leg from the current body and feet.
function Gait.pose(s)
    for _, leg in ipairs(s.legs) do
        leg.hip = Gait.to_world(s, leg.hx, leg.hy, 0)
        leg.knee, leg.tip = Gait.solve_leg(leg.hip, leg.foot, s.up)
    end
end

local function step_on_surface(s, dt, velocity, probe)
    velocity = add(velocity, s.n, -dot(velocity, s.n))
    local speed = len(velocity)
    local duration = clamp(0.9 / math.max(speed, 0.1), 0.08, 0.22)
    -- Aim ahead, so that the foot is in the middle of its stance when the body passes.
    local ahead = add(s.at, velocity, duration * 0.5)
    local wanted = speed < 0.15 and SETTLE_DISTANCE or STEP_DISTANCE

    local swinging = nil
    local worst = { 0, 0 }
    for _, leg in ipairs(s.legs) do
        local d = sub(leg.foot, rest_place(s, leg, s.at))
        local r, f, h = dot(d, s.r) - leg.miss_r, dot(d, s.f) - leg.miss_f, math.abs(dot(d, s.n))
        leg.off = math.sqrt(r * r + f * f)
        if h > LEFT_BEHIND then leg.off = leg.off + h end
        if leg.swing then swinging = leg.group end
        worst[leg.group] = math.max(worst[leg.group], leg.off)
    end

    if swinging == nil then
        local group = 3 - s.last_group
        if worst[group] <= wanted then group = s.last_group end
        if worst[group] > wanted then
            s.last_group = group
            for _, leg in ipairs(s.legs) do
                if leg.group == group and leg.off > wanted * 0.35 then
                    leg.swing = { from = leg.foot, t = 0, duration = duration }
                end
            end
        end
    end

    for _, leg in ipairs(s.legs) do
        local swing = leg.swing
        if swing then
            swing.t = math.min(1, swing.t + dt / swing.duration)
            local target
            target, leg.miss_r, leg.miss_f = foothold(s, leg, ahead, probe)
            local t = swing.t
            leg.foot = add(mix(swing.from, target, t * t * (3 - 2 * t)), s.n, math.sin(t * math.pi) * Gait.STEP_HEIGHT)
            if t >= 1 then
                leg.foot = target
                leg.swing = nil
            end
        end
    end
end

local function step_in_air(s, dt)
    local k = 1 - math.exp(-12 * dt)
    for _, leg in ipairs(s.legs) do
        leg.swing = nil
        -- Tucked in and hanging a little. The foot moves with the body, only the tuck is eased.
        local tucked = Gait.to_world(s, leg.rx * 0.72, leg.ry * 0.72, -0.75)
        leg.foot = mix(add(leg.foot, s.moved), tucked, k)
    end
end

-- Leans the body the way the planted feet stand. Returns their mean height over the surface.
local function lean(s, dt)
    local front, back, left, right = 0, 0, 0, 0
    for i, leg in ipairs(s.legs) do
        local h = clamp(dot(sub(leg.swing and leg.swing.from or leg.foot, s.at), s.n), -LEFT_BEHIND, LEFT_BEHIND)
        if (i - 1) % 4 < 2 then front = front + h / 4 else back = back + h / 4 end
        if i <= 4 then left = left + h / 4 else right = right + h / 4 end
    end
    local k = 1 - math.exp(-8 * dt)
    local pitch, roll = 0, 0
    if not s.airborne then
        pitch = clamp((front - back) / (Gait.FOOT_RADIUS * 1.2), -0.7, 0.7)
        roll = clamp((right - left) / (Gait.FOOT_RADIUS * 1.5), -0.7, 0.7)
    end
    s.pitch = s.pitch + (pitch - s.pitch) * k
    s.roll = s.roll + (roll - s.roll) * k
    return (left + right) / 2
end

-- One frame. `to`: at, n, f as in Gait.new, velocity (metres a second), airborne, and jump:
-- `at` moved to another surface, so glide there instead of following at once. `reach` (metres,
-- optional) pushes the body forward over its feet. `step` (metres, optional): the ground jumped
-- up this far, so glide up while following at once in every other direction.
function Gait.update(s, dt, to, probe)
    s.time = s.time + dt
    local before = s.pos
    local moved = sub(s.at, to.at)
    local teleported = not to.jump and len(sub(moved, s.slip)) > SNAP_DISTANCE
    if to.jump then s.slip = moved elseif teleported then s.slip = { 0, 0, 0 } end
    s.slip = add(s.slip, to.n, -(to.step or 0))
    local fade = math.exp(-GLIDE_RATE * dt)
    s.slip = { s.slip[1] * fade, s.slip[2] * fade, s.slip[3] * fade }
    s.at = add(to.at, s.slip)

    local landed = s.airborne and not to.airborne
    s.airborne = to.airborne
    ease_frame(s, dt, to.n, to.f)
    if teleported then
        s.lift = Gait.BODY_HEIGHT
        plant_all(s, probe)
    end

    local feet = lean(s, dt)
    local lift = Gait.BODY_HEIGHT
    if not s.airborne then
        lift = lift + clamp(feet, -0.6, 0.6) + math.sin(s.time * 2) * 0.03
        if landed then s.lift = s.lift - 0.45 end -- the legs give way a little
    end
    s.lift = s.lift + (lift - s.lift) * (1 - math.exp(-9 * dt))
    s.pos = add(add(s.at, s.n, s.lift), s.f, to.reach or 0)
    s.moved = teleported and { 0, 0, 0 } or sub(s.pos, before)
    set_axes(s)

    if s.airborne then
        step_in_air(s, dt)
    else
        if landed then
            for _, leg in ipairs(s.legs) do
                leg.swing = { from = leg.foot, t = 0, duration = 0.12 }
            end
        end
        step_on_surface(s, dt, to.velocity, probe)
    end
    Gait.pose(s)
end

return Gait
