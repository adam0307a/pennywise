-- The keys to move with: the arrow keys do everything that W, A, S and D do, except in a menu.
-- Run from the spider-mod folder: nvim -l tests/keys.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")

local ARROWS = { W = "UP", S = "DOWN", A = "LEFT", D = "RIGHT" }

-- Plays the same twice, with the letter and with its arrow, and gives where it ended.
local function both(letter, play)
    local a, b = play(letter, false), play(ARROWS[letter], true)
    return a, b, Gait.len(Gait.sub(a, b))
end

for _, letter in ipairs({ "W", "A", "S", "D" }) do
    test("in the manhole and in the sewer the arrow for " .. letter .. " goes the same way", function()
        local a, b, off = both(letter, function(key)
            local g = start({ models = true, bones = "fine" })
            g.turn("pennywise")
            g.run(2)
            g.press("G")
            g.run(2.5)
            local from = g.pos
            g.held[key] = true
            g.run(1)
            local d = Gait.sub(g.pos, from)
            check(Gait.len(d) > 3, key .. " moves him " .. Gait.len(d) .. " m")
            check(math.abs(d[letter == "W" and 2 or letter == "S" and 2 or 1]) > 3 and (d[1] + d[2] > 0) == (letter == "W" or letter == "D"), "the wrong way")
            return g.pos
        end)
        check(off < 0.01, "ends " .. off .. " m apart")
        a, b, off = both(letter, function(key)
            local g = start({ models = true, bones = "fine" })
            g.turn("pennywise")
            g.run(2)
            g.press("G")
            g.run(2.5)
            g.press("E")
            g.run(4)
            local function middle()
                local sum, n = { 0, 0, 0 }, 0
                for _, o in pairs(H.worn(g)) do sum, n = Gait.add(sum, o.pos), n + 1 end
                return { sum[1] / n, sum[2] / n, sum[3] / n }
            end
            local from = middle()
            g.held[key] = true
            g.run(0.8)
            check(from[3] < -30 and Gait.len(Gait.sub(middle(), from)) > 0.5, key .. " does not move him in the sewer")
            return middle()
        end)
        check(off < 0.01, "ends " .. off .. " m apart in the sewer")
    end)
end

test("the spider climbs a wall and runs fast with the arrows, where the game walks with them", function()
    local a, b, off = both("W", function(key, arrows)
        local g = start({ boxes = { H.GROUND, H.HOUSE }, pos = { 0, 5, 1 }, arrows = arrows })
        g.turn()
        g.run(0.5)
        g.held[key] = true
        g.run(2.5)
        check(g.pos[3] > 3, key .. " climbs only to " .. g.pos[3])
        return g.pos
    end)
    check(off < 0.01, "ends " .. off .. " m apart")
    a, b, off = both("W", function(key, arrows)
        local g = start({ arrows = arrows, runs = 5 })
        require("@/settings").values.pace = 400
        g.turn()
        g.run(0.5)
        g.held[key] = true
        g.run(3)
        check(g.pos[2] > 30, key .. " runs only " .. g.pos[2] .. " m")
        return g.pos
    end)
    check(off < 0.01, "ends " .. off .. " m apart")
end)

test("in a menu the arrows choose a line and move nobody", function()
    for _, menu in ipairs({ "F2", "F3" }) do
        local g = start({ models = true, bones = "fine" })
        g.turn("pennywise")
        g.run(2)
        g.press("G")
        g.run(2.5)
        g.press(menu)
        local from = g.pos[2]
        g.held.DOWN = true
        g.run(1)
        near(g.pos[2], from, 1e-6, "moves while " .. menu .. " is open")
        g.held.DOWN = nil
        g.press(menu)
        g.held.DOWN = true
        g.run(1)
        check(g.pos[2] < from - 3, "does not move when it is closed again")
        -- And on the road, where the game walks with the arrows.
        g = start({ arrows = true })
        g.turn()
        g.run(0.5)
        g.press(menu)
        g.run(0.1)
        from = g.pos[2]
        g.held.UP = true
        g.run(1)
        near(g.pos[2], from, 1e-6, "the game walks while " .. menu .. " is open")
        g.held.UP = nil
        g.press(menu)
        g.run(0.1)
        g.held.UP = true
        g.run(1)
        check(g.pos[2] > from + 3, "stands when it is closed")
    end
end)

H.finish()
