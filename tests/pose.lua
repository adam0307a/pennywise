-- Writes scenes for model/preview.py: the 3D parts exactly where the mod puts them.
-- Run from the spider-mod folder: nvim -l tests/pose.lua FOLDER [SCENE ...]; without names: all scenes.

local H = dofile("tests/harness.lua")

local function numbers(p) return string.format("[%.5f,%.5f,%.5f]", p[1], p[2], p[3]) end

-- A wall or floor, in 1 m pieces, from corner `a` along `u` and `v` for m and n pieces.
local function sheet(out, a, u, v, m, n)
    local function at(i, k) return { a[1] + u[1] * i + v[1] * k, a[2] + u[2] * i + v[2] * k, a[3] + u[3] * i + v[3] * k } end
    for i = 0, m - 1 do
        for k = 0, n - 1 do
            table.insert(out, "[" .. table.concat({ numbers(at(i, k)), numbers(at(i + 1, k)), numbers(at(i + 1, k + 1)), numbers(at(i, k + 1)) }, ",") .. "]")
        end
    end
end

local wanted = nil
for i = 2, #arg do wanted = wanted or {} wanted[arg[i]] = true end

local scenes = {}
local function scene(name, opts, view, play)
    if wanted and not wanted[name] then return end
    opts.models, opts.bones = true, "fine"
    local g = H.start(opts)
    g.turn(view.form or "spider")
    g.run(2)
    play(g)
    local parts, walls = {}, {}
    for h, o in pairs(g.objects) do
        if g.visible[h] ~= false then table.insert(parts, string.format('{"model":"%s","at":%s,"rot":%s}', o.model, numbers(o.pos), numbers(o.rot))) end
    end
    assert(#parts >= (view.hidden and 4 or 26), #parts .. " parts") -- hidden: only the manhole shows
    for _, w in ipairs(view.sheets) do sheet(walls, unpack(w)) end
    local p = view.room and { g.pos[1], g.pos[2], g.pos[3] - 41 } or g.pos -- the middle of the sewer's floor
    local function near(d) return numbers({ p[1] + d[1], p[2] + d[2], p[3] + d[3] }) end
    local lamps, people = {}, {}
    for e, o in pairs(g.others) do
        table.insert(people, string.format('{"at":%s,"rot":%s,"number":%d}', numbers(o.pos), numbers(o.rot or { 0, 0, o.heading or 0 }), tonumber(e:sub(2)) or 1))
    end
    if view.room then
        for _, l in ipairs(g.lamps) do
            table.insert(lamps, string.format('{"at":%s,"colour":[%d,%d,%d],"range":%g,"power":%g}', numbers(l.at), l.colour[1], l.colour[2], l.colour[3], l.range, l.power))
        end
    end
    local eye, look = near(view.eye or { 0, 0, 0 }), near(view.look or { 0, 0, 0 })
    if view.room and not view.eye then -- what the player sees
        local c = g.cam
        eye = numbers(c)
        look = numbers({ c[1] - math.sin(g.yaw) * math.cos(g.pitch), c[2] + math.cos(g.yaw) * math.cos(g.pitch), c[3] + math.sin(g.pitch) })
    end
    table.insert(scenes, string.format('{"name":"%s","eye":%s,"look":%s,"fov":%d,"half":%.1f,"parts":[%s],"walls":[%s],"lamps":[%s],"people":[%s]}', name,
        eye, look, view.fov or 45, view.half or 9, table.concat(parts, ","), table.concat(walls, ","), table.concat(lamps, ","), table.concat(people, ",")))
end

local floor = { { -20, -16, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, 40, 40 }
local function still() end
scene("on", {}, { eye = { 3.6, 5.6, 1.5 }, look = { 0, 0.2, 0.1 }, sheets = { floor } }, still)
scene("arka", {}, { eye = { -3.2, -7.2, 3.4 }, look = { 0, -0.2, 0.2 }, sheets = { floor } }, still)
scene("yuruyus", {}, { eye = { 7, 1.5, 1.2 }, look = { 0, 0, 0.2 }, sheets = { floor } }, function(g)
    g.held.W = true
    g.run(1.2)
end)
scene("duvar", { boxes = { H.GROUND, H.HOUSE } , pos = { 0, 5, 1 } }, { eye = { 6.5, -6, 0.5 }, look = { 0, 0, 0 },
    sheets = { floor, { { -10, 10, 0 }, { 1, 0, 0 }, { 0, 0, 1 }, 20, 12 } } }, function(g)
    g.held.W = true
    g.run(2.2)
end)

local small = { { -8, -8, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, 16, 16 }
local function walk(seconds) return function(g) g.held.W = true g.run(seconds) end end
scene("zifir_on", {}, { form = "zifir", eye = { 0.9, 3.9, 0.7 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, still)
scene("zifir_yuz", {}, { form = "zifir", eye = { 0.35, 1.35, 0.95 }, look = { 0.02, 0, 0.86 }, fov = 34, half = 2.6, sheets = { small } }, still)
scene("zifir_yuruyus", {}, { form = "zifir", eye = { 3.6, 1.6, 0.5 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, walk(1.2))
scene("zifir_arka", {}, { form = "zifir", eye = { -1.9, -3.4, 1.0 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, walk(0.86))

scene("pennywise_on", {}, { form = "pennywise", eye = { 0.9, 3.9, 0.7 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, still)
scene("pennywise_yuz", {}, { form = "pennywise", eye = { 0.35, 1.35, 0.95 }, look = { 0.02, 0, 0.86 }, fov = 34, half = 2.6, sheets = { small } }, still)
scene("pennywise_yuruyus", {}, { form = "pennywise", eye = { 3.6, 1.6, 0.5 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, walk(1.2))
scene("pennywise_arka", {}, { form = "pennywise", eye = { -1.9, -3.4, 1.0 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, walk(0.86))

scene("kasvet_on", {}, { form = "kasvet", eye = { 0.9, 3.9, 0.7 }, look = { 0, 0, 0.28 }, fov = 42, half = 2.6, sheets = { small } }, still)
scene("kasvet_yuz", {}, { form = "kasvet", eye = { 0.30, 1.35, 0.98 }, look = { 0.02, 0, 0.90 }, fov = 34, half = 2.6, sheets = { small } }, still)
scene("kasvet_yuruyus", {}, { form = "kasvet", eye = { 3.6, 1.6, 0.5 }, look = { 0, 0, 0.28 }, fov = 42, half = 2.6, sheets = { small } }, walk(1.2))
scene("kasvet_arka", {}, { form = "kasvet", eye = { -1.9, -3.4, 1.0 }, look = { 0, 0, 0.28 }, fov = 42, half = 2.6, sheets = { small } }, walk(0.86))

-- Standing with a balloon, then walking.
local function lurkless(seconds, walks) return function(g)
    g.run(seconds)
    if walks then g.held.W = true g.run(walks) end
end end
local function lurk(seconds, click) return function(g)
    require("@/settings").values.peek = true
    g.press("G")
    g.run(seconds)
    if click then g.press(0x01) g.run(click) end
end end
scene("rogar_dalis", {}, { form = "kasvet", eye = { 1.6, 3.6, 0.9 }, look = { 0.2, 0, -0.2 }, fov = 40, half = 2.6, sheets = { small } }, lurk(1.1))
scene("rogar_kafa", {}, { form = "kasvet", eye = { 0.7, 2.3, 0.1 }, look = { 0.25, 0, -0.75 }, fov = 38, half = 2.0, sheets = { small } }, lurk(5))
scene("rogar_pennywise", {}, { form = "pennywise", eye = { 0.7, 2.3, 0.1 }, look = { 0.25, 0, -0.75 }, fov = 38, half = 2.0, sheets = { small } }, lurk(5))
scene("rogar_yakala", { others = { a = { pos = { 0.2, 2.6, 1 }, vel = { 0, 0, 0 }, hp = 200 } } }, { form = "kasvet", eye = { 2.6, 2.6, 0.6 }, look = { 0.2, 0.1, -0.3 }, fov = 40, half = 2.6, sheets = { small } }, lurk(5, 0.35))

scene("balon_kasvet", {}, { form = "kasvet", eye = { 0.9, 3.9, 0.9 }, look = { -0.1, 0, 0.45 }, fov = 46, half = 2.6, sheets = { small } }, lurkless(6))
scene("balon_zifir", {}, { form = "zifir", eye = { -2.4, 3.2, 0.7 }, look = { -0.1, 0, 0.45 }, fov = 46, half = 2.6, sheets = { small } }, lurkless(6))
scene("balon_yuruyus", {}, { form = "kasvet", eye = { 4.2, 1.2, 0.7 }, look = { 0, -0.2, 0.45 }, fov = 46, half = 2.6, sheets = { small } }, lurkless(6, 1.3))
scene("balon_el", {}, { form = "kasvet", eye = { -0.75, 1.25, 0.55 }, look = { -0.4, 0.3, 0.30 }, fov = 34, half = 2.6, sheets = { small } }, lurkless(6))
scene("balon_sal", {}, { form = "kasvet", eye = { 1.6, 6.4, 1.1 }, look = { -0.1, 0, 1.5 }, fov = 50, half = 4.6, sheets = { small } }, function(g) lurkless(6)(g) g.press("B") g.run(1.3) end)
scene("balon_rogar", {}, { form = "kasvet", eye = { 0.9, 2.9, 0.3 }, look = { 0.1, 0, -0.35 }, fov = 44, half = 2.0, sheets = { small } }, function(g) lurkless(5)(g) lurk(5)(g) end)

-- The money, and those who come for it.
local function crowd(n)
    local others = {}
    for i = 1, n do others["p" .. i] = { pos = { 12 * math.sin(i * 1.15 - 1.6), 12 * math.cos(i * 1.15 - 1.6), 1 }, vel = { 0, 0, 0 }, hp = 200 } end
    return others
end
local function lure(seconds, first) return function(g)
    if first then first(g) end
    g.press("N")
    g.run(seconds)
end end
scene("para_el", {}, { form = "pennywise", eye = { 0.75, 1.75, 0.55 }, look = { 0.2, 0.3, 0.22 }, fov = 34, half = 2.6, sheets = { small } }, lure(2))
scene("para_on", {}, { form = "pennywise", eye = { 0.9, 3.9, 0.7 }, look = { 0, 0, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, lure(2))
scene("para_arka", {}, { form = "kasvet", eye = { 1.7, -2.6, 0.9 }, look = { 0.1, 0.3, 0.18 }, fov = 40, half = 2.6, sheets = { small } }, lure(2))
scene("para_insan", { others = crowd(5) }, { form = "pennywise", eye = { 3.4, -4.4, 2.6 }, look = { 0, 0.4, -0.1 }, fov = 46, half = 5, sheets = { small } }, lure(14))
scene("para_rogar", { others = crowd(4) }, { form = "pennywise", eye = { 1.5, 3.7, 0.7 }, look = { 0.1, 0.2, -0.6 }, fov = 44, half = 4, sheets = { small } }, lure(14, function(g) g.press("G") g.run(5) end))

-- Left on the ground, and he goes away from it; then from below, among them.
local function leave(back, after) return function(g)
    g.keys.N, g.held.N = true, true
    g.run(0.6)
    g.held.N = nil
    g.run(0.6)
    g.held.S = true
    g.run(back)
    g.held.S = nil
    g.run(14)
    if after then after(g) end
end end
scene("para_yer", { others = crowd(6) }, { form = "pennywise", eye = { 2.6, -2.6, 1.9 }, look = { -0.4, 5, -0.6 }, fov = 46, half = 7, sheets = { small } }, leave(1.2))
scene("para_yer_yakin", { others = crowd(6) }, { form = "kasvet", eye = { 3.4, 1.4, 1.5 }, look = { 0.2, 7, -0.8 }, fov = 40, half = 7, sheets = { small } }, leave(1.2))
scene("para_tuzak", { others = crowd(6) }, { form = "pennywise", eye = { 2.2, -3.4, 1.6 }, look = { 0, 0.9, -0.7 }, fov = 46, half = 5, sheets = { small } }, leave(1.2, function(g)
    g.press("G")
    g.run(3)
    g.held.W = true
    for _ = 1, 100 do
        g.run(0.1)
        if g.pos[2] > -0.9 then break end
    end
    g.held.W = nil
    g.run(4)
end))

scene("kapak_bekler", { others = crowd(6) }, { hidden = true, form = "pennywise", eye = { 2.4, -3.0, 1.5 }, look = { 0.2, 0.9, -0.7 }, fov = 46, half = 5, sheets = { small } }, leave(1.2, function(g)
    g.press("G")
    g.run(3)
    g.held.W = true
    for _ = 1, 100 do
        g.run(0.1)
        if g.pos[2] > -0.6 then break end
    end
    g.held.W = nil
    g.run(4)
end))
scene("kapak_para", { others = crowd(6) }, { hidden = true, form = "pennywise", eye = { 1.3, 2.6, 0.5 }, look = { 0, 0.3, -0.8 }, fov = 44, half = 4, sheets = { small } }, lure(8, function(g) g.press("G") g.run(4) end))

-- In the sewer with those who were pulled in.
local function sewer(n, after) return function(g)
    g.press("G")
    g.run(5)
    for i = 1, n do
        g.others["p" .. i] = { pos = { 0.3, 0.2, 1 }, vel = { 0, 0, 0 }, hp = 200 }
        g.run(0.4)
        g.press(0x01)
        g.run(2)
    end
    g.press("E")
    g.run(4)
    if after then after(g) end
end end
scene("kanal_giris", {}, { form = "kasvet", room = true, fov = 58, sheets = {} }, sewer(8, function(g) g.pitch = 0.02 g.run(0.1) end))
scene("kanal_yuz", {}, { form = "kasvet", room = true, eye = { 0.3, -0.9, 1.75 }, look = { -0.35, 2.7, 1.75 }, fov = 52, sheets = {} }, sewer(8, function(g) g.yaw = 1.9 g.held.W = true g.run(1.1) end))
scene("kanal_goz", {}, { form = "zifir", room = true, eye = { 0.75, 1.55, 1.68 }, look = { 1.0, 2.55, 1.66 }, fov = 30, sheets = {} }, sewer(2))
scene("kanal_genis", {}, { form = "kasvet", room = true, eye = { -5.4, -2.2, 3.4 }, look = { 1.0, 0.9, 1.7 }, fov = 70, sheets = {} }, sewer(8, function(g) g.yaw = -1.7 g.held.W = true g.run(1.6) end))

-- The tunnels and the rooms they lead to. `to`: the places he walks to; `yaw`, `pitch`: where he looks then.
local function beyond(to, yaw, pitch) return function(g)
    sewer(0)(g)
    g.run(2)
    g.held.W, g.held.SHIFT = true, true
    for _, p in ipairs(to) do
        for _ = 1, 400 do
            local x, y, n = 0, 0, 0
            for h, o in pairs(H.worn(g)) do if g.visible[h] then x, y, n = x + o.pos[1], y + o.pos[2], n + 1 end end
            x, y = p[1] - (x / n - g.pos[1]), p[2] - (y / n - g.pos[2])
            if x * x + y * y < 0.1 then break end
            g.yaw = -math.atan2(x, y)
            g.run(1 / 30)
        end
    end
    g.held.W, g.held.SHIFT = nil, nil
    g.yaw, g.pitch = yaw, pitch or -0.02
    g.run(1.2)
end end
local function room(name, eye, look, to, yaw, pitch, fov) scene(name, {}, { form = "kasvet", room = true, eye = eye, look = look, fov = fov or 62, sheets = {} }, beyond(to, yaw, pitch)) end
local E, C, H1 = { { -1.6, -3 }, { 4.6, 0 }, { 8, 0 } }, { { -1.6, -3 }, { 4.6, 0 }, { 8, 0 }, { 15, 0 }, { 18, 0 } }, { { -1.6, -3 }, { -1.6, 5 }, { 0, 7 }, { 0, 15 }, { 0, 18.6 } }
local M = { { -1.6, -3 }, { -4.6, 0 }, { -8, 0 }, { -15, 0 }, { -17.5, 0 } }
room("tunel_kapi", nil, nil, { { -1.6, -3 }, { 2.4, 0.0 } }, -1.57)
room("tunel_ic", nil, nil, { { -1.6, -3 }, { -1.6, 5 }, { 0, 7 }, { 0, 10.5 } }, 0)
room("tunel_donemec", nil, nil, { { -1.6, -3 }, { 4.6, 0 }, { 8, 0 }, { 15, 0 }, { 18, 0 }, { 18, 5 }, { 18, 17.5 } }, 0.35)
room("sarnic", nil, nil, C, -1.35, -0.06)
room("sarnic_genis", { 17.2, 4.9, 2.3 }, { 25, -1.5, 0.6 }, C, -1.35, 0, 74)
room("makine", nil, nil, M, 1.5, -0.02)
room("makine_genis", { -17.2, 5.0, 2.2 }, { -23, -0.4, 1.3 }, M, 1.5, 0, 76)
room("yigin", nil, nil, H1, 0, 0.16)
room("yigin_genis", { -5.2, 19.6, 4.6 }, { 0.8, 24, 2.4 }, H1, 0.4, 0, 76)

-- The web traps, and those who stick to them.
local function post(x, y, wide, tall) -- the four sides of a trunk
    local w = wide / 2
    return { { x - w, y - w, 0 }, { wide, 0, 0 }, { 0, 0, 1 }, 1, tall }, { { x - w, y + w, 0 }, { wide, 0, 0 }, { 0, 0, 1 }, 1, tall },
        { { x - w, y - w, 0 }, { 0, wide, 0 }, { 0, 0, 1 }, 1, tall }, { { x + w, y - w, 0 }, { 0, wide, 0 }, { 0, 0, 1 }, 1, tall }
end
local function trunk(x, y, wide, tall) local w = wide / 2 return { x - w, y - w, -1, x + w, y + w, tall } end
local function trap(who, speed, pitch) return function(g)
    g.pitch = pitch or -math.atan2(3.6, 12)
    g.run(0.5)
    g.press("G")
    g.run(8, function()
        for e, o in pairs(g.others) do if who[e] and not o.frozen then o.pos = { o.pos[1], o.pos[2] + speed / 60, 1 } end end
    end)
end end
local function person(x, y) return { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200, heading = 0 } end
local ground = { { -18, -8, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, 36, 40 }
local a1, a2, a3, a4 = post(-4.2, 12, 0.6, 9)
local b1, b2, b3, b4 = post(3.6, 12.3, 0.5, 9)
scene("ag_agac", { boxes = { H.GROUND, trunk(-4.2, 12, 0.6, 9), trunk(3.6, 12.3, 0.5, 9) }, others = { p1 = person(-1.6, 8), p2 = person(1.1, 7) } },
    { eye = { 3.6, 0.2, 1.9 }, look = { -0.3, 12, 1.5 }, fov = 48, half = 9, sheets = { ground, a1, a2, a3, a4, b1, b2, b3, b4 } }, trap({ p1 = true, p2 = true }, 1.4))
local left, right = { { -6, 9, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, 14, 12 }, { { 6, 9, 0 }, { 0, 1, 0 }, { 0, 0, 1 }, 14, 12 }
local front_l, front_r = { { -16, 9, 0 }, { 1, 0, 0 }, { 0, 0, 1 }, 10, 12 }, { { 6, 9, 0 }, { 1, 0, 0 }, { 0, 0, 1 }, 10, 12 }
scene("ag_ev", { boxes = { H.GROUND, { -30, 9, 0, -6, 23, 12 }, { 6, 9, 0, 30, 23, 12 } }, others = { p1 = person(-3.4, 8), p2 = person(0.6, 7), p3 = person(3.1, 6) } },
    { eye = { -2.4, -3.8, 2.4 }, look = { 0.2, 12, 1.8 }, fov = 52, half = 11, sheets = { ground, left, right, front_l, front_r } }, trap({ p1 = true, p2 = true, p3 = true }, 1.6))
scene("ag_yer", { others = { p1 = person(-1.0, 8), p2 = person(1.2, 7.4) } },
    { eye = { 4.2, 5.2, 3.2 }, look = { 0, 11.6, -0.4 }, fov = 46, half = 8, sheets = { ground } }, trap({ p1 = true, p2 = true }, 1.4))
scene("ag_yakin", { boxes = { H.GROUND, trunk(-3, 9, 0.6, 9), trunk(3, 9, 0.5, 9) }, others = { p1 = person(0.7, 6) } },
    { eye = { 2.6, 6.3, 0.9 }, look = { 0.3, 9, 0.6 }, fov = 46, half = 6, sheets = { ground } }, trap({ p1 = true }, 1.4, -math.atan2(3.6, 9)))

local file = assert(io.open(arg[1] .. "/scenes.json", "w"))
file:write("[" .. table.concat(scenes, ",\n") .. "]")
file:close()
