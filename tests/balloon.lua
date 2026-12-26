-- The red balloon: held, let go, blown up anew.
-- Run from the spider-mod folder: nvim -l tests/balloon.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local sub, len, add = Gait.sub, Gait.len, Gait.add
local PIECE = 0.16

-- The objects of a model that are in sight.
local function seen(g, model)
    local list = {}
    for h, o in pairs(g.objects) do if o.model:find("^" .. model) and g.visible[h] then table.insert(list, o) end end
    return list
end

local function clown(opts, form)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = opts.models == nil or opts.models, "fine", opts.fps or 25
    local g = start(opts)
    g.turn(form or "kasvet")
    g.run(opts.wait or 6)
    return g
end

-- Where the far end of a piece of string is: along its own +y.
local function far_end(o)
    local x, z = o.rot[1], o.rot[3]
    return add(o.pos, { -math.sin(z) * math.cos(x), math.cos(z) * math.cos(x), math.sin(x) }, PIECE)
end

-- The string of the only balloon in sight, from the knot down; checks that it hangs together.
local function string_of(g)
    local all, knots = seen(g, "bl_string"), seen(g, "bl_balloon")
    check(#knots == 1 and #all == 6, #knots .. " balloons, " .. #all .. " pieces of string")
    local list, at = { knots[1].pos }, knots[1].pos
    for i = 1, 6 do
        local best, far = nil, 0.004
        for k, o in ipairs(all) do if len(sub(o.pos, at)) < far then best, far = k, len(sub(o.pos, at)) end end
        check(best, "the string is torn at piece " .. i)
        at = far_end(table.remove(all, best))
        table.insert(list, at)
    end
    return list
end

local HAND = { kasvet = "kv_hand_l", zifir = "zf_hand_l" }
local HEAD = { kasvet = "kv_head_1", zifir = "zf_mask_1" }
local function part(g, model) return seen(g, model .. "$")[1].pos end

test("Zifir and Kasvet blow one up and hold it with a raised arm; the others have none", function()
    for form, hand in pairs(HAND) do
        local g = clown({ wait = 0.2 }, form)
        check(#seen(g, "bl_") == 0)
        local low = nil
        local small, sizes = 0, {}
        g.run(6, function()
            if #seen(g, hand) > 0 then low = low or part(g, hand)[3] end
            for _, m in ipairs({ "bl_puff_a", "bl_puff_b", "bl_puff_c", "bl_balloon" }) do
                if #seen(g, m) > 0 and sizes[#sizes] ~= m then table.insert(sizes, m) end
            end
            check(#seen(g, "bl_puff") + #seen(g, "bl_balloon") <= 1, "two at once")
        end)
        check(table.concat(sizes, " ") == "bl_puff_a bl_puff_b bl_puff_c bl_balloon", table.concat(sizes, " "))
        check(g.heard("blow") == 1)
        local s = string_of(g)
        check(part(g, hand)[3] > low + 0.2, "the arm hangs")
        local d = len(sub(s[6], part(g, hand)))
        check(d < 0.16, form .. ": the hand is " .. d .. " m from the string")
        check(s[1][3] - s[6][3] > 0.7 and s[7][3] < s[6][3] - 0.1, "it does not float")
    end
    for _, form in ipairs({ "pennywise", "spider" }) do
        local g = clown(nil, form)
        check(#seen(g, "bl_") == 0 and g.heard("blow") == 0, form .. " has one")
    end
end)

test("it stays on its string, out of his head, and does not jump, however he moves", function()
    for _, fps in ipairs({ 23, 30, 60 }) do
        for form, head in pairs(HEAD) do
            local g = clown({ fps = fps }, form)
            local last, grip, pull = nil, nil, 0
            local function look()
                local s = string_of(g)
                check(len(sub(s[1], s[6])) < 5 * PIECE + 0.02 and len(sub(s[6], part(g, HAND[form]))) < 0.17, "off the hand: " .. len(sub(s[1], s[6])) .. " " .. len(sub(s[6], part(g, HAND[form]))))
                check(s[1][3] > s[6][3] - 0.1, "it swings below his hand")
                local m = add(s[1], Gait.norm(sub(s[1], s[2])), 0.23)
                local h = part(g, head)
                check(len(sub(m, h)) > 0.27, "in his head: " .. len(sub(m, h)))
                if last then
                    -- The fake player starts and turns in one frame, so what counts is how his hand pulls.
                    local speed = len(sub(m, last)) * fps
                    pull = math.max(pull - 20 / fps, len(sub(s[6], grip)) * fps)
                    check(speed < pull + 6, "the balloon moves at " .. speed .. " m/s, his hand at " .. pull)
                end
                last, grip = m, s[6]
            end
            g.run(2, look)
            g.held.W = true
            g.run(3, look)
            g.held.SHIFT = true
            g.run(3, look)
            g.held.W, g.held.D = nil, true
            g.run(2, look)
            g.held.D, g.held.SHIFT = nil, nil
            g.run(3, look)
            -- Turning on the spot swings the balloon across his face.
            for _ = 1, 40 do
                g.heading = g.heading + 9 / fps
                g.run(1 / fps, look)
            end
            g.run(1, look)
        end
    end
end)

test("when he stops and turns, the balloon goes round his head, not through it", function()
    local g = clown()
    for _ = 1, 6 do
        for _, seconds in ipairs({ 0.8, 0.6 }) do
            g.held.W = seconds == 0.8 or nil
            g.run(seconds, function()
                local s = string_of(g)
                local far = len(sub(add(s[1], Gait.norm(sub(s[1], s[2])), 0.23), part(g, "kv_head_1")))
                check(far > 0.33, "the balloon's middle is " .. far .. " m from his head")
            end)
        end
        g.heading = g.heading + 2.2
    end
end)

test("the player is put somewhere else: the balloon comes along whole", function()
    local g = clown()
    g.pos = { 300, -200, 1 }
    g.run(1)
    local s = string_of(g)
    check(len(sub(s[6], part(g, "kv_hand_l"))) < 0.17 and s[1][3] > s[6][3] + 0.6)
end)

test("after 40 to 80 seconds he lets it go: it rises out of sight while he blows up another", function()
    local g = clown()
    local t, last = 6, nil
    while not g.logged("let the balloon go") do
        g.run(0.5)
        t = t + 0.5
        check(t < 90, "he never lets it go")
    end
    check(t > 40, "after " .. t .. " s")
    local up = seen(g, "bl_balloon")[1]
    local from = up.pos[3]
    g.run(4, function()
        check(last == nil or up.pos[3] > last, "it does not rise")
        last = up.pos[3]
    end)
    string_of(g)
    check(up.pos[3] > from + 5 and up.pos[3] < from + 12, "it rose " .. up.pos[3] - from .. " m")
    g.run(7)
    check(#seen(g, "bl_balloon") == 2 and g.heard("blow") == 2, "no second one")
    g.run(13)
    check(#seen(g, "bl_balloon") == 1 and #seen(g, "bl_string") == 6, "the first is still there")
    string_of(g)
end)

test("B lets it go, B again blows up a new one at once", function()
    local g = clown()
    g.press("B")
    check(g.logged("let the balloon go"))
    g.run(1)
    g.press("B")
    g.run(3)
    check(#seen(g, "bl_balloon") == 2 and g.heard("blow") == 2)
    for _ = 1, 12 do g.press("B") g.run(0.3) end -- both are in the air: no more than there are
    check(#seen(g, "bl_balloon") <= 2 and #seen(g, "bl_puff") <= 1)
    g.run(30)
    string_of(g)
end)

test("under a roof it stays below it, and when it is let go it bursts there", function()
    local roof = 2.5
    local g = clown({ boxes = { H.GROUND, { -50, -50, roof, 50, 50, roof + 1 } } })
    g.run(3, function() check(seen(g, "bl_balloon")[1].pos[3] < roof - 0.38, "in the roof") end)
    g.press("B")
    g.run(3, function() check(seen(g, "bl_balloon")[1].pos[3] < roof - 0.38, "through the roof") end)
    check(g.heard("pop") == 0)
    g.run(4)
    check(g.heard("pop") == 1, "it does not burst")
    -- In the open it does not.
    g = clown()
    g.press("B")
    g.run(24)
    check(g.heard("pop") == 0)
end)

test("in the manhole it floats over the edge of the hole, goes along, and goes up when somebody is pulled in", function()
    local g = clown({ others = { a = { pos = { 3, 6, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    local last = nil
    local function look()
        local s = string_of(g)
        check(last == nil or len(sub(s[1], last)) < 0.5, "it jumps " .. (last and len(sub(s[1], last)) or 0))
        last = s[1]
        return s
    end
    g.press("G")
    g.run(4, look)
    local s = look()
    check(s[1][3] > 0.6 and s[1][3] < 1.1, "the knot is at " .. s[1][3])
    near(math.sqrt((s[6][1] - g.pos[1]) ^ 2 + (s[6][2] - g.pos[2]) ^ 2), 0.6, 0.03, "not at the edge")
    g.held.W = true
    g.run(1, look)
    g.held.W = nil
    check(g.pos[2] > 2, "he does not move")
    g.run(3, look)
    g.press(0x01)
    g.run(2.5, function() for _, o in pairs(g.others) do for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end end)
    check(g.others.a.hp == 200 and g.logged("let the balloon go"), "he keeps it")
    g.run(10)
    g.press("G")
    g.run(2)
    local held = nil
    for _, o in ipairs(seen(g, "bl_string")) do held = held or len(sub(far_end(o), part(g, "kv_hand_l"))) < 0.17 end
    check(held, "not back in his hand")
end)

test("a car, a fall, another form: it flies off, and nothing of it is left later", function()
    local ways = {
        car = function(g) g.riding, g.foot = true, false end,
        limp = function(g) g.limp = true end,
        human = function(g) g.turn("human") end,
        pennywise = function(g) g.turn("pennywise") end,
        spider = function(g) g.turn("spider") end,
    }
    for name, leave in pairs(ways) do
        local g = clown()
        local from = seen(g, "bl_balloon")[1].pos[3]
        leave(g)
        g.run(2)
        check(g.logged("let the balloon go") and seen(g, "bl_balloon")[1].pos[3] > from + 2, name .. ": it does not fly off")
        g.run(24)
        check(#seen(g, "bl_") == 0, name .. ": it is still in the sky")
        if name ~= "car" and name ~= "limp" then
            for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "bl_", name .. ": objects are left") end
        end
    end
    for _, how in ipairs({ "restore", "unload" }) do
        local g = clown()
        g.press("B")
        if how == "restore" then g.events["vise.mods.restore_all"]() g.run(1) else g.unload() end
        check(H.count(g.objects) == 0, how .. ": something is left")
    end
end)

test("switched off in the settings there is none, and without its files the clown still works", function()
    local g = clown()
    require("@/settings").values.balloon = false
    g.run(26)
    check(#seen(g, "bl_") == 0 and #seen(g, "kv_") == 34)
    g = clown({ lacks = "bl_" })
    g.run(8)
    g.press("B")
    check(#seen(g, "bl_") == 0 and #seen(g, "kv_") == 34 and g.logged("no balloon"))
end)

test("the game is closed while the manhole or the balloon waits unused: they come again next time", function()
    local g = clown({ wait = 6 })
    require("@/settings").values.balloon = false
    local kept = g.stored
    check(kept["Manhole model, build 1"] ~= "trying", "it is taken for a crash")
    -- While it is being loaded it is one, once.
    g = clown({ wait = 0.05 })
    check(g.stored["Balloon model, build 1"] == "trying", tostring(g.stored["Balloon model, build 1"]))
end)

test("the mod asks for exactly the balloon files that were built", function()
    local g = clown()
    local asked = {}
    for _, o in pairs(g.objects) do if o.model:sub(1, 3) == "bl_" then asked[o.model] = true end end
    local files = vim.fn.glob("stream/balloon/*.zdr", true, true)
    check(#files == 5 and H.count(asked) == 5)
    for _, path in ipairs(files) do check(asked[path:match("([%w_]+)%.zdr$")], path) end
end)

H.finish()
