-- A fake game for the offline tests. LuaJIT stands in for Luau, so the tests check the logic,
-- not how the real game answers.

local ffi = require("ffi") -- before require is the one of the mod
local ROOT = "packages/giant_spider/scripts/"
local failures, count = 0, 0

-- PART=2/4 in the environment: only every fourth test, from the second on, so that a long file can run in parts side by side.
local part, parts_in_all = (os.getenv("PART") or "1/1"):match("(%d+)/(%d+)")
local seen_tests = 0

local function test(name, fn)
    seen_tests = seen_tests + 1
    if (seen_tests - part) % parts_in_all ~= 0 then return end
    count = count + 1
    local ok, err = xpcall(fn, debug.traceback)
    if not ok then failures = failures + 1 end
    print((ok and "ok    " or "FAIL  ") .. name .. (ok and "" or "\n" .. tostring(err)))
end

local function check(cond, message)
    if not cond then error(message or "check failed", 2) end
end

local function near(a, b, eps, message)
    check(math.abs(a - b) <= (eps or 1e-6), string.format("%s: %g is not %g", message or "near", a, b))
end

buffer = {
    create = function() return {} end,
    fill = function(b, _, v) for k in pairs(b) do b[k] = v end end,
    readu32 = function(b, at)
        local v = b[at] or 0
        if type(v) ~= "table" then return v end
        local cell = ffi.new("union { float f; uint32_t u; }")
        cell.f = v.f
        return tonumber(cell.u)
    end,
    writef32 = function(b, at, v) b[at] = { f = v } end,
    writeu32 = function(b, at, v) b[at] = v end,
    writei32 = function(b, at, v) b[at] = v end,
    fromstring = function(s) return { text = s } end,
    readstring = function(b, at) return b["s" .. at] or "" end,
    readf32 = function(b, at) return b[at] or 0 end,
    readi32 = function(b, at) return b[at] or 0 end,
}

-- Luau has bit32, LuaJIT has bit.
local bit = require("bit")

-- The sphere round every model's shape, { x, y, z, radius } from its origin, as the lists in stream/ give it to the game.
local SPHERES = {}
do
    local ffi = require("ffi")
    local by_hash = {}
    local function joaat(name)
        local h = ffi.new("uint32_t", 0)
        for k = 1, #name do
            h = ffi.cast("uint32_t", h + name:byte(k))
            h = ffi.cast("uint32_t", h + ffi.cast("uint32_t", bit.lshift(tonumber(h), 10)))
            h = ffi.cast("uint32_t", bit.bxor(tonumber(h), bit.rshift(tonumber(h), 6)))
        end
        h = ffi.cast("uint32_t", h + ffi.cast("uint32_t", bit.lshift(tonumber(h), 3)))
        h = ffi.cast("uint32_t", bit.bxor(tonumber(h), bit.rshift(tonumber(h), 11)))
        return tonumber(ffi.cast("uint32_t", h + ffi.cast("uint32_t", bit.lshift(tonumber(h), 15))))
    end
    for _, path in ipairs(vim.fn.glob("stream/*/*.zdr", true, true)) do
        local name = path:match("([%w_]+)%.zdr$")
        by_hash[joaat(name)] = name
    end
    for _, path in ipairs(vim.fn.glob("stream/*/*.ztyp", true, true)) do
        local file = assert(io.open(path, "rb"))
        local data = file:read("*a")
        file:close()
        local at = ffi.cast("const uint8_t *", data) + 16
        for k = 0, ffi.cast("const uint16_t *", at + 0x980)[0] - 1 do
            local record = at + 0x60 + k * 0xB8
            local sphere = ffi.cast("const float *", record + 0x40 + 24)
            local name = assert(by_hash[tonumber(ffi.cast("const uint32_t *", record + 0x74)[0])], path .. " lists a model that is not there")
            SPHERES[name] = { sphere[0], sphere[1], sphere[2], sphere[3] }
        end
    end
end
bit32 = { bxor = function(a, b) return bit.bxor(a, b) % 4294967296 end }
local function load_lib()
    local loaded = {}
    function require(name)
        local file = name:gsub("^@/", "")
        if loaded[file] == nil then loaded[file] = dofile(ROOT .. "lib/" .. file .. ".luau") end
        return loaded[file]
    end
end
load_lib()
local Gait, Climb = require("@/gait"), require("@/climb")
local UP, NORTH = { 0, 0, 1 }, { 0, 1, 0 }

-- What the game calls the bones, worked out apart from the mod. 21030, 45454 and 33646 are known from
-- other mods.
local BONE_TAGS = {
    SKEL_Pelvis = 56200, SKEL_Neck1 = 14284, SKEL_Head = 21030, FB_L_Eyeball = 6354, FB_R_Eyeball = 7890,
    SKEL_L_UpperArm = 37873, SKEL_L_Forearm = 53675, SKEL_L_Hand = 34606, SKEL_L_Finger11 = 41324, SKEL_L_Finger41 = 41340,
    SKEL_L_Thigh = 65478, SKEL_L_Calf = 55120, SKEL_L_Foot = 45454, SKEL_L_Toe0 = 53081,
    SKEL_R_UpperArm = 46065, SKEL_R_Forearm = 54187, SKEL_R_Hand = 22798, SKEL_R_Finger11 = 16748, SKEL_R_Finger41 = 16764,
    SKEL_R_Thigh = 6884, SKEL_R_Calf = 43312, SKEL_R_Foot = 33646, SKEL_R_Toe0 = 41273,
}

-- Where the bones of a walking human are: bone number -> { right, forward, up } from the origin.
local function human(t, walks, bend)
    local swing = walks and math.sin(t * 9) or 0
    local b = { SKEL_Pelvis = { 0, 0, -0.03 }, SKEL_Neck1 = { 0, 0.02 + (bend or 0) * 0.3, 0.50 - (bend or 0) * 0.1 } }
    local neck = b.SKEL_Neck1
    b.SKEL_Head = { 0, neck[2] + 0.02, neck[3] + 0.12 }
    for _, side in ipairs({ { "L", -1 }, { "R", 1 } }) do
        local s, x = side[1], side[2]
        local function limb(from, a, long, out)
            return { from[1] + x * long * out, from[2] + math.sin(a) * long, from[3] - math.cos(a) * long }
        end
        local arm, leg = -x * swing * 0.6, x * swing * 0.6
        local shoulder = { x * 0.18, neck[2] - 0.01, neck[3] - 0.05 }
        local elbow = limb(shoulder, arm - 0.1, 0.28, 0.25)
        local wrist = limb(elbow, arm + 0.4, 0.26, 0.1)
        local hip = { x * 0.09, 0, -0.08 }
        local knee = limb(hip, leg + 0.1, 0.42, 0.05)
        local ankle = limb(knee, leg - 0.1 - (walks and 0.4 or 0), 0.41, 0)
        for name, at in pairs({ UpperArm = shoulder, Forearm = elbow, Hand = wrist, Thigh = hip, Calf = knee, Foot = ankle,
            Finger11 = { wrist[1], wrist[2] + 0.07, wrist[3] - 0.08 }, Finger41 = { wrist[1], wrist[2] + 0.01, wrist[3] - 0.09 },
            Toe0 = { ankle[1] + x * 0.02, ankle[2] + 0.13, ankle[3] - 0.06 } }) do
            b["SKEL_" .. s .. "_" .. name] = at
        end
    end
    local tagged = {}
    for name, at in pairs(b) do tagged[BONE_TAGS[name] or error("no number for " .. name)] = at end
    return tagged
end

-- A world of solid boxes { x1, y1, z1, x2, y2, z2 }. Returns ray(a, b) -> point, normal.
local function world(boxes)
    return function(a, b)
        local best, bp, bn = 2, nil, nil
        for _, box in ipairs(boxes) do
            local t0, t1, axis = -math.huge, math.huge, nil
            for i = 1, 3 do
                local d = b[i] - a[i]
                if math.abs(d) < 1e-12 then
                    if a[i] < box[i] or a[i] > box[i + 3] then t0, t1 = 1, 0 end
                else
                    local near_t, far_t = (box[i] - a[i]) / d, (box[i + 3] - a[i]) / d
                    if near_t > far_t then near_t, far_t = far_t, near_t end
                    if near_t > t0 then t0, axis = near_t, i end
                    t1 = math.min(t1, far_t)
                end
            end
            if axis and t0 <= t1 and t0 >= 0 and t0 <= 1 and t0 < best then
                best = t0
                bp = Gait.add(a, Gait.sub(b, a), t0)
                bn = { 0, 0, 0 }
                bn[axis] = b[axis] > a[axis] and -1 or 1
            end
        end
        return bp, bn
    end
end

local GROUND = { -500, -500, -10, 500, 500, 0 }
local HOUSE = { -10, 10, 0, 10, 30, 12 } -- its south wall is at y = 10, its roof at z = 12

-- A fresh game with the mod loaded. The player walks like a simple character: no steps, no walls.
local function start(opts)
    opts = opts or {}
    local cast = world(opts.boxes or { GROUND })
    local all = {} -- opts.cars: boxes only rays that look for vehicles hit
    for _, list in ipairs({ opts.boxes or { GROUND }, opts.cars or {} }) do
        for _, box in ipairs(list) do table.insert(all, box) end
    end
    local cast_cars = world(all)
    local g = {
        sky = {}, pos = opts.pos or { 0, 0, 1 }, vel = { 0, 0, 0 }, heading = 0, pitch = 0, yaw = 0, air = false, foot = true,
        ped = "ped-1", keys = {}, held = {}, visible = {}, invincible = {}, frozen = false, solid = true,
        handled = {}, -- how often somebody was put somewhere or turned
        stopped = {}, -- control -> when it was last kept from the game
        calls = {}, log = {}, lines = 0, events = {}, texts = {}, memory = {},
        objects = {}, coming = {}, made = 0, loaded = {}, -- opts.models: the game has the 3D models
        sounds = {}, playing = {}, stored = opts.stored, time = 0,
        others = opts.others or {}, -- handle -> { pos, vel, hp, car, limp, pace, riding }
    }
    -- The handle of the player or somebody else; anything else is a mistake of the mod.
    local function who(e)
        if e == g.ped or e == "ped-1" then return g end
        return g.others[e] or error("a command for an unknown entity " .. tostring(e))
    end
    local function list(cars)
        return function(me, out)
            check(me == g.ped)
            local head, body, n = { [16] = 16 }, {}, 0
            for e, o in pairs(g.others) do
                if (o.car == true) == cars then body["s" .. n * 16] = e n = n + 1 end
            end
            head[8] = n
            local at = cars and 5000 or 9000
            g.memory[at], g.memory[at + 40] = head, body
            out[0], out[4] = at, 0
        end
    end
    local function object(e) return g.objects[e] end
    local function known(model)
        if opts.lacks and model:sub(1, #opts.lacks) == opts.lacks then return false end
        return opts.models == true or opts.models == "slow" and model ~= "gs_abdomen_2"
    end
    local rays = {}
    local natives = {
        -- opts.bones: "fine", "stiff" (they stand still while the player is hidden), "none", "heap" (all in one place).
        ["PED::GET_PED_BONE_COORDS"] = function(e, tag, x, y, z)
            local o = g.others[e]
            if o and opts.bones and opts.bones ~= "none" then
                -- Somebody else stands still; only the head and the eyes are known.
                local p = tag == 21030 and { -z, 0.04 + y, 0.62 + x } or not opts.eyeless and (tag == 6354 and { -0.032, 0.11, 0.675 } or tag == 7890 and { 0.032, 0.11, 0.675 })
                if not p then return o.pos[1], o.pos[2], o.pos[3] end
                -- As the game turns things: first about y, then x, then z.
                local r = o.rot or { 0, 0, 0 }
                local x1, z1 = p[1] * math.cos(r[2]) + p[3] * math.sin(r[2]), p[3] * math.cos(r[2]) - p[1] * math.sin(r[2])
                local y2, z2 = p[2] * math.cos(r[1]) - z1 * math.sin(r[1]), p[2] * math.sin(r[1]) + z1 * math.cos(r[1])
                return o.pos[1] + x1 * math.cos(r[3]) - y2 * math.sin(r[3]), o.pos[2] + x1 * math.sin(r[3]) + y2 * math.cos(r[3]), o.pos[3] + z2
            end
            if e ~= g.ped or opts.bones == nil then return nil end
            if opts.bones == "none" then return 0, 0, 0 end
            if opts.bones == "heap" then return g.pos[1], g.pos[2], g.pos[3] end
            if opts.bones ~= "stiff" or g.visible[g.ped] ~= false then g.stride, g.walks = g.time, Gait.len(g.vel) > 0.1 end
            -- The whole skeleton is worked out once for every pose.
            local pose = (g.stride or 0) * 2 + (g.walks and 1 or 0)
            if g.pose ~= pose then g.pose, g.skeleton = pose, human(g.stride or 0, g.walks, opts.bend) end
            local b = g.skeleton[tag]
            if b == nil or tag == opts.lost then return g.pos[1], g.pos[2], g.pos[3] end
            -- Every bone has axes of its own; only the head's are known.
            local p = tag == 21030 and { b[1] - z, b[2] + y, b[3] + x } or { b[1] + y, b[2] - x, b[3] + z }
            local c, s = math.cos(g.heading), math.sin(g.heading)
            return g.pos[1] + p[1] * c - p[2] * s, g.pos[2] + p[1] * s + p[2] * c, g.pos[3] + p[3]
        end,
        ["STREAMING::IS_MODEL_VALID"] = function(m) return opts.models ~= nil and not opts.shy end,
        ["STREAMING::REQUEST_MODEL"] = function(m) if known(m) then g.loaded[m] = true end end,
        ["STREAMING::HAS_MODEL_LOADED"] = function(m) return g.loaded[m] == true end,
        ["VISE::_CREATE_OBJECT"] = function(m, x, y, z)
            check(g.loaded[m], "asked for a model that is not loaded")
            if #g.coming >= (opts.slots or 32) then return 0 end
            -- opts.lacks_object: a pattern; these never come. opts.strays: a pattern; these appear 5 m away. opts.drops: so many get lost at first.
            if opts.drops and opts.drops > 0 then opts.drops = opts.drops - 1 return 1 end
            if opts.strays and m:find(opts.strays) then x, y, z = x + 3, y, z + 4 end
            if not opts.lacks_object or not m:find(opts.lacks_object) then table.insert(g.coming, { model = m, pos = { x, y, z }, wait = opts.delay or 2 }) end
            return 1
        end,
        -- Found when the sphere round its shape reaches into the one that is searched. The game's log of
        -- 2026-12-26 fits this: it found gs_abdomen_1 (its middle 1.7 m from its origin), not sw_sky (8 m).
        ["OBJECT::GET_CLOSEST_OBJECT_OF_TYPE"] = function(x, y, z, r, m)
            local best, near_by = "", math.huge
            for h, o in pairs(g.objects) do
                local s = SPHERES[m] or { 0, 0, 0, 0 }
                local d = Gait.len(Gait.sub(o.pos, { x, y, z }))
                if o.model == m and d < near_by and Gait.len(Gait.sub(Gait.add(o.pos, s), { x, y, z })) - s[4] <= r then best, near_by = h, d end
            end
            return best
        end,
        ["ENTITY::GET_ENTITY_MODEL"] = function(e) return object(e).model end,
        ["ENTITY::SET_ENTITY_ROTATION"] = function(e, x, y, z, order)
            check(order == 2 and x - x == 0 and y - y == 0 and z - z == 0, "bad rotation")
            local o = object(e) or who(e)
            o.rot = { x, y, z }
            if not object(e) then g.handled[e] = (g.handled[e] or 0) + 1 end
        end,
        ["OBJECT::DELETE_OBJECT"] = function(b)
            check(g.objects[b.text], "deleted something else")
            if not opts.sticky then g.objects[b.text] = nil end
        end,
        ["PED::DELETE_PED"] = function(b)
            check(g.others[b.text], "deleted somebody else")
            if not opts.clings then g.others[b.text] = nil end
        end,
        ["ENTITY::SET_ENTITY_AS_MISSION_ENTITY"] = function(e) if not object(e) then who(e).kept = true end end,
        ["PED::SET_PED_CAN_RAGDOLL"] = function(e, on) if not on then who(e).limp = false end end,
        ["PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS"] = function(e, on) who(e).calm = on end,
        ["TASK::CLEAR_PED_TASKS_IMMEDIATELY"] = function(e) check(e ~= g.ped) who(e).stands = true end,
        -- The weather: { from, to, share, held }. `g.sky` is what the test says it is.
        ["MISC::GET_PREV_WEATHER_TYPE_HASH_NAME"] = function() return g.sky[1] end,
        ["MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME"] = function() return g.sky[2] end,
        ["MISC::SET_CURR_WEATHER_STATE"] = function(from, to, share, held) g.sky = { from, to, share, held } end,
        ["MISC::CLEAR_OVERRIDE_WEATHER"] = function() g.sky.cleared = true end,
        ["MISC::CLEAR_WEATHER_TYPE_PERSIST"] = function() end,
        ["MISC::_SET_WEATHER_TYPE_FROZEN"] = function(held) g.sky[4] = held end,
        ["CLOCK::GET_CLOCK_HOURS"] = function() return 20 end,
        ["GRAPHICS::DRAW_LIGHT_WITH_RANGE"] = function(x, y, z, b, gr, r, range, power) -- blue first, as in the game
            for _, c in ipairs({ r, gr, b }) do check(c == math.floor(c) and c >= 0 and c <= 255, "bad colour") end
            check(range > 0 and power > 0 and x - x == 0)
            if g.lit_at ~= g.time then g.lit_at, g.lamps = g.time, {} end
            table.insert(g.lamps, { at = { x, y, z }, colour = { r, gr, b }, range = range, power = power })
        end,
        ["PAD::DISABLE_CONTROL_ACTION"] = function(_, h) g.blocked, g.stopped[h] = (g.blocked or 0) + 1, g.time end,
        ["PLAYER::PLAYER_PED_ID"] = function() return g.ped end,
        ["ENTITY::GET_ENTITY_COORDS"] = function(e) local p = (object(e) or who(e)).pos return p[1], p[2], p[3] end,
        ["ENTITY::DOES_ENTITY_EXIST"] = function(e) return e == g.ped or g.others[e] ~= nil or object(e) ~= nil end,
        ["PED::GET_PED_NEARBY_PEDS"] = list(false),
        ["PED::GET_PED_NEARBY_VEHICLES"] = list(true),
        ["PED::IS_PED_DEAD_OR_DYING"] = function(e) return who(e).hp == 0 end,
        ["PED::IS_PED_IN_ANY_VEHICLE"] = function(e) return who(e).riding == true end,
        ["PED::IS_PED_RAGDOLL"] = function(e) return who(e).limp == true end,
        ["PED::_REQUEST_RAGDOLL_FOR_PED"] = function(e, how) check(how[0] == 0x4349E22B) who(e).limp = true return true end,
        ["PED::GET_PED_MAX_HEALTH"] = function(e) return 200 end,
        ["ENTITY::GET_ENTITY_HEALTH"] = function(e) return who(e).hp end,
        ["ENTITY::SET_ENTITY_HEALTH"] = function(e, hp, by) check(by == g.ped and e ~= g.ped, "who hurt whom") who(e).hp = hp end,
        ["PED::SET_PED_MOVE_RATE_OVERRIDE"] = function(e, rate) who(e).pace = rate end,
        ["WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH"] = function() return 77 end,
        ["WEAPON::SET_CURRENT_PED_WEAPON"] = function(e, w) g.weapon = w end,
        ["ENTITY::SET_ENTITY_COORDS_NO_OFFSET"] = function(e, x, y, z, a, b, c)
            check(a == false and b == false and c == false, "a flag that clears the area")
            check(x - x == 0 and y - y == 0 and z - z == 0, "bad place")
            if object(e) then object(e).pos = { x, y, z } else who(e).pos = { x, y, z } g.handled[e] = (g.handled[e] or 0) + 1 end
        end,
        ["ENTITY::GET_ENTITY_HEADING"] = function(e) local o = who(e) return o == g and g.heading or o.heading or 0 end,
        -- What people are told to do; `g.run` lets them do it.
        ["TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY"] = function(e, to, x, y, z, pace, ms, radius)
            check(e ~= g.ped and (to == g.ped or object(to)) and (pace == 1 or pace == 2) and ms == -1 and radius > 0 and x - x == 0 and y - y == 0 and z == 0, "a bad way")
            local o = who(e)
            o.task, o.orders = { kind = "follow", to = object(to), x = x, y = y, speed = pace == 2 and 4 or 1.4, radius = radius }, (o.orders or 0) + 1
        end,
        ["TASK::TASK_GO_STRAIGHT_TO_COORD"] = function(e, ...)
            local v = {}
            for i, word in ipairs({ ... }) do
                local high, low = word:match("^0x(%x%x%x%x%x%x%x%x)(%x%x%x%x%x%x%x%x)$")
                v[i * 8 - 8], v[i * 8 - 4] = tonumber(low, 16), tonumber(high, 16)
            end
            local function f(at) local cell = ffi.new("union { float f; uint32_t u; }") cell.u = v[at] return cell.f end
            check(e ~= g.ped and select("#", ...) == 10 and (f(16) == 1 or f(16) == 2) and v[20] == 6000 and f(32) == 40000 and v[12] == 0 and v[72] == 0, "a bad straight way")
            local o = who(e)
            check(math.abs(f(8) - o.pos[3]) < 6, "to a place " .. f(8) .. " m high")
            o.task, o.orders, o.straight = { kind = "straight", x = f(0), y = f(4), speed = f(16) == 2 and 4 or 1.4, radius = 0.1, ends = g.time + 6 }, (o.orders or 0) + 1, true
        end,
        ["TASK::TASK_ACHIEVE_HEADING"] = function(e, h, ms)
            check(e ~= g.ped and h - h == 0 and ms == math.floor(ms) and ms > 0)
            local o = who(e)
            o.task, o.orders = { kind = "turn", h = h }, (o.orders or 0) + 1
        end,
        ["TASK::TASK_STAND_STILL"] = function(e, ms) check(e ~= g.ped and ms == -1) local o = who(e) o.task, o.orders = { kind = "stand" }, (o.orders or 0) + 1 end,
        ["TASK::TASK_WANDER_STANDARD"] = function(e) check(e ~= g.ped) who(e).task = { kind = "wander" } end,
        ["TASK::CLEAR_PED_TASKS"] = function(e) check(e ~= g.ped) who(e).task = nil end,
        ["PED::IS_PED_HUMAN"] = function(e) return who(e).animal ~= true end,
        ["ENTITY::IS_ENTITY_A_MISSION_ENTITY"] = function(e) return who(e).needed == true or who(e).kept == true end,
        ["ENTITY::SET_ENTITY_HEADING"] = function(_, h) g.heading = h end,
        ["ENTITY::GET_ENTITY_VELOCITY"] = function(e) local v = who(e).vel return v[1], v[2], v[3] end,
        ["ENTITY::SET_ENTITY_VELOCITY"] = function(e, x, y, z) who(e).vel = { x, y, z } end,
        ["ENTITY::SET_ENTITY_VISIBLE"] = function(p, v) g.visible[p] = v end,
        ["ENTITY::SET_ENTITY_INVINCIBLE"] = function(p, v) g.invincible[p] = v end,
        ["ENTITY::FREEZE_ENTITY_POSITION"] = function(e, v) if object(e) then object(e).frozen = v else who(e).frozen = v end end,
        ["ENTITY::SET_ENTITY_COLLISION"] = function(e, v) if object(e) then object(e).solid = v else who(e).solid = v end end,
        ["ENTITY::IS_ENTITY_ATTACHED"] = function() return g.carried == true end,
        ["ENTITY::IS_ENTITY_IN_AIR"] = function() return g.air end,
        ["PED::IS_PED_ON_FOOT"] = function() return g.foot end,
        ["SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE"] = function(ax, ay, az, bx, by, bz, what, me)
            check(me == g.ped, "the ray does not leave out the player")
            if opts.no_rays then return 0 end
            local p, n = (math.floor(what / 2) % 2 == 1 and cast_cars or cast)({ ax, ay, az }, { bx, by, bz })
            table.insert(rays, { p = p, n = n })
            return #rays
        end,
        ["SHAPETEST::GET_SHAPE_TEST_RESULT"] = function(id, hit, at, normal)
            local r = rays[id]
            hit[0] = r.p and 1 or 0
            for i = 1, 3 do
                at[i * 4 - 4] = r.p and r.p[i] or 0
                normal[i * 4 - 4] = r.p and r.n[i] or 0
            end
            return 2
        end,
        ["WATER::GET_WATER_HEIGHT"] = function(x, y, z, out)
            if opts.water == nil or y < opts.water[1] then return false end
            out[0] = opts.water[2]
            return true
        end,
        ["CAMERA::GET_GAMEPLAY_CAM_ROT"] = function() return g.pitch, 0, g.yaw end,
        ["CAMERA::GET_GAMEPLAY_CAM_FOV"] = function() return 50 end,
        ["CAMERA::GET_GAMEPLAY_CAM_COORD"] = function() return g.pos[1], g.pos[2] - 4, g.pos[3] + 1 end,
        ["CAMERA::CREATE_CAMERA_WITH_PARAMS"] = function() return opts.no_camera and 0 or 7 end,
        ["CAMERA::SET_CAM_COORD"] = function(_, x, y, z) g.cam = { x, y, z } end,
        ["CAMERA::RENDER_SCRIPT_CAMS"] = function(on) g.filmed = on end,
        ["GRAPHICS::GET_SCREEN_COORD_FROM_WORLD_COORD"] = function(x, _, z, ox, oy)
            ox[0], oy[0] = 0.5 + (x - g.pos[1]) / 20, 0.5 - (z - g.pos[3]) / 20
            return true
        end,
    }
    vise = {
        native = {
            available = function() return true end,
            handle_valid = function(h) return h ~= nil and h ~= "" end,
            call = function(name, sig, ...)
                g.calls[name] = (g.calls[name] or 0) + 1
                -- The number of values must match the signature, as VISE demands.
                local want = 0
                for token in sig:match("^(.-)%->"):gmatch("[^,]+") do want = want + (token == "v3" and 3 or 1) end
                if select("#", ...) ~= want then error(name .. ": wrong number of arguments") end
                if natives[name] then return natives[name](...) end
            end,
        },
        memory = { read = function(at) return g.memory[at] end },
        input = {
            just_pressed = function(k) local d = g.keys[k] g.keys[k] = nil return d == true end,
            is_down = function(k) return g.held[k] == true end,
        },
        events = { on = function(n, f) g.events[n] = f end },
        ui = {
            on_hud = function(f) g.hud = f end,
            viewport_size = function() return 1920, 1080 end,
            draw_line = function(...)
                check(select("#", ...) == 9, "draw_line arguments")
                for i = 1, 9 do local n = select(i, ...) check(n - n == 0, "draw_line got a bad number") end
                g.lines = g.lines + 1
            end,
            draw_rect = function(...)
                for i = 1, select("#", ...) do local n = select(i, ...) check(n - n == 0, "draw_rect got a bad number") end
                local x, y, w, h, r, gr, b, a = ...
                if w == 1920 and h == 1080 then check(x == 0 and y == 0 and r + gr + b == 0) g.dark = a end
            end, draw_text = function(_, _, text) g.texts[text] = true end,
        },
        audio = {
            listener = function(x, y, z, yaw) g.ear = { x, y, z, yaw } end,
            play_at = function(file, x, y, z, how)
                if opts.no_sound then error("no device") end
                check(how.volume > 0 and how.volume <= 4 and x - x == 0, "bad sound")
                local f = io.open("packages/giant_spider/" .. file:gsub("^@/", ""), "rb")
                -- The two voices are not in the repository (see README.md): they count as 5.4 s long.
                local size = 480000
                check(f or file:find("/hello.wav", 1, true) or file:find("/creep.wav", 1, true), "no file " .. file)
                if f then
                    size = f:seek("end")
                    f:close()
                end
                table.insert(g.sounds, file:match("([%a]+)[_%d]*%.wav$"))
                -- Every sound is as long as its file.
                g.playing[#g.sounds] = { name = g.sounds[#g.sounds], ends = g.time + (size - 44) / 88200, at = { x, y, z } }
                return #g.sounds
            end,
            move = function(id, x, y, z)
                local p = g.playing[id]
                if p == nil or p.ends < g.time then return false end
                p.at = { x, y, z }
                return true
            end,
            stop = function(id) g.playing[id] = nil end,
        },
        storage = {
            get = function(k) return g.stored and g.stored[k] end,
            set = function(k, v)
                g.stored = g.stored or {}
                g.stored[k] = v
                if type(v) == "table" then
                    g.stored[k] = {}
                    for a, b in pairs(v) do g.stored[k][a] = b end
                end
            end,
        },
        mm3_64 = function(name) return name end,
        on_tick = function(f) g.tick = f end,
        on_unload = function(f) g.unload = f end,
        log = function(m) table.insert(g.log, m) end,
        joaat = function(name) -- the same number for the same name, that is all
            local n = 7
            for k = 1, #name do n = (n * 31 + name:byte(k)) % 4294967296 end
            return n
        end,
    }
    load_lib()
    dofile(ROOT .. "main.luau")
    -- `each` runs every frame, before the mod. W walks the player north at 5 m/s, S south.
    function g.run(seconds, each)
        local fps = opts.fps or 60
        for _ = 1, math.max(1, math.floor(seconds * fps + 0.5)) do
            if each then each() end
            if opts.gravity and not g.frozen then
                -- Falls, and stops on whatever is below.
                local floor = cast(g.pos, { g.pos[1], g.pos[2], g.pos[3] - 1.02 })
                g.air = floor == nil or g.vel[3] > 0.5
                if g.air then
                    g.vel[3] = g.vel[3] - 9.8 / fps
                    g.pos = { g.pos[1] + g.vel[1] / fps, g.pos[2] + g.vel[2] / fps, g.pos[3] + g.vel[3] / fps }
                    local ground = cast({ g.pos[1], g.pos[2], g.pos[3] + 1 }, { g.pos[1], g.pos[2], g.pos[3] - 1 })
                    if ground then g.pos[3] = ground[3] + 1 end
                end
            end
            if not g.frozen and not g.air then
                -- opts.arrows: the game has walking on the arrow keys.
                local v = g.held[opts.arrows and "UP" or "W"] and 5 or g.held[opts.arrows and "DOWN" or "S"] and -5 or 0
                if (g.stopped[0xFDA83190] or -1) > g.time - 1.5 / fps then v = 0 end
                -- opts.runs: walks this fast whatever the mod asks for, as the real game does.
                if opts.runs then v = v / 5 * opts.runs end
                g.vel = { 0, v, 0 }
                g.pos[2] = g.pos[2] + v / fps
            end
            for _, o in pairs(g.others) do
                local t = o.task
                -- opts.no_things: the game does not let people follow to things.
                if t and (t.kind == "follow" and not (t.to and opts.no_things) or t.kind == "straight" and g.time < t.ends) and not (o.walled or o.limp or o.frozen) then
                    local a, p = t.to and t.to.rot[3] or g.heading, t.to and t.to.pos or g.pos
                    local c, s = math.cos(a), math.sin(a)
                    local x, y = p[1] + t.x * c - t.y * s - o.pos[1], p[2] + t.x * s + t.y * c - o.pos[2]
                    if t.kind == "straight" then x, y = t.x - o.pos[1], t.y - o.pos[2] end
                    local far = math.sqrt(x * x + y * y)
                    if far > t.radius then
                        o.pos[1], o.pos[2] = o.pos[1] + x / far * t.speed / fps, o.pos[2] + y / far * t.speed / fps
                        o.heading = math.atan2(-x, y)
                    end
                elseif t and t.kind == "turn" then
                    o.heading = t.h
                end
            end
            for i = #g.coming, 1, -1 do
                local c = g.coming[i]
                c.wait = c.wait - 1
                if c.wait <= 0 then
                    table.remove(g.coming, i)
                    g.made = g.made + 1
                    g.objects["object-" .. g.made] = { model = c.model, pos = c.pos }
                end
            end
            for _, o in pairs(g.objects) do
                if not o.frozen and (o.fallen or 0) < 0.55 then o.pos[3], o.fallen = o.pos[3] - 0.1, (o.fallen or 0) + 0.1 end -- falls a little until it is held
            end
            g.time = g.time + 1 / fps
            g.tick(1 / fps)
            g.dark = 0
            g.hud()
        end
    end
    function g.press(key) g.keys[key] = true g.run(1 / 60) end
    -- Chooses a form in the F3 menu: `form`, or the spider for a human and the other way round.
    function g.turn(form)
        local Forms = require("@/forms")
        g.press("F3")
        if form == nil then form = Forms.now == "spider" and "human" or "spider" end
        for _ = 1, #Forms.LIST do if Forms.LIST[Forms.row].id ~= form then g.press("DOWN") end end
        check(Forms.LIST[Forms.row].id == form, "no " .. form .. " in the menu")
        g.press(0x0D)
    end
    function g.heard(name)
        local n = 0
        for _, s in ipairs(g.sounds) do if s == name then n = n + 1 end end
        return n
    end
    function g.logged(text)
        for _, m in ipairs(g.log) do if m:find(text, 1, true) then return m end end
    end
    function g.free() return g.solid and not g.frozen end
    return g
end

-- The objects of the body itself, without the manhole that waits under the ground, the balloons, the money, the webs and the sewer.
local function worn(g)
    local list = {}
    for h, o in pairs(g.objects) do if not ({ mh_ = true, bl_ = true, sw_ = true, tn_ = true, mn_ = true, wb_ = true })[o.model:sub(1, 3)] then list[h] = o end end
    return list
end

local function size(map)
    local n = 0
    for _ in pairs(map) do n = n + 1 end
    return n
end

local function finish()
    print(string.format("%d tests, %d failed", count, failures))
    os.exit(failures == 0 and 0 or 1)
end

return {
    test = test, check = check, near = near, world = world, start = start, spheres = SPHERES, finish = finish, worn = worn, count = size,
    BONE_TAGS = BONE_TAGS, UP = UP, NORTH = NORTH, GROUND = GROUND, HOUSE = HOUSE,
}
