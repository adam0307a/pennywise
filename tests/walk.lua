-- Body, legs and walking on every kind of surface.
-- Run from the spider-mod folder: nvim -l tests/walk.lua

local H = dofile("tests/harness.lua")
local test, check, near, world, start = H.test, H.check, H.near, H.world, H.start
local UP, NORTH, GROUND, HOUSE = H.UP, H.NORTH, H.GROUND, H.HOUSE
local Gait, Climb = require("@/gait"), require("@/climb")

local flat = Climb.probe(world({ GROUND }))

local function check_bones(s)
    for i, leg in ipairs(s.legs) do
        near(Gait.len(Gait.sub(leg.knee, leg.hip)), Gait.FEMUR, 1e-3, "femur " .. i)
        near(Gait.len(Gait.sub(leg.tip, leg.knee)), Gait.TIBIA, 1e-3, "tibia " .. i)
    end
end

test("leg bones keep their length, also when the foot is out of reach", function()
    for _, foot in ipairs({ { 2, 0, -1.3 }, { 9, 0, 0 }, { 0, 0, -2 }, { 0, 0, 3 }, { 0.01, 0, 0 } }) do
        local knee, tip = Gait.solve_leg({ 0, 0, 0 }, foot, UP)
        near(Gait.len(knee), Gait.FEMUR, 1e-3)
        near(Gait.len(Gait.sub(tip, knee)), Gait.TIBIA, 1e-3)
    end
end)

test("spider is about 5 m wide, stands on 8 feet, knees above the body", function()
    local s = Gait.new({ 0, 0, 0 }, UP, NORTH, flat)
    check(#s.legs == 8)
    local lo, hi = 0, 0
    for _, leg in ipairs(s.legs) do
        lo, hi = math.min(lo, leg.tip[1]), math.max(hi, leg.tip[1])
        near(leg.tip[3], 0, 1e-3, "foot on the ground")
        check(leg.knee[3] > s.pos[3], "knee above the body")
    end
    check(hi - lo > 4 and hi - lo < 5.5, "width " .. (hi - lo))
    near(s.right[1], 1, 1e-6, "right is east when facing north")
end)

-- The same walk on the ground, up a wall and along a ceiling.
for _, surface in ipairs({
    { "ground", GROUND, { 0, 0, 0 }, UP, NORTH },
    { "wall", { -500, 0, -500, 500, 10, 500 }, { 0, 0, 0 }, { 0, -1, 0 }, UP },
    { "ceiling", { -500, -500, 0, 500, 500, 10 }, { 0, 0, 0 }, { 0, 0, -1 }, NORTH },
}) do
    local name, box, at, n, f = unpack(surface)
    for _, speed in ipairs({ 1.5, 4, 8, 12 }) do
        test("walks on a " .. name .. " at " .. speed .. " m/s: feet keep up and do not slide", function()
            local probe = Climb.probe(world({ box }))
            local s = Gait.new(at, n, f, probe)
            local steps, worst = 0, 0
            for i = 1, 600 do
                local before = {}
                for k, leg in ipairs(s.legs) do before[k] = not leg.swing and leg.foot or nil end
                Gait.update(s, 1 / 60, { at = Gait.add(at, f, i * speed / 60), n = n, f = f,
                    velocity = Gait.add({ 0, 0, 0 }, f, speed), airborne = false }, probe)
                check_bones(s)
                local planted = 0
                for k, leg in ipairs(s.legs) do
                    if leg.swing then steps = steps + 1 else
                        planted = planted + 1
                        near(Gait.dot(Gait.sub(leg.foot, at), n), 0, 1e-6, "foot off the surface")
                        if before[k] then near(Gait.len(Gait.sub(leg.foot, before[k])), 0, 1e-9, "slide") end
                    end
                    if i > 60 then worst = math.max(worst, Gait.len(Gait.sub(leg.tip, leg.foot))) end
                end
                check(planted >= 4, "only " .. planted .. " feet down")
            end
            check(steps > 50, "it hardly stepped")
            check(worst < 0.35, "a foot is pulled " .. worst .. " m off its place")
        end)
    end
end

local function stand(s, seconds, to, probe)
    to.velocity, to.airborne = to.velocity or { 0, 0, 0 }, to.airborne or false
    for _ = 1, seconds * 60 do Gait.update(s, 1 / 60, to, probe) end
end

test("turns the short way round and leans up a slope", function()
    local function heading(h) return { -math.sin(h), math.cos(h), 0 } end
    local s = Gait.new({ 0, 0, 0 }, UP, heading(3), flat)
    for _ = 1, 120 do
        stand(s, 1 / 60, { at = { 0, 0, 0 }, n = UP, f = heading(-3) }, flat)
        check(s.f[2] < -0.9, "went the long way")
    end
    local slope = function(_, _, p) return { p[1], p[2], p[2] * 0.3 } end
    s = Gait.new({ 0, 0, 0 }, UP, NORTH, slope)
    stand(s, 4, { at = { 0, 0, 0 }, n = UP, f = NORTH }, slope)
    check(s.fwd[3] > 0.15, "no lean: " .. s.fwd[3])
    near(Gait.dot(s.fwd, s.up), 0, 1e-6)
    near(Gait.dot(s.right, s.up), 0, 1e-6)
end)

test("legs follow through a leap and a teleport", function()
    local s = Gait.new({ 0, 0, 0 }, UP, NORTH, flat)
    for i = 1, 60 do
        Gait.update(s, 1 / 60, { at = { 0, i * 0.25, 3 }, n = UP, f = NORTH, velocity = { 0, 15, 0 }, airborne = true }, flat)
    end
    for _, leg in ipairs(s.legs) do check(leg.foot[3] > 2, "a foot stayed behind") end
    stand(s, 1, { at = { 0, 15, 0 }, n = UP, f = NORTH }, flat)
    for _, leg in ipairs(s.legs) do near(leg.tip[3], 0, 0.02, "landed") end
    stand(s, 1 / 60, { at = { 400, 400, 0 }, n = UP, f = NORTH }, flat)
    for _, leg in ipairs(s.legs) do check(math.abs(leg.tip[1] - 400) < 3, "a foot was left at the old place") end
end)

test("feet reach onto a wall ahead and round an edge, then rest", function()
    for name, at in pairs({ wall = { 0, 9, 0 }, edge = { 0, 10.8, 12 } }) do
        local probe = Climb.probe(world({ GROUND, HOUSE }))
        local s = Gait.new(at, UP, NORTH, probe)
        stand(s, 2, { at = at, n = UP, f = NORTH }, probe)
        local on_wall = 0
        for _ = 1, 60 do
            stand(s, 1 / 60, { at = at, n = UP, f = NORTH }, probe)
            for _, leg in ipairs(s.legs) do check(leg.swing == nil, name .. ": keeps stepping on the spot") end
        end
        for _, leg in ipairs(s.legs) do
            if math.abs(leg.foot[2] - 10) < 1e-6 then on_wall = on_wall + 1 end
        end
        check(on_wall >= 2, name .. ": " .. on_wall .. " feet on the wall")
    end
end)

test("keys follow the camera on every surface", function()
    local look, right = NORTH, { 1, 0, 0 }
    local function go(n, f, r) return Climb.wish(n, look, right, f, r) end
    local function same(a, b, m) near(Gait.len(Gait.sub(a, b)), 0, 1e-6, m) end
    same(go(UP, 1, 0), NORTH, "ground W")
    same(go(UP, 0, 1), right, "ground D")
    same(go({ 0, -1, 0 }, 1, 0), UP, "wall ahead W goes up")
    same(go({ 0, -1, 0 }, 0, 1), right, "wall ahead D")
    same(go({ 0, 1, 0 }, 1, 0), { 0, 0, -1 }, "wall behind W goes down")
    same(go({ -1, 0, 0 }, 1, 0), NORTH, "wall beside W goes along")
    same(go({ -1, 0, 0 }, 0, 1), UP, "wall on the right D goes up")
    same(go({ 0, 0, -1 }, 1, 0), NORTH, "ceiling W")
    same(go({ 0, 0, -1 }, 0, 1), right, "ceiling D")
    check(go(UP, 0, 0) == nil)
end)

H.finish()
