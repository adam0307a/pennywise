-- What is heard of Zifir, and when.
-- Run from the spider-mod folder: nvim -l tests/voice.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start

-- 25 frames a second, as in the user's game.
local function zifir(opts)
    opts.models, opts.bones, opts.fps = true, "fine", 25
    local g = start(opts)
    g.turn("zifir")
    g.run(0.5)
    return g
end

-- The long sound of that name being played now.
local function playing(g, name)
    for _, p in pairs(g.playing) do if p.name == name and p.ends > g.time then return p end end
end

test("the sentence is heard once he has appeared, goes with him, and stops when he leaves", function()
    local g = start({ models = true, bones = "fine", delay = 6 })
    g.turn("zifir")
    g.run(0.7)
    check(g.heard("hello") == 0, "over the sound of the change")
    g.run(0.5)
    check(g.heard("hello") == 1 and playing(g, "hello"))
    g.held.W = true
    g.run(3)
    near(playing(g, "hello").at[2], g.pos[2], 0.2, "the voice stays behind")
    g.turn("human")
    check(playing(g, "hello") == nil, "a human goes on speaking")
    g.held.W = nil
    g.run(2)
    g.turn("zifir")
    g.run(20)
    check(g.heard("hello") == 2, "once for every change")
    g.turn("spider")
    g.run(3)
    check(g.heard("hello") == 2, "the spider speaks")
end)

test("he says nothing when he cannot be shown, and nothing with the sound off", function()
    local g = start({ bones = "fine" })
    g.turn("zifir")
    g.run(8)
    check(g.heard("hello") == 0)
    g = start({ models = true, bones = "fine", stored = { settings = { volume = 0 } }, others = { a = { pos = { 1, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.turn("zifir")
    g.run(30)
    check(#g.sounds == 0)
end)

test("the creepy sound: when he comes close to somebody, once each, and not all the time", function()
    local function person(y, more)
        local p = { pos = { 1, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
        for k, v in pairs(more or {}) do p[k] = v end
        return p
    end
    local g = zifir({ others = { a = person(30), dead = person(2, { hp = 0 }), driver = person(3, { riding = true }), car = person(4, { car = true }) } })
    g.run(25)
    check(g.heard("creep") == 0, "nobody is near")
    g.held.W = true
    g.run(4.5) -- 22 m further
    check(g.heard("creep") == 0, "still too far")
    g.run(1)
    g.held.W = nil
    check(g.heard("creep") == 1 and playing(g, "creep"), "nothing at " .. 30 - g.pos[2] .. " m")
    g.run(100)
    check(g.heard("creep") == 1, "again for the same one")
    for i = 1, 9 do g.others["b" .. i] = person(g.pos[2] + 2) end
    g.run(0.6)
    check(g.heard("creep") == 2, "not for somebody new")
    for i = 1, 9 do g.others["c" .. i] = person(g.pos[2] + 2) end
    g.run(34)
    check(g.heard("creep") == 2, "too soon")
    g.run(30)
    check(g.heard("creep") == 3, "never again")
end)

test("the creepy sound does not cut the sentence off, and none starts in a car", function()
    local g = zifir({ others = { a = { pos = { 1, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.run(5)
    check(g.heard("hello") == 1 and g.heard("creep") == 0 and playing(g, "hello"))
    g.riding, g.foot = true, false
    g.run(30)
    check(g.heard("creep") == 0)
    g.riding, g.foot = nil, true
    g.run(1)
    check(g.heard("creep") == 1)
end)

test("the spider: the creepy sound plays once when transforming, not when biting", function()
    local g = start({ models = true, fps = 25, others = { a = { pos = { 0, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.turn("spider")
    g.run(0.5)
    check(g.heard("creep") == 0, "over the sound of the change")
    g.run(0.5)
    check(g.heard("creep") == 1 and playing(g, "creep"), "no creep after transforming")
    g.run(6)
    g.press(0x01)
    g.run(2)
    check(g.others.a.hp < 200 and g.heard("bite") == 1 and g.heard("creep") == 1, "bite played creep")
    g.press(0x01)
    g.run(2)
    check(g.heard("bite") == 2 and g.heard("creep") == 1, "second bite played creep")
    g.turn("human")
    g.run(0.5)
    g.turn("spider")
    g.run(1.0)
    check(g.heard("creep") == 2 and playing(g, "creep"), "no creep on second transform")
    g.turn("human")
    check(playing(g, "creep") == nil, "a human goes on")
end)

test("people are found without the spider having been there, and the spider finds them after him", function()
    local g = zifir({ others = { a = { pos = { 1, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } } })
    g.run(15)
    check(g.heard("creep") == 1)
    g.turn("spider")
    g.run(0.5)
    g.press(0x01)
    g.run(0.3)
    check(g.others.a.hp < 200, "the spider cannot bite any more")
end)

H.finish()
