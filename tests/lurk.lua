-- The manhole: in, along under the road, peeking, pulling people in, and out again.
-- Run from the spider-mod folder: nvim -l tests/lurk.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local CLICK = 0x01

local function part(g, model)
    for h, o in pairs(g.objects) do if o.model == model then return o, g.visible[h] end end
end

local function clown(opts, form)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = opts.models == nil or opts.models, "fine", 25
    local g = start(opts)
    g.turn(form or "kasvet")
    g.run(2.5)
    return g
end

local function seen(g)
    local n = 0
    for h in pairs(H.worn(g)) do if g.visible[h] then n = n + 1 end end
    return n
end
local HEAD = { kasvet = "kv_head_1", zifir = "zf_mask_1", pennywise = "pw_mask_1" }
local function head(g, form) return part(g, HEAD[form or "kasvet"]).pos[3] end
local function hidden(g)
    check(g.visible["ped-1"] == false and g.invincible["ped-1"] == true and g.frozen and not g.solid, "the player is not hidden and held")
end
local function person(x, y, more)
    local p = { pos = { x, y, 1 }, vel = { 0, 0, 0 }, hp = 200 }
    for k, v in pairs(more or {}) do p[k] = v end
    return p
end
-- The fake game does not move others by itself.
local function moves(g) return function()
    for _, o in pairs(g.others) do for i = 1, 2 do o.pos[i] = o.pos[i] + o.vel[i] / 25 end end
end end

test("the manhole waits out of sight; G opens it and he sinks, hidden and unhurt, the player above", function()
    for _, form in ipairs({ "kasvet", "zifir", "pennywise" }) do
        local g = clown(nil, form)
        local lid, shows = part(g, "mh_lid_1")
        check(lid and not shows and lid.pos[3] < -5 and lid.solid == false, "it is not waiting")
        local before = head(g, form)
        g.press("G")
        local last = before
        g.run(1.2, function()
            check(head(g, form) <= last + 1e-6, "he comes up again")
            last = head(g, form)
            hidden(g)
        end)
        check(last < before - 0.5 and last > before - 2.4 and seen(g) > 20, form .. ": he does not sink slowly, " .. before - last)
        local _, now = part(g, "mh_lid_1")
        local hole, open = part(g, "mh_hole_1")
        check(now and open and math.abs(hole.pos[3]) < 0.01 and Gait.len(Gait.sub(hole.pos, { 0, 0, 0 })) < 0.05, "no hole where he stands")
        check(part(g, "mh_lid_1").pos[1] ^ 2 + part(g, "mh_lid_1").pos[2] ^ 2 > 1.2, "the lid is not aside")
        g.held.W = true
        g.run(2)
        check(seen(g) == 0, form .. " still shows")
        near(g.pos[3], 1, 1e-6, "the player left the ground")
    end
end)

test("he moves along under the road with the lid shut over him, faster with SHIFT", function()
    local g = clown()
    g.press("G")
    g.held.W = true
    g.run(3)
    local from = g.pos[2]
    g.run(1)
    local slow = g.pos[2] - from
    check(slow > 4 and slow < 8, slow .. " m/s")
    local hole, lid = part(g, "mh_hole_1"), part(g, "mh_lid_1")
    near(hole.pos[2], g.pos[2], 0.01, "the manhole stays behind")
    near(lid.pos[2], hole.pos[2], 0.01, "the lid is open")
    check(seen(g) == 0)
    hidden(g)
    g.held.SHIFT = true
    from = g.pos[2]
    g.run(1)
    check(g.pos[2] - from > slow * 1.5, "SHIFT does nothing")
end)

test("standing still he waits under the shut lid, and only a click opens it, until he has somebody", function()
    for _, form in ipairs({ "kasvet", "zifir", "pennywise" }) do
        local g = clown({ others = { a = person(3, 0) } }, form)
        local function shut()
            local hole, lid = part(g, "mh_hole_1"), part(g, "mh_lid_1")
            return Gait.len(Gait.sub(hole.pos, lid.pos)) < 0.03
        end
        g.press("G")
        g.run(3)
        g.run(8, function() check(shut() and seen(g) == 0, form .. ": the lid opens, or he shows") end)
        hidden(g)
        check(g.texts["Left mouse: pull in"], "not offered")
        g.press(CLICK)
        g.run(0.6, moves(g))
        check(not shut() and seen(g) > 0, form .. ": it stays shut")
        g.run(4, moves(g))
        check(g.logged("pulled somebody") and shut() and seen(g) == 0, form .. ": it is not shut again")
        -- He comes out as ever.
        g.press("G")
        g.run(1.5)
        check(g.free() and g.logged("jumped out") and seen(g) > 20, form .. ": he is not out")
    end
end)

test("when the settings say so he peeks, standing still: only the head, towards whoever is near, and moving ducks again", function()
    local g = clown({ others = { a = person(6, 0) } })
    local set = require("@/settings").values
    set.peek = true
    g.press("G")
    g.run(6)
    hidden(g)
    check(seen(g) == 34, "nothing to see")
    check(head(g) > 0.05 and head(g) < 0.2, "the head is at " .. head(g))
    check(part(g, "kv_chest_1").pos[3] < 0, "the neck is out")
    local face = part(g, "kv_head_1").rot[3]
    near(math.sin(face), -1, 0.1, "he does not look at the person in the east")
    check(g.heard("creep") >= 1)
    g.held.W = true
    g.run(0.8)
    check(seen(g) == 0 and g.pos[2] > 0.3, "he moves with his head out")
    g.held.W = nil
    g.run(4)
    check(seen(g) == 34)
    set.peek = false
    g.run(1)
    check(seen(g) == 0, "he does not duck when it is switched off")
end)

test("a click pulls the nearest in: dragged, down the hole, gone; and nobody when nobody is near", function()
    local g = clown({ others = { a = person(3, 0), far = person(9, 0), dead = person(1, 1, { hp = 0 }) } })
    g.press("G")
    g.run(5)
    check(g.texts["Left mouse: pull in"], "not offered")
    g.press(CLICK)
    g.run(0.4, moves(g)) -- the lid opens first
    check(g.others.a.limp and g.others.a.vel[1] < -2, "not dragged to the hole")
    g.run(0.9, moves(g))
    check(g.others.a.solid == false, "not over the hole")
    g.run(1.5, moves(g))
    local a = g.others.a
    check(a.hp == 200 and g.visible.a == false and a.pos[3] < -5 and math.abs(a.pos[1]) < 0.1, "still there, or dead")
    check(g.others.far.hp == 200 and g.others.far.vel[1] == 0 and not g.others.far.limp and g.logged("pulled somebody"))
    check(g.heard("grab") == 1 and g.heard("bite") == 0)
    g.run(3)
    hidden(g)
    g.press(CLICK)
    check(g.texts["Nobody is close enough"] and g.others.far.hp == 200)
end)

test("G again: he jumps out where he is, the player walks on, and the manhole goes away", function()
    local g = clown()
    g.press("G")
    g.held.W = true
    g.run(4)
    g.held.W = nil
    g.run(0.2)
    local there = g.pos[2]
    g.press("G")
    g.run(1)
    check(g.free() and g.invincible["ped-1"] == false and seen(g) == 34 and head(g) > 1.5, "he is not out")
    check(g.logged("jumped out"))
    near(part(g, "mh_hole_1").pos[2], there, 0.6, "the manhole is elsewhere")
    g.held.W = true
    g.run(5)
    local _, shows = part(g, "mh_hole_1")
    check(not shows and g.pos[2] > there + 10, "the manhole stays")
    g.press("G")
    g.run(1)
    check(select(2, part(g, "mh_hole_1")) and part(g, "mh_hole_1").pos[2] > there + 10, "not a second time")
end)

test("not under a car, not up a wall, not over an edge, not into water", function()
    local g = clown({ cars = { { -1, 14, 0.4, 1, 60, 1.6 } } })
    g.press("G")
    g.held.W = true
    g.run(6)
    check(g.pos[2] > 15, "a car stops him")
    g.press("G")
    g.run(1)
    check(g.texts["A vehicle is on the lid"] and not g.free(), "he jumps out into a car")

    g = clown({ boxes = { H.GROUND, H.HOUSE } })
    g.press("G")
    g.held.W = true
    g.run(8)
    check(g.pos[2] < 10 and g.pos[2] > 8 and g.pos[3] < 1.1, "through the wall, or up: " .. g.pos[2])

    g = clown({ boxes = { { -50, -50, -10, 50, 9, 0 }, { -50, 9, -10, 50, 50, -6 } } })
    g.press("G")
    g.held.W = true
    g.run(8)
    check(g.pos[2] < 9.1 and g.pos[3] > 0.9, "over the edge")
    g.press("G")
    g.run(1)
    check(g.pos[3] > 0.9)

    for _, high in ipairs({ 1, -1, 0.15, -0.15 }) do -- a wall, a drop, and a kerb up and down
        g = clown({ boxes = { { -50, -50, -10, 50, 9, 0 }, { -50, 9, -10, 50, 50, high } } })
        g.press("G")
        g.held.W = true
        g.run(8)
        if math.abs(high) == 1 then
            check(g.pos[2] < 9.1 and math.abs(g.pos[3] - 1) < 0.01, "over a step of " .. high .. " m")
        else
            check(g.pos[2] > 12 and math.abs(g.pos[3] - 1 - high) < 0.01, "a kerb of " .. high .. " m stops him")
        end
    end

    g = clown({ water = { 9, 3 } })
    g.press("G")
    g.held.W = true
    g.run(8)
    check(g.pos[2] < 9.5, "into the water")
end)

test("where it cannot be, he says so and nothing happens", function()
    local g = clown({ water = { -5, 3 } })
    g.press("G")
    check(g.texts["Not in the water"] and g.free())
    g = start({ models = true, bones = "fine", fps = 25 })
    g.press("G")
    g.run(0.5)
    check(g.free() and not g.logged("manhole"), "a human goes in")
    g.turn("spider")
    g.run(1)
    g.press("G")
    g.run(0.5)
    check(not g.logged("into a manhole"), "the spider goes in")
end)

test("another form, another mod, a car, a restore or the end while he is in there: the player is back and whole", function()
    local ways = {
        form = function(g) g.turn("human") end,
        spider = function(g) g.turn("spider") end,
        clown = function(g) g.turn("zifir") end,
        restore = function(g) g.events["vise.mods.restore_all"]() end,
        carried = function(g) g.carried = true end,
        car = function(g) g.riding, g.foot = true, false end,
        unload = function(g) g.unload() end,
    }
    for name, leave in pairs(ways) do
        for _, seconds in ipairs({ 0.6, 5, 5.6 }) do -- going in, peeking, dragging somebody
            local g = clown({ others = { a = person(2, 0) } })
            require("@/settings").values.peek = seconds == 5
            g.press("G")
            g.run(math.min(5, seconds), moves(g))
            if seconds > 5 then g.press(CLICK) g.run(0.6, moves(g)) end
            leave(g)
            if name ~= "unload" then g.run(name == "clown" and 3 or 1) end
            check(g.free(), name .. ": the player is still held")
            check(name == "spider" or g.invincible["ped-1"] == false, name .. ": still unhurt")
            check(g.pos[3] > 0.9, name)
            if g.others.a and g.others.a.hp > 0 then check(g.others.a.solid ~= false and g.visible.a ~= false, name .. ": the other one stays half gone") end
            if name == "form" or name == "restore" or name == "unload" then
                check(H.count(H.worn(g)) == 0 and not part(g, "mh_lid_1") and g.visible["ped-1"] == true, name .. ": something is left over")
            end
        end
    end
end)

test("without the manhole's files the costume still works, and G says why", function()
    local g = clown({ lacks = "mh_" })
    g.run(14)
    check(seen(g) == 34, "no clown")
    g.press("G")
    check(g.texts["The manhole could not be loaded"] and g.free())
end)

test("the mod asks for exactly the manhole files that were built", function()
    local g = clown()
    for _, path in ipairs(vim.fn.glob("stream/manhole/*.zdr", true, true)) do
        check(part(g, path:match("([%w_]+)%.zdr$")), path .. " is never shown")
    end
    for _, model in ipairs({ "mh_hole_1", "mh_hole_2", "mh_lid_1", "mh_lid_2" }) do
        local f = io.open("stream/manhole/" .. model .. ".zdr", "rb")
        check(f and part(g, model), model)
        f:close()
    end
end)

H.finish()
