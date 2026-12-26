-- The game commands the mod uses, in one place. Call from vise.on_tick or on_unload only.

local Gait = require("@/gait")

local Game = {}

local SOLID = 1 + 16 + 64 -- what rays hit: the map and objects, not people or vehicles
local VEHICLES = 2
local DEEP = 0.7 -- water this far over the feet is swum in
local LIST_MOST = 64
local RAGDOLL = 0x4349E22B -- kind of ragdoll request: goes limp

Game.owner = nil -- the ped rays pass through: the player
Game.kept = {} -- those who are kept in the sewer (lair.luau): nobody else has to do with them

local warned = {}

-- Calls a native; nil when it fails. Each failing native is logged once.
function Game.call(name, sig, ...)
    local ok, a, b, c = pcall(vise.native.call, name, sig, ...)
    if ok then return a, b, c end
    if not warned[name] then
        warned[name] = true
        vise.log("giant_spider: " .. name .. " failed: " .. tostring(a))
    end
    return nil
end
local call = Game.call

function Game.player()
    local ped = call("PLAYER::PLAYER_PED_ID", "->h")
    if ped == nil or not vise.native.handle_valid(ped) then return nil end
    return ped
end

function Game.exists(e)
    return e ~= nil and vise.native.handle_valid(e) and call("ENTITY::DOES_ENTITY_EXIST", "h->b", e) == true
end

function Game.coords(e)
    local x, y, z = call("ENTITY::GET_ENTITY_COORDS", "h,b->v3", e, true)
    if x == nil then return nil end
    return { x, y, z }
end

function Game.velocity(e)
    local x, y, z = call("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", e, -1) -- -1: the root
    return { x or 0, y or 0, z or 0 }
end

function Game.set_velocity(e, v)
    call("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", e, v[1], v[2], v[3])
end

local hit_out, at_out = buffer.create(16), buffer.create(16)
local normal_out, entity_out = buffer.create(16), buffer.create(16)

-- First solid thing between two points: where, and its normal, facing back along the ray.
local function ray(a, b, what)
    local id = call("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32",
        a[1], a[2], a[3], b[1], b[2], b[3], what, Game.owner, 4)
    if id == nil or id == 0 then return nil end
    buffer.fill(hit_out, 0, 0)
    local state = call("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32",
        id, hit_out, at_out, normal_out, entity_out, true)
    if state ~= 2 or buffer.readi32(hit_out, 0) == 0 then return nil end
    local p = { buffer.readf32(at_out, 0), buffer.readf32(at_out, 4), buffer.readf32(at_out, 8) }
    local n = { buffer.readf32(normal_out, 0), buffer.readf32(normal_out, 4), buffer.readf32(normal_out, 8) }
    local size = Gait.len(n)
    -- Also false for NaN.
    if not (size > 0.9 and size < 1.1 and Gait.len(Gait.sub(p, a)) <= Gait.len(Gait.sub(b, a)) + 0.5) then return nil end
    if Gait.dot(n, Gait.sub(b, a)) > 0 then n = { -n[1], -n[2], -n[3] } end
    return p, Gait.norm(n)
end

function Game.ray(a, b) return ray(a, b, SOLID) end
function Game.ray_cars(a, b) return ray(a, b, SOLID + VEHICLES) end

local water_out = buffer.create(16)

-- Whether the place `p` is under water. The surface is looked for from `up` metres over it.
function Game.water(p, up)
    if call("WATER::GET_WATER_HEIGHT", "v3,buf->b", p[1], p[2], p[3] + up, water_out) ~= true then return false end
    return buffer.readf32(water_out, 0) > p[3]
end

-- Whether somebody standing at `feet` would have to swim.
function Game.deep(feet) return Game.water({ feet[1], feet[2], feet[3] + DEEP }, 3 - DEEP) end

-- The game answers with the place of a list in its memory: the count at 8, the size of an
-- entry at 16, the entries (handles) from 40 on.
local function read_list(out)
    local at = buffer.readu32(out, 0) + buffer.readu32(out, 4) * 4294967296
    if at == 0 then return {} end
    local head = vise.memory.read(at, 40)
    if not head or buffer.readu32(head, 16) ~= 16 then return {} end
    local n = math.min(buffer.readu32(head, 8), LIST_MOST)
    local body = n > 0 and vise.memory.read(at + 40, n * 16)
    local list = {}
    if body then
        for i = 0, n - 1 do
            local e = buffer.readstring(body, i * 16, 16)
            if vise.native.handle_valid(e) then table.insert(list, e) end
        end
    end
    return list
end

local list_out = buffer.create(64)

local function nearby(name, sig, ...)
    buffer.fill(list_out, 0, 0)
    call(name, sig, Game.owner, list_out, ...)
    local ok, list = pcall(read_list, list_out)
    return ok and list or {}
end

function Game.vehicles() return nearby("PED::GET_PED_NEARBY_VEHICLES", "h,buf->") end

function Game.peds()
    local list = {}
    for _, e in ipairs(nearby("PED::GET_PED_NEARBY_PEDS", "h,buf,i32->", -1)) do
        if e ~= Game.owner and not Game.kept[e] then table.insert(list, e) end
    end
    return list
end

function Game.dead(ped) return call("PED::IS_PED_DEAD_OR_DYING", "h,b->b", ped, true) == true end

function Game.riding(ped) return call("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) == true end

function Game.limp(ped) return call("PED::IS_PED_RAGDOLL", "h->b", ped) == true end

local request = buffer.create(256)
function Game.go_limp(ped)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
    buffer.fill(request, 0, 0)
    buffer.writeu32(request, 0, RAGDOLL)
    buffer.writei32(request, 4, 1500) -- shortest and longest time, ms
    buffer.writei32(request, 8, 20000)
    call("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", ped, request)
end

-- Takes `share` (0..1) of the full health; the player is the one to blame.
function Game.hurt(ped, share)
    local full = call("PED::GET_PED_MAX_HEALTH", "h->i32", ped) or 0
    local now = call("ENTITY::GET_ENTITY_HEALTH", "h->i32", ped) or 0
    if full <= 0 or now <= 0 then return end
    local left = math.floor(now - full * share)
    if left < full * 0.08 then left = 0 end
    call("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", ped, left, Game.owner, false, false)
end

function Game.pace(ped, rate) call("PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, rate) end

-- Puts the player's weapon away, so that the bite does not fire it.
function Game.empty_hands(ped)
    local fists = call("WEAPON::_GET_DEFAULT_UNARMED_WEAPON_HASH", "h->u32", ped)
    if fists == nil or fists == 0 then return end
    call("WEAPON::SET_CURRENT_PED_WEAPON", "h,u32,b,i32,b,b,i32->", ped, fists, true, 0, false, false, 0)
end

return Game
