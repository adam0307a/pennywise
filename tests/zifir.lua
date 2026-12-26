-- Zifir on the player's bones, and the menu to choose a form.
-- Run from the spider-mod folder: nvim -l tests/zifir.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local sub, dot, len = Gait.sub, Gait.dot, Gait.len

-- What the game does with three angles in order 2: about y first, then x, then z.
local function turned(rot, p)
    local cx, sx, cy, sy, cz, sz = math.cos(rot[1]), math.sin(rot[1]), math.cos(rot[2]), math.sin(rot[2]), math.cos(rot[3]), math.sin(rot[3])
    local x, y, z = p[1] * cy + p[3] * sy, p[2], -p[1] * sy + p[3] * cy
    y, z = y * cx - z * sx, y * sx + z * cx
    return { x * cz - y * sz, x * sz + y * cz, z }
end
local function out(o, p) return Gait.add(o.pos, turned(o.rot, p)) end

local function count(g, start_of_name)
    local n = 0
    for _, o in pairs(g.objects) do if o.model:find("^" .. (start_of_name or "")) then n = n + 1 end end
    return n
end

local function all(g, model)
    local found = {}
    for _, o in pairs(g.objects) do if o.model == model then table.insert(found, o) end end
    return found
end

-- How far the nearest of `places` is.
local function nearest(p, places)
    local best = 99
    for _, q in ipairs(places) do best = math.min(best, len(sub(p, q))) end
    return best
end

-- Every limb ends where the next begins, up to `loose` metres: limbs of real people differ in length.
local function check_body(g, tall, loose)
    check(count(g, "zf_") == 26 and H.count(H.worn(g)) == 26, count(g) .. " pieces")
    for h, o in pairs(H.worn(g)) do check(o.rot and o.frozen and o.solid == false and g.visible[h], o.model .. " is not set up") end
    local s = tall / 1.15
    local function starts(model) local t = {} for _, o in ipairs(all(g, model)) do table.insert(t, o.pos) end return t end
    for _, o in ipairs(all(g, "zf_arm")) do check(nearest(out(o, { 0, 0.32 * s, 0 }), starts("zf_fore")) < loose, "gap at an elbow") end
    for _, o in ipairs(all(g, "zf_thigh")) do check(nearest(out(o, { 0, 0.48 * s, 0 }), starts("zf_calf")) < loose, "gap at a knee") end
    for _, o in ipairs(all(g, "zf_calf")) do check(nearest(out(o, { 0, 0.47 * s, 0 }), starts("zf_foot")) < loose, "gap at an ankle") end
    local back = all(g, "zf_chest_1")[1].pos[3] - all(g, "zf_hips_1")[1].pos[3]
    check(back > 0.4 * s and back < 0.7 * s, "the chest is " .. back .. " m above the hips")
    local hands = { all(g, "zf_hand_l")[1].pos, all(g, "zf_hand_r")[1].pos }
    for _, o in ipairs(all(g, "zf_fore")) do check(nearest(out(o, { 0, 0.30 * s, 0 }), hands) < loose, "gap at a wrist") end
    -- What belongs together moves together.
    for _, set in ipairs({ { "zf_mask_1", "zf_mask_2", "zf_mask_3", "zf_mask_4", "zf_cowl", "zf_horns_1", "zf_horns_2", "zf_glow" },
        { "zf_chest_1", "zf_chest_2", "zf_ruff_1", "zf_ruff_2" }, { "zf_hips_1", "zf_hips_2" } }) do
        local first = all(g, set[1])[1]
        for _, model in ipairs(set) do
            local o = all(g, model)[1]
            near(len(sub(o.pos, first.pos)) + len(sub(o.rot, first.rot)), 0, 1e-9, model .. " is off")
        end
    end
end

-- The way something in front, at the right and above lies: all three must agree with the player.
local function check_way(g, model, least)
    for _, o in ipairs(all(g, model)) do
        local f = { -math.sin(g.heading), math.cos(g.heading), 0 }
        check(dot(turned(o.rot, { 0, 1, 0 }), f) > least, model .. " looks away")
        check(dot(turned(o.rot, { 1, 0, 0 }), { f[2], -f[1], 0 }) > least, model .. " is the wrong way round")
        check(dot(turned(o.rot, { 0, 0, 1 }), { 0, 0, 1 }) > least, model .. " does not stand")
    end
end

local function zifir(opts)
    opts = opts or {}
    opts.models = opts.models == nil or opts.models
    opts.bones = opts.bones or "fine"
    local g = start(opts)
    g.turn("zifir")
    g.run(0.5)
    return g
end

test("the human stays in sight until Zifir is there, then 26 pieces stand on the bones and the human is hidden", function()
    local g = start({ models = true, bones = "fine", delay = 6 })
    g.turn("zifir")
    check(g.visible["ped-1"] == true, "nobody in sight")
    g.run(1.5)
    check(g.visible["ped-1"] == false and g.lines == 0)
    check_body(g, 1.15, 0.03)
    for _, m in ipairs({ "zf_mask_1", "zf_chest_1", "zf_hips_1" }) do check_way(g, m, 0.97) end
    for _, o in ipairs(all(g, "zf_foot")) do
        local ball, heel = out(o, { 0, 0.14, -0.080 }), out(o, { 0, -0.05, -0.078 })
        near(ball[3], 0, 0.05, "front of the sole")
        near(heel[3], 0, 0.05, "heel")
    end
    local top = all(g, "zf_cowl")[1].pos[3] + 0.26
    check(top > 1.95 and top < 2.2, "he is " .. top .. " m tall")
    check(g.solid and not g.frozen, "the player cannot walk")
end)

test("he faces where the player does, right hand on the right, in every direction", function()
    local g = zifir()
    require("@/settings").values.balloon = false -- it is held with a raised arm
    g.run(1)
    for i = 0, 15 do
        g.heading = i * math.pi / 8
        g.run(1)
        check_body(g, 1.15, 0.03)
        for _, m in ipairs({ "zf_mask_1", "zf_chest_1", "zf_hips_1" }) do check_way(g, m, 0.97) end
        check_way(g, "zf_foot", 0.85)
        local right = { math.cos(g.heading), math.sin(g.heading), 0 }
        local r, l = all(g, "zf_hand_r")[1], all(g, "zf_hand_l")[1]
        check(dot(sub(r.pos, l.pos), right) > 0.4, "the hands are swapped")
        -- Palms towards the body: +z of the right hand, -z of the left. Thumbs in front.
        check(dot(turned(r.rot, { 0, 0, 1 }), right) < -0.5, "the right palm looks outwards")
        check(dot(turned(l.rot, { 0, 0, 1 }), right) < -0.5, "the left palm looks outwards")
        for _, h in ipairs({ r, l }) do check(turned(h.rot, { 0, 1, 0 })[3] < -0.5, "the fingers do not hang") end
    end
end)

test("nothing jumps or turns over while he walks, turns round and bends", function()
    local g = zifir()
    local last = {}
    local function look(most)
        for h, o in pairs(H.worn(g)) do
            for k, axis in ipairs({ { 1, 0, 0 }, { 0, 1, 0 }, { 0, 0, 1 } }) do
                local v = turned(o.rot, axis)
                local before = last[h .. k]
                if before then check(dot(before, v) > most, string.format("%s turns %.0f degrees in a frame", o.model, math.deg(math.acos(math.min(1, dot(before, v)))))) end
                last[h .. k] = v
            end
        end
    end
    look(0.93)
    g.held.W = true
    g.run(0.1) -- the fake player starts to walk with a jerk
    last = {}
    for _ = 1, 180 do g.run(1 / 60) look(0.93) end
    check_body(g, 1.15, 0.03)
    check(math.abs(all(g, "zf_chest_1")[1].pos[2] - g.pos[2]) < 0.3, "left behind")
    g.held.W = nil
    g.run(0.1)
    last = {}
    for _ = 1, 120 do g.heading = g.heading + 0.05 g.run(1 / 60) look(0.93) end
end)

test("the bones of a hidden player move: he stays hidden, and the log says how it was measured", function()
    local g = zifir()
    g.held.W = true
    g.run(3)
    check(g.visible["ped-1"] == false)
    check(g.logged("good") and g.logged("bones: back"), "nothing in the log")
end)

test("the bones of a hidden player stand still: the player is shown and the costume is as tall as they are", function()
    local g = zifir({ bones = "stiff" })
    check(g.visible["ped-1"] == false)
    g.held.W = true
    g.run(3, function() g.heading = g.heading + 0.02 end)
    check(g.visible["ped-1"] == true, "still hidden")
    check(g.logged("stays in sight"))
    check_body(g, 1, 0.03)
    local before = all(g, "zf_foot")[1].rot
    g.run(0.2)
    check(len(sub(before, all(g, "zf_foot")[1].rot)) > 0.01, "the feet do not walk")
end)

test("standing still, or turning on the spot, says nothing about the bones", function()
    local g = zifir({ bones = "stiff" })
    g.run(5, function() g.heading = g.heading + 0.05 end)
    check(g.visible["ped-1"] == false and not g.logged("stays in sight"))
end)

test("no bones, or all in one place: a human again, a word on the screen, nothing left over", function()
    for _, how in ipairs({ "none", "heap" }) do
        local g = zifir({ bones = how })
        check(g.visible["ped-1"] == true and H.count(H.worn(g)) == 0, how)
        check(g.logged("no longer Zifir") and g.texts["Zifir could not be loaded"], how)
        g.run(1)
        g.turn("spider")
        g.run(0.5)
        check(count(g, "gs_") == 26, "no spider after that")
    end
end)

test("bones that are not vital may be missing", function()
    for _, bone in ipairs({ "SKEL_L_Toe0", "SKEL_R_Toe0", "SKEL_R_Finger11", "SKEL_L_Finger41", "SKEL_Neck1" }) do
        local g = zifir({ lost = H.BONE_TAGS[bone] })
        check(g.visible["ped-1"] == false, bone)
        check_body(g, 1.15, 0.03)
        for _, m in ipairs({ "zf_mask_1", "zf_chest_1", "zf_hips_1" }) do check_way(g, m, 0.95) end
        check_way(g, "zf_foot", 0.85)
    end
end)

test("the model files are not there: a human again", function()
    local g = start({ bones = "fine" })
    g.turn("zifir")
    check(g.visible["ped-1"] == true)
    g.run(6)
    check(g.visible["ped-1"] == true and H.count(H.worn(g)) == 0 and g.logged("mods/stream/zifir"))
    check(g.logged("no longer Zifir"))
end)

test("a game stopped by the models last time: not tried again until he is chosen twice", function()
    local g = start({ models = true, bones = "fine", stored = { ["Zifir model, build 4"] = "trying" } })
    g.turn("zifir")
    g.run(1)
    check(H.count(H.worn(g)) == 0 and g.logged("the game stopped"))
    g.turn("zifir")
    g.run(1)
    check(count(g, "zf_") == 26)
    g.run(6)
    check(g.stored["Zifir model, build 4"] == "fine")
end)

test("in a car the human is seen and Zifir is not; on foot he is back", function()
    local g = zifir()
    g.riding, g.foot = true, false
    g.run(0.1)
    check(g.visible["ped-1"] == true)
    for h in pairs(H.worn(g)) do check(g.visible[h] == false, "a piece shows in the car") end
    g.turn("spider")
    check(count(g, "zf_") == 26 and g.texts["Get out of the vehicle first"], "changed in a car")
    g.riding, g.foot = nil, true
    g.run(0.1)
    check(g.visible["ped-1"] == false)
    check_body(g, 1.15, 0.03)
end)

test("a human in a car is told to get out first, and F3 there does no harm", function()
    local g = start({ models = true, bones = "fine" })
    g.riding, g.foot = true, false
    g.turn("zifir")
    g.run(1)
    check(H.count(H.worn(g)) == 0 and g.visible["ped-1"] == nil and g.texts["Get out of the vehicle first"])
end)

test("a piece the game deleted is made again", function()
    local g = zifir()
    g.objects[next(H.worn(g))] = nil
    g.run(1.5)
    check(g.visible["ped-1"] == false)
    check_body(g, 1.15, 0.03)
end)

test("no piece stays behind: human, spider, restore, unload, character switch", function()
    for name, leave in pairs({
        human = function(g) g.turn("human") end,
        early = function(g) g.turn("human") g.run(1) end,
        restore = function(g) g.events["vise.mods.restore_all"]() g.run(0.1) end,
        unload = function(g) g.unload() end,
        switch = function(g) g.ped = "ped-2" g.run(0.1) end,
    }) do
        local g = start({ models = true, bones = "fine", delay = name == "early" and 20 or 2 })
        g.turn("zifir")
        g.run(name == "early" and 0.1 or 0.5)
        leave(g)
        check(H.count(H.worn(g)) == 0 and g.visible["ped-1"] == true, name)
    end
end)

test("through all forms and back: the right body every time", function()
    local g = start({ models = true, bones = "fine" })
    for _, form in ipairs({ "zifir", "spider", "zifir", "human", "spider", "human", "zifir", "spider", "human" }) do
        g.turn(form)
        g.run(0.6)
        check(count(g, "zf_") == (form == "zifir" and 26 or 0) and count(g, "gs_") == (form == "spider" and 26 or 0), form)
        check(g.visible["ped-1"] == (form == "human"), form .. ": who is seen")
    end
    check(g.free() and g.invincible["ped-1"] == false)
end)

test("from a wall the spider turns into Zifir, unhurt until he lands", function()
    local g = start({ models = true, bones = "fine", boxes = { H.GROUND, H.HOUSE }, pos = { 0, 7, 1 }, gravity = true })
    g.turn("spider")
    g.run(0.3)
    g.held.W = true
    g.run(1.5)
    g.held.W = nil
    check(g.frozen and g.pos[3] > 3, "not on the wall")
    g.turn("zifir")
    check(g.free() and g.invincible["ped-1"] == true)
    g.run(4)
    check(g.invincible["ped-1"] == false and g.pos[3] < 1.1)
    check_body(g, 1.15, 0.03)
end)

test("the menu: offers the likely form, closes by itself, and F2 closes it", function()
    local g = start({ models = true, bones = "fine" })
    local Forms, Settings = require("@/forms"), require("@/settings")
    g.press("F3")
    check(Forms.open and Forms.LIST[Forms.row].id == "zifir" and g.texts["TURN INTO"])
    check(g.texts["Human  (now)"] and (g.blocked or 0) > 0, "the arrow keys go to the game too")
    g.run(7)
    check(not Forms.open and H.count(H.worn(g)) == 0)
    g.press("F3") g.press("F3")
    check(not Forms.open, "F3 does not close it")
    g.press("F3") g.press(0x0D) g.run(0.5)
    check(count(g, "zf_") == 26, "ENTER does not choose")
    g.press("F3")
    check(Forms.LIST[Forms.row].id == "spider")
    g.press("LEFT")
    check(not Forms.open and count(g, "zf_") == 26)
    g.press("F3") g.press("F2")
    check(not Forms.open and Settings.open)
    g.press("F3")
    check(Forms.open and not Settings.open)
    for _ = 1, #Forms.LIST do g.press("DOWN") end
    check(Forms.LIST[Forms.row].id == "spider", "does not go round")
    g.press("UP")
    check(Forms.LIST[Forms.row].id == "pennywise", "pennywise missing above spider")
    g.press("UP")
    check(Forms.LIST[Forms.row].id == "kasvet", "kasvet missing above pennywise")
    g.press("UP")
    g.press("RIGHT")
    check(not Forms.open and count(g, "zf_") == 26, "the form he already has")
end)

test("the change is heard", function()
    local g = zifir()
    check(g.heard("change") == 1)
    g.turn("spider")
    g.run(0.2)
    check(g.heard("change") == 2, "once for every change")
    g.turn("human")
    g.run(0.2)
    check(g.heard("change") == 3)
end)

local function pennywise(opts)
    opts = opts or {}
    opts.models = opts.models == nil or opts.models
    opts.bones = opts.bones or "fine"
    local g = start(opts)
    g.turn("pennywise")
    g.run(0.5)
    return g
end

local function check_pennywise(g, tall, loose)
    check(count(g, "pw_") == 26 and H.count(H.worn(g)) == 26, count(g) .. " pieces")
    for h, o in pairs(H.worn(g)) do check(o.rot and o.frozen and o.solid == false and g.visible[h], o.model .. " is not set up") end
    local s = tall / 1.15
    local function starts(model) local t = {} for _, o in ipairs(all(g, model)) do table.insert(t, o.pos) end return t end
    for _, o in ipairs(all(g, "pw_arm")) do check(nearest(out(o, { 0, 0.32 * s, 0 }), starts("pw_fore")) < loose, "gap at an elbow") end
    for _, o in ipairs(all(g, "pw_thigh")) do check(nearest(out(o, { 0, 0.48 * s, 0 }), starts("pw_calf")) < loose, "gap at a knee") end
    for _, o in ipairs(all(g, "pw_calf")) do check(nearest(out(o, { 0, 0.47 * s, 0 }), starts("pw_foot")) < loose, "gap at an ankle") end
    local back = all(g, "pw_chest_1")[1].pos[3] - all(g, "pw_hips_1")[1].pos[3]
    check(back > 0.4 * s and back < 0.7 * s, "the chest is " .. back .. " m above the hips")
    local hands = { all(g, "pw_hand_l")[1].pos, all(g, "pw_hand_r")[1].pos }
    for _, o in ipairs(all(g, "pw_fore")) do check(nearest(out(o, { 0, 0.30 * s, 0 }), hands) < loose, "gap at a wrist") end
    for _, set in ipairs({ { "pw_mask_1", "pw_mask_2", "pw_mask_3", "pw_mask_4", "pw_cowl", "pw_hair_1", "pw_hair_2", "pw_glow" },
        { "pw_chest_1", "pw_chest_2", "pw_ruff_1", "pw_ruff_2" }, { "pw_hips_1", "pw_hips_2" } }) do
        local first = all(g, set[1])[1]
        for _, model in ipairs(set) do
            local o = all(g, model)[1]
            near(len(sub(o.pos, first.pos)) + len(sub(o.rot, first.rot)), 0, 1e-9, model .. " is off")
        end
    end
end

test("Pennywise loads 26 pieces on the bones, faces forward, hands/feet aligned, height right", function()
    local g = start({ models = true, bones = "fine", delay = 6 })
    g.turn("pennywise")
    check(g.visible["ped-1"] == true, "nobody in sight")
    g.run(1.5)
    check(g.visible["ped-1"] == false and g.lines == 0)
    check_pennywise(g, 1.15, 0.03)
    for _, m in ipairs({ "pw_mask_1", "pw_chest_1", "pw_hips_1" }) do check_way(g, m, 0.97) end
    for _, o in ipairs(all(g, "pw_foot")) do
        local ball, heel = out(o, { 0, 0.14, -0.080 }), out(o, { 0, -0.05, -0.080 })
        near(ball[3], 0, 0.05, "front of the sole")
        near(heel[3], 0, 0.05, "heel")
    end
    local top = all(g, "pw_cowl")[1].pos[3] + 0.252
    check(top > 1.95 and top < 2.25, "he is " .. top .. " m tall")
    local right = { math.cos(g.heading), math.sin(g.heading), 0 }
    local r, l = all(g, "pw_hand_r")[1], all(g, "pw_hand_l")[1]
    check(dot(sub(r.pos, l.pos), right) > 0.4, "the hands are swapped")
    check(dot(turned(r.rot, { 0, 0, 1 }), right) < -0.5, "the right palm looks outwards")
    check(dot(turned(l.rot, { 0, 0, 1 }), right) < -0.5, "the left palm looks outwards")
    check(g.solid and not g.frozen, "the player cannot walk")
end)

test("the mod asks for exactly the Pennywise models that were built", function()
    local g = pennywise()
    for _, o in pairs(H.worn(g)) do
        local f = io.open("stream/pennywise/" .. o.model .. ".zdr", "rb")
        check(f, "no file for " .. o.model)
        check(f:seek("end") <= 16 + 0xCF0 + 0x10000, o.model .. " is larger than one tile")
        f:close()
    end
end)

test("through all 4 forms and back: the right body every time", function()
    local g = start({ models = true, bones = "fine" })
    for _, form in ipairs({ "zifir", "pennywise", "spider", "pennywise", "human", "zifir", "human" }) do
        g.turn(form)
        g.run(0.6)
        check(count(g, "zf_") == (form == "zifir" and 26 or 0)
            and count(g, "pw_") == (form == "pennywise" and 26 or 0)
            and count(g, "gs_") == (form == "spider" and 26 or 0), form)
        check(g.visible["ped-1"] == (form == "human"), form .. ": who is seen")
    end
    check(g.free() and g.invincible["ped-1"] == false)
end)

test("Pennywise hides in a car, fails cleanly, respects crash guard, and speaks", function()
    local g = pennywise({ others = { a = { pos = { 1, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.run(1.0)
    check(g.heard("hello") == 1, "no hello from Pennywise")
    g.run(15)
    check(g.heard("creep") == 1, "no creep from Pennywise")
    g.riding, g.foot = true, false
    g.run(0.1)
    check(g.visible["ped-1"] == true)
    for h in pairs(H.worn(g)) do check(g.visible[h] == false, "a piece shows in the car") end
    g.riding, g.foot = nil, true
    g.run(0.1)
    check(g.visible["ped-1"] == false)
    check_pennywise(g, 1.15, 0.03)

    g = start({ bones = "fine" })
    g.turn("pennywise")
    g.run(6)
    check(g.visible["ped-1"] == true and H.count(H.worn(g)) == 0 and g.logged("mods/stream/pennywise"))
    check(g.logged("no longer Pennywise"))

    g = start({ models = true, bones = "fine", stored = { ["Pennywise model, build 4"] = "trying" } })
    g.turn("pennywise")
    g.run(1)
    check(H.count(H.worn(g)) == 0 and g.logged("the game stopped"))
    g.turn("pennywise")
    g.run(1)
    check(count(g, "pw_") == 26)
    g.run(6)
    check(g.stored["Pennywise model, build 4"] == "fine")
end)

H.finish()
