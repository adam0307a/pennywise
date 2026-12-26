-- The tunnels under the road and the rooms they lead to.
-- Run from the spider-mod folder: nvim -l tests/tunnels.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")

local function parts(g, model)
    local list = {}
    for h, o in pairs(g.objects) do if o.model == model then table.insert(list, { o = o, seen = g.visible[h], h = h }) end end
    return list
end
-- `yaw`: the camera's when he goes down.
local function down(opts, yaw)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = opts.models == nil or opts.models, "fine", 25
    local g = start(opts)
    g.turn("kasvet")
    g.run(opts.first or 2.5)
    g.yaw = yaw or 0
    g.press("G")
    g.run(opts.wait or 6)
    g.press("E")
    g.run(1.6)
    g.turned = yaw or 0 -- how the rooms lie
    g.base = parts(g, "sw_orb")[1] and { g.pos[1], g.pos[2], nil }
    for _, p in ipairs(parts(g, "sw_floor")) do if Gait.len(Gait.sub(p.o.pos, g.pos)) < 60 and p.seen and math.abs(p.o.pos[1] - g.pos[1]) < 4 and math.abs(p.o.pos[2] - g.pos[2]) < 4 then g.base[3] = p.o.pos[3] + 0.3 end end
    return g
end
-- A place of the game as the rooms have it.
local function map(g, p)
    local d = Gait.sub(p, g.base)
    local c, k = math.cos(g.turned), math.sin(g.turned)
    return d[1] * c + d[2] * k, -d[1] * k + d[2] * c, d[3]
end
local function him(g)
    local sum, n = { 0, 0, 0 }, 0
    for h, o in pairs(H.worn(g)) do if g.visible[h] then sum, n = Gait.add(sum, o.pos), n + 1 end end
    return map(g, { sum[1] / n, sum[2] / n, sum[3] / n })
end
-- Walks to a place of the rooms, straight on.
local function go(g, x, y, each)
    g.held.W, g.held.SHIFT = true, true
    for _ = 1, 400 do
        local a, b = him(g)
        if (x - a) ^ 2 + (y - b) ^ 2 < 0.35 ^ 2 then g.held.W = nil return end
        g.yaw = g.turned - math.atan2(x - a, y - b)
        g.run(1 / 25)
        if each then each() end
    end
    local a, b = him(g)
    error(string.format("he does not get to %.1f, %.1f but stands at %.1f, %.1f", x, y, a, b))
end
local TOUR = { { -1.6, -3 }, { 4.6, 0 }, { 8, 0 }, { 15, 0 }, { 18, 0 }, { 18, 5 }, { 18, 18 }, { 16.5, 21.5 }, { 13, 23 }, { 6, 23 }, { 3.4, 27.0 }, { -3.4, 27.0 }, { -5.2, 23 }, { -8, 23 }, { -13, 23 }, { -16.5, 21.5 },
    { -18, 18 }, { -18, 5 }, { -18, 0 }, { -22.5, 0.5 }, { -18, 0 }, { -9, 0 }, { -5, 0 }, { -1.6, 5 }, { 0, 7 }, { 0, 15 }, { 0, 18.4 }, { 0, 12 }, { 0, 5.5 } }
local ROOMS = { "The cistern", "The hoard", "The engine room" }

-- What stands where, for the camera and for him: worked out here once more, from the plan of the rooms.
local function in_tunnel(x, y, wide)
    local function strip(a, b, lo, hi) return math.abs(a) < wide and b > lo and b < hi end
    if strip(x, y, 6, 17) or strip(y, x, 6, 17) or strip(y, -x, 6, 17) then return true end
    if strip(math.abs(x) - 18, y, 5, 18.05) or strip(y - 23, math.abs(x), 6, 13.05) then return true end
    local dx, dy = math.abs(x) - 13, y - 18
    return dx > -0.1 and dy > -0.1 and math.abs(math.sqrt(dx * dx + dy * dy) - 5) < wide
end
local function in_room(x, y, off)
    return math.sqrt(x * x + y * y) < 7 - off or math.sqrt(x * x + (y - 23) ^ 2) < 7 - off
        or x > 16 + off and x < 28 - off and y > -6 + off and y < 6 - off or x > -24 + off and x < -16 - off and y > -2 + off and y < 6 - off
end
local function stands_well(g)
    local x, y, z = him(g)
    check(in_tunnel(x, y, 1.12) or in_room(x, y, 0.32), string.format("in the wall at %.2f, %.2f", x, y))
    local a, b, c = map(g, g.cam)
    check((in_tunnel(a, b, 1.2) and c < 2.75) or in_room(a, b, 0.13), string.format("the camera is in the wall at %.2f, %.2f, %.2f", a, b, c))
    check(c > 0.1 and c < (math.sqrt(a * a + (b - 23) ^ 2) < 7 and 9.3 or 6.2), "the camera is " .. c .. " m high")
    -- Under the vaults: each bay is 4 m wide, 2.3 m high at its corners and 3.9 m in the middle.
    if (a > 16.2 and a < 27.8 and math.abs(b) < 5.8) or (a > -23.8 and a < -16.2 and b > -1.8 and b < 5.8) then
        local function bow(t) return 2.3 + 1.6 * math.sqrt(math.max(0, 1 - ((t % 4 - 2) / 2) ^ 2)) end
        check(c < math.max(bow(a), bow(b + 2)) - 0.05, "the camera is over the vault")
    end
    check(math.sqrt(x * x + (y - 23) ^ 2) > 3.4, "in the heap")
    check(math.sqrt(a * a + (b - 23) ^ 2) > 3.2 * (1 - math.max(0, c) / 4.1), "the camera is in the heap")
    check(math.abs(g.pos[1]) < 0.01 and math.abs(g.pos[2]) < 0.01, "the player moves on the road")
end

test("with the tunnels there the gates are open: all their parts in sight, none twice, the bars away", function()
    local g = down()
    check(g.logged("tunnels ready"), "the log does not say it")
    for _, p in ipairs(parts(g, "sw_bars_1")) do check(p.seen == false, "a gate is barred") end
    check(#parts(g, "sw_bars_1") == 3)
    local taken, n = {}, 0
    for h, o in pairs(g.objects) do
        if o.model:sub(1, 3) == "tn_" then
            n = n + 1
            check(g.visible[h] and o.frozen and o.pos[3] < -30, o.model .. " is not in its place")
            local key = string.format("%s %.2f %.2f %.2f %.2f", o.model, o.pos[1], o.pos[2], o.pos[3], o.rot[3])
            check(not taken[key], key .. " twice")
            taken[key] = true
        end
    end
    check(n > 100, n .. " parts")
    near(#parts(g, "tn_tube"), 21, 0) near(#parts(g, "tn_bend"), 6, 0) near(#parts(g, "tn_door"), 6, 0) near(#parts(g, "tn_gate"), 4, 0) near(#parts(g, "sw_water"), 2, 0)
end)

test("the game finds every part, each its own, also when they come slowly or somewhere else", function()
    local plain = down()
    local want = {}
    for _, o in pairs(plain.objects) do want[o.model] = (want[o.model] or 0) + 1 end
    for _, opts in ipairs({ { slots = 4, delay = 3, wait = 14 }, { delay = 25, first = 8, wait = 22 }, { strays = "^[ts][nw]_", wait = 12 }, { strays = "^tn_tube", slots = 5, wait = 12 } }) do
        local g = down(opts)
        check(g.logged("tunnels ready") and not g.logged("no tunnels"), "not ready")
        local got, at = {}, {}
        for h, o in pairs(g.objects) do
            got[o.model] = (got[o.model] or 0) + 1
            if o.model:match("^tn_") then
                local key = string.format("%s %.2f %.2f %.2f %.2f", o.model, o.pos[1], o.pos[2], o.pos[3], o.rot[3])
                check(g.visible[h] and not at[key], "two at one place: " .. key)
                at[key] = true
            end
        end
        for name, n in pairs(want) do if name:match("^[ts][nw]_") then check(got[name] == n, name .. ": " .. tostring(got[name]) .. ", not " .. n) end end
    end
end)

-- What the lamps give at his chest: they fade with the square of the way.
local function light_at(g)
    local at, sum = parts(g, "kv_chest_1")[1].o.pos, 0
    for _, l in ipairs(g.lamps) do
        local d2 = (l.at[1] - at[1]) ^ 2 + (l.at[2] - at[2]) ^ 2 + (l.at[3] - at[3]) ^ 2
        if d2 < l.range ^ 2 then sum = sum + l.power * (1 - (d2 / l.range ^ 2) ^ 2) ^ 2 / math.max(d2, 0.01) end
    end
    return sum
end

test("he goes round through every tunnel and room, never into a wall, and reads where he is", function()
    for _, yaw in ipairs({ 0, 2.3 }) do
        local g = down(nil, yaw)
        local told, most, low, bright = {}, 0, 0, 1e9
        for _, p in ipairs(TOUR) do
            go(g, p[1], p[2], function()
                stands_well(g)
                for _, name in ipairs(ROOMS) do if g.texts[name] then told[name] = true end end
                most = math.max(most, #g.lamps)
                check(#g.lamps >= 3, "dark: " .. #g.lamps)
                local x, y, z = him(g)
                bright = math.min(bright, light_at(g))
                if x > 18.5 and x < 27 and y > -5 and y < 4.5 then low = math.min(low, z) end
            end)
        end
        for _, name in ipairs(ROOMS) do check(told[name], "not told: " .. name) check(g.logged("in the sewer: " .. name), "not in the log: " .. name) end
        check(most <= 20, most .. " lamps")
        -- It was 0.12 in v0.14.0, where the user saw nothing but the lamps themselves; now it is about 11.
        check(bright > 4, string.format("too dark somewhere: %.1f", bright))
        check(g.heard("wade") > 3 and g.heard("pace") > 10, "no steps")
    end
end)

test("wherever he runs he stays in the rooms, and so does the camera", function()
    local g = down()
    local seen = {}
    math.randomseed(5)
    for leg = 1, #TOUR, 2 do
        go(g, TOUR[leg][1], TOUR[leg][2])
        g.held.W, g.held.SHIFT = true, leg % 4 == 1
        for i = 1, 6 do
            g.yaw, g.pitch = math.random() * 6.28, (math.random() - 0.5) * 2.6
            for _ = 1, 12 do g.run(1 / 25) stands_well(g) end
        end
        g.pitch = 0
    end
end)

test("he wades in the cistern, and stands dry on its landings and in the engine room", function()
    local g = down()
    local function feet(x, y) go(g, x, y) g.run(0.6) local low = 9 for h, o in pairs(H.worn(g)) do if o.model:match("foot") then low = math.min(low, o.pos[3] - g.base[3]) end end return low end
    for i = 1, 3 do go(g, TOUR[i][1], TOUR[i][2]) end
    local dry = feet(11, 0)
    local wet = feet(22, 0)
    near(dry - wet, 0.42, 0.08, "how much deeper he stands")
end)

test("round the columns, the boat, the boiler and the heap, not through them", function()
    local g = down()
    for i = 1, 5 do go(g, TOUR[i][1], TOUR[i][2]) end
    go(g, 22, 0)
    for _, p in ipairs({ { 24, 2 }, { 20, 2 }, { 20, -2 }, { 25.2, 0.5 } }) do
        for _ = 1, 60 do
            local a, b = him(g)
            g.held.W, g.yaw = true, -math.atan2(p[1] - a, p[2] - b)
            g.run(1 / 25)
            a, b = him(g)
            check((p[1] - a) ^ 2 + (p[2] - b) ^ 2 > 0.55 ^ 2, "in what stands at " .. p[1] .. ", " .. p[2])
        end
        go(g, 22, 0)
    end
end)

test("without the files of the tunnels the gates stay barred and nobody goes past them", function()
    local g = down({ lacks = "tn_", wait = 14 })
    check(g.logged("no tunnels"), "the log does not say why")
    for _, p in ipairs(parts(g, "sw_bars_1")) do check(p.seen == true, "a gate is open") end
    for _, yaw in ipairs({ -1.57, 1.57, 0 }) do
        g.yaw, g.held.W, g.held.SHIFT = yaw, true, true
        g.run(5)
        local x, y = him(g)
        check(math.sqrt(x * x + y * y) < 6.6, "he is past the gate")
    end
    for _, o in pairs(g.objects) do check(o.model:sub(1, 3) ~= "tn_") end
end)

test("tunnels that come later open while he waits; a few missing parts do not matter", function()
    local g = down({ delay = 30, first = 8, wait = 5.5 })
    local before = parts(g, "sw_bars_1")[1]
    check(before and before.seen == true, "open too early")
    g.run(14)
    check(parts(g, "sw_bars_1")[1].seen == false and #parts(g, "tn_door") == 6, "still barred")
    g = down({ lacks_object = "^tn_cage", wait = 16 })
    check(g.logged("tunnels ready") and g.logged("tn_cage"), "the log does not say what is missing")
    check(parts(g, "sw_bars_1")[1].seen == false, "barred")
end)

test("a part that goes missing while he is far off brings him back to the hall, and the gates open again", function()
    local g = down()
    for i = 1, 5 do go(g, TOUR[i][1], TOUR[i][2]) end
    for h, o in pairs(g.objects) do if o.model == "tn_boat" then g.objects[h] = nil end end
    local back = false
    for _ = 1, 25 * 12 do
        g.run(1 / 25)
        local x, y = him(g)
        if x * x + (y + 4.1) ^ 2 < 0.5 then back = true break end
    end
    check(back and g.logged("barred"), "he stands in nothing")
    g.run(8)
    check(parts(g, "sw_bars_1")[1].seen == false and #parts(g, "tn_boat") == 1, "they do not open again")
end)

test("E and G bring him up from everywhere, and nothing stays in sight; the next time all is there again", function()
    for _, key in ipairs({ "E", "G" }) do
        local g = down()
        for i = 1, 7 do go(g, TOUR[i][1], TOUR[i][2]) end
        g.press(key)
        g.run(3)
        for h, o in pairs(g.objects) do if o.model:match("^tn_") or o.model:match("^sw_") then check(g.visible[h] == false, o.model .. " is in sight") end end
        check(#g.lamps == 0 or g.lit_at < g.time - 0.5, "still lit")
        g.press("E")
        g.run(2)
        local x, y = him(g)
        check(math.sqrt(x * x + y * y) < 6.5, "he does not start in the hall")
        check(parts(g, "sw_bars_1")[1].seen == false and parts(g, "tn_door")[1].seen, "closed the second time")
        for i = 1, 4 do go(g, TOUR[i][1], TOUR[i][2]) end
    end
end)

test("another form or the end while he is in a tunnel: nothing of it is left", function()
    for _, stop in ipairs({ "form", "end" }) do
        local g = down()
        for i = 1, 4 do go(g, TOUR[i][1], TOUR[i][2]) end
        g.held.W = nil
        if stop == "form" then g.turn("spider") g.run(2) else g.unload() end
        for _, o in pairs(g.objects) do check(not (o.model:match("^tn_") or o.model:match("^sw_")), o.model .. " is left") end
    end
end)

test("the fan turns, the boat rocks, the water moves, all else lies still", function()
    local g = down()
    local function all() local list = {} for h, o in pairs(g.objects) do if g.visible[h] and o.model:match("^[ts][nw]_") then list[h] = { o.model, unpack(o.pos) } list[h][5] = table.concat({ unpack(o.rot) }, " ") end end return list end
    local before = all()
    g.run(1)
    local moved = {}
    for h, a in pairs(all()) do
        local b = before[h]
        if b and (Gait.len({ a[2] - b[2], a[3] - b[3], a[4] - b[4] }) > 1e-6 or a[5] ~= b[5]) then moved[a[1]] = (moved[a[1]] or 0) + 1 end
    end
    for _, name in ipairs({ "tn_blades", "tn_pond", "tn_boat", "sw_candles", "sw_flames" }) do check(moved[name] == 1, name .. ": " .. tostring(moved[name])) end
    check(moved.sw_water == 2)
    for name in pairs(moved) do check(({ tn_blades = 1, tn_pond = 1, tn_boat = 1, sw_candles = 1, sw_flames = 1, sw_water = 1, sw_orb = 1 })[name], name .. " moves") end
    -- The fan stays in its hole while it turns.
    local hub = parts(g, "tn_blades")[1].o
    for _ = 1, 20 do g.run(0.1) local x, y, z = map(g, hub.pos) near(x, -24.25, 0.01) near(y, 0, 0.01) near(z, 1.75, 0.01) end
end)

test("where one of the rooms would lie in water, all of them are up in the air", function()
    local g = down({ water = { 15, 0 } })
    check(g.logged("over the road"), "he goes into the water")
end)

test("the mod asks for exactly the tunnel files that were built", function()
    local g = down()
    local built = {}
    for _, path in ipairs(vim.fn.glob("stream/tunnels/*.zdr", true, true)) do
        local model = path:match("([%w_]+)%.zdr$")
        built[model] = true
        check(#parts(g, model) > 0, path .. " is never shown")
    end
    for _, o in pairs(g.objects) do if o.model:sub(1, 3) == "tn_" then check(built[o.model], o.model .. " was not built") end end
end)

H.finish()
