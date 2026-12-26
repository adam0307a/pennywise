-- Kasvet, the clown, against a made-up game.
-- Run from the spider-mod folder: nvim -l tests/kasvet.lua

local H = dofile("tests/harness.lua")
local test, check, near, start = H.test, H.check, H.near, H.start
local Gait = require("@/gait")
local sub, dot, len = Gait.sub, Gait.dot, Gait.len
local PIECES = 34
local PERSON = { a = { pos = { 1, 3, 1 }, vel = { 0, 0, 0 }, hp = 200 } }

local function all(g, prefix)
    local list = {}
    for _, o in pairs(g.objects) do if o.model:sub(1, #prefix) == prefix then table.insert(list, o) end end
    return list
end
local function count(g, prefix) return #all(g, prefix or "") end

local function kasvet(opts)
    opts = opts or {}
    opts.models, opts.bones, opts.fps = true, opts.bones or "fine", 25
    local g = start(opts)
    g.turn("kasvet")
    g.run(2) -- one model a frame the first time
    return g
end

-- A point of an object, given in its own directions.
local function turned(r, v)
    local cx, sx, cy, sy, cz, sz = math.cos(r[1]), math.sin(r[1]), math.cos(r[2]), math.sin(r[2]), math.cos(r[3]), math.sin(r[3])
    local x, y, z = v[1] * cy + v[3] * sy, v[2], -v[1] * sy + v[3] * cy
    y, z = y * cx - z * sx, y * sx + z * cx
    return { x * cz - y * sz, x * sz + y * cz, z }
end
local function out(o, v) return Gait.add(o.pos, turned(o.rot, v)) end

local function whole(g)
    check(count(g, "kv_") == PIECES and H.count(H.worn(g)) == PIECES, count(g, "kv_") .. " pieces")
    for h, o in pairs(H.worn(g)) do check(o.rot and o.frozen and o.solid == false and g.visible[h], o.model .. " is not set up") end
    for _, s in ipairs({ "l", "r" }) do
        for _, joint in ipairs({ { "arm", 0.32, "fore" }, { "fore", 0.30, "hand" }, { "thigh", 0.48, "calf" } }) do
            local a, b = all(g, "kv_" .. joint[1] .. "_" .. s)[1], all(g, "kv_" .. joint[3] .. "_" .. s)[1]
            check(len(sub(out(a, { 0, joint[2], 0 }), b.pos)) < 0.03, "gap between " .. joint[1] .. " and " .. joint[3])
        end
    end
    for _, set in ipairs({ { "kv_head_1", "kv_head", "kv_hair", "kv_hat", "kv_glow" }, { "kv_chest_1", "kv_chest", "kv_ruff" }, { "kv_hips_1", "kv_hips" } }) do
        local first = all(g, set[1])[1]
        for i = 2, #set do
            for _, o in ipairs(all(g, set[i])) do near(len(sub(o.pos, first.pos)) + len(sub(o.rot, first.rot)), 0, 1e-9, o.model .. " is off") end
        end
    end
end

test("he is whole, stands on the ground, looks ahead, and his sides are not swapped", function()
    local g = kasvet()
    check(g.visible["ped-1"] == false and g.lines == 0)
    whole(g)
    local ahead, right = { -math.sin(g.heading), math.cos(g.heading), 0 }, { math.cos(g.heading), math.sin(g.heading), 0 }
    for _, m in ipairs({ "kv_head_1", "kv_chest_1", "kv_hips_1" }) do check(dot(turned(all(g, m)[1].rot, { 0, 1, 0 }), ahead) > 0.95, m .. " looks away") end
    for _, limb in ipairs({ "hand", "arm", "fore", "thigh", "calf" }) do
        check(dot(sub(all(g, "kv_" .. limb .. "_r")[1].pos, all(g, "kv_" .. limb .. "_l")[1].pos), right) > 0.1, "the " .. limb .. "s are swapped")
    end
    check(count(g, "kv_foot") == 2)
    for _, o in ipairs(all(g, "kv_foot")) do
        local front, heel = out(o, { 0, 0.40, -0.08 })[3], out(o, { 0, -0.10, -0.08 })[3]
        near(front, 0, 0.05, "front of the sole")
        near(front, heel, 0.01, "the sole is not level")
    end
    check(g.solid and not g.frozen, "the player cannot walk")
end)

test("somebody is seen all the time, and the second time he comes at once", function()
    for _, state in ipairs({ "new", "fine" }) do
        local g = start({ models = true, bones = "fine", fps = 25, delay = 6, stored = state == "fine" and { ["Kasvet model, build 1"] = "fine" } or nil })
        g.turn("kasvet")
        local since = 0
        g.run(4, function()
            local pieces = 0
            for h in pairs(H.worn(g)) do if g.visible[h] then pieces = pieces + 1 end end
            check(g.visible["ped-1"] or pieces == PIECES, "nobody in sight")
            if pieces == 0 then since = since + 0.04 end
        end)
        whole(g)
        check(since < (state == "fine" and 0.8 or 2.5), state .. ": it took " .. since .. " s")
    end
end)

test("he stays whole while he walks and turns", function()
    local g = kasvet()
    g.held.W = true
    local before = all(g, "kv_foot")[1].rot
    for _ = 1, 8 do g.run(0.23) whole(g) end
    check(len(sub(before, all(g, "kv_foot")[1].rot)) > 0.01 and g.pos[2] > 1)
end)

test("the mod asks for exactly the models that were built", function()
    local g, asked = kasvet(), {}
    for _, o in pairs(H.worn(g)) do
        asked[o.model] = true
        local f = io.open("stream/kasvet/" .. o.model .. ".zdr", "rb")
        check(f, "no file for " .. o.model)
        check(f:seek("end") <= 16 + 0xCF0 + 0x10000, o.model .. " is larger than one tile")
        f:close()
    end
    local n = 0
    for _, path in ipairs(vim.fn.glob("stream/kasvet/*.zdr", true, true)) do
        local model = path:match("([%w_]+)%.zdr$")
        n = n + 1
        check(asked[model], model .. " is never shown")
    end
    check(n == 33, n .. " files")
end)

test("he does not say he is somebody else: the creepy sound comes with him, and again near people", function()
    local g = kasvet({ others = PERSON })
    g.run(0.5)
    check(g.heard("hello") == 0 and g.heard("creep") == 1, "not heard when he appears")
    g.run(25)
    check(g.heard("creep") == 1, "again at once")
    g.run(20)
    check(g.heard("creep") == 2 and g.heard("hello") == 0, "not near somebody")
    g.turn("zifir")
    g.run(2)
    check(g.heard("hello") == 1, "Zifir lost his sentence")
end)

test("the menu has him, and every way from one form to another gives the right body", function()
    local g = start({ models = true, bones = "fine", fps = 25 })
    g.press("F3")
    check(g.texts["Kasvet"], "not in the menu")
    g.press("LEFT")
    local size = { zifir = { "zf_", 26 }, pennywise = { "pw_", 26 }, spider = { "gs_", 26 }, kasvet = { "kv_", PIECES } }
    for _, form in ipairs({ "kasvet", "zifir", "kasvet", "pennywise", "kasvet", "spider", "kasvet", "human" }) do
        g.turn(form)
        g.run(2)
        local s = size[form]
        check(H.count(H.worn(g)) == (s and s[2] or 0) and (s == nil or count(g, s[1]) == s[2]), form .. ": " .. count(g))
        check(g.visible["ped-1"] == (form == "human"), form .. ": who is seen")
    end
    check(g.free() and g.invincible["ped-1"] == false)
end)

test("he hides in a car, and the player comes back when he cannot be shown", function()
    local g = kasvet()
    g.riding, g.foot = true, false
    g.run(0.1)
    check(g.visible["ped-1"] == true)
    for h in pairs(H.worn(g)) do check(g.visible[h] == false, "a piece shows in the car") end
    g.riding, g.foot = nil, true
    g.run(0.1)
    check(g.visible["ped-1"] == false)
    whole(g)

    g = start({ bones = "fine" })
    g.turn("kasvet")
    g.run(6)
    check(g.visible["ped-1"] == true and H.count(H.worn(g)) == 0 and g.logged("mods/stream/kasvet") and g.logged("no longer Kasvet"))

    g = start({ models = true, bones = "fine", stored = { ["Kasvet model, build 1"] = "trying" } })
    g.turn("kasvet")
    g.run(1)
    check(H.count(H.worn(g)) == 0 and g.logged("the game stopped"))
    g.turn("kasvet")
    g.run(7)
    check(count(g, "kv_") == PIECES and g.stored["Kasvet model, build 1"] == "fine")
end)

H.finish()
