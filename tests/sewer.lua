-- The room under the road: who is pulled in stands there alive, he goes down to them and up again.
-- Here the files of the tunnels are missing: the room must be what it is without them. With them: tests/tunnels.lua.
-- Run from the spider-mod folder: nvim -l tests/sewer.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local CLICK, DEEP = 0x01, 40

local function person(x, y, more)
    local p = { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
    for k, v in pairs(more or {}) do p[k] = v end
    return p
end
-- The fake game does not move others by itself.
local function moves(g) return function()
    for _, o in pairs(g.others) do if not o.frozen then for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end end
end end
local function run(g, seconds) g.run(seconds, moves(g)) end

local function clown(opts, form)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = opts.models == nil or opts.models, opts.bones or "fine", 25
    opts.lacks = opts.lacks or "tn_"
    local g = start(opts)
    g.turn(form or "kasvet")
    run(g, 2.5)
    return g
end
-- In a manhole, with `n` people pulled in.
local function hunter(n, opts, form)
    opts = opts or {}
    opts.others = opts.others or {}
    local g = clown(opts, form)
    g.press("G")
    run(g, 5)
    for i = 1, n do
        g.others["p" .. i] = person(1.5, 0.5)
        run(g, 0.4)
        g.press(CLICK)
        run(g, 3)
    end
    return g
end
local function parts(g, model)
    local list = {}
    for h, o in pairs(g.objects) do if o.model == model then table.insert(list, { o = o, seen = g.visible[h], h = h }) end end
    return list
end
local function down(g) g.press("E") run(g, 1.6) end
local function worn_seen(g)
    local n, low, high = 0, 1e9, -1e9
    for h, o in pairs(H.worn(g)) do
        if g.visible[h] then n, low, high = n + 1, math.min(low, o.pos[3]), math.max(high, o.pos[3]) end
    end
    return n, low, high
end
local function level(a, b) return math.sqrt((a[1] - b[1]) ^ 2 + (a[2] - b[2]) ^ 2) end

test("whoever is pulled in lives: on their feet, calm, unhurt, held and out of sight, and he is told", function()
    local g = hunter(1)
    local a = g.others.p1
    check(a and a.hp == 200 and a.kept and a.stands and a.calm and not a.limp, "not kept")
    check(g.invincible.p1 == true and a.frozen and a.solid == false and g.visible.p1 == false and a.pos[3] < -5)
    check(g.texts["E: go down and look"], "nobody tells him")
end)

test("E fades to black, and then he is in the room: all of it in sight, far under the road, the player still above", function()
    local g = hunter(2)
    g.pos[3] = 1
    g.press("E")
    local darkest, was = 0, 0
    g.run(0.4, moves(g))
    check(g.dark > 0.9 and not g.filmed or g.filmed, "no fade")
    run(g, 0.12)
    check(g.dark == 1 and g.filmed, "not black when the picture changes: " .. g.dark)
    run(g, 1.6)
    check(g.dark == 0, "it stays black")
    local rooms = 0
    for h, o in pairs(g.objects) do
        if o.model:sub(1, 3) == "sw_" then
            if o.model ~= "sw_eyes" then
                check(g.visible[h], o.model .. " is not seen")
                check(o.pos[3] + DEEP > -1 and o.pos[3] + DEEP < 9 and level(o.pos, g.pos) < 13, o.model .. " is elsewhere")
            end
            check(o.solid == false and o.frozen)
            rooms = rooms + 1
        end
    end
    check(rooms > 50, rooms .. " pieces")
    local n, low, high = worn_seen(g)
    check(n == 34 and low > -DEEP - 0.6 and high < -DEEP + 2.6 and high > -DEEP + 1.4, string.format("%d pieces of him from %.2f to %.2f", n, low, high))
    near(g.pos[3], 1, 1e-6, "the player left the road")
    check(g.visible["ped-1"] == false and g.invincible["ped-1"] == true and g.frozen)
    check(g.cam[3] < -DEEP + 6 and g.cam[3] > -DEEP and level(g.cam, g.pos) < 7, "the camera is not in the room")
    local lid = parts(g, "mh_lid_1")[1]
    check(level(lid.o.pos, g.pos) < 0.05, "the lid is open over him")
    -- He looks where the lights are.
    local middle, him = parts(g, "sw_water")[1].o.pos, parts(g, "kv_chest_1")[1].o
    local f = Gait.norm({ middle[1] - him.pos[1], middle[2] - him.pos[2], 0 })
    check(level(him.pos, middle) > 3 and f[1] * -math.sin(him.rot[3]) + f[2] * math.cos(him.rot[3]) > 0.98, "he looks away from the lights")
    check(#g.lamps >= 6 and g.heard("drip") >= 1 and g.ear[3] < -DEEP + 6)
end)

test("they stand in a ring, apart, upright, their faces and bright eyes to the lights", function()
    local g = hunter(5)
    down(g)
    local middle = parts(g, "sw_water")[1].o.pos
    for i = 1, 5 do
        local a = g.others["p" .. i]
        check(g.visible["p" .. i] and math.abs(a.pos[3] + DEEP - 1) < 0.03, "not on the floor: " .. a.pos[3])
        local to, h = Gait.norm({ middle[1] - a.pos[1], middle[2] - a.pos[2], 0 }), a.rot[3]
        check(to[1] * -math.sin(h) + to[2] * math.cos(h) > 0.97, "looks away")
        near(level(a.pos, middle), 2.7, 0.15, "the ring")
        check(a.rot[1] == 0 and a.rot[2] == 0, "leans")
        for k = 1, i - 1 do check(level(a.pos, g.others["p" .. k].pos) > 1.2, "in each other") end
    end
    local eyes = 0
    for _, e in ipairs(parts(g, "sw_eyes")) do
        if e.seen then
            eyes = eyes + 1
            local best = 9
            for i = 1, 5 do
                local function eye(tag) return { vise.native.call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", "p" .. i, tag, 0, 0, 0) } end
                local l, r = eye(6354), eye(7890)
                best = math.min(best, Gait.len(Gait.sub(Gait.add(l, Gait.sub(r, l), 0.5), e.o.pos)))
            end
            check(best < 0.004, "the eyes are " .. best .. " m from any face")
        end
    end
    check(eyes == 5, eyes .. " pairs of eyes")
end)

test("nobody down there is touched again once they stand, so that they do not shake; whoever strays is put back", function()
    local g = hunter(5)
    check((g.calls["TASK::TASK_STAND_STILL"] or 0) == 5, "they were not told to stand still")
    down(g)
    local before = {}
    for i = 1, 5 do before[i] = g.handled["p" .. i] end
    g.held.W = true
    run(g, 5)
    for i = 1, 5 do check(g.handled["p" .. i] == before[i], "p" .. i .. " was moved " .. g.handled["p" .. i] - before[i] .. " times in 5 s") end
    -- Somebody slips away: back once.
    local p = g.others.p3
    local at = { unpack(p.pos) }
    p.pos = { at[1] + 1, at[2], at[3] }
    run(g, 1)
    near(level(p.pos, at), 0, 0.01, "not put back")
    check(g.handled.p3 == before[3] + 2 and g.logged("from their place"))
    -- One who will not stay: not again and again.
    for _ = 1, 45 do
        p.pos = { at[1] + 1, at[2], at[3] }
        run(g, 0.2)
    end
    check(g.handled.p3 <= before[3] + 6, "moved " .. g.handled.p3 - before[3] .. " times")
    -- Up and down again: everybody at their place in the new room.
    g.held.W = nil
    g.press("E")
    run(g, 2)
    g.press("E")
    run(g, 2)
    local middle = parts(g, "sw_water")[1].o.pos
    for i = 1, 5 do near(level(g.others["p" .. i].pos, middle), 2.7, 0.15, "the ring") end
end)

test("three lights go round each other over their heads, all one way, never touching, and light the room from there", function()
    local g = hunter(3)
    down(g)
    local middle = parts(g, "sw_water")[1].o.pos
    middle = { middle[1], middle[2], middle[3] + 3.7 }
    local turned, before = { 0, 0, 0 }, {}
    for _ = 1, 100 do
        g.run(1 / 25)
        local orbs = parts(g, "sw_orb")
        table.sort(orbs, function(a, b) return a.h < b.h end)
        check(#orbs == 3)
        for i, o in ipairs(orbs) do
            local d = Gait.sub(o.o.pos, middle)
            check(o.seen and Gait.len(d) > 0.5 and Gait.len(d) < 0.9, "a light is " .. Gait.len(d) .. " m off")
            check(o.o.pos[3] - middle[3] > -0.6, "in his hat")
            for k = 1, i - 1 do check(Gait.len(Gait.sub(o.o.pos, orbs[k].o.pos)) > 0.5, "two lights touch") end
            local lamp = 9
            for _, l in ipairs(g.lamps) do lamp = math.min(lamp, Gait.len(Gait.sub(l.at, o.o.pos))) end
            check(lamp < 0.01, "no lamp in it")
            local a = math.atan2(d[2], d[1])
            if before[i] then
                local step = (a - before[i] + math.pi) % (2 * math.pi) - math.pi
                check(step > 0, "goes back")
                turned[i] = turned[i] + step
            end
            before[i] = a
        end
    end
    for i = 1, 3 do check(turned[i] > 6 and turned[i] < 12, "turned by " .. turned[i]) end
end)

test("the game finds every part, each its own, also when they come slowly, and the log says what is missing if not", function()
    for _, opts in ipairs({ {}, { slots = 3, delay = 6 }, { slots = 1, delay = 1 }, { delay = 25 }, { strays = "^sw_" }, { strays = "^sw_dome", slots = 3 }, { strays = "^sw_", delay = 70, slots = 200 } }) do
        opts.models, opts.bones, opts.fps, opts.lacks = true, "fine", 25, "tn_"
        local g = H.start(opts)
        g.turn("kasvet")
        run(g, 7)
        g.press("G")
        run(g, 10)
        local ready = false
        for _, line in ipairs(g.log) do
            ready = ready or line:find("sewer ready", 1, true) ~= nil
            check(not line:find("no sewer", 1, true) and not line:find(" failed: ", 1, true), line)
        end
        check(ready, "not ready")
        -- Nothing is made twice, and nothing stays behind unseen.
        local count = {}
        for _, o in pairs(g.objects) do count[o.model] = (count[o.model] or 0) + 1 end
        for name, n in pairs({ sw_eyes = 8, sw_sky = 1, sw_flames = 4, sw_pillar = 8, sw_arch = 8, sw_orb = 3, sw_water = 1, sw_wall_1 = 4, sw_wall_2 = 4, sw_bars_1 = 3, sw_bars_2 = 3,
            sw_mouth_1 = 1, sw_mouth_2 = 1, sw_shaft = 1, sw_floor = 8, sw_candles = 4, sw_dome = 8 }) do
            check(count[name] == n, name .. ": " .. tostring(count[name]))
        end
        -- Each at a place of its own in the room.
        g.press("E")
        run(g, 2)
        local at = {}
        for _, o in pairs(g.objects) do
            if o.model:sub(1, 3) == "sw_" and o.model ~= "sw_eyes" and o.model ~= "sw_orb" then
                local key = string.format("%s %.2f %.2f %.2f %.2f", o.model, o.pos[1], o.pos[2], o.pos[3], o.rot[3])
                check(not at[key], "two at one place: " .. key)
                at[key] = true
            end
        end
    end
end)

test("a few parts that never come do not keep him out, many do, and the log says which", function()
    local function said(pattern, line)
        local g = H.start({ models = true, bones = "fine", fps = 25, lacks_object = pattern, lacks = "tn_" })
        g.turn("kasvet")
        run(g, 3)
        g.press("G")
        run(g, 16)
        local found = false
        for _, l in ipairs(g.log) do found = found or l:find(line, 1, true) ~= nil end
        check(found, "does not say: " .. line)
        return g
    end
    local g = said("^sw_arch", "62 of 70 are there, not: sw_arch x8")
    g.press("E")
    run(g, 2)
    check(#parts(g, "sw_dome") == 8 and parts(g, "sw_dome")[1].seen and g.filmed, "he is not down there")
    g.held.W = true
    run(g, 3)
    g.held.W = nil
    g.press("E")
    run(g, 2)
    check(not g.filmed, "he does not come back up")
    for _, line in ipairs(g.log) do check(not line:find(" failed: ", 1, true), line) end
    g = said("^sw_[dwf]", "no sewer (the game did not make sw_flames; ")
    g.press("E")
    run(g, 2)
    check(not g.filmed)
end)

test("without eye bones, or without a head, nothing breaks", function()
    local g = hunter(1, { eyeless = true })
    down(g)
    local e = nil
    for _, p in ipairs(parts(g, "sw_eyes")) do if p.seen then e = p.o end end
    local a = g.others.p1
    check(e and math.abs(e.pos[3] - a.pos[3] - 0.675) < 0.03 and level(e.pos, a.pos) < 0.16, "no eyes by the head")
end)

test("he walks there with moving legs, faster with SHIFT, and never through the wall or somebody", function()
    local g = hunter(8)
    down(g)
    local base = parts(g, "sw_water")[1].o.pos
    local function him() return parts(g, "kv_chest_1")[1].o.pos end
    local from = { unpack(him()) }
    g.yaw = g.yaw + math.pi / 2
    g.held.W = true
    run(g, 0.5)
    local a = { unpack(him()) }
    run(g, 0.5)
    local pace = level(him(), a) / 0.5
    near(pace, 1.9, 0.25, "his pace")
    local least, most = 9, -9
    for _ = 1, 30 do
        g.run(1 / 25)
        local l, r = parts(g, "kv_foot"), nil
        local d = l[1].o.pos[3] - l[2].o.pos[3]
        least, most = math.min(least, d), math.max(most, d)
    end
    check(most > 0.05 and least < -0.05, "the legs do not move")
    -- Everywhere, for a while, with every key.
    for round = 1, 24 do
        g.yaw = round * 2.4
        g.held.SHIFT = round % 2 == 0
        run(g, 1.2)
        local p = him()
        check(level(p, base) < 6.6, "through the wall: " .. level(p, base))
        for i = 1, 8 do check(level(p, g.others["p" .. i].pos) > 0.33, "through somebody") end
        check(level(g.cam, base) < 6.7 and g.cam[3] > base[3] + 0.2 and g.cam[3] < base[3] + 6.1, "the camera leaves the room")
        check(math.abs(g.pos[1]) < 0.01 and math.abs(g.pos[2]) < 0.01, "the player moves on the road")
    end
    check(g.heard("pace") > 5 and g.heard("wade") > 1, "no steps")
    -- Between them into the ring, under the lights, and out at the other side.
    g = hunter(8)
    down(g)
    g.held.W = true
    run(g, 9)
    local at = Gait.sub(parts(g, "kv_chest_1")[1].o.pos, parts(g, "sw_water")[1].o.pos)
    check(at[2] > 5.5 and at[2] < 6.6 and math.abs(at[1]) < 1, "he is stopped at " .. at[2])
end)

test("looking up, down and all round the camera stays in the room", function()
    local g = hunter(1)
    down(g)
    local base = parts(g, "sw_water")[1].o.pos
    for i = 1, 60 do
        g.pitch, g.yaw = 1.4 * math.sin(i * 1.7), i * 0.9
        g.held.W = i % 3 > 0
        run(g, 0.2)
        check(level(g.cam, base) < 6.6 and g.cam[3] > base[3] + 0.2 and g.cam[3] < base[3] + 6, "outside")
        check(Gait.len(Gait.sub(g.cam, { base[1], base[2], base[3] + 3.7 })) > 1.1, "in the lights")
    end
end)

test("with the lights right behind him the camera does not go among them", function()
    local g = hunter(0)
    down(g)
    local base = parts(g, "sw_water")[1].o.pos
    g.held.W = true
    run(g, 3.2)
    g.held.W = nil
    local away = 9
    for i = 0, 30 do
        g.pitch = -i * 0.045
        run(g, 0.2)
        local d = Gait.len(Gait.sub(g.cam, { base[1], base[2], base[3] + 3.7 }))
        check(d > 1.1, "in the lights: " .. d)
        away = math.min(away, d)
    end
    check(away < 1.6, "it never came near them: " .. away)
end)

test("the shapes of the parts are where the room needs them", function()
    local g = hunter(0)
    down(g)
    local base = parts(g, "sw_water")[1].o.pos
    -- How far from the middle, and how high, the middle of the shape is.
    for name, want in pairs({ sw_sky = { 0, 8.08 }, sw_shaft = { 0, 7.08 }, sw_dome = { 4.09, 4.87 }, sw_pillar = { 6.87, 1.64 }, sw_arch = { 4.06, 4.78 }, sw_floor = { 3.65, -0.28 }, sw_wall_1 = { 6.82, 1.45 },
        sw_wall_2 = { 6.77, 1.45 }, sw_bars_2 = { 8.32, 1.45 }, sw_mouth_2 = { 8.32, 1.45 } }) do
        local s = H.spheres[name]
        for _, p in ipairs(parts(g, name)) do
            local c, k = math.cos(p.o.rot[3]), math.sin(p.o.rot[3])
            local at = { p.o.pos[1] + s[1] * c - s[2] * k, p.o.pos[2] + s[1] * k + s[2] * c, p.o.pos[3] + s[3] }
            near(level(at, base), want[1], 0.03, name .. " from the middle")
            near(at[3] - base[3], want[2], 0.03, name .. " above the floor")
        end
    end
end)

test("E or G goes back up: he is under the same manhole again, or peeks out of it, and jumps out as ever", function()
    for _, key in ipairs({ "E", "G" }) do
        local g = hunter(1)
        require("@/settings").values.peek = key == "E"
        down(g)
        g.press(key)
        run(g, 1.6)
        check(g.dark == 0 and not g.filmed and g.visible.p1 == false, key .. ": still down there")
        for h, o in pairs(g.objects) do if o.model:sub(1, 3) == "sw_" then check(not g.visible[h], o.model .. " is left over") end end
        run(g, 2)
        local n, _, high = worn_seen(g)
        if key == "E" then check(n == 34 and high > 0 and high < 1.2, "he does not peek") else check(n == 0, "the lid is open") end
        g.press("G")
        run(g, 1.5)
        check(g.free() and g.invincible["ped-1"] == false and g.logged("jumped out"))
        check(g.others.p1 and g.others.p1.hp == 200, "they are gone")
    end
end)

test("elsewhere, later and as somebody else he finds them all again", function()
    local g = hunter(2)
    g.press("G")
    run(g, 2)
    g.turn("zifir")
    run(g, 3)
    g.held.W = true
    run(g, 6)
    g.held.W = nil
    run(g, 0.5)
    check(g.pos[2] > 20)
    g.press("G")
    run(g, 5)
    down(g)
    for i = 1, 2 do check(g.visible["p" .. i] and level(g.others["p" .. i].pos, g.pos) < 6, "not with him") end
end)

test("there is room for eight: the ninth takes the place of the first", function()
    local g = hunter(9)
    check(g.others.p1 == nil and g.others.p2 and g.others.p9, "who is gone?")
    down(g)
    for i = 2, 9 do
        check(g.visible["p" .. i])
        for k = 2, i - 1 do check(level(g.others["p" .. i].pos, g.others["p" .. k].pos) > 1.2, "in each other") end
    end
end)

test("nobody down there is seen by the rest of the mod: he does not look at them, creep them out or grab them again", function()
    local g = hunter(3)
    run(g, 3)
    check(#require("@/game").peds() == 0, "they are still among the people of the town")
    g.press(CLICK)
    check(g.texts["Nobody is close enough"], "he grabs somebody who is down there")
end)

test("over water the room is up in the air, and the log says so", function()
    -- The sea lies under the town as well: its surface is just under the road.
    local g = hunter(1, { water = { -500, -2 } })
    down(g)
    check(parts(g, "sw_water")[1].o.pos[3] > 100 and g.others.p1.pos[3] > 100 and g.logged("over the road"))
end)

test("another form, another mod, a restore or the end while he is down there: nothing of it stays", function()
    local ways = {
        form = function(g) g.turn("human") end,
        clown = function(g) g.turn("zifir") end,
        restore = function(g) g.events["vise.mods.restore_all"]() end,
        carried = function(g) g.carried = true end,
        unload = function(g) g.unload() end,
    }
    for name, leave in pairs(ways) do
        for _, seconds in ipairs({ 0.2, 0.5, 3 }) do -- fading, black, there
            local g = hunter(1)
            g.press("E")
            run(g, seconds)
            leave(g)
            if name ~= "unload" then run(g, name == "clown" and 3 or 1) else g.hud() end
            check(g.free() and not g.filmed and g.pos[3] > 0.9, name .. ": the player is still held")
            check(g.invincible["ped-1"] == false, name .. ": still unhurt")
            if name ~= "unload" then check(g.dark == 0, name .. ": black") end
            for h, o in pairs(g.objects) do if o.model:sub(1, 3) == "sw_" then check(not g.visible[h], name .. ": " .. o.model .. " is left over") end end
            if name == "restore" or name == "unload" then
                check(g.others.p1 == nil, name .. ": somebody is left down there")
                for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "sw_", name .. ": " .. o.model) end
            else
                check(g.others.p1 and g.visible.p1 == false, name .. ": they are seen or gone")
            end
            if name == "carried" then check(g.texts["Another mod took over: switch it off"]) end
        end
    end
end)

test("somebody the game takes away is forgotten, and somebody who will not go is asked again", function()
    local g = hunter(2)
    down(g)
    g.others.p1 = nil
    run(g, 0.5)
    local n = 0
    for _, e in ipairs(parts(g, "sw_eyes")) do if e.seen then n = n + 1 end end
    check(n == 1, n .. " pairs of eyes")
    g = hunter(1, { clings = true })
    local before = g.calls["PED::DELETE_PED"] or 0
    g.events["vise.mods.restore_all"]()
    run(g, 1)
    check(g.calls["PED::DELETE_PED"] - before == 5, "asked " .. g.calls["PED::DELETE_PED"] - before .. " times")
end)

test("without the sewer's files, or a camera, the manhole works as before, and he says why", function()
    local g = hunter(1, { lacks = "sw_" })
    run(g, 6)
    g.press("E")
    check(g.texts["The sewer could not be loaded"] and not g.filmed and g.dark == 0)
    run(g, 0.5)
    g.press("G")
    run(g, 1.5)
    check(g.free())
    g = hunter(1, { no_camera = true })
    g.press("E")
    run(g, 2.5)
    check(g.dark == 0 and not g.filmed and g.frozen and g.visible.p1 == false)
    g.press("G")
    run(g, 1.5)
    check(g.free())
end)

test("as a human or on the road E does nothing of it, nor while he is going in or grabbing", function()
    local g = clown()
    g.press("E")
    run(g, 1)
    check(not g.filmed and g.dark == 0)
    g.press("G")
    run(g, 0.3)
    g.press("E")
    run(g, 1)
    check(not g.filmed, "while he goes in")
end)

test("while he is down there the air is clear; whichever way he leaves, the old weather is back", function()
    for name, out in pairs({
        key = function(g) g.press("E") run(g, 0.25) check(g.sky[1] == vise.joaat("extrasunny"), "changed while one sees it") run(g, 2) end,
        restore = function(g) g.events["vise.mods.restore_all"]() run(g, 1) end,
        unload = function(g) g.unload() end,
    }) do
        local g = hunter(0)
        local fog, rain = vise.joaat("foggy"), vise.joaat("rain")
        g.sky = { fog, rain, 0.4, false }
        g.press("E")
        run(g, 0.25)
        check(g.sky[1] == fog and g.dark < 1, "changed while one sees it")
        run(g, 1.6)
        check(g.sky[1] == vise.joaat("extrasunny") and g.sky[2] == g.sky[1] and g.sky[4] == true, "no clear air")
        check(g.logged("weather over the sewer: foggy to rain, 20 o'clock"), "not in the log")
        out(g)
        check(g.sky[1] == fog and g.sky[2] == rain and g.sky[4] == false and g.sky.cleared, name .. ": the weather is not given back")
    end
end)

test("where the game does not tell the weather, it is only let go again", function()
    local g = hunter(0)
    g.sky = {}
    down(g)
    check(g.sky[1] == vise.joaat("extrasunny"))
    g.press("E")
    run(g, 2)
    check(g.sky.cleared and g.sky[4] == false and not g.logged("failed"), "not let go")
end)

test("the three lights are orange, the candles too, and the light over the water is green", function()
    local g = hunter(0)
    down(g)
    for i = 1, 3 do local c = g.lamps[i].colour check(c[1] > c[2] and c[2] > c[3], "light " .. i) end
    local c = g.lamps[5].colour
    check(c[2] > c[1] and c[2] > c[3], "the water")
    c = g.lamps[#g.lamps].colour
    check(c[1] > c[2] and c[2] > c[3], "the candles")
end)

test("a light setting saved for the old weak lamps is not taken over", function()
    local g = hunter(0, { stored = { settings = { sewer_light = 400 } } })
    down(g)
    check(require("@/settings").values.sewer_lamps == 100 and g.lamps[1].power < 300)
end)

test("the light setting makes it brighter", function()
    local g = hunter(0)
    down(g)
    local one = g.lamps[4].power
    require("@/settings").values.sewer_lamps = 200
    g.run(1 / 25)
    near(g.lamps[4].power, 2 * one, 1e-6)
end)

test("the mod asks for exactly the sewer files that were built", function()
    local g = hunter(0)
    local built = {}
    for _, path in ipairs(vim.fn.glob("stream/sewer/*.zdr", true, true)) do
        local model = path:match("([%w_]+)%.zdr$")
        built[model] = true
        check(#parts(g, model) > 0, path .. " is never shown")
    end
    for _, o in pairs(g.objects) do if o.model:sub(1, 3) == "sw_" then check(built[o.model], o.model .. " was not built") end end
end)

H.finish()
