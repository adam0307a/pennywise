-- Running and climbing at up to 500 %.
-- Run from the spider-mod folder: nvim -l tests/speed.lua

local H = dofile("tests/harness.lua")
local test, check, near, world, start = H.test, H.check, H.near, H.world, H.start
local UP, NORTH, GROUND, HOUSE = H.UP, H.NORTH, H.GROUND, H.HOUSE
local Gait, Climb = require("@/gait"), require("@/climb")

local function with(pace, opts)
    opts = opts or {}
    opts.stored = { settings = { pace = pace } }
    return start(opts)
end

test("the speed goes up to 500 in steps of 50, also from an older value", function()
    local function press_all(from, key, times)
        local g = with(from)
        g.press("F2")
        for _ = 1, 4 do g.press("DOWN") end
        for _ = 1, times do g.press(key) end
        return g.stored.settings.pace
    end
    near(press_all(200, "RIGHT", 1), 250)
    near(press_all(200, "RIGHT", 6), 500)
    near(press_all(200, "RIGHT", 20), 500)
    near(press_all(140, "RIGHT", 1), 150)
    near(press_all(140, "LEFT", 1), 100)
    near(press_all(500, "LEFT", 1), 450)
    near(press_all(500, "LEFT", 20), 100)
end)

-- Runs north for `seconds` and calls each(g) every frame.
local function run(pace, sprint, opts, seconds, each)
    opts.gravity, opts.runs = true, 2
    local g = with(pace, opts)
    g.turn()
    g.held.W, g.held.SHIFT = true, sprint
    g.run(seconds, each and function() each(g) end)
    return g
end

test("really runs at the speed that is set, although the game itself is slow", function()
    for _, fps in ipairs({ 60, 25, 12 }) do
        for _, case in ipairs({ { 500, false, 17.5 }, { 500, true, 32.5 }, { 150, false, 5.25 }, { 200, true, 13 } }) do
            local g = run(case[1], case[2], { fps = fps }, 1)
            local from = g.pos[2]
            g.run(2)
            near((g.pos[2] - from) / 2, case[3], 0.05, case[1] .. " % at " .. fps .. " fps")
            near(g.pos[3], 1, 0.01, "off the ground")
            g.held.W = nil
            from = g.pos[2]
            g.run(1)
            check(g.pos[2] - from < 6 and g.free(), "slides " .. g.pos[2] - from .. " m, or stays held")
            check(not g.logged("failed"), g.logged("failed"))
        end
    end
end)

test("at 100 % the game runs by itself", function()
    local g = run(100, true, {}, 2, function(g) check(g.free(), "held") end)
    check(g.pos[2] < 5)
end)

test("kerbs, steps, ramps and cars do not throw the spider up", function()
    local stairs = { GROUND }
    for i = 1, 20 do table.insert(stairs, { -5, 30 + i * 0.3, 0, 5, 60, i * 0.17 }) end
    table.insert(stairs, { -5, 60, 0, 5, 400, 3.4 })
    local worlds = {
        kerb = { boxes = { GROUND, { -50, 30, 0, 50, 33, 0.15 }, { -50, 40, 0, 50, 41, 0.3 } } },
        stairs = { boxes = stairs },
        car = { boxes = { GROUND }, cars = { { -1, 30, 0.2, 1, 34.5, 1.45 }, { -1, 50, 0.2, 1, 54.5, 1.45 } } },
        down = { boxes = { { -500, -500, -10, 500, 30, 0 }, { -500, 30, -10, 500, 500, -1.4 } } },
    }
    for name, w in pairs(worlds) do
        for _, fps in ipairs({ 60, 25, 12 }) do
            local all = {}
            for _, list in ipairs({ w.boxes, w.cars or {} }) do for _, box in ipairs(list) do table.insert(all, box) end end
            local ray = world(all)
            local top = 0
            local g = run(500, true, { boxes = w.boxes, cars = w.cars, fps = fps }, 3, function(g)
                top = math.max(top, g.pos[3] - 1)
                local ground = ray(g.pos, { g.pos[1], g.pos[2], g.pos[3] - 20 })
                near(g.pos[3] - ground[3], 1, 0.02, name .. ": height over the ground at " .. g.pos[2])
            end)
            check(g.pos[2] > 80, name .. ": stopped at " .. g.pos[2])
            if w.cars then near(top, 1.45, 0.01, "went through the car") end
        end
    end
end)

test("the body glides over a step, and the legs go as fast as the body", function()
    local Run = require("@/run")
    local ray = world({ GROUND, { -5, 30, 0, 5, 200, 0.3 }, { -5, 60, 0, 5, 64, 1.45 } })
    for _, fps in ipairs({ 60, 25 }) do
        local r = Run.new(ray, { 0, 0, 0 }, { 0, 0, 0 })
        local s = Gait.new(r.at, UP, NORTH, Climb.probe(ray))
        local z, y, worst = s.pos[3], 0, 0
        for i = 1, 3 * fps do
            local state = Run.step(r, ray, NORTH, 5, true, 1 / fps)
            check(state == "run", state)
            Gait.update(s, 1 / fps, { at = r.at, n = UP, f = NORTH, velocity = r.velocity, airborne = false, step = r.step }, Climb.probe(ray))
            near(r.velocity[2], (r.at[2] - y) * fps, 1e-6, "legs and body")
            near(s.pos[2], r.at[2], 0.7, "the body stays behind")
            y = r.at[2]
            worst = math.max(worst, math.abs(s.pos[3] - z))
            z = s.pos[3]
        end
        check(worst < 1.45 * (1 - math.exp(-8 / fps)) + 0.12, "the body jumped " .. worst .. " m in a frame")
    end
end)

test("runs off a high edge that cannot be climbed, and goes on below", function()
    local fell, fastest = false, 0
    local g = run(500, true, { boxes = { { -500, -500, -20, 500, 500, -10 }, { -50, -50, -0.3, 50, 40, 0 } }, fps = 25 }, 6, function(g)
        if g.air then fell, fastest = true, math.max(fastest, g.vel[2]) end
    end)
    check(fell and g.pos[2] > 100, "did not get down")
    near(fastest, 32.5, 0.1, "speed off the edge")
    near(g.pos[3], -9, 0.02)
end)

test("a wall that cannot be climbed: stops there, gives the player back, and turns away again", function()
    local Run = require("@/run")
    local ray = world({ GROUND, { -5, 10, 0, 5, 11, 1.9 } })
    local g = run(500, true, { boxes = { GROUND, { -5, 10, 0, 5, 11, 1.65 } }, fps = 25 }, 0.9)
    check(g.pos[2] < 10 or g.pos[2] > 11, "in the wall")
    local r = Run.new(ray, { 0, 0, 0 }, { 0, 0, 0 })
    local state
    for _ = 1, 50 do
        state = Run.step(r, ray, NORTH, 5, true, 0.04)
        check(r.at[2] < 9.6, "in the wall")
        if state == "stop" then break end
    end
    check(state == "stop", "does not give up")
    check(not Run.clear(ray, r.at, NORTH), "would start again at once")
    check(Run.clear(ray, r.at, { 0, -1, 0 }) and Run.clear(ray, r.at, { 1, 0, 0 }), "cannot leave")
end)

test("slides along a wall at a slant", function()
    local Run = require("@/run")
    local ray = world({ GROUND, { -500, 10, 0, 500, 11, 5 } })
    for _, fps in ipairs({ 60, 25, 12 }) do
        local r = Run.new(ray, { 0, 0, 0 }, { 0, 0, 0 })
        local nearest = 0
        for _ = 1, 3 * fps do
            check(Run.step(r, ray, { 0.8, 0.6, 0 }, 5, false, 1 / fps) == "run", "stops")
            nearest = math.max(nearest, r.at[2])
        end
        check(nearest < 9.62, "too near: " .. 10 - nearest)
        check(r.at[1] > 0.8 * 17.5 * 3 * 0.85, "sticks to it at " .. fps .. " fps: " .. r.at[1])
    end
end)

test("does not get through the corner of two walls, nor stuck in a narrow alley", function()
    local Run = require("@/run")
    local corner = world({ GROUND, { -50, 10, 0, 50, 11, 5 }, { 10, -50, 0, 11, 50, 5 } })
    local alley = world({ GROUND, { -50, 5, 0, -0.45, 60, 5 }, { 0.45, 5, 0, 50, 60, 5 } })
    for _, fps in ipairs({ 60, 25, 12 }) do
        local r = Run.new(corner, { 0, 0, 0 }, { 0, 0, 0 })
        for _ = 1, 3 * fps do
            Run.step(r, corner, { math.sqrt(0.5), math.sqrt(0.5), 0 }, 5, true, 1 / fps)
            check(r.at[1] < 9.9 and r.at[2] < 9.9, "through the corner")
        end
        r = Run.new(alley, { 0, 0, 0 }, { 0, 0, 0 })
        for _ = 1, 3 * fps do
            Run.step(r, alley, NORTH, 5, true, 1 / fps)
            check(r.at[2] < 5 or r.at[2] > 60 or math.abs(r.at[1]) < 0.45, "in a wall of the alley")
        end
        check(r.at[2] > 60, "stuck in the alley at " .. r.at[2])
    end
end)

test("water is left to the game", function()
    local g = run(500, true, { boxes = { GROUND, { -500, 30, -10, 500, 500, -0.01 } }, water = { 40, 1.5 }, fps = 25 }, 3)
    check(g.free(), "held in the water")
    check(g.pos[2] > 40 and g.pos[2] < 50, "ran on under water to " .. g.pos[2])
end)

test("SPACE, web, F3 and another mod take over from running", function()
    local function go(boxes)
        return run(500, true, { boxes = boxes or { GROUND }, fps = 25 }, 1, nil)
    end
    local g = go()
    check(g.frozen, "not running")
    g.press("SPACE")
    check(g.free() and g.vel[3] > 5 and g.vel[2] > 30, "no leap")
    g = go()
    g.turn()
    check(g.free() and g.visible["ped-1"] == true, "still held as a human")
    g = go({ GROUND, { -30, 60, 0, 30, 62, 60 } })
    g.pitch = 0.5
    g.held[0x02] = true
    g.press(0x02)
    check(g.logged("web, "), "no web")
    g.held.W = nil
    g.held[0x02] = nil
    g.run(3)
    check(g.logged("let go (web)"))
    g = go()
    g.carried = true
    g.run(0.2)
    check(g.free(), "fights over the player")
end)

for _, fps in ipairs({ 60, 25, 12 }) do
    for _, pace in ipairs({ 500, 300 }) do
        test(pace .. " % over the house and down again at " .. fps .. " fps", function()
            local g = with(pace, { boxes = { GROUND, HOUSE }, pos = { 0, -60, 1 }, fps = fps, runs = 2 })
            g.turn()
            g.held.W, g.held.SHIFT = true, true
            local seen, wall = {}, 0
            g.run(12, function()
                local up = g.pos[3] - 1
                local where = up > 0.01 and up < 11.99 and "wall" or g.pos[3] > 12 and "roof" or g.pos[2] > 30 and "far ground" or "ground"
                if seen[#seen] ~= where then table.insert(seen, where) end
                if where == "wall" then wall = wall + 1 / fps end
                check(not (g.pos[2] > 10.01 and g.pos[2] < 29.99 and g.pos[3] < 11.9), "inside the house")
            end)
            local path = table.concat(seen, ", ")
            check(path == "ground, wall, roof, wall, far ground", path)
            check(wall < 2.4, "the walls took " .. wall .. " s")
            near(g.pos[3], 1, 0.01, "back on the ground")
            g.held.W = nil
            g.run(1)
            check(g.free() and not g.logged("failed"), "left frozen, or something failed")
        end)
    end
end

test("climbing at 150 % is as fast as it was", function()
    local ray = world({ GROUND, HOUSE })
    local a, b = Climb.from_floor(ray, { 0, 9, 0 }, NORTH), Climb.from_floor(ray, { 0, 9, 0 }, NORTH)
    for _ = 1, 30 do
        local w = Climb.wish(a.n, NORTH, { 1, 0, 0 }, 1, 0)
        Climb.step(a, ray, w, Climb.SPEED, 1 / 60)
        Climb.run(b, ray, w, Climb.SPEED, 1 / 60)
        near(Gait.len(Gait.sub(a.at, b.at)), 0, 1e-9)
    end
end)

test("a fast climber misses no edge, however high the wall is", function()
    for i = 0, 24 do
        local height = 5 + i * 0.25
        local ray = world({ GROUND, { -10, 10, 0, 10, 30, height } })
        local c = Climb.from_floor(ray, { 0, 9, 0 }, NORTH)
        local state = "climb"
        for _ = 1, 24 do
            if state == "climb" then state = Climb.run(c, ray, Climb.wish(c.n, NORTH, { 1, 0, 0 }, 1, 0), 33, 1 / 12) end
        end
        check(state == "floor" and math.abs(c.at[3] - height) < 0.01, "wall of " .. height .. " m: " .. state)
    end
end)

for _, speed in ipairs({ 18, 25, 35 }) do
    for _, fps in ipairs({ 60, 25 }) do
        test("legs keep up at " .. speed .. " m/s and " .. fps .. " fps", function()
            local flat = Climb.probe(world({ GROUND }))
            local s = Gait.new({ 0, -400, 0 }, UP, NORTH, flat)
            local worst, sum, n, up = 0, 0, 0, 0
            for i = 1, fps * 10 do
                Gait.update(s, 1 / fps, { at = { 0, -400 + i * speed / fps, 0 }, n = UP, f = NORTH, velocity = { 0, speed, 0 }, airborne = false }, flat)
                for _, leg in ipairs(s.legs) do
                    local pulled = Gait.len(Gait.sub(leg.tip, leg.foot))
                    near(Gait.len(Gait.sub(leg.tip, leg.knee)), Gait.TIBIA, 1e-3)
                    if i > fps then
                        worst, sum, n = math.max(worst, pulled), sum + pulled, n + 1
                        if leg.swing then up = up + 1 end
                    end
                end
            end
            print(string.format("      pulled %.2f m on average, %.2f at most; %d %% of the feet in the air", sum / n, worst, up / n * 100))
            check(sum / n < 0.25 and worst < 1.2, "the legs trail behind")
        end)
    end
end

H.finish()
