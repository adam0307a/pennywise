-- The 3D model, the sounds and the settings.
-- Run from the spider-mod folder: nvim -l tests/model.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local GROUND, HOUSE = H.GROUND, H.HOUSE
local Gait, Body = require("@/gait"), require("@/body")

-- What the game does with three angles in order 2: about y first, then x, then z.
local function turned(rot, p)
    local cx, sx, cy, sy, cz, sz = math.cos(rot[1]), math.sin(rot[1]), math.cos(rot[2]), math.sin(rot[2]), math.cos(rot[3]), math.sin(rot[3])
    local x, y, z = p[1] * cy + p[3] * sy, p[2], -p[1] * sy + p[3] * cy
    y, z = y * cx - z * sx, y * sx + z * cx
    return { x * cz - y * sz, x * sz + y * cz, z }
end

local function count(g, model)
    local n = 0
    for _, o in pairs(g.objects) do if model == nil or o.model == model then n = n + 1 end end
    return n
end

-- Upper legs start on the hips, lower legs start where an upper one ends. Returns the feet.
-- `lag`: how far the body may be from the player, while it glides from one surface to another.
local function check_body(g, lag)
    check(count(g) == 26, count(g) .. " pieces")
    local head, knees, feet = nil, {}, {}
    for h, o in pairs(g.objects) do
        check(o.rot and o.frozen and o.solid == false and g.visible[h], o.model .. " is not set up")
        if o.model == "gs_head_1" then head = o end
        if o.model == "gs_femur" then table.insert(knees, Gait.add(o.pos, turned(o.rot, { 0, Gait.FEMUR, 0 }))) end
    end
    near(Gait.len(Gait.sub(head.pos, g.pos)), 0, lag or 0.5, "head and player")
    for _, o in pairs(g.objects) do
        if o.model:find("head") or o.model == "gs_eyes" then near(Gait.len(Gait.sub(o.pos, head.pos)), 0, 1e-9, "the head is in pieces") end
        if o.model == "gs_femur" then near(Gait.len(Gait.sub(o.pos, head.pos)), Gait.HIP_RADIUS, 1e-3, "hip") end
        if o.model == "gs_tibia" then
            local best = 9
            for _, k in ipairs(knees) do best = math.min(best, Gait.len(Gait.sub(k, o.pos))) end
            near(best, 0, 1e-3, "gap at a knee")
            table.insert(feet, Gait.add(o.pos, turned(o.rot, { 0, Gait.TIBIA, 0 })))
        end
        if o.model:find("abdomen") then
            check(Gait.dot(turned(o.rot, { 0, 1, 0 }), turned(head.rot, { 0, 1, 0 })) > 0.7, "the abdomen points away")
        end
    end
    return feet, head
end

test("angles give back the axes they were made from, also straight up and down", function()
    math.randomseed(5)
    local function r() return math.random() * 2 - 1 end
    for i = 1, 500 do
        local f = i == 1 and { 0, 0, 1 } or i == 2 and { 0, 0, -1 } or Gait.norm({ r(), r(), r() })
        local side = Gait.norm(Gait.cross(f, { r(), r(), r() + 2 }))
        if i <= 2 then side = Gait.norm({ r(), r(), 0 }) end
        local u = Gait.cross(side, f)
        local rot = { Body.angles(side, f, u) }
        for k, want in ipairs({ side, f, u }) do
            local got = turned(rot, { k == 1 and 1 or 0, k == 2 and 1 or 0, k == 3 and 1 or 0 })
            near(Gait.len(Gait.sub(got, want)), 0, 1e-3, "axis " .. k)
        end
    end
end)

test("the human stays in sight until the model is there, then 26 pieces stand on the ground and no lines are drawn", function()
    local g = start({ models = true, delay = 6 })
    g.turn()
    check(g.visible["ped-1"] == true and g.lines == 0)
    g.run(0.5)
    check(g.visible["ped-1"] == false and g.lines == 0, "lines although there is a model")
    for _, foot in ipairs((check_body(g))) do near(foot[3], 0, 0.02, "foot on the ground") end
end)

test("pieces that the game forgets are asked for again, and those come through", function()
    local g = start({ models = true, drops = 7 })
    g.turn()
    g.run(4)
    check_body(g)
end)

test("the pieces fit together while walking, climbing and leaping", function()
    local g = start({ models = true, boxes = { GROUND, HOUSE }, pos = { 0, 5, 1 }, gravity = true })
    g.turn()
    g.run(0.3)
    g.held.W = true
    for i = 1, 150 do
        g.run(1 / 30)
        if i == 90 then g.keys.SPACE = true end
        check_body(g, 2.5)
    end
    check(g.logged("climbs"), "did not climb")
end)

test("without the model files there are lines at once, and a word about it", function()
    local g = start()
    g.turn()
    check(g.visible["ped-1"] == false and g.lines > 0)
    g.run(5)
    check(g.logged("no 3D model") and count(g) == 0)
end)

test("a model the game says it does not know is still tried", function()
    local g = start({ models = true, shy = true })
    g.turn()
    g.run(0.5)
    check_body(g)
end)

test("a model that never loads: lines after a moment, then given up", function()
    local g = start({ models = "slow" })
    g.turn()
    g.run(1)
    check(g.visible["ped-1"] == true and g.lines == 0)
    g.run(0.5)
    check(g.visible["ped-1"] == false and g.lines > 0)
    g.run(12)
    check(g.logged("did not load") and count(g) == 0)
end)

test("objects the game never makes: asked for again, then given up", function()
    local g = start({ models = true, delay = 1e9, slots = 1e9 })
    g.turn()
    g.run(20)
    check(g.logged("did not make"))
    check(g.calls["VISE::_CREATE_OBJECT"] <= 26 * 4, g.calls["VISE::_CREATE_OBJECT"] .. " times")
end)

test("a busy game gets the pieces done a few at a time", function()
    local g = start({ models = true, slots = 3, delay = 5 })
    g.turn()
    g.run(1.5)
    check_body(g)
end)

test("no piece stays behind: F3, vehicle, restore, unload, character switch", function()
    for name, leave in pairs({
        F3 = function(g) g.turn() end,
        vehicle = function(g) g.foot = false g.run(0.05) end,
        restore = function(g) g.events["vise.mods.restore_all"]() g.run(0.05) end,
        unload = function(g) g.unload() end,
        switch = function(g) g.ped = "ped-2" g.run(0.05) end,
    }) do
        local g = start({ models = true })
        g.turn()
        g.run(0.5)
        check_body(g)
        leave(g)
        check(count(g) == 0, count(g) .. " pieces left after " .. name)
        check(g.visible["ped-1"] == true, "the human is hidden after " .. name)
    end
end)

test("pieces that come after F3 are deleted too", function()
    local g = start({ models = true, delay = 40 })
    g.turn()
    g.run(0.3)
    g.turn()
    g.run(1.5)
    check(g.made == 26 and count(g) == 0, count(g) .. " of " .. g.made .. " left")
end)

test("a piece that will not go away is not tried for ever", function()
    local g = start({ models = true, sticky = true })
    g.turn()
    g.run(0.5)
    g.turn()
    g.run(1)
    check(g.calls["OBJECT::DELETE_OBJECT"] <= 26 * 6, g.calls["OBJECT::DELETE_OBJECT"] .. " tries")
end)

test("a model that stops the game is not tried again by itself, but by switching it on in the menu", function()
    local g = start({ models = true })
    g.turn()
    local stored = g.stored -- the game stops here
    g = start({ models = true, stored = stored })
    g.turn()
    g.run(1)
    check(count(g) == 0 and g.lines > 0 and g.calls["STREAMING::REQUEST_MODEL"] == nil, "tried again")
    g.turn() g.turn() g.run(1)
    check(count(g) == 0, "tried again after a change")
    g.press("F2") g.press("RIGHT") g.press("RIGHT")
    g.run(5)
    check_body(g)
    g = start({ models = true, stored = g.stored })
    g.turn()
    g.run(0.5)
    check_body(g)
    check(not g.logged("loaded gs"), "still careful although all is fine")
end)

test("leaving early, or closing the game, does not count as a crash", function()
    for _, leave in ipairs({ function(g) g.turn() end, function(g) g.unload() end }) do
        for _, seconds in ipairs({ 0, 0.05, 1 }) do
            local g = start({ models = true })
            g.turn()
            if seconds > 0 then g.run(seconds) end
            leave(g)
            g = start({ models = true, stored = g.stored })
            g.turn()
            g.run(0.5)
            check_body(g)
        end
    end
end)

test("the mod asks for exactly the models that were built", function()
    local g = start({ models = true })
    g.turn()
    g.run(0.5)
    for _, o in pairs(g.objects) do
        local f = io.open("stream/giant_spider/" .. o.model .. ".zdr", "rb")
        check(f, "no file for " .. o.model)
        check(f:seek("end") <= 16 + 0xCF0 + 0x10000, o.model .. " is larger than one tile")
        f:close()
    end
end)

test("a piece deleted by somebody else is made again", function()
    local g = start({ models = true })
    g.turn()
    g.run(0.5)
    for h, o in pairs(g.objects) do
        if o.model == "gs_femur" then g.objects[h] = nil break end
    end
    g.run(1.5)
    check_body(g)
    check(g.logged("is gone"))
end)

test("F2: switches the model off and on, and the choice is kept", function()
    local g = start({ models = true })
    g.turn()
    g.run(0.5)
    g.blocked = nil -- the F3 menu
    g.press("RIGHT")
    check(count(g) == 26, "the arrows work without the menu")
    check(g.blocked == nil, "controls blocked without the menu")
    g.press("F2")
    check(g.texts["SETTINGS"] and g.texts["3D model: ready"] and g.blocked)
    g.press("RIGHT")
    g.run(0.2)
    check(count(g) == 0 and g.lines > 0 and g.visible["ped-1"] == false)
    check(g.stored.settings.model == false, "not saved")
    g.press("LEFT")
    g.run(0.5)
    check_body(g)
    g.press("F2")
    local blocked = g.blocked
    g.run(0.1)
    check(g.blocked == blocked, "controls still blocked")
end)

test("settings: up and down go round, numbers stop at their ends, reset puts all back", function()
    local g = start()
    g.press("F2")
    g.press("DOWN") g.press("DOWN")
    for _ = 1, 30 do g.press("RIGHT") end
    near(g.stored.settings.camera, 14)
    for _ = 1, 30 do g.press("LEFT") end
    near(g.stored.settings.camera, 5)
    for _ = 1, 3 do g.press("UP") end
    g.press("LEFT")
    near(g.stored.settings.camera, 5, 0, "LEFT on reset")
    g.press("RIGHT")
    near(g.stored.settings.camera, 8.5)
end)

test("saved settings are used; nonsense in the file is not", function()
    local function reach(stored)
        local g = start({ stored = { settings = stored } })
        g.turn()
        g.run(2)
        return g.cam and Gait.len(Gait.sub(g.cam, g.pos)) or 0, g
    end
    local usual = reach(nil)
    check(reach({ camera = 13 }) > usual + 3, "the camera distance is not used")
    near(reach({ camera = 900 }), usual, 1e-6, "too far")
    near(reach({ camera = "far", volume = {}, model = 3 }), usual, 1e-6, "wrong kind")
    near(reach("broken"), usual, 1e-6, "no table")
    local _, g = reach({ far_camera = false })
    check(g.cam == nil and not g.calls["CAMERA::CREATE_CAMERA_WITH_PARAMS"], "far camera although it is off")
end)

test("leap and bite follow the settings", function()
    local function leap(power)
        local g = start({ stored = { settings = { leap = power } } })
        g.turn()
        g.press("SPACE")
        return Gait.len(g.vel)
    end
    near(leap(200) / leap(100), math.sqrt(2), 0.02, "leap")
    local function bite(power)
        local g = start({ stored = { settings = { bite = power } }, others = { a = { pos = { 0, 2.5, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
        g.turn()
        g.run(0.3)
        g.press(0x01)
        return 200 - g.others.a.hp
    end
    near(bite(100), 30, 1)
    near(bite(300), 90, 1)
end)

test("sounds: change, steps, leap, landing, web, wrap, trap, bite, thread", function()
    local g = start({ boxes = { GROUND, { -30, 38, 30, 30, 42, 32 } }, gravity = true,
        others = { a = { pos = { 1, 7, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.turn()
    g.run(0.3)
    check(g.heard("change") == 1 and g.ear ~= nil)
    g.press("E") g.run(0.1)
    g.press(0x01) g.run(0.1)
    g.pitch = -0.4
    g.press("G") g.run(0.1)
    check(g.heard("wrap") == 1 and g.heard("bite") == 1 and g.heard("trap") == 1)
    g.pitch = 0
    check(g.heard("step") == 0, "steps while standing still")
    g.held.W = true
    g.run(2)
    g.held.W = nil
    check(g.heard("step") >= 8 and g.heard("step") <= 40, g.heard("step") .. " steps in 2 s")
    g.run(0.5)
    g.press("SPACE")
    g.run(4)
    check(g.heard("leap") == 1 and g.heard("land") == 1, g.heard("land") .. " landings")
    g.pitch = 0.8
    g.held[0x02] = true
    g.press(0x02) g.run(0.2)
    check(g.heard("web") == 1, "no web")
end)

test("every take of every sound is there, in the form the game can play", function()
    local g = start()
    local Sound = require("@/sound")
    local seen = {}
    local play = vise.audio.play_at
    vise.audio.play_at = function(file, ...)
        seen[file:match("[^/]+$")] = "packages/giant_spider/" .. file:gsub("^@/", "")
        return play(file, ...)
    end
    for _, name in ipairs({ "step", "web", "thread", "wrap", "trap", "bite", "grab", "leap", "land", "change", "hello", "creep" }) do
        for _ = 1, 100 do
            Sound.play(name, { 0, 0, 0 })
            Sound.tick(0.01)
        end
    end
    local n = 0
    for name, path in pairs(seen) do
        n = n + 1
        local f = io.open(path, "rb")
        -- The two voices are not in the repository (see README.md).
        check(f or name == "hello.wav" or name == "creep.wav", name .. " is missing")
        local head, size = "RIFF" .. ("."):rep(16) .. "\1\0\1\0\68\172\0\0" .. ("."):rep(6) .. "\16\0", 0
        if f then
            head, size = f:read(44), f:seek("end")
            f:close()
        end
        check(head:sub(1, 4) == "RIFF" and head:sub(21, 28) == "\1\0\1\0\68\172\0\0" and head:sub(35, 36) == "\16\0",
            name .. " is not 16 bit, one channel, 44100 a second")
        check(size < 44100 * 2 * ((name == "hello.wav" or name == "creep.wav") and 6 or 2), name .. " is long")
    end
    check(n == 31, n .. " files")
    check(seen["step_8.wav"] and seen["bite_3.wav"])
end)

test("a sound file that is missing is left out, and all others are heard", function()
    local g = start()
    local Sound = require("@/sound")
    local play, tried = vise.audio.play_at, 0
    vise.audio.play_at = function(file, ...)
        if file:find("hello", 1, true) then tried = tried + 1 error("no such file") end
        return play(file, ...)
    end
    for _ = 1, 10 do
        Sound.speak("hello", { 0, 0, 0 })
        check(not Sound.speaking())
        Sound.play("lid", { 0, 0, 0 })
        Sound.tick(0.01)
    end
    check(tried == 1, "tried " .. tried .. " times")
    check(g.heard("lid") == 10, "the others are silent too: " .. g.heard("lid"))
end)

test("no sound at volume 0; a sound device that fails is left alone", function()
    local g = start({ stored = { settings = { volume = 0 } } })
    g.turn()
    g.held.W = true
    g.run(1)
    check(#g.sounds == 0)
    g = start({ no_sound = true })
    g.turn()
    g.held.W = true
    g.run(1)
    local told = 0
    for _, m in ipairs(g.log) do if m:find("no sound", 1, true) then told = told + 1 end end
    check(told >= 1 and told <= 3, told .. " messages")
    local tried = 0
    vise.audio.play_at = function() tried = tried + 1 error("no device") end
    g.run(2)
    check(tried == 0, "it goes on trying")
end)

test("with the model the game is asked for less than with lines", function()
    local function cost(models)
        local g = start({ models = models })
        g.turn()
        g.held.W = true
        g.run(6)
        local before = 0
        for _, n in pairs(g.calls) do before = before + n end
        g.run(2)
        local after = 0
        for _, n in pairs(g.calls) do after = after + n end
        return (after - before) / 120
    end
    local model, lines = cost(true), cost(nil)
    print(string.format("      natives a frame: %.0f with the model, %.0f with lines", model, lines))
    check(model < lines)
end)

H.finish()
