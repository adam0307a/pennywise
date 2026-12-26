-- Webs, threads, wrapping, traps and the bite.
-- Run from the spider-mod folder: nvim -l tests/web.lua

local H = dofile("tests/harness.lua")
local test, check, near, world, start = H.test, H.check, H.near, H.world, H.start
local UP, NORTH, GROUND, HOUSE = H.UP, H.NORTH, H.GROUND, H.HOUSE
local Gait, Climb, Web = require("@/gait"), require("@/climb"), require("@/web")

local RMB, LMB, CTRL = 0x02, 0x01, 0x11
local BEAM = { -30, 38, 30, 30, 42, 32 } -- a beam high above the ground, to swing from

test("a web aimed ahead sticks to a wall; aimed at the sky or the ground, to something higher", function()
    local ray = world({ GROUND, { -30, 40, 0, 30, 50, 60 } })
    local from = { 0, 0, 2 }
    local p, n = Web.aim(ray, from, NORTH)
    near(p[2], 40, 1e-6) near(p[3], 2, 1e-6) near(n[2], -1)
    p = Web.aim(ray, from, Gait.norm({ 0, 1, -0.15 }))
    check(p[3] > 5, "stuck to the ground although there is a house")
    p, n = Web.aim(world({ GROUND }), from, Gait.norm({ 0, 1, -0.15 }))
    near(p[3], 0, 1e-6, "with nothing else, the ground will do")
    check(Web.aim(world({ GROUND }), from, Gait.norm({ 0, 1, 0.5 })) == nil, "stuck to the sky")
end)

for _, fps in ipairs({ 60, 20 }) do
    test("swings under a beam at " .. fps .. " fps: web never longer, speed bounded, off the ground", function()
        local ray = world({ GROUND, BEAM })
        local stick, n = { 0, 40, 30 }, { 0, 0, -1 }
        local w = Web.swing(ray, stick, n, { 0, 10, 12 }, { 0, 0, 0 })
        local far, low, fastest = 0, 100, 0
        for i = 1, 4 * fps do
            check(Web.step(w, ray, nil, false, false, 1 / fps) == "hang", "let go")
            local d = Gait.len(Gait.sub(w.anchor, w.pos))
            check(d <= w.len + 0.05, string.format("web %.2f m, but %.2f m away", w.len, d))
            check(d - d == 0)
            far, low = math.max(far, w.pos[2]), math.min(low, w.pos[3])
            fastest = math.max(fastest, Gait.len(w.vel))
        end
        check(far > 50, "did not swing through: " .. far)
        check(low > 2.5, "dragged on the ground: " .. low)
        check(fastest > 12 and fastest <= 42, "speed " .. fastest)
    end)
end

test("the pendulum does not gain energy by itself", function()
    local ray = world({ GROUND, BEAM })
    local w = Web.thread({ 0, 40, 30 }, { 0, 0, -1 }, { 0, 30, 25 }, { 0, 0, 0 })
    local top = w.pos[3]
    for _ = 1, 1200 do
        Web.step(w, ray, nil, false, false, 1 / 60)
        check(w.pos[3] < top + 0.1, "rose to " .. w.pos[3])
    end
    check(Gait.len(w.vel) < 0.5, "never comes to rest")
    near(w.pos[3], 30 - w.len, 0.05, "hangs straight down")
end)

test("swinging into a wall holds on to it, never goes through", function()
    local ray = world({ GROUND, BEAM, { -30, 48, 0, 30, 60, 60 } })
    local w = Web.swing(ray, { 0, 40, 30 }, { 0, 0, -1 }, { 0, 10, 14 }, { 0, 0, 0 })
    local state, held
    for _ = 1, 100 do
        state, held = Web.step(w, ray, NORTH, false, false, 1 / 20)
        check(w.pos[2] < 48, "inside the wall")
        if state ~= "hang" then break end
    end
    check(state == "wall" and math.abs(held.n[2] + 1) < 1e-6, "no hold: " .. tostring(state))
end)

test("hold right mouse to swing from the ground, let go to fly on", function()
    local g = start({ boxes = { GROUND, BEAM }, gravity = true })
    g.pitch = math.atan2(28, 40)
    g.turn()
    g.held[RMB] = true
    g.press(RMB)
    check(g.frozen and g.logged("web,"), "no web")
    g.run(1.5)
    check(g.pos[3] > 3 and g.pos[2] > 10, string.format("still at %.1f %.1f", g.pos[2], g.pos[3]))
    g.held[RMB] = nil
    g.run(1 / 60)
    check(g.free(), "still held")
    local v = Gait.len(g.vel)
    check(v > 8, "lost the speed of the swing: " .. v)
    g.run(6)
    near(g.pos[3], 1, 0.05, "landed")
    check(g.logged("failed") == nil, g.logged("failed"))
end)

test("nothing to stick to: says so and stays on foot", function()
    local g = start()
    g.pitch = 0.5
    g.turn()
    g.held[RMB] = true
    g.press(RMB)
    check(g.free() and g.texts["Nothing for the web to stick to"])
end)

test("CTRL on a ceiling: down on a thread, SHIFT up again, down to the floor", function()
    local roof = { -20, 0, 12, 20, 40, 14 }
    local g = start({ boxes = { GROUND, HOUSE, roof }, pos = { 0, 7, 1 }, gravity = true })
    g.turn()
    g.held.W = true
    g.run(2.8) -- up the wall, and out along the ceiling
    g.held.W = nil
    check(g.pos[3] > 10 and g.pos[2] < 8.5, string.format("not on the ceiling: %.1f %.1f", g.pos[2], g.pos[3]))
    g.held[CTRL] = true
    g.press(CTRL)
    g.run(1.4) -- falls freely until the thread, let out at 6 m/s, is tight
    check(g.logged("thread"), "no thread")
    check(g.frozen and g.pos[3] < 7 and g.pos[3] > 2, "at height " .. g.pos[3])
    g.held[CTRL], g.held.SHIFT = nil, true
    g.run(1.5)
    check(g.logged("from the web") and g.pos[3] > 10.5, "did not come up again: " .. g.pos[3])
    g.held.SHIFT = nil
    g.held[CTRL] = true
    g.press(CTRL)
    g.run(4)
    check(g.free(), "still held on the floor")
    near(g.pos[3], 1, 0.05, "on the floor")
end)

test("CTRL on a wall: hangs beside it, not in it", function()
    local g = start({ boxes = { GROUND, HOUSE }, pos = { 0, 8, 1 }, gravity = true })
    g.turn()
    g.held.W = true
    g.run(2)
    g.held.W = nil
    local high = g.pos[3]
    g.held[CTRL] = true
    g.press(CTRL)
    for _ = 1, 40 do
        g.run(1 / 60)
        check(g.pos[2] < 9.8, "went into the wall: " .. g.pos[2])
    end
    check(g.pos[3] < high - 1.5, "did not go down")
end)

test("SPACE leaps off a web, F3 on a web gives an unhurt human back", function()
    for _, key in ipairs({ "SPACE", "F3" }) do
        local g = start({ boxes = { GROUND, BEAM }, gravity = true })
        g.pitch = math.atan2(28, 40)
        g.turn()
        g.held[RMB] = true
        g.press(RMB)
        g.run(1)
        if key == "F3" then g.turn() else g.press(key) end
        check(g.free(), key .. ": still held")
        if key == "F3" then
            check(g.visible["ped-1"] == true and g.invincible["ped-1"] == true, "would be hurt by the fall")
            g.run(6)
            check(g.invincible["ped-1"] == false, "stays invincible")
        end
    end
end)

local function somebody(x, y, more)
    local o = { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

test("E wraps up whoever is aimed at, and keeps them down for a while", function()
    local g = start({ others = { ahead = somebody(0.5, 15), behind = somebody(0, -15), far = somebody(0, 60) } })
    g.turn()
    g.run(0.3)
    g.press("E")
    g.run(1)
    check(g.others.ahead.limp and not g.others.behind.limp and not g.others.far.limp, "the wrong one")
    g.others.ahead.limp = false -- tries to get up
    g.run(0.6)
    check(g.others.ahead.limp, "got away")
    check(g.others.ahead.hp == 200, "wrapping should not hurt")
    g.run(31)
    g.others.ahead.limp = false
    g.run(1)
    check(not g.others.ahead.limp, "never let go")
end)

test("E does not reach through walls, into cars, or the dead", function()
    local g = start({ boxes = { GROUND, { -5, 8, 0, 5, 9, 6 } },
        others = { hidden = somebody(0, 14), driver = somebody(3, 5, { riding = true }), dead = somebody(-3, 5, { hp = 0 }) } })
    g.turn()
    g.run(0.3)
    g.press("E")
    g.run(1)
    for name, o in pairs(g.others) do check(not o.limp, name) end
    check(g.texts["Nobody to wrap up"], "no word about it")
end)

test("the bite hurts at once, the poison kills in time; others are left alone", function()
    local g = start({ others = { near = somebody(0, 3), away = somebody(0, 12) } })
    g.turn()
    g.run(0.3)
    g.press(LMB)
    near(g.others.near.hp, 170, 1, "the bite")
    g.run(4)
    check(g.others.near.hp < 100 and g.others.near.hp > 40, "half way: " .. g.others.near.hp)
    g.run(5)
    check(g.others.near.hp == 0, "survived with " .. g.others.near.hp)
    check(g.others.away.hp == 200, "bit from afar")
    check(g.weapon == 77, "a weapon stays in the hidden hands")
end)

test("the trap holds people and cars inside, and lets go of them when the spider is gone", function()
    local g = start({ others = { walker = somebody(1, 12), other = somebody(20, 12),
        car = somebody(-1, 12, { car = true, vel = { 20, 0, 0 } }), free_car = somebody(-1, 40, { car = true, vel = { 20, 0, 0 } }) } })
    g.pitch = -math.atan2(3.6, 12) -- at the ground, 12 m ahead
    g.turn()
    g.run(0.3)
    g.press("G")
    g.run(0.1)
    check(g.others.walker.pace == 0.25, "the walker is not slowed")
    g.run(1.4)
    check(g.others.walker.frozen and g.others.walker.pace == 1, "the walker does not stick")
    check(g.others.other.pace == nil, "slowed somebody outside")
    check(g.others.car.vel[1] < 2, "the car goes on at " .. g.others.car.vel[1])
    check(g.others.free_car.vel[1] == 20, "braked a car outside")
    g.turn()
    check(g.others.walker.frozen == false, "sticks after the spider is gone")
end)

test("the aim, the middle of the screen, is clear of the spider's body", function()
    local g = start()
    g.turn()
    g.run(1)
    local cam, at = g.cam, g.pos
    check(cam and cam[3] > 3 and cam[2] < -7.5, "camera at " .. tostring(cam and cam[3]))
    -- Under a low roof the camera stays below it.
    g = start({ boxes = { GROUND, { -30, -30, 3.4, 30, 30, 5 } } })
    g.turn()
    g.run(1)
    check(g.cam[3] < 3.4, "camera above the roof: " .. g.cam[3])
end)

test("webs behind a wall are not drawn through it", function()
    local wall = { -30, 6, 0, 30, 6.5, 30 }
    local boxes = { GROUND }
    local g = start({ boxes = boxes })
    g.pitch = -math.atan2(3.6, 12)
    g.turn()
    g.run(0.5)
    local bare = g.lines
    g.run(1 / 60)
    local per_frame = g.lines - bare
    g.press("G")
    g.run(0.5)
    local before = g.lines
    g.run(1 / 60)
    check(g.lines - before > per_frame + 40, "the trap is not drawn")
    table.insert(boxes, wall)
    g.run(0.5)
    before = g.lines
    g.run(1 / 60)
    near(g.lines - before, per_frame, 6, "still drawn behind the wall")
end)

test("keys pressed as a human do nothing after the change", function()
    local g = start({ others = { near = somebody(0, 3) } })
    for _, key in ipairs({ "E", "G", "SPACE", LMB, RMB, CTRL }) do g.press(key) end
    g.turn()
    g.run(1)
    check(g.others.near.hp == 200 and not g.others.near.limp, "attacked somebody by itself")
    check(g.free() and Gait.len(g.vel) < 0.1, "leapt or shot a web by itself")
end)

test("people who disappear, and lists that cannot be read, do no harm", function()
    local g = start({ others = { near = somebody(0, 3) } })
    g.turn()
    g.run(0.3)
    g.press("E")
    g.press(LMB)
    g.press("G")
    g.others.near = nil
    g.run(1)
    vise.memory.read = function() error("bad address") end
    g.run(1)
    check(g.logged("failed") == nil, g.logged("failed"))
end)

test("lets go of a web when another mod carries the player", function()
    local g = start({ boxes = { GROUND, BEAM } })
    g.pitch = math.atan2(28, 40)
    g.turn()
    g.held[RMB] = true
    g.press(RMB)
    check(g.frozen)
    g.carried = true
    local places = g.calls["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"]
    g.run(0.5)
    g.press(RMB)
    check(g.free() and g.calls["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] == places, "fought over the player")
end)

H.finish()
