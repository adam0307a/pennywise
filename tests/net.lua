-- The web traps: between two things, on the ground, and who sticks to them.
-- Run from the spider-mod folder: nvim -l tests/net.lua

local H = dofile("tests/harness.lua")
local test, check, near, world, start = H.test, H.check, H.near, H.world, H.start
local UP, GROUND = H.UP, H.GROUND
local Gait, Span = require("@/gait"), require("@/span")
local add, sub, dot, len, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.cross
local LMB = 0x01

local function trunk(x, y, tall, thick) local w = (thick or 0.5) / 2 return { x - w, y - w, -1, x + w, y + w, tall or 9 } end
-- Two walls with an alley of `wide` metres between them; their fronts are at y = 10.
local function alley(wide) return { GROUND, { -40, 10, 0, -wide / 2, 40, 20 }, { wide / 2, 10, 0, 40, 40, 20 } } end

-- How far a place is from the surface of the nearest box.
local function off_solid(boxes, p)
    local best = math.huge
    for _, b in ipairs(boxes) do
        local out, deep = 0, math.huge
        for i = 1, 3 do
            local d = math.max(b[i] - p[i], p[i] - b[i + 3])
            if d > 0 then out = out + d * d end
            deep = math.min(deep, -d)
        end
        best = math.min(best, out > 0 and math.sqrt(out) or math.max(0, deep))
    end
    return best
end

local function look_over(web, boxes, wide)
    for i, orb in ipairs(web.orbs) do
        check(orb.a * 2 <= wide / #web.orbs + 0.7 or orb.size == "a", "orb of size " .. orb.size .. " in " .. wide .. " m")
        if web.low then
            local lowest = orb.at[3] - orb.b
            check(lowest > 0.05 and lowest < 0.4, "the web is " .. lowest .. " m over the ground")
        end
        local left, right = 0, 0
        for _, r in ipairs(orb.ropes) do
            near(len(r.dir), 1, 1e-6)
            local tied = #web.orbs == 2 and math.abs(dot(sub(r.at, web.at), web.x)) < 0.05
            check(tied or off_solid(boxes, r.at) < 0.05, string.format("a rope of orb %d ends %.2f m from anything, at %.1f %.1f %.1f", i, off_solid(boxes, r.at), r.at[1], r.at[2], r.at[3]))
            if dot(r.dir, web.x) > 0.5 then right = right + 1 elseif dot(r.dir, web.x) < -0.5 then left = left + 1 end
        end
        check(left >= 1 and right >= 1, left .. " ropes to the left, " .. right .. " to the right")
    end
end

for _, wide in ipairs({ 3, 4.4, 5, 7, 9.5, 12, 14.5, 18, 26 }) do
    test("a web fits between two trees " .. wide .. " m apart, and its ropes hold on to them", function()
        local boxes = { GROUND, trunk(-wide / 2 - 0.25, 12), trunk(wide / 2 + 0.25, 12) }
        -- Aimed at the sides that he sees, 1 and 3 m high.
        local web = assert(Span.between(world(boxes), { -wide / 2 - 0.2, 11.75, 1 }, { 0, -1, 0 }, { wide / 2 + 0.3, 11.75, 3 }, { 0, -1, 0 }))
        near(web.half * 2, wide, 0.02) near(web.at[1], 0, 0.02)
        check(#web.orbs == (wide > 15 and 2 or 1), #web.orbs .. " orbs")
        look_over(web, boxes, wide)
    end)
end

test("between two houses: aimed at the walls of the alley, or at their fronts beside it", function()
    for _, wide in ipairs({ 4, 8, 13, 22 }) do
        local boxes = alley(wide)
        local web = assert(Span.between(world(boxes), { -wide / 2, 14, 2 }, { 1, 0, 0 }, { wide / 2, 14, 5 }, { -1, 0, 0 }))
        near(web.half * 2, wide, 0.02) near(web.at[2], 14, 0.01)
        look_over(web, boxes, wide)
        web = assert(Span.between(world(boxes), { -wide / 2 - 1.5, 10, 2 }, { 0, -1, 0 }, { wide / 2 + 0.6, 10, 2 }, { 0, -1, 0 }))
        near(web.half * 2, wide, 0.02, "not in the mouth of the alley")
        look_over(web, boxes, wide)
    end
end)

test("too near, too far, slanting ground, and high up between two roofs", function()
    local ray = world({ GROUND })
    local web, why = Span.between(ray, { 0, 0, 1 }, { 1, 0, 0 }, { 1.5, 0, 1 }, { -1, 0, 0 })
    check(web == nil and why == "Too close together")
    web, why = Span.between(ray, { 0, 0, 1 }, { 1, 0, 0 }, { 40, 0, 1 }, { -1, 0, 0 })
    check(web == nil and why == "Too far apart")
    web = assert(Span.between(world(alley(8)), { -4, 14, 14 }, { 1, 0, 0 }, { 4, 14, 16 }, { -1, 0, 0 }))
    check(not web.low) near(web.at[3], 15, 1e-6)
    look_over(web, alley(8), 8)
    -- Trees that end below the upper ropes: nothing is tied to the air.
    local stumps = { GROUND, trunk(-4.25, 12, 4), trunk(4.25, 12, 4) }
    web = assert(Span.between(world(stumps), { -4.2, 11.75, 1 }, { 0, -1, 0 }, { 4.2, 11.75, 1 }, { 0, -1, 0 }))
    look_over(web, stumps, 8)
    -- Under a low roof the web is not much higher than the room.
    local boxes = { GROUND, { -40, 0, 0, -6, 40, 20 }, { 6, 0, 0, 40, 40, 20 }, { -6, 0, 3.4, 6, 40, 20 } }
    web = assert(Span.between(world(boxes), { -6, 14, 1 }, { 1, 0, 0 }, { 6, 14, 1 }, { -1, 0, 0 }))
    check(web.orbs[1].size == "a", web.orbs[1].size)
end)

test("finds what stands on either side of the place that is aimed at", function()
    local q = { 0, 12, 2 }
    local ray = world({ GROUND, trunk(-3, 12.6), trunk(4, 11.2) })
    local a, na, b, nb = Span.sides(ray, q, { 0, 0.9, -0.3 })
    check(a and a[1] < -2.5 and b[1] > 3.5, "not the two trees")
    check(Span.between(ray, a, na, b, nb))
    -- Straight across an alley, not slanting along it.
    a, na, b = Span.sides(world(alley(9)), { 1, 20, 2 }, { 0.2, 1, -0.2 })
    check(math.abs(a[2] - b[2]) < 1, "slanting: " .. a[2] - b[2])
    local none, left, right = Span.sides(world({ GROUND, trunk(-3, 12) }), q, { 0, 1, 0 })
    check(none == nil and left > 0 and right == 0)
end)

test("the pieces of a web are models that exist, square to each other, and ropes have no gap", function()
    local boxes = alley(26)
    local low = { GROUND, { -40, 0, 0, -7, 40, 20 }, { 7, 0, 0, 40, 40, 20 }, { -7, 0, 3.4, 7, 40, 20 } }
    for _, web in ipairs({ Span.between(world(low), { -7, 14, 1 }, { 1, 0, 0 }, { 7, 14, 1 }, { -1, 0, 0 }), Span.between(world(boxes), { -13, 14, 2 }, { 1, 0, 0 }, { 13, 14, 2 }, { -1, 0, 0 }), Span.lying({ 1, 2, 0 }, UP),
        Span.lying({ 1, 2, 3 }, Gait.norm({ 1, 0.3, 0.2 })), Span.between(world(alley(5)), { -2.5, 14, 2 }, { 1, 0, 0 }, { 2.5, 14, 2 }, { -1, 0, 0 }) }) do
        local list = Span.pieces(web)
        local ropes = {}
        for _, p in ipairs(list) do
            local s = check(H.spheres[p.model], "no model " .. p.model) or H.spheres[p.model]
            near(len(p.r), 1, 1e-6) near(len(p.f), 1, 1e-6) near(dot(p.r, p.f), 0, 1e-6)
            near(len(sub(cross(p.r, p.f), p.u)), 0, 1e-6, "left-handed")
            check(s[4] < 2.6, p.model .. " is too big to be found: " .. s[4])
            if not p.rope then
                local size = Span.SIZES[p.orb.size]
                local d = sub(p.at, p.orb.at)
                check(math.abs(dot(d, web.x)) < size[1] and math.abs(dot(d, web.z)) < size[2] and math.abs(dot(d, web.y)) < 1e-6, p.model .. " lies outside its web")
                local full = math.sqrt((size[1] / size[3]) ^ 2 + (size[2] / size[4]) ^ 2)
                check(s[4] < full + 0.1 and s[4] > full * 0.7 and math.sqrt(s[1] ^ 2 + s[2] ^ 2 + s[3] ^ 2) < (web.lying and 0.75 or 0.45), p.model .. " is not the cell it is taken for")
            end
        end
        for _, orb in ipairs(web.orbs) do
            for _, r in ipairs(orb.ropes) do
                for i = 0, 40 do
                    local at, on = add(r.at, r.dir, -r.long * i / 40), false
                    for _, p in ipairs(list) do
                        local half = p.model == "wb_tie" and 0.81 or 1.81
                        if p.rope and len(sub(at, add(p.at, p.f, dot(sub(at, p.at), p.f)))) < 1e-3 and math.abs(dot(sub(at, p.at), p.f)) < half then on = true end
                    end
                    check(on, "a gap in a rope of " .. r.long .. " m")
                end
            end
        end
    end
end)

local function somebody(x, y, more)
    local o = { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
    for k, v in pairs(more or {}) do o[k] = v end
    return o
end

-- Walks everybody in `who` north (or south) at `speed` for as long as they can.
local function walk(g, who, speed)
    return function()
        for _, e in ipairs(who) do
            local o = g.others[e]
            if o and not o.frozen then o.pos = { o.pos[1], o.pos[2] + speed / (g.fps or 60), o.pos[3] } end
        end
    end
end

local function silk(g, name)
    local list = {}
    for h, o in pairs(g.objects) do
        if o.model:sub(1, #name) == name and g.visible[h] ~= false then table.insert(list, o) end
    end
    return list
end

local TREES = { GROUND, trunk(-4, 12), trunk(4, 12) }
local function game(opts)
    opts.models = opts.models == nil and true or opts.models
    local g = start(opts)
    g.fps = opts.fps
    g.pitch = opts.pitch or -math.atan2(3.6, 12) -- at the ground, 12 m ahead
    g.turn()
    g.run(1)
    return g
end

for _, how in ipairs({ { 1.4, 60 }, { 6, 25 }, { -6, 25 }, { 9, 20 }, { 15, 10 } }) do
    test(string.format("G between two trees: whoever goes through at %g m/s sticks to the web (%d frames a second)", how[1], how[2]), function()
        local from = how[1] > 0 and 9.5 or 14.5
        local g = game({ boxes = TREES, fps = how[2], others = { a = somebody(1, from), b = somebody(-1.5, from), beside = somebody(6, from) } })
        g.press("G")
        check(g.logged("web stretched"), "no web between the trees")
        check(not g.logged("laid down"))
        g.run(4, walk(g, { "a", "b", "beside" }, how[1]))
        for _, e in ipairs({ "a", "b" }) do
            local o = g.others[e]
            check(o.frozen and o.calm and o.task.kind == "stand", e .. " walks on, at " .. o.pos[2])
            near(math.abs(o.pos[2] - 12), 0.2, 0.06, "not at the web")
            check((o.pos[2] < 12) == (how[1] > 0), "hangs on the wrong side")
            near(o.pos[3], 1.22, 0.01, "does not hang")
            near(math.cos(o.rot[3]), how[1] > 0 and 1 or -1, 1e-3, "does not face the web")
            check(o.pace == nil or o.pace == 1)
        end
        check(not g.others.beside.frozen, "somebody beside the tree sticks")
        -- Silk round each of them, and nobody is touched any more.
        check(#silk(g, "wb_wrap_1") == 2 and #silk(g, "wb_wrap_2") == 2 and #silk(g, "wb_grip") == 2 and #silk(g, "wb_feet") == 0, "silk round them")
        for _, o in ipairs(silk(g, "wb_wrap_1")) do
            check(math.min(len(sub(o.pos, g.others.a.pos)), len(sub(o.pos, g.others.b.pos))) < 0.01, "silk beside them")
        end
        local handled = g.handled.a
        g.run(3)
        check(g.handled.a == handled, "moved again and again: they would tremble")
    end)
end

test("G at one tree, then at the other: a web between them, wherever he stands", function()
    local g = game({ boxes = TREES, pitch = 0 })
    g.press("G")
    check(g.logged("web stretched"), "he looks through between them: no web")
    g = game({ boxes = { GROUND, trunk(-4, 12), trunk(4, 14), trunk(-9, 13) }, pitch = 0 })
    g.yaw = math.atan2(4, 12) -- to the left
    g.run(0.2)
    g.press("G")
    check(g.logged("one end is fixed"), "did not take the first tree")
    check(g.texts["Aim at the other side, press G"], "does not say what to do")
    local lines = g.lines
    g.run(1 / 60)
    check(g.lines > lines, "no thread to the first tree")
    g.pitch = -0.5
    g.run(0.1)
    g.press("G")
    check(g.texts["Aim at a tree or a wall"] and not g.logged("web stretched") and not g.logged("laid down"), "took the ground for the other end")
    g.pitch = 0
    g.yaw = -math.atan2(4, 14) - math.rad(3.5) -- a little beside it
    g.run(0.1)
    g.press("G")
    check(g.logged("web stretched"), "missed the other tree")
    check(#silk(g, "wb_") > 0 or g.run(2) or #silk(g, "wb_") > 0, "not seen")
end)

test("whoever aims at the ground twice does not want the other end any more", function()
    local g = game({ boxes = { GROUND, H.HOUSE }, pitch = 0 })
    g.press("G")
    g.pitch = -0.9
    g.run(0.3)
    g.press("G")
    check(not g.logged("laid down"))
    g.press("G")
    check(g.logged("laid down"))
end)

test("twice on the same wall: there. At a kerb, near his feet or with nothing on the sides: on the ground", function()
    local g = game({ boxes = { GROUND, H.HOUSE }, pitch = 0 })
    g.press("G") g.press("G")
    check(g.logged("laid down"), "not on the wall")
    g = game({ boxes = { GROUND, { -30, 12, 0, 30, 30, 0.4 } }, pitch = -math.atan2(3.4, 12) })
    g.press("G")
    check(g.logged("laid down") and not g.logged("one end"), "took the kerb for a wall")
    g = game({ boxes = { GROUND, trunk(-3, 3), trunk(3, 3) }, pitch = -1.0 })
    g.press("G")
    check(g.logged("laid down"), "not near his feet")
    g = game({ boxes = { GROUND, trunk(-4, 12) } })
    g.press("G")
    check(g.logged("laid down") and g.logged("0 to the right"), "with one tree")
end)

test("whoever walks onto a web on the ground gets stuck in it, not at its edge; others are left alone", function()
    local g = game({ others = { a = somebody(0.5, 8.2), b = somebody(-0.6, 8.2), far = somebody(6, 12) } })
    g.press("G")
    g.run(6, walk(g, { "a", "b" }, 1.4))
    for _, e in ipairs({ "a", "b" }) do
        local o = g.others[e]
        check(o.frozen, "walked over it")
        near(o.pos[3], 1, 1e-6, "lifted off the ground")
        check(o.pos[2] > 8.8 and o.pos[2] < 12, "stuck at " .. o.pos[2])
        check(o.pace == 1, "still slow")
    end
    check(#silk(g, "wb_feet") == 2 and #silk(g, "wb_grip") == 0 and #silk(g, "wb_wrap_1") == 2, "silk round them")
    check(not g.others.far.frozen and g.others.far.pace == nil)
end)

test("people of the story and animals are only held up", function()
    local g = game({ others = { story = somebody(0.5, 11, { needed = true }), dog = somebody(-0.5, 11, { animal = true }) } })
    g.press("G")
    g.run(3)
    for _, e in ipairs({ "story", "dog" }) do check(not g.others[e].frozen and g.others[e].pace == 0.25, e) end
    g.turn()
    for _, e in ipairs({ "story", "dog" }) do check(g.others[e].pace == 1, e .. " stays slow") end
end)

local function free(o) return o.frozen == false and o.calm == false and o.task and o.task.kind == "wander" end

test("set free when the web is worn out, when he becomes human, and when another web takes its place", function()
    local g = game({ boxes = TREES, fps = 10, others = { a = somebody(1, 9.5) } })
    g.press("G")
    g.run(4, walk(g, { "a" }, 1.4))
    check(g.others.a.frozen)
    g.run(170)
    check(g.others.a.frozen, "free too early")
    g.run(10)
    check(free(g.others.a), "not free when the web is gone")
    check(#silk(g, "wb_") == 0, "silk is left")
    g.others.a.pos = { 1, 9.5, 1 }
    g.press("G")
    g.run(4, walk(g, { "a" }, 1.4))
    check(g.others.a.frozen, "a second web does not hold")
    g.pitch = -0.9
    g.run(0.3)
    for _ = 1, 3 do g.press("G") g.run(0.5) end
    check(free(g.others.a), "held by a web that is gone")
    g.run(3)
    g.others.a.pos = { 0, 4, 1 }
    g.run(3)
    check(g.others.a.frozen)
    g.turn()
    check(free(g.others.a), "not free when he is human")
    g.run(1)
    for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "wb_", o.model .. " is left") end
end)

test("the bite reaches those who hang there; when they die they drop", function()
    local g = game({ boxes = { GROUND, trunk(-3, 6), trunk(3, 6) }, pitch = -math.atan2(3.6, 6), others = { a = somebody(0.2, 4) } })
    g.press("G")
    check(g.logged("web stretched"))
    g.run(3, walk(g, { "a" }, 1.4))
    check(g.others.a.frozen)
    g.held.W = true
    g.run(0.7)
    g.held.W = nil
    g.press("E")
    g.run(0.6)
    check(not g.others.a.limp, "wrapped up somebody who hangs there")
    g.press(LMB)
    check(g.others.a.hp < 200, "not bitten")
    g.others.a.hp = 0
    g.run(0.5)
    check(g.others.a.frozen == false and #silk(g, "wb_wrap_1") == 0, "a dead one hangs on")
end)

test("six hang there at most, none in another; the rest is slow", function()
    local others, names = {}, {}
    for i = 1, 9 do
        others["p" .. i] = somebody(-0.2 + 0.05 * i, 9 + 0.1 * i)
        table.insert(names, "p" .. i)
    end
    local g = game({ boxes = TREES, others = others })
    g.press("G")
    g.run(5, walk(g, names, 1.4))
    local hang = {}
    for _, o in pairs(g.others) do if o.frozen then table.insert(hang, o) end end
    check(#hang >= 5 and #hang <= 6, #hang .. " hang there")
    for i, a in ipairs(hang) do
        for k = 1, i - 1 do check(len(sub(a.pos, hang[k].pos)) > 0.58, "one in another: " .. len(sub(a.pos, hang[k].pos))) end
        check(math.abs(a.pos[1]) < 3.3, "hangs beside the web")
    end
end)

test("three webs one after the other all get their models; a fourth takes the place of the first", function()
    local g = game({ boxes = TREES })
    g.press("G")
    g.run(0.3)
    g.pitch = -0.9
    g.run(0.3)
    g.press("G") g.run(0.1) g.press("G")
    g.run(4)
    local function cells(name) return #silk(g, name) end
    check(cells("wb_g_") == 16, cells("wb_g_") .. " cells on the ground")
    check(cells("wb_c_") == 4, cells("wb_c_") .. " cells between the trees")
    check(cells("wb_tie") + cells("wb_rope") >= 8, "ropes")
    check(not g.logged("no web"), g.logged("no web"))
    g.press("G")
    g.run(4)
    check(cells("wb_g_") == 24 and cells("wb_c_") == 0 and cells("wb_tie") == 0, "the first is still there")
    -- Nothing is made twice, nothing is left behind.
    local made = 0
    for _, o in pairs(g.objects) do if o.model:sub(1, 3) == "wb_" then made = made + 1 end end
    check(made == 24 + 24, made .. " objects")
    g.unload()
    for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "wb_", o.model .. " is left") end
end)

test("nothing is left of a web that he gives up before it is there, and no web takes another's pieces", function()
    local g = game({ boxes = TREES, delay = 40 })
    g.press("G")
    g.run(0.3)
    g.turn()
    g.run(6)
    for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "wb_", o.model .. " is left") end
    -- The pieces come up somewhere else than they were asked for, so they have to be looked for all around.
    g = game({ strays = "^wb_g_", delay = 55, pitch = -0.9 })
    g.press("G")
    g.run(4)
    check(#silk(g, "wb_g_") == 8, #silk(g, "wb_g_") .. " cells")
    g.press("G")
    g.run(4)
    check(#silk(g, "wb_g_") == 16, #silk(g, "wb_g_") .. " cells of two webs")
    for _, o in ipairs(silk(g, "wb_g_")) do check(o.pos[3] > 0 and o.frozen, "a cell that no web has") end
end)

test("the ropes fly out, the web is woven from the middle; then it costs nothing until it trembles", function()
    local g = game({ boxes = TREES, others = { a = somebody(1, 9.5) } })
    g.run(0.2)
    g.press("G")
    local seen = {}
    for _ = 1, 120 do
        g.run(1 / 60)
        table.insert(seen, #silk(g, "wb_c_"))
    end
    check(seen[1] == 0 and seen[#seen] == 4, "cells: " .. seen[1] .. ", then " .. seen[#seen])
    for i = 2, #seen do check(seen[i] >= seen[i - 1] and seen[i] <= seen[i - 1] + 1, "all at once") end
    g.run(1)
    local function moves(name)
        local before = {}
        for h, o in pairs(g.objects) do if o.model:sub(1, #name) == name then before[h] = o.pos end end
        g.run(1 / 60)
        local n, far = 0, 0
        for h, p in pairs(before) do
            if g.objects[h].pos ~= p then n, far = n + 1, math.max(far, len(sub(p, g.objects[h].pos))) end
        end
        return n, far
    end
    check(moves("wb_c_") == 0, "moved without need")
    local function where() for h, o in pairs(g.objects) do if o.model == "wb_c_1" and g.visible[h] then return o.pos end end end
    local place = where()
    g.run(3, function() if not g.others.a.frozen then walk(g, { "a" }, 1.4)() end end)
    check(g.others.a.frozen)
    g.run(5)
    check(moves("wb_") == 0, "never comes to rest")
    near(len(sub(place, where())), 0, 1e-6, "not back in its place")
end)

test("without models the web is drawn with lines, and holds all the same", function()
    local g = game({ boxes = TREES, lacks = "wb_", others = { a = somebody(1, 9.5) } })
    local lines = g.lines
    g.run(1 / 60)
    local bare = g.lines - lines
    g.press("G")
    g.run(14, walk(g, { "a" }, 1.4))
    check(g.logged("no web"), "does not say that the models are missing")
    lines = g.lines
    g.run(1 / 60)
    check(g.lines - lines > bare + 40, "not drawn")
    check(g.others.a.frozen, "does not hold")
    -- The same when he wants lines.
    g = game({ boxes = TREES, others = { a = somebody(1, 9.5) } })
    require("@/settings").values.model = false
    g.press("G")
    g.run(4, walk(g, { "a" }, 1.4))
    check(#silk(g, "wb_") == 0 and g.others.a.frozen)
    require("@/settings").values.model = true
    g.run(3)
    check(#silk(g, "wb_c_") == 4 and #silk(g, "wb_wrap_1") == 1, "no models when he wants them again")
end)

test("a car is stopped by a web between two trees", function()
    local g = game({ boxes = { GROUND, trunk(-4, 14), trunk(4, 14) }, pitch = -math.atan2(3.6, 14), others = { car = somebody(0, 6, { car = true, vel = { 0, 20, 0 } }) } })
    g.press("G")
    g.run(2, function()
        local c = g.others.car
        c.pos = { c.pos[1], c.pos[2] + c.vel[2] / 60, c.pos[3] }
    end)
    check(g.others.car.vel[2] < 2, "goes on at " .. g.others.car.vel[2])
    check(g.others.car.pos[2] < 16, "went through, to " .. g.others.car.pos[2])
end)

test("people who vanish or are taken away by another mod do no harm", function()
    local g = game({ boxes = TREES, others = { a = somebody(1, 9.5), b = somebody(-1, 9.5) } })
    g.press("G")
    g.run(3, walk(g, { "a", "b" }, 1.4))
    check(g.others.a.frozen and g.others.b.frozen)
    g.others.a = nil
    g.others.b.pos = { 20, 0, 5 }
    g.run(0.5)
    check(g.others.b.frozen == false and #silk(g, "wb_wrap_1") == 0)
    check(g.logged("failed") == nil, g.logged("failed"))
end)

H.finish()
