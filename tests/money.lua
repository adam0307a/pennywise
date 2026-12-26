-- The money: held out, whoever is near comes for it, and is let go again.
-- Run from the spider-mod folder: nvim -l tests/money.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local sub, len = Gait.sub, Gait.len
local CLICK = 0x01

local function person(x, y, more)
    local p = { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
    for k, v in pairs(more or {}) do p[k] = v end
    return p
end

local function clown(opts, form)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = opts.models == nil or opts.models, "fine", opts.fps or 25
    local g = start(opts)
    if not opts.as_new then require("@/settings").values.people = 12 end -- as many as the tests like
    g.turn(form or "pennywise")
    g.run(3)
    return g
end

local function seen(g, model)
    local list = {}
    for h, o in pairs(g.objects) do if o.model:find("^" .. model) and g.visible[h] then table.insert(list, o) end end
    return list
end

local HAND = { pennywise = "pw_hand_r", kasvet = "kv_hand_r", zifir = "zf_hand_r" }
local function level(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end

-- How far somebody looks past the money: the cosine.
local function looks(g, o)
    local m = seen(g, "mn_fan_1")[1].pos
    local d = Gait.norm({ m[1] - o.pos[1], m[2] - o.pos[2], 0 })
    return d[1] * -math.sin(o.heading or 0) + d[2] * math.cos(o.heading or 0)
end

-- The key held for a while.
local function hold(g)
    g.keys.N, g.held.N = true, true
    g.run(0.6)
    g.held.N = nil
    g.run(1)
end

local function heap(g) return seen(g, "mn_heap_1")[1] end
local function round_it(g, others, names)
    local m = heap(g).pos
    for _, e in ipairs(names) do
        local o = others[e]
        local far = level(o.pos, m)
        check(far < 3.2 and far > 1, e .. " is " .. far .. " m from it")
        local d = Gait.norm({ m[1] - o.pos[1], m[2] - o.pos[2], 0 })
        check(d[1] * -math.sin(o.heading) + d[2] * math.cos(o.heading) > 0.6, e .. " looks elsewhere")
    end
end

test("N: every clown holds it out in the raised right hand, N again: away", function()
    for form, hand in pairs(HAND) do
        local g = clown(nil, form)
        check(#seen(g, "mn_") == 0 and g.heard("money") == 0)
        local low = seen(g, hand)[1].pos[3]
        g.press("N")
        g.run(1.5)
        check(#seen(g, "mn_") == 3 and g.heard("money") == 1, form .. " holds nothing")
        local h, m = seen(g, hand)[1].pos, seen(g, "mn_fan_1")[1].pos
        check(h[3] > low + 0.15, form .. ": the arm hangs, " .. h[3] - low)
        check(len(sub(m, h)) < 0.24 and m[3] > h[3] + 0.03 and m[2] > g.pos[2] + 0.3, form .. ": it is not in the hand: " .. len(sub(m, h)))
        check(g.texts["Nobody is near enough to see it"])
        g.held.W = true
        g.run(3, function() check(len(sub(seen(g, "mn_fan_2")[1].pos, seen(g, hand)[1].pos)) < 0.40, "it is left behind") end)
        g.held.W = nil
        g.press("N")
        g.run(1.5)
        check(#seen(g, "mn_") == 0 and math.abs(seen(g, hand)[1].pos[3] - low) < 0.03, form .. ": not put away")
    end
    local g = clown(nil, "spider")
    g.press("N")
    g.run(1)
    check(#seen(g, "mn_") == 0)
end)

test("people come, stand round it, apart, and look at it; those who cannot or must not stay", function()
    for _, fps in ipairs({ 23, 60 }) do
        local others = { far = person(0, 34), car = person(5, 5, { riding = true }), dead = person(4, 3, { hp = 0 }), dog = person(-4, 3, { animal = true }),
            story = person(-3, 6, { needed = true }), roof = person(2, 8), van = person(3, 3, { car = true }) }
        others.roof.pos[3] = 9
        for i = 1, 6 do others["p" .. i] = person(20 * math.sin(i * 1.3), 20 * math.cos(i * 1.3)) end
        local g = clown({ others = others, fps = fps })
        local stay = {}
        for e, o in pairs(others) do stay[e] = { unpack(o.pos) } end
        g.press("N")
        g.run(1)
        check(g.texts["6 people want the money"], "not told how many")
        check(others.p1.task.speed > 3 and others.p1.calm, "they do not run")
        g.run(14)
        for i = 1, 6 do
            local p = others["p" .. i]
            check(level(p.pos, g.pos) < 3.2 and level(p.pos, g.pos) > 1, "p" .. i .. " is " .. level(p.pos, g.pos) .. " m away")
            check(looks(g, p) > 0.97 and p.task.kind == "stand", "p" .. i .. " does not stare: " .. looks(g, p) .. " " .. p.task.kind)
            for k = 1, i - 1 do check(level(p.pos, others["p" .. k].pos) > 0.7, "in each other") end
        end
        for _, e in ipairs({ "far", "car", "dead", "dog", "story", "roof", "van" }) do
            check(level(others[e].pos, stay[e]) < 0.01 and not others[e].orders and not others[e].calm, e .. " was called")
        end
        check(g.logged("money out: 6 people") and g.logged("the first was"))
    end
end)

test("who stands there is left in peace: not one command, and never moved by hand", function()
    local others = {}
    for i = 1, 5 do others["p" .. i] = person(i * 2 - 6, 8) end
    local g = clown({ others = others })
    g.press("N")
    g.run(12)
    local before = {}
    for e, o in pairs(others) do before[e] = o.orders end
    g.run(15)
    for e, o in pairs(others) do check(o.orders == before[e], e .. " was told " .. o.orders - before[e] .. " times") check(not g.handled[e], "moved by hand") end
    -- On the way a few words are enough too.
    for e in pairs(others) do check(before[e] <= 5, e .. " was told " .. before[e] .. " times on the way") end
end)

test("they go after him when he walks off, and turn when he goes round them", function()
    local others = { a = person(3, 6), b = person(-3, 6) }
    local g = clown({ others = others })
    g.press("N")
    g.run(8)
    g.held.W = true
    g.run(4)
    g.held.W = nil
    check(level(others.a.pos, g.pos) > 5, "the fake player is too slow")
    g.run(12)
    for e, o in pairs(others) do check(level(o.pos, g.pos) < 3.2 and looks(g, o) > 0.9, e .. " does not follow") end
    g.heading = g.heading + math.pi
    g.run(6)
    for e, o in pairs(others) do check(looks(g, o) > 0.5, e .. " looks past it: " .. looks(g, o)) end
end)

test("without a word in the settings only two come, the nearest, and another one for whom he pulls in", function()
    local others = {}
    for i = 1, 6 do others["p" .. i] = person((i % 3 - 1) * 2, 4 + i) end
    local g = clown({ others = others, as_new = true })
    local function called() local list = {} for i = 1, 6 do if others["p" .. i].calm then table.insert(list, i) end end return list end
    hold(g)
    g.run(15)
    local list = called()
    check(#list == 2 and list[1] == 1 and list[2] == 2, #list .. " come")
    for i = 3, 6 do check(not others["p" .. i].orders, "p" .. i .. " is told, too") end
    round_it(g, others, { "p1", "p2" })
    g.press("G")
    g.run(3)
    g.press(CLICK)
    g.run(6, function() for _, o in pairs(others) do for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end end)
    local kept, waiting = 0, 0
    for _, o in pairs(others) do if o.kept then kept = kept + 1 elseif o.calm then waiting = waiting + 1 end end
    check(kept == 1 and waiting == 2, kept .. " pulled in, " .. waiting .. " there")
end)

test("the setting says how many, at most twelve, the nearest first", function()
    local others = {}
    for i = 1, 20 do others["p" .. i] = person((i % 5 - 2) * 1.5, 4 + i) end
    local g = clown({ others = others })
    g.press("N")
    g.run(1)
    local n = 0
    for i = 1, 20 do if others["p" .. i].orders then n = n + 1 check(i <= 13, "p" .. i .. " before nearer ones") end end
    check(n == 12, n .. " are called")
    g.run(20)
    for i = 1, 20 do for k = 1, i - 1 do
        local a, b = others["p" .. i], others["p" .. k]
        if a.orders and b.orders then check(level(a.pos, b.pos) > 0.5, "in each other") end
    end end
end)

test("put away, they are free again and go their ways", function()
    local ways = {
        N = function(g) g.press("N") end,
        car = function(g) g.riding, g.foot = true, false end,
        human = function(g) g.turn("human") end,
        spider = function(g) g.turn("spider") end,
        kasvet = function(g) g.turn("kasvet") end,
        restore = function(g) g.events["vise.mods.restore_all"]() end,
        unload = function(g) g.unload() g.tick = function() end end,
    }
    for name, leave in pairs(ways) do
        local others = { a = person(3, 6), b = person(-3, 20) }
        local g = clown({ others = others })
        g.press("N")
        g.run(6)
        check(others.a.calm and others.b.calm)
        leave(g)
        g.run(name == "kasvet" and 4 or 1)
        for e, o in pairs(others) do check(o.calm == false and o.task.kind == "wander", name .. ": " .. e .. " is still under its spell") end
        check(#seen(g, "mn_") == 0, name .. ": the money is still there")
        if name ~= "N" and name ~= "car" and name ~= "kasvet" then
            for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "mn_", name .. ": objects are left") end
        end
    end
end)

test("who cannot get there gives up, and is not asked again at once", function()
    local others = { a = person(3, 9, { walled = true }) }
    local g = clown({ others = others })
    g.press("N")
    g.run(13)
    check(others.a.calm == false and others.a.task.kind == "wander", "he runs against the wall for ever")
    local before = others.a.orders
    g.run(12)
    check(others.a.orders == before, "asked again")
    others.a.walled = nil
    g.run(20)
    check(level(others.a.pos, g.pos) < 3.2, "never again")
end)

test("from the manhole it lures them to its edge, a click pulls one in, and in the sewer there is none", function()
    local others = { a = person(2, 9), b = person(-8, 6), c = person(1, 14) }
    local g = clown({ others = others })
    local function moves() for _, o in pairs(others) do for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end end
    g.press("N")
    g.run(1)
    local last = seen(g, "mn_fan_1")[1].pos
    g.press("G")
    g.run(3, function()
        local now = seen(g, "mn_fan_1")[1].pos
        check(len(sub(now, last)) < 0.25, "it jumps " .. len(sub(now, last)))
        last = now
    end)
    near(level(last, g.pos), 0.68, 0.05, "not at the edge of the hole")
    check(last[3] > 0.1 and last[3] < 0.25, "not on the ground: " .. last[3])
    g.run(12)
    for e, o in pairs(others) do check(level(o.pos, g.pos) < 3 and level(o.pos, g.pos) > 1, e .. " is " .. level(o.pos, g.pos) .. " m away") end
    g.press(CLICK)
    local victim = nil
    g.run(3, moves)
    for e, o in pairs(others) do if o.kept then check(victim == nil) victim = e end end
    check(victim, "nobody was pulled in")
    local v = others[victim]
    check(v.calm and v.task.kind == "stand" and v.frozen, "the money took him out of the sewer again: " .. tostring(v.task and v.task.kind))
    local orders = v.orders
    g.press("E")
    g.run(3)
    check(#seen(g, "mn_") == 0, "money in the sewer")
    for e, o in pairs(others) do if e ~= victim then check(o.calm == false, e .. " still waits") end end
    g.press("N")
    g.run(1)
    check(#seen(g, "mn_") == 0 and v.orders == orders and v.calm)
    g.press("E")
    g.run(3)
    check(#seen(g, "mn_") == 3, "it does not come back at the hole")
end)

test("somebody who falls down is let be, and called again when he stands", function()
    local others = { a = person(2, 8) }
    local g = clown({ others = others })
    g.press("N")
    g.run(1)
    others.a.limp = true
    g.run(1)
    check(others.a.calm == false)
    others.a.limp = false
    g.run(9)
    check(others.a.calm and level(others.a.pos, g.pos) < 3.2)
end)

test("the setting says from how far; without its files the clown still works and says so", function()
    local others = { a = person(0, 18), b = person(0, 12) }
    local g = clown({ others = others })
    require("@/settings").values.money = 15
    g.press("N")
    g.run(1)
    check(others.b.orders and not others.a.orders)
    g = clown({ others = { a = person(0, 8) }, lacks = "mn_" })
    g.run(12)
    g.press("N")
    g.run(1)
    check(g.texts["The money could not be loaded"] and #seen(g, "mn_") == 0 and #seen(g, "pw_") > 20 and not g.others.a.orders)
end)

test("N held: the money lies on the ground before him, his hand is empty, N beside it takes it up again", function()
    for form, hand in pairs(HAND) do
        local g = clown(nil, form)
        local low = seen(g, hand)[1].pos[3]
        g.press("N")
        g.run(1)
        local sounds = g.heard("money")
        hold(g)
        g.run(1)
        check(#seen(g, "mn_heap") == 3 and #seen(g, "mn_fan") == 0 and g.heard("money") == sounds + 1, form .. ": it does not lie there")
        check(g.texts["The money stays here"] and math.abs(seen(g, hand)[1].pos[3] - low) < 0.03, "his hand is still up")
        local p = heap(g).pos
        near(p[3], 0.012, 0.002, "not on the ground")
        near(p[2] - g.pos[2], 0.8, 0.01, "not before him")
        g.press("N")
        g.run(1.5)
        check(#seen(g, "mn_heap") == 0 and #seen(g, "mn_fan") == 3 and len(sub(seen(g, "mn_fan_1")[1].pos, seen(g, hand)[1].pos)) < 0.24, "not in his hand again")
        g.press("N")
        g.run(1)
        check(#seen(g, "mn_") == 0)
        -- Straight from nothing, too.
        hold(g)
        check(#seen(g, "mn_heap") == 3 and #seen(g, "mn_fan") == 0)
    end
end)

test("they gather round the heap, not round him, and stay there while he is far away", function()
    for _, no_things in ipairs({ false, true }) do
        local others = { a = person(3, 9), b = person(-4, 12), c = person(1, 20) }
        local g = clown({ others = others, no_things = no_things })
        g.press("N")
        g.run(2)
        hold(g)
        local at = { unpack(heap(g).pos) }
        g.held.S = true
        g.run(8)
        g.held.S = nil
        check(level(g.pos, at) > 35, "the fake player is too slow")
        g.run(16)
        round_it(g, others, { "a", "b", "c" })
        check(level(heap(g).pos, at) < 0.001 and #seen(g, "mn_heap") == 3, "the heap moves")
        local before = others.a.orders
        g.run(10)
        check(others.a.orders == before, "they are told again and again")
        check((others.a.straight == true) == no_things and (g.logged("sent straight") ~= nil) == no_things, "the other way: " .. tostring(others.a.straight))
        -- A press from far away only says where it is.
        g.press("N")
        g.run(0.2)
        check(#seen(g, "mn_heap") == 3 and #seen(g, "mn_fan") == 0)
        local told = false
        for text in pairs(g.texts) do told = told or text:find("It lies %d+ m away") ~= nil end
        check(told, "not told where it is")
        -- Held, it comes back, and they are free.
        hold(g)
        check(#seen(g, "mn_") == 0 and others.a.calm == false and others.c.task.kind == "wander", "it does not come back")
    end
end)

test("a trap: left there, he goes along under the road and pulls one in; the others stay, also while he is in the sewer", function()
    local others = { a = person(3, 9), b = person(-4, 12), c = person(1, 20) }
    local g = clown({ others = others })
    local function moves() for _, o in pairs(others) do for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end end
    hold(g)
    g.held.S = true
    g.run(2)
    g.held.S = nil
    g.run(12)
    g.press("G")
    g.run(3)
    round_it(g, others, { "a", "b", "c" })
    check(#seen(g, "mn_fan") == 0 and #seen(g, "mn_heap") == 3)
    g.held.W = true
    for _ = 1, 100 do
        g.run(0.1)
        if level(g.pos, heap(g).pos) < 2 then break end
    end
    g.held.W = nil
    g.run(3)
    g.press(CLICK)
    g.run(3, moves)
    local victim, rest = nil, {}
    for e, o in pairs(others) do if o.kept then victim = e else table.insert(rest, e) end end
    check(victim and #rest == 2, "nobody was pulled in")
    g.press("E")
    g.run(4)
    round_it(g, others, rest)
    for _, e in ipairs(rest) do check(others[e].calm, e .. " was let go") end
    check(others[victim].calm and others[victim].task.kind == "stand" and #seen(g, "mn_heap") == 3)
    g.press("E")
    g.run(3)
    -- Out of the hole, too.
    check(level(g.pos, heap(g).pos) < 3.2, "the hole is too far from it")
    g.press("N")
    g.run(2)
    check(#seen(g, "mn_fan") == 3)
    hold(g)
    check(#seen(g, "mn_heap") == 3 and #seen(g, "mn_fan") == 0 and math.abs(heap(g).pos[3]) < 0.05, "not left from the hole")
end)

test("only where it can lie: not in the water, not over an edge; before a wall at his feet", function()
    local g = clown({ water = { -100, 0.5 } })
    hold(g)
    check(g.texts["Not in the water"] and #seen(g, "mn_heap") == 0 and #seen(g, "mn_fan") == 3)
    g = clown({ boxes = { { -50, -50, -20, 50, 0.4, 0 } } })
    hold(g)
    check(g.texts["Not here: the ground is not flat"] and #seen(g, "mn_heap") == 0 and #seen(g, "mn_fan") == 3)
    g = clown({ boxes = { H.GROUND, H.HOUSE }, pos = { 0, 9.3, 1 } })
    hold(g)
    check(#seen(g, "mn_heap") == 3 and heap(g).pos[2] < 9.4, "in the wall")
end)

test("too far away, in another form or without the mod the heap is gone and everybody is free", function()
    local ways = {
        far = function(g) g.pos = { 0, -130, 1 } end,
        human = function(g) g.turn("human") end,
        zifir = function(g) g.turn("zifir") end,
        spider = function(g) g.turn("spider") end,
        restore = function(g) g.events["vise.mods.restore_all"]() end,
        unload = function(g) g.unload() g.tick = function() end end,
    }
    for name, leave in pairs(ways) do
        local others = { a = person(3, 6), b = person(-3, 12) }
        local g = clown({ others = others })
        hold(g)
        g.run(5)
        check(others.a.calm and others.b.calm)
        leave(g)
        g.run(name == "zifir" and 4 or 1)
        check(#seen(g, "mn_") == 0, name .. ": it still lies there")
        for e, o in pairs(others) do check(o.calm == false and o.task.kind == "wander", name .. ": " .. e .. " still waits") end
    end
    -- In a car it stays, so that he can come back.
    local others = { a = person(3, 6) }
    local g = clown({ others = others })
    hold(g)
    g.riding, g.foot = true, false
    g.run(6)
    check(#seen(g, "mn_heap") == 3 and others.a.calm, "gone when he drives")
end)

test("the mod asks for exactly the money files that were built", function()
    local g = clown()
    local asked = {}
    for _, o in pairs(g.objects) do if o.model:sub(1, 3) == "mn_" then asked[o.model] = true end end
    local files = vim.fn.glob("stream/money/*.zdr", true, true)
    check(#files == 6 and H.count(asked) == 6)
    for _, path in ipairs(files) do check(asked[path:match("([%w_]+)%.zdr$")], path) end
end)

H.finish()
