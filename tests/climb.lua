-- Climbing, leaping, transforming and giving the player back.
-- Run from the spider-mod folder: nvim -l tests/climb.lua

local H = dofile("tests/harness.lua")
local test, check, near, world, start = H.test, H.check, H.near, H.world, H.start
local UP, NORTH, GROUND, HOUSE = H.UP, H.NORTH, H.GROUND, H.HOUSE
local Gait, Climb = require("@/gait"), require("@/climb")

local function check_bones(s)
    for i, leg in ipairs(s.legs) do
        near(Gait.len(Gait.sub(leg.knee, leg.hip)), Gait.FEMUR, 1e-3, "femur " .. i)
        near(Gait.len(Gait.sub(leg.tip, leg.knee)), Gait.TIBIA, 1e-3, "tibia " .. i)
    end
end

for _, case in ipairs({ { 60, false }, { 25, false }, { 25, true }, { 12, true } }) do
test("climbs over the house and down the other side at " .. case[1] .. " fps" .. (case[2] and ", fast" or ""), function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 4, 1 }, fps = case[1] })
    g.turn()
    g.held.SHIFT = case[2]
    g.held.W = true
    local seen, last, jump = {}, nil, 0
    g.run(12, function()
        local up = g.pos[3] - 1 -- running holds the player too, so go by the height
        local where = up > 0.01 and up < 11.99 and "wall" or g.pos[3] > 12 and "roof" or g.pos[2] > 30 and "far ground" or "ground"
        if seen[#seen] ~= where then table.insert(seen, where) end
        check(not (g.pos[2] > 10.01 and g.pos[2] < 29.99 and g.pos[3] < 11.9), "inside the house")
        if last then jump = math.max(jump, math.abs(g.pos[3] - last)) end
        last = g.pos[3]
    end)
    local path = table.concat(seen, ", ")
    check(path == "ground, wall, roof, wall, far ground", path)
    near(g.pos[3], 1, 0.01, "back on the ground")
    g.held.W = nil
    g.run(1)
    check(g.free(), "left frozen")
    check(g.logged("failed") == nil, g.logged("failed"))
end)
end

test("lets go when another mod carries the player, and does not grab meanwhile", function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 } })
    g.turn()
    g.held.W = true
    g.run(1.5)
    check(g.frozen)
    g.carried, g.held.W = true, nil
    local places = g.calls["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"]
    g.pos, g.vel, g.air = { 0, 8.5, 6 }, { 0, 14, 0 }, true
    g.run(1)
    check(g.free(), "still held")
    check(g.calls["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] == places, "fought over the player")
    g.carried = false
    g.run(1 / 60)
    check(g.frozen, "does not hold on again afterwards")
end)

test("the drawn body moves smoothly over the corners", function()
    local ray = world({ GROUND, HOUSE })
    local probe = Climb.probe(ray)
    local c = Climb.from_floor(ray, { 0, 9, 0 }, NORTH)
    check(c, "no climb")
    near(c.n[2], -1)
    local s = Gait.new({ 0, 9, 0 }, UP, NORTH, probe)
    local last, worst = s.pos, 0
    for i = 1, 400 do
        local state = i > 1 and Climb.step(c, ray, Climb.wish(c.n, NORTH, { 1, 0, 0 }, 1, 0), 6, 1 / 60) or "climb"
        Gait.update(s, 1 / 60, { at = c.at, n = c.n, f = c.f, velocity = c.velocity, airborne = false, jump = c.jump }, probe)
        worst = math.max(worst, Gait.len(Gait.sub(s.pos, last)))
        last = s.pos
        check_bones(s)
        check(not (s.pos[2] > 10 and s.pos[3] < 12), "the body is in the wall")
        if state == "floor" then break end
        c.jump = false
    end
    near(c.n[3], 1, 1e-6, "ended on the roof")
    check(worst < 0.5, "the body jumped " .. worst .. " m in a frame")
end)

local ROOF = { -20, 0, 12, 20, 40, 14 }

test("holding W goes up a wall and on along the ceiling, not back and forth in the corner", function()
    for _, fps in ipairs({ 60, 20 }) do
        local g = start({ boxes = { GROUND, HOUSE, ROOF }, pos = { 0, 8, 1 }, fps = fps })
        g.turn()
        g.held.W = true
        local y
        for i = 1, 14 do
            g.run(0.2)
            if g.pos[3] > 10.75 and y then check(g.pos[2] < y - 0.5, string.format("%d fps: stuck at %.2f", fps, g.pos[2])) end
            y = g.pos[3] > 10.75 and g.pos[2] or nil
        end
        check(y and y < 8, "never came onto the ceiling")
        -- After letting go of the key, forward is where the camera looks again.
        g.held.W = nil
        g.run(0.1)
        g.held.W = true
        local before = g.pos[2]
        g.run(0.2)
        check(g.pos[2] > before + 0.5, "W does not follow the camera")
    end
end)

test("turning the camera on the ceiling steers by it again", function()
    local g = start({ boxes = { GROUND, HOUSE, ROOF }, pos = { 0, 8, 1 } })
    g.turn()
    g.held.W = true
    g.run(2.5)
    g.yaw = -math.pi / 2 -- looks east
    local x, y = g.pos[1], g.pos[2]
    g.run(0.5)
    check(g.pos[1] > x + 2 and math.abs(g.pos[2] - y) < 0.3, string.format("went %.1f %.1f", g.pos[1] - x, g.pos[2] - y))
end)

test("D goes on round corners between walls, inner and outer", function()
    local inner = world({ GROUND, { -20, 10, 0, 20, 12, 30 }, { 5, -20, 0, 7, 12, 30 } })
    local outer = world({ GROUND, { -20, 10, 0, 5, 40, 30 } })
    for name, case in pairs({ inner = { inner, { -1, 0, 0 }, { 0, -1, 0 } }, outer = { outer, { 1, 0, 0 }, { 0, 1, 0 } } }) do
        local c = Climb.at({ 2, 10, 8 }, { 0, -1, 0 })
        for _ = 1, 60 do
            local wish = Climb.steer(c, Climb.wish(c.n, NORTH, { 1, 0, 0 }, 0, 1), 1, 0)
            check(Climb.step(c, case[1], wish, 6, 1 / 60) == "climb", name .. ": fell off")
        end
        near(Gait.dot(c.n, case[2]), 1, 1e-3, name .. " wall")
        near(Gait.dot(Gait.norm(c.velocity), case[3]), 1, 1e-3, name .. " direction")
        near(c.at[3], 8, 0.05, name .. " height")
    end
end)

test("goes from a wall onto a ceiling, and gives up when the wall is gone", function()
    local ray = world({ GROUND, HOUSE, { -10, 0, 8, 10, 10, 9 } })
    local c = Climb.from_floor(ray, { 0, 9, 0 }, NORTH)
    for _ = 1, 120 do check(Climb.step(c, ray, c.n[3] < -0.5 and { 0, -1, 0 } or UP, 6, 1 / 60) == "climb") end
    near(c.n[3], -1, 1e-6, "not on the ceiling")
    near(c.at[3], 8, 1e-6)
    check(Climb.hold(c)[3] < 7, "the player is in the ceiling")
    local state
    for _ = 1, 10 do state = Climb.step(c, world({}), nil, 6, 1 / 60) if state ~= "climb" then break end end
    check(state == "lost")
end)

test("does not climb stairs, a low kerb, or a wall it only passes", function()
    local stairs = { GROUND }
    for i = 1, 20 do table.insert(stairs, { -2, i * 0.28, 0, 2, 20, i * 0.18 }) end
    check(Climb.from_floor(world(stairs), { 0, 0, 0 }, NORTH) == nil, "stairs")
    check(Climb.from_floor(world({ GROUND, { -2, 1, 0, 2, 9, 0.3 } }), { 0, 0, 0 }, NORTH) == nil, "kerb")
    check(Climb.from_floor(world({ GROUND, HOUSE }), { 0, 9, 0 }, { 1, 0, 0 }) == nil, "along the wall")
    check(Climb.over_edge(world({ GROUND, { -9, -9, 0, 9, 1, 1 } }), { 0, 0.5, 1 }, NORTH) == nil, "a one metre drop")
end)

test("a thin wall can be climbed over", function()
    local g = start({ boxes = { GROUND, { -9, 10, 0, 9, 10.2, 5 } }, pos = { 0, 6, 1 } })
    g.turn()
    g.held.W = true
    g.run(6)
    check(g.pos[2] > 11 and math.abs(g.pos[3] - 1) < 0.01, string.format("at %.1f %.1f", g.pos[2], g.pos[3]))
end)

test("SPACE leaps off a wall, and a wall in the way is held on to", function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 } })
    g.turn()
    g.held.W = true
    g.run(1.5)
    check(g.frozen and not g.solid, "not on the wall")
    g.held.W = nil
    g.air = true
    g.press("SPACE")
    check(g.free(), "still held")
    check(g.vel[2] <= -5.9 and g.vel[3] > 3, "not away from the wall")
    g.run(0.5) -- falls free for a while
    check(g.free())
    g.pos, g.vel = { 0, 8.5, 6 }, { 0, 14, 2 }
    g.run(1 / 60)
    check(g.frozen and g.logged("flew into it"), "flew into the wall")
    near(g.pos[2], 9, 1e-6, "kept a metre off the wall")
end)

test("F3 on a wall: a human, let go, unhurt until the landing", function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 } })
    g.turn()
    g.held.W = true
    g.run(1.5)
    check(g.frozen)
    g.air, g.held.W = true, nil
    g.turn()
    check(g.free() and g.visible["ped-1"] == true, "not given back")
    g.run(1)
    check(g.invincible["ped-1"] == true, "the fall would hurt")
    g.air = false
    g.run(0.1)
    check(g.invincible["ped-1"] == false, "stays invincible")
end)

test("F3 hides the player and draws; F3 again puts everything back", function()
    local g = start()
    g.run(0.1)
    check(g.lines == 0 and g.visible["ped-1"] == nil, "it touched a human player")
    g.turn()
    g.run(0.5)
    check(g.visible["ped-1"] == false and g.lines > 0)
    check(g.calls["CAMERA::CREATE_CAMERA_WITH_PARAMS"] == 1, "one camera")
    g.turn()
    check(g.visible["ped-1"] == true and g.invincible["ped-1"] == false)
    check(g.calls["CAMERA::DESTROY_CAM"] == 1, "camera left behind")
    local lines = g.lines
    g.run(0.2)
    check(g.lines == lines, "still drawing")
    check(g.logged("failed") == nil, g.logged("failed"))
end)

test("SPACE leaps along the camera, once, and not in the air", function()
    local g = start()
    g.yaw = math.pi / 2 -- west
    g.press("SPACE")
    check(g.calls["ENTITY::SET_ENTITY_VELOCITY"] == nil, "a human leapt")
    g.turn()
    g.press("SPACE")
    check(g.vel[1] < -14 and math.abs(g.vel[2]) < 0.01 and g.vel[3] > 7, "wrong direction")
    g.air = true
    g.run(0.5)
    local n = g.calls["ENTITY::SET_ENTITY_VELOCITY"]
    g.press("SPACE")
    check(g.calls["ENTITY::SET_ENTITY_VELOCITY"] == n, "leapt in the air")
    g.air = false
    g.run(0.1)
    g.press("SPACE")
    check(g.calls["ENTITY::SET_ENTITY_VELOCITY"] > n, "no second leap")
end)

test("vehicle, character switch, restore and unload give the player back, also on a wall", function()
    for _, how in ipairs({ "vehicle", "switch", "restore", "unload", "switch wall", "restore wall", "unload wall" }) do
        local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 } })
        g.turn()
        if how:find("wall") then
            g.held.W = true
            g.run(1.5)
            check(g.frozen, how)
        end
        if how:find("vehicle") then g.foot = false end
        if how:find("switch") then g.ped = "ped-2" end
        if how:find("restore") then g.events["vise.mods.restore_all"]() end
        if how:find("unload") then g.unload("reload") else g.run(0.1) end
        check(g.visible["ped-1"] == true and g.invincible["ped-1"] == false, how)
        check(g.visible["ped-2"] == nil, how .. ": touched the new character")
        check(g.free(), how .. ": left frozen")
    end
end)

test("the far camera stays out of walls, and falls back to the game's", function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 7, 1 } })
    g.yaw = math.pi -- looks away from the house, so the camera is on its side
    g.turn()
    g.run(0.5)
    check(g.cam[2] < 10, "the camera is in the house: " .. g.cam[2])
    g = start({ no_camera = true })
    g.turn()
    g.run(0.5)
    check(g.calls["CAMERA::CREATE_CAMERA_WITH_PARAMS"] == 1, "kept trying")
    check(g.lines > 0)
end)

test("works without rays: walks, does not climb", function()
    local g = start({ no_rays = true, boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 } })
    g.turn()
    g.held.W = true
    g.run(1)
    check(not g.frozen and g.lines > 0)
end)

H.finish()
