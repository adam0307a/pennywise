-- The room at the bottom of every manhole: those who were pulled in stand there alive in a ring,
-- staring up at three lights that go round each other, and he walks among them. Three of its gates lead
-- on, through tunnels to other rooms (tunnels.luau). Call from vise.on_tick
-- or on_unload only; Lair.black may be read anywhere.
--
-- The room is made of objects far under the road (model/sewer.py). They stop nobody, so its walls,
-- its floor and the way of the camera are worked out here. The player stays on the road, held and
-- unseen (lurk.luau); only the costume and the camera are down there.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local Settings = require("@/settings")
local Sound = require("@/sound")
local Tunnels = require("@/tunnels")
local call = Game.call
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Lair = {}

local UP = { 0, 0, 1 }
local PED_ORIGIN = 1.0 -- a human's origin above the soles, metres
local ROT_ORDER = 2
local DEEP, HIGH = 40, 180 -- metres under the road; or over it, where there is water below
-- The room as model/sewer.py has it: height of the wall, and of the dome over it.
local WALL, RISE = 3.2, 3.0
local LIGHTS = { 0, 0, 3.7 } -- the middle between the three lights: he sees them over his hat
local ORBIT, BREATH = 0.7, 0.14 -- metres: how far from it they are, and how much nearer and farther they come
local SPIN, TILT, FLOW = 2.1, 0.45, 0.05 -- radians a second; how slanting their way is, radians; the water
local CANDLES = { { -4.55, 4.35, 0.4 }, { 4.65, 4.2, 2.2 }, { -5.0, -3.8, 1.1 }, { 4.35, -4.5, 3.0 } } -- x, y, how it is turned
-- Where they stand: in a ring, the first ones at the far side, so that he sees their faces as he comes
-- in. As many as there is room for.
local PLACES, RING = {}, 2.7
for _, k in ipairs({ 0.5, -0.5, 1.5, -1.5, 2.5, -2.5, 3.5, -3.5 }) do
    table.insert(PLACES, { RING * math.sin(k * math.pi / 4), RING * math.cos(k * math.pi / 4) })
end
local START = { 0, -4.1 }
local STRAYED = 0.2 -- metres: whoever is further from their place is put back
local WALK, FAST = 1.9, 4.4 -- metres a second
local EDGE, BODY = Tunnels.EDGE, 0.55 -- metres: how near the wall he goes, and how near somebody
local LAMPS_MOST = 20 -- so many lamps at once
local EYES_UP, EYES_OUT = 0.055, 0.07 -- where the eyes are, from the head bone
local EYES_AHEAD = 0.002 -- the bright ball before the real one: its edge stays under the lids
local EYE_TAGS = { 6354, 7890 } -- the eyeballs, as another mod found
local HEAD_TAG = 21030
local CAMERA_FAR, CAMERA_HIGH, CAMERA_NEAREST, CAMERA_FOV = 3.3, 1.75, 0.55, 58
local DIM, DARK, CLEAR = 0.4, 0.25, 0.7 -- seconds: the picture goes black, stays, comes back
-- The fog of the game's weather fills the rooms too, and far thicker than it is on the road: one evening
-- (seen in the game, v0.14.0) nothing was left of any light after ten metres. So it is fine weather
-- while he is down there.
local FINE = "extrasunny"
local WEATHERS = { "sun", "sunny", "clear", "extrasunny", "clouds", "cloudy", "overcast", "drizzle", "rain", "hail", "thunder",
    "thunderstorm", "hurricane", "wind", "fog", "foggy", "misty", "smog", "snow" } -- for the log

local SPREAD = 11 -- metres between two of the same part while they are made: more than the biggest one's size
local plan = Tunnels.plan()
local piece, OF = plan.piece, plan.of -- OF: piece numbers by name
for _ = 1, #PLACES do piece("sw_eyes") end
piece("sw_sky", 0)
for _, c in ipairs(CANDLES) do piece("sw_flames", c[3], c[1], c[2]) end
for _ = 1, 3 do piece("sw_orb") end
piece("sw_water")
for k = 0, 7 do
    local kind = k == 4 and "sw_mouth" or (k == 0 or k == 2 or k == 6) and "sw_bars" or "sw_wall"
    for file = 1, 2 do piece(kind .. "_" .. file, k * math.pi / 4) end
end
piece("sw_shaft", 0)
for k = 0, 7 do piece("sw_floor", k * math.pi / 4) end
for _, c in ipairs(CANDLES) do piece("sw_candles", c[3], c[1], c[2]) end
for k = 0, 7 do piece("sw_dome", k * math.pi / 4) end
-- Last what the room can best do without.
for k = 0, 7 do piece("sw_pillar", (k + 0.5) * math.pi / 4) end
for k = 0, 7 do piece("sw_arch", (k + 0.5) * math.pi / 4) end

local Set = Parts.new("sewer", "Sewer model, build 5", "sewer", plan.pieces, SPREAD)

local kept = {} -- who is down there: { e, place, phase }, the longest first; in the room also { at, f, tries, again }
local gone = {} -- { e, tries }: to be deleted
-- While he is on the way or down there: { phase, t, base, x, y (the room's own directions), pos, vel,
-- z, f, stride, swing, side, far, drip, age, watch, weather (what it was), open (the gates), room (the name of the one he is in) }.
local s = nil
local camera, camera_failed = nil, false
Lair.black = 0 -- how dark the picture is, 0 to 1

function Lair.active() return s ~= nil end
-- Whether he is seen down there, not on the road.
function Lair.inside() return s ~= nil and s.inside == true end
function Lair.count() return #kept end
-- Where the picture is taken from; nil when he is not there.
function Lair.ear() return s and s.eye end

function Lair.want(at)
    Set.want(at)
    -- The tunnels come after the room: they use some of the same models, and it must not wait for them.
    if Set.stage() == "ready" then Tunnels.want(at) end
end

-- When the models failed, choosing a costume again tries them again.
function Lair.retry()
    if Set.stage() == "failed" then Set.retry(true) end
    Tunnels.retry()
end

-- A place in the room, and a direction, in the world.
local function way(x, y, z) return add(add({ 0, 0, z or 0 }, s.x, x), s.y, y) end
local function spot(x, y, z) return add(s.base, way(x, y, z)) end

local function place(e, at)
    -- The flags stay false: one of them clears people and vehicles out of the way.
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, at[1], at[2], at[3], false, false, false, 0)
end

local function delete(e, tries)
    Game.kept[e] = nil
    if not Game.exists(e) then return end
    call("PED::DELETE_PED", "buf->", buffer.fromstring(e))
    if not Game.exists(e) then return end
    -- Would not go: out of sight at least, and asked again.
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", e, false)
    if tries < 5 then table.insert(gone, { e = e, tries = tries + 1 }) end
end

-- Somebody alive who has just gone down the hole at `at`. Whoever has been there longest makes room.
function Lair.keep(e, at)
    if #kept >= #PLACES then delete(table.remove(kept, 1).e, 1) end
    local taken = {}
    for _, k in ipairs(kept) do taken[k.place] = true end
    local free = 1
    while taken[free] do free = free + 1 end
    table.insert(kept, { e = e, place = free, phase = math.random() * 6.28 })
    Game.kept[e] = true
    -- As the game's own missions do, or it would clear them away.
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", e, true, true)
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", e, true)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", e, false, false, false)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, true)
    -- On their feet, and minding nothing.
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", e, false)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", e, true)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", e, true, true)
    call("TASK::TASK_STAND_STILL", "h,i32->", e, -1) -- or they try to walk on; -1: for good
    call("PED::SET_PED_KEEP_TASK", "h,b->", e, true)
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", e, false)
    place(e, add(at, UP, -DEEP))
end

local function drop_camera()
    if camera == nil then return end
    call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, false, 0, true, false, 0)
    call("CAMERA::SET_CAM_ACTIVE", "i32,b->", camera, false)
    call("CAMERA::DESTROY_CAM", "i32,b->", camera, false)
    camera = nil
end

local function show_kept(on)
    for _, k in ipairs(kept) do
        if Game.exists(k.e) then call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", k.e, on) end
    end
end

-- Puts somebody at their place, upright, with the face to the lights. Once, not every frame: the game
-- moves and straightens them itself, and the two together made them shake (seen in the game, v0.9.2).
local function settle(k)
    local x, y = PLACES[k.place][1], PLACES[k.place][2]
    local a = math.atan2(LIGHTS[1] - x, LIGHTS[2] - y) + 0.07 * math.sin(k.phase)
    k.f, k.at = way(math.sin(a), math.cos(a)), spot(x, y, 0.01 + PED_ORIGIN)
    place(k.e, k.at)
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", k.e, 0, 0, math.atan2(-k.f[1], k.f[2]), ROT_ORDER, true)
end

-- The gates to the tunnels: open as soon as those are there, barred without them.
local function gates(open)
    s.open = open
    if open then Tunnels.open(spot, way) else Tunnels.close() end
    for file = 1, 2 do
        for _, number in ipairs(OF["sw_bars_" .. file]) do Set.show_piece(number, not open) end
    end
end

local function weather_name(hash)
    for _, name in ipairs(WEATHERS) do if vise.joaat(name) == hash then return name end end
    return tostring(hash)
end

local function set_weather(from, to, hold) call("MISC::SET_CURR_WEATHER_STATE", "u32,u32,f32,b->", from, to, 0, hold) end

-- Fine weather, and the one that was there again. Both while the picture is black.
local function clear_air()
    local from, to = call("MISC::GET_PREV_WEATHER_TYPE_HASH_NAME", "->u32"), call("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32")
    s.weather = { from or 0, to or 0 }
    vise.log(string.format("giant_spider: weather over the sewer: %s to %s, %s o'clock", weather_name(from), weather_name(to), tostring(call("CLOCK::GET_CLOCK_HOURS", "->i32"))))
    set_weather(vise.joaat(FINE), vise.joaat(FINE), true)
end

local function give_weather_back()
    local w = s.weather
    if w == nil then return end
    s.weather = nil
    if w[1] ~= 0 and w[2] ~= 0 then set_weather(w[1], w[2], false) end
    call("MISC::CLEAR_OVERRIDE_WEATHER", "->")
    call("MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
    call("MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
end

-- Puts the room there, turned so that he comes in with the lights before him.
local function arrive()
    plan.put(Set, spot, way)
    for _, number in ipairs(OF.sw_eyes) do Set.place(number, spot(0, 0, -0.3), s.x, s.y, UP) end
    Set.show(true)
    for _, k in ipairs(kept) do
        k.tries, k.again = 0, 0
        settle(k)
    end
    show_kept(true)
    clear_air()
    s.inside = true
    if not Sound.speaking() then Sound.speak("creep", spot(LIGHTS[1], LIGHTS[2], LIGHTS[3]), 0.8) end
    vise.log(string.format("giant_spider: in the sewer with %d others, %s", #kept, s.above and "over the road, because there is water under it" or "under the road"))
end

-- Back to the road at once, without the fading.
local function dismiss()
    drop_camera()
    give_weather_back()
    Set.show(false)
    show_kept(false)
    Tunnels.close()
    s.inside, s.open, s.eye = false, false, nil
end

-- Goes down from the manhole at `at`. `yaw`: the camera's. Returns why it cannot be.
function Lair.enter(at, yaw)
    if Set.stage() == "failed" then return "The sewer could not be loaded" end
    if Set.stage() ~= "ready" then return "The sewer is still loading" end
    local x, y = { math.cos(yaw), math.sin(yaw), 0 }, { -math.sin(yaw), math.cos(yaw), 0 }
    local above = Game.water(add(at, UP, -DEEP), DEEP + 3)
    for _, c in ipairs(Tunnels.CENTRES) do above = above or Game.water(add(add(add(at, x, c[1]), y, c[2]), UP, -DEEP), DEEP + 3) end
    s = { phase = "dim", t = 0, above = above, base = add(at, UP, above and HIGH or -DEEP),
        x = x, y = y,
        pos = { START[1], START[2] }, vel = { 0, 0 }, z = 0, f = { 0, 1 }, stride = 0, swing = 0, side = 0, far = CAMERA_FAR, drip = 1, age = 0, watch = 0 }
    return nil
end

function Lair.leave()
    if s and s.phase == "here" then s.phase, s.t = "back", 0 end
end

-- When the player is taken away, or changes: nothing of it may stay.
function Lair.stop()
    if s == nil then return end
    if s.inside then dismiss() end
    s, Lair.black = nil, 0
    vise.log("giant_spider: out of the sewer")
end

-- When no costume is worn any more. Those who are kept stay kept.
function Lair.remove()
    Lair.stop()
    Set.remove()
    Tunnels.remove()
end

function Lair.free_all()
    for _, k in ipairs(kept) do delete(k.e, 1) end
    kept = {}
end

function Lair.unload()
    Lair.stop()
    Lair.free_all()
    Set.unload()
    Tunnels.unload()
end

-- Every frame.
function Lair.tick(dt)
    Set.tick(dt)
    Tunnels.tick(dt)
    local again = gone
    gone = {}
    for _, g in ipairs(again) do delete(g.e, g.tries) end
    for i = #kept, 1, -1 do
        if not Game.exists(kept[i].e) then
            Game.kept[kept[i].e] = nil
            table.remove(kept, i)
        end
    end
end

-- Whether the camera may be at that place.
local function clear(x, y, z)
    if s.open and x * x + y * y > 36 and Tunnels.clear(x, y, z) then return true end
    if z < 0.25 or z > WALL + RISE - 0.35 then return false end
    if x * x + y * y + (z - LIGHTS[3]) ^ 2 < 1.5 then return false end -- not among the lights
    return math.sqrt(x * x + y * y) < Tunnels.dome(z + 0.25) - 0.5
end

local function push_out(x, y, far)
    local dx, dy = s.pos[1] - x, s.pos[2] - y
    local d = math.sqrt(dx * dx + dy * dy)
    if d >= far then return end
    if d < 0.01 then dx, dy, d = 0, -1, 1 end
    s.pos[1], s.pos[2] = x + dx / d * far, y + dy / d * far
end

-- One step of his. `dir`: where the keys ask to go, in the world, or nil.
local function walk(dir, sprint, dt)
    local pace = sprint and FAST or WALK
    local go = dir and { dot(dir, s.x) * pace, dot(dir, s.y) * pace } or { 0, 0 }
    local share = 1 - math.exp(-9 * dt)
    local from = { s.pos[1], s.pos[2] }
    for i = 1, 2 do
        s.vel[i] = s.vel[i] + (go[i] - s.vel[i]) * share
        s.pos[i] = s.pos[i] + s.vel[i] * dt
    end
    for _, k in ipairs(kept) do push_out(PLACES[k.place][1], PLACES[k.place][2], BODY) end
    for _, c in ipairs(CANDLES) do push_out(c[1], c[2], BODY) end
    if s.open then for _, b in ipairs(Tunnels.BLOCKS) do push_out(b[1], b[2], b[3]) end end
    local x, y = s.pos[1], s.pos[2]
    local r = math.sqrt(x * x + y * y)
    if r > EDGE then
        -- To the nearest place where he can be: along the wall of the room, or on into a tunnel.
        s.pos[1], s.pos[2] = x * EDGE / r, y * EDGE / r
        if s.open then
            local nx, ny, far = Tunnels.nearest(x, y)
            if far < r - EDGE then s.pos[1], s.pos[2] = nx, ny end
        end
    end

    -- Down into the water and up again.
    local ground, wet = Tunnels.ring(r)
    if r > EDGE + 0.5 then ground, wet = Tunnels.ground(s.pos[1], s.pos[2]) end
    s.z = s.z + (ground - s.z) * (1 - math.exp(-12 * dt))

    -- What he really moved, not what he wanted, moves the legs.
    local dx, dy = s.pos[1] - from[1], s.pos[2] - from[2]
    local speed = math.sqrt(dx * dx + dy * dy) / dt
    if speed > 0.25 then
        local k = 1 - math.exp(-9 * dt)
        local fx, fy = dx / dt / speed, dy / dt / speed
        if fx * s.f[1] + fy * s.f[2] < -0.95 then fx, fy = fx - fy, fy + fx end -- not through himself
        fx, fy = s.f[1] + (fx - s.f[1]) * k, s.f[2] + (fy - s.f[2]) * k
        local l = math.max(1e-3, math.sqrt(fx * fx + fy * fy))
        s.f = { fx / l, fy / l }
    end
    local stride = 1.1 + 0.36 * speed -- metres for two steps
    s.stride = s.stride + speed / stride * 2 * math.pi * dt
    s.swing = s.swing + ((speed > 0.25 and math.atan(stride / 4 / 0.95) or 0) - s.swing) * (1 - math.exp(-8 * dt))
    local side = math.floor(s.stride / math.pi)
    if side ~= s.side then
        s.side = side
        Sound.play(wet > 0.5 and "wade" or "pace", spot(s.pos[1], s.pos[2], s.z), sprint and 0.9 or 0.6)
    end
end

-- Behind him, where the player looks from, but inside the room.
local function film(pitch, yaw, dir, dt)
    local x, y, z = s.pos[1], s.pos[2], s.z + CAMERA_HIGH
    local back = { -dot(dir, s.x), -dot(dir, s.y), -dir[3] }
    local room = 0
    while room < CAMERA_FAR and clear(x + back[1] * (room + 0.1), y + back[2] * (room + 0.1), z + back[3] * (room + 0.1)) do room = room + 0.1 end
    s.far = math.max(CAMERA_NEAREST, math.min(room, s.far + 4 * dt))
    local at = spot(x + back[1] * s.far, y + back[2] * s.far, z + back[3] * s.far)
    if camera == nil and not camera_failed then
        local made = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
            vise.joaat("DEFAULT_SCRIPTED_CAMERA"), at[1], at[2], at[3], pitch, 0, yaw, CAMERA_FOV, true, ROT_ORDER)
        if made ~= nil and made ~= 0 then
            camera = made
            call("CAMERA::SET_CAM_ACTIVE", "i32,b->", camera, true)
            call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
        else
            camera_failed = true
            vise.log("giant_spider: no camera for the sewer")
        end
    end
    if camera == nil then return false end
    call("CAMERA::SET_CAM_COORD", "i32,v3,b->", camera, at[1], at[2], at[3], false)
    call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", camera, pitch, 0, yaw, ROT_ORDER, false)
    call("CAMERA::SET_CAM_FOV", "i32,f32->", camera, CAMERA_FOV)
    s.eye = at
    return true
end

-- The game wants blue first: with red first the orange lamps shone blue (measured in a picture of it).
-- Its light fades with the square of the way: a wall 6 m off needs some hundreds.
local function light(x, y, z, colour, range, power)
    local p = spot(x, y, z)
    call("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", p[1], p[2], p[3], colour[3], colour[2], colour[1], range,
        power * Settings.values.sewer_lamps / 100)
end

-- The three lights chase each other on a slanting ring that itself turns slowly.
local function orbs()
    local turn, tilt = s.age * 0.37, TILT + 0.15 * math.sin(s.age * 0.5)
    local up = { math.sin(tilt) * math.sin(turn), math.sin(tilt) * math.cos(turn), math.cos(tilt) }
    local a = norm(cross({ 0, 1, 0 }, up))
    local b = cross(up, a)
    local list = {}
    for i, number in ipairs(OF.sw_orb) do
        local at = s.age * SPIN + 0.5 * math.sin(s.age * 0.8) + (i - 1) * 2 * math.pi / 3
        local far = ORBIT + BREATH * math.sin(s.age * 1.3 + i * 2.1)
        local out = add(add({ 0, 0, 0 }, a, math.cos(at)), b, math.sin(at))
        local ahead = cross(up, out)
        local p = add(LIGHTS, out, far)
        Set.place(number, spot(p[1], p[2], p[3]), way(out[1], out[2], out[3]), way(ahead[1], ahead[2], ahead[3]), way(up[1], up[2], up[3]))
        list[i] = p
    end
    return list
end

-- No lamp lasts longer than a frame. `three`: where the three lights are; what they throw on the walls
-- and faces goes round with them.
local GREEN, WARM, DAY, ORANGE = { 60, 200, 110 }, { 255, 185, 120 }, { 150, 185, 205 }, { 255, 185, 125 }
local OWN_LAMPS = 3 + 1 + 4 + #CANDLES
local function own_lights(three, share)
    for i, p in ipairs(three) do light(p[1], p[2], p[3], ORANGE, 16, share * (190 + 45 * math.sin(s.age * 2.3 + i * 2))) end
    light(0, 0, WALL + RISE - 0.8, DAY, 15, share * 260)
    for k = 0, 3 do
        local a = k * math.pi / 2 + math.pi / 4
        light(5.1 * math.sin(a), 5.1 * math.cos(a), 0.35, GREEN, 6, share * 9)
    end
    for i, c in ipairs(CANDLES) do
        light(c[1], c[2], 0.95, WARM, 9, share * (26 + 5 * math.sin(s.age * 11 + i * 2) * math.sin(s.age * 7.3 + i)))
    end
end

local function lights(three)
    -- The room's own go out when he is far off in the tunnels.
    local far = math.sqrt(s.pos[1] ^ 2 + s.pos[2] ^ 2)
    local share = math.max(0, math.min(1, (19 - far) / 4))
    local others = s.open and Tunnels.lamps(s.age, s.pos[1], s.pos[2], LAMPS_MOST - (share > 0 and OWN_LAMPS or 0)) or {}
    if share > 0 then own_lights(three, share) end
    for _, l in ipairs(others) do light(l[1], l[2], l[3], l[4], l[5], l[6]) end
end

local function bone(e, tag, x, y, z)
    local a, b, c = call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", e, tag, x or 0, y or 0, z or 0)
    if a == nil or a ~= a or (a == 0 and b == 0 and c == 0) then return nil end
    return { a, b, c }
end

-- The bright eyes of `e`, who looks along `f`.
local function stare(number, e, at, f)
    local head = bone(e, HEAD_TAG)
    if head == nil or len(sub(head, at)) > 1.5 then
        Set.show_piece(number, false)
        return
    end
    -- The head's own directions: up its x axis, forward its y axis.
    local up, ahead = bone(e, HEAD_TAG, 1, 0, 0), bone(e, HEAD_TAG, 0, 1, 0)
    up, ahead = up and sub(up, head) or UP, ahead and sub(ahead, head) or f
    if math.abs(len(up) - 1) > 0.1 or math.abs(len(ahead) - 1) > 0.1 or dot(ahead, f) < 0 then up, ahead = UP, f end
    local middle = add(add(head, up, EYES_UP), ahead, EYES_OUT)
    local l, r = bone(e, EYE_TAGS[1]), bone(e, EYE_TAGS[2])
    local right = norm(cross(ahead, up))
    if l and r and len(sub(l, r)) > 0.03 and len(sub(l, r)) < 0.1 and len(sub(l, middle)) < 0.08 then
        middle = add(l, sub(r, l), 0.5)
        -- Through both eyes, whatever the head is like.
        local through = norm(sub(r, l))
        if math.abs(dot(through, right)) > 0.9 then right = dot(through, right) > 0 and through or add({ 0, 0, 0 }, through, -1) end
        ahead = norm(add(ahead, right, -dot(ahead, right)))
    end
    Set.place(number, add(middle, ahead, EYES_AHEAD), right, ahead, cross(right, ahead))
    Set.show_piece(number, true)
end

-- They stand there as the game lets them stand and breathe. One a frame is looked at: whoever is not
-- at their place any more is put back, but not again and again.
local function hold_people()
    for i, number in ipairs(OF.sw_eyes) do
        if kept[i] and kept[i].at then stare(number, kept[i].e, kept[i].at, kept[i].f) else Set.show_piece(number, false) end
    end
    if #kept == 0 then return end
    s.watch = s.watch % #kept + 1
    local k = kept[s.watch]
    local p = Game.coords(k.e)
    if p and k.at and len(sub(p, k.at)) > STRAYED and k.tries < 3 and s.age > k.again then
        k.tries, k.again = k.tries + 1, s.age + 2
        vise.log(string.format("giant_spider: somebody in the sewer was %.2f m from their place", len(sub(p, k.at))))
        settle(k)
    end
end

-- One frame. `dir`: where the movement keys ask to go, level, or nil. `pitch`, `yaw`, `look`: the
-- camera's. Returns where the costume is and how it walks (see costume.luau) while he is down there, and
-- the name of a room he has just come into.
function Lair.update(dt, dir, sprint, pitch, yaw, look)
    s.t = s.t + dt
    if s.phase == "dim" or s.phase == "back" then
        Lair.black = math.min(1, s.t / DIM)
        if s.t >= DIM then
            if s.phase == "dim" then arrive() else dismiss() end
            s.phase, s.t = s.phase == "dim" and "open" or "gone", 0
        end
    elseif s.phase == "open" or s.phase == "gone" then
        Lair.black = math.max(0, math.min(1, 1 - (s.t - DARK) / CLEAR))
        if Lair.black <= 0 then
            if s.phase == "gone" then
                Lair.stop()
                return nil
            end
            s.phase = "here"
        end
    end
    if not s.inside then return nil end
    if not Set.ready(dt) then
        Lair.stop()
        return nil
    end
    s.age = s.age + dt
    local there = Tunnels.ready(dt)
    if there and not s.open then
        gates(true)
    elseif s.open and not there then
        -- Something of them is gone. He may not stay where nothing is.
        gates(false)
        if s.pos[1] ^ 2 + s.pos[2] ^ 2 > EDGE * EDGE then s.pos, s.vel = { START[1], START[2] }, { 0, 0 } end
        vise.log("giant_spider: the tunnels are barred")
    end
    walk(s.phase == "here" and dir or nil, sprint, dt)
    local flow = s.age * FLOW
    Set.place(OF.sw_water[1], s.base, way(math.cos(flow), -math.sin(flow)), way(math.sin(flow), math.cos(flow)), UP)
    if s.open then Tunnels.move(s.age, spot, way) end
    hold_people()
    lights(orbs())
    if not film(pitch, yaw, look, dt) then
        Lair.stop()
        return nil
    end
    s.drip = s.drip - dt
    if s.drip <= 0 then
        s.drip = 0.6 + 2.2 * math.random()
        local a, r = math.random() * 6.28, 1 + 5 * math.random()
        Sound.play("drip", spot(s.pos[1] + r * math.sin(a), s.pos[2] + r * math.cos(a), 0), 0.4 + 0.4 * math.random())
    end
    local f = way(s.f[1], s.f[2])
    local room, entered = s.open and Tunnels.room(s.pos[1], s.pos[2]) or nil, nil
    if room ~= s.room then
        s.room, entered = room, room
        if room then vise.log("giant_spider: in the sewer: " .. room) end
    end
    return { at = spot(s.pos[1], s.pos[2], s.z), heading = math.atan2(-f[1], f[2]), stride = s.stride, swing = s.swing }, entered
end

return Lair
