-- Under the road: a costume goes down a manhole, moves along beneath it, waits there under the shut lid
-- (or peeks out, if the settings say so), pulls people in and jumps out somewhere else. Call from vise.on_tick or on_unload only.
--
-- Nobody really is under the ground: from there the game lets people fall out of the world. The
-- player stays above, held, unseen and unhurt, and is moved along the ground like the running spider
-- (run.luau). Only the costume is put lower. The hole is an object that lies on the road.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local Run = require("@/run")
local Lair = require("@/lair")
local Settings = require("@/settings")
local Sound = require("@/sound")
local call = Game.call
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Lurk = {}

local UP = { 0, 0, 1 }
local PED_ORIGIN = 1.0 -- the player's origin above the soles, metres
local LEVEL = 0.9 -- the ground's normal points up at least this much where he goes in
local STEEP = 0.75 -- and where he goes along
local HIGHEST = 0.6 -- metres: over anything higher he does not go
local PACE = 1.7 -- times the running speeds of Run
local HAT = 0.55 -- metres from the head bone up to the tip of the highest hat
local CHIN = 0.12 -- how high the bottom of the skull is while he peeks: the mouth is just over the edge
local WAIST = 0.75 -- how far the head bone comes out while he grabs
-- Metres a second: going in, ducking, coming up to peek, jumping out, reaching for somebody, dragging.
local DIVE, DUCK, RISE, JUMP, REACH_UP, DRAG = 1.5, 4, 0.8, 7, 6, 3.2
local LID_SPEED, LID_SPIN = 3, 0.6 -- shares of the way a second; radians
local LID_ASIDE = 1.16 -- metres
local RIM = 0.60 -- metres from the middle
local WAIT = 0.6 -- standing still this long he peeks out, if he is to
local HOP = 3.5 -- metres a second upwards when he jumps out
local REACH, REACH_HIGH = 4.5, 2.5 -- metres to whom he can grab
local WATCH = 15 -- metres: he looks at people this near
local LOOK_EVERY = 0.25 -- seconds between looks for people
local PULL_SECONDS, PULL_NEAR = 0.9, 0.7 -- dragged to the hole at most this long, or until this near
local SWALLOW_SECONDS, SWALLOW_SPEED = 0.95, 3.5
local STAY_SECONDS, SHUT_AFTER = 3.5, 1.2 -- the manhole he came out of stays this long
local STORE, STORE_FAR = 14, 15 -- metres: how deep the manhole waits, and how far it is left behind

local Set = Parts.new("manhole", "Manhole model, build 1", "manhole", { { model = "mh_hole_1" }, { model = "mh_hole_2" }, { model = "mh_lid_1" }, { model = "mh_lid_2" } })

-- While he is in there: { run, goal, sink, lid, f, n, still, deep, peek, reach, victim }. `sink`: how
-- far the costume is under where it would stand; `lid`: 0 shut, 1 aside.
local s = nil
local left = nil -- the manhole he came out of: { at, n, f, lid, t }
local stored = nil -- where the manhole waits
local people, look_in = {}, 0 -- { e, at }: alive and on foot
Lurk.prey = nil -- whom a click would pull in
Lurk.pulled_in = 0 -- how many so far

function Lurk.active() return s ~= nil end

-- When the models failed, choosing a costume again tries them again.
function Lurk.retry()
    if Set.stage() == "failed" then Set.retry(true) end
end

-- A place on the ring at his left, where a string comes out from under the lid.
function Lurk.rim() return add(add(s.run.at, norm(cross(s.n, s.f)), RIM), s.n, 0.05) end

-- A place on the ring before him, the way he looks and the way up there.
function Lurk.front()
    local f = Gait.along(s.f, s.n) or s.f
    return add(s.run.at, f, RIM + 0.08), f, s.n
end

-- Whom he is pulling in.
function Lurk.victim() return s and s.victim and s.victim.e end

local function toward(from, to, most)
    return from < to and math.min(to, from + most) or math.max(to, from - most)
end

local function place(e, at)
    -- The flags stay false: one of them clears people and vehicles out of the way.
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, at[1], at[2], at[3], false, false, false, 0)
end

local function hold(e, on)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", e, not on, not on, false)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, on)
end

-- Lays the manhole on the ground at `at`.
local function draw(at, n, f, lid)
    local y = Gait.along(f, n) or Gait.along({ 0.3, 1, 0 }, n)
    local x = cross(y, n)
    Set.place(1, at, x, y, n)
    Set.place(2, at, x, y, n)
    local a = lid * LID_SPIN
    -- It slides over the ring and comes down beside it.
    local high = lid < 0.8 and 0.022 or 0.022 * (1 - lid) / 0.2 + 0.004
    local lx = add(add({ 0, 0, 0 }, x, math.cos(a)), y, math.sin(a))
    for piece = 3, 4 do Set.place(piece, add(add(at, x, lid * LID_ASIDE), n, high), lx, cross(n, lx), n) end
    Set.show(true)
    stored = nil
end

-- Every frame while a costume is worn, so that the manhole is there when it is wanted.
function Lurk.want(at)
    Set.want(at)
    if s or left or Set.stage() ~= "ready" then return end
    if stored and len(sub(stored, at)) < STORE_FAR then return end
    Set.show(false)
    stored = at
    for piece = 1, 4 do Set.place(piece, add(at, UP, -STORE), { 1, 0, 0 }, { 0, 1, 0 }, UP) end
end

-- Every frame.
function Lurk.tick(dt)
    Set.tick(dt)
    if left == nil then return end
    left.t = left.t + dt
    if s or left.t > STAY_SECONDS or not Set.ready(dt) then
        left = nil
        if s == nil then Set.show(false) end
        return
    end
    if left.t > SHUT_AFTER and left.lid > 0 then
        if left.lid == 1 then Sound.play("lid", left.at) end
        left.lid = toward(left.lid, 0, LID_SPEED * dt)
    end
    draw(left.at, left.n, left.f, left.lid)
end

-- Goes in where `ped` stands. `head`: how high the costume's head bone is. Returns why it cannot be.
function Lurk.start(ped, f, head)
    if Set.stage() == "failed" then return "The manhole could not be loaded" end
    if Set.stage() ~= "ready" then return "The manhole is still loading" end
    local at = Game.coords(ped)
    if at == nil then return nil end
    local feet = add(at, UP, -PED_ORIGIN)
    local p, n = Game.ray(add(feet, UP, 0.5), add(feet, UP, -0.6))
    if p == nil or n[3] < LEVEL then return "Stand on flat ground for that" end
    if Game.deep(feet) then return "Not in the water" end
    local run = Run.new(Game.ray, feet, { 0, 0, 0 })
    if run == nil then return "Stand on flat ground for that" end
    head = head or 1.75
    s = { run = run, goal = "dive", sink = 0, lid = 0, f = f, n = n, still = 0, age = 0, deep = head + HAT, peek = head - CHIN, reach = head - WAIST }
    people, look_in = {}, 0
    hold(ped, true)
    Sound.play("lid", p)
    vise.log("giant_spider: into a manhole")
    return nil
end

local function let_victim_go()
    local v = s and s.victim
    if v == nil then return end
    s.victim = nil
    if v.swallow and Game.exists(v.e) then
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", v.e, true, true, false)
        place(v.e, add(s.run.at, UP, PED_ORIGIN))
    end
end

-- Puts the player back on the road at once.
function Lurk.stop(ped, why)
    if s == nil then return end
    let_victim_go()
    left = { at = s.run.at, n = s.n, f = s.f, lid = s.lid, t = SHUT_AFTER }
    if Game.exists(ped) then
        if not Game.riding(ped) then place(ped, add(s.run.at, UP, PED_ORIGIN)) end
        hold(ped, false)
        call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    end
    s, Lurk.prey = nil, nil
    vise.log("giant_spider: out of the manhole (" .. why .. ")")
end

-- When no costume is worn any more.
function Lurk.remove()
    left, stored = nil, nil
    Set.remove()
end

function Lurk.unload() Set.unload() end

local function look_around()
    people, Lurk.prey = {}, nil
    local best = REACH
    for _, e in ipairs(Game.peds()) do
        local at = Game.exists(e) and not Game.dead(e) and not Game.riding(e) and Game.coords(e)
        if at then
            local d = sub(at, s.run.at)
            local far = math.sqrt(d[1] * d[1] + d[2] * d[2])
            table.insert(people, { at = at, far = far })
            if far < best and math.abs(d[3] - PED_ORIGIN) < REACH_HIGH then best, Lurk.prey = far, e end
        end
    end
end

-- Along the ground under the road; what is too high or too steep, or no ground, stops him.
local function move(dir, sprint, dt)
    local at, wanted = s.run.at, s.run.wanted
    local state = Run.step(s.run, Game.ray, dir, PACE, sprint, dt)
    local p, n = Game.ray(add(s.run.at, UP, 0.4), add(s.run.at, UP, -0.4))
    if state == "fall" or p == nil or n[3] < STEEP or math.abs(s.run.step) > HIGHEST or Game.deep(s.run.at) then
        s.run.at, s.run.wanted, s.run.velocity = at, { 0, 0, 0 }, { 0, 0, 0 }
        return
    end
    s.n = norm(add(s.n, sub(n, s.n), 1 - math.exp(-12 * dt)))
end

local function turn(f, dt)
    if f == nil or len(f) < 0.01 then return end
    f = norm({ f[1], f[2], 0 })
    if dot(f, s.f) < -0.95 then f = { f[1] - f[2], f[2] + f[1], 0 } end -- not through himself
    s.f = norm(add(s.f, sub(norm(f), s.f), 1 - math.exp(-5 * dt)))
end

-- Somebody who has been grabbed: dragged to the hole, then down it. Returns false when it is over.
local function drag(v, dt)
    if not Game.exists(v.e) then return false end
    v.t = v.t + dt
    local at = Game.coords(v.e)
    if at == nil then return false end
    if v.swallow == nil then
        v.limp = v.limp - dt
        if v.limp <= 0 then
            v.limp = 0.3
            if not Game.limp(v.e) then Game.go_limp(v.e) end
        end
        local d = sub(add(s.run.at, UP, 0.6), at)
        local far = math.sqrt(d[1] * d[1] + d[2] * d[2])
        if far > PULL_NEAR and v.t < PULL_SECONDS then
            local speed = math.min(8, 3 + far * 4)
            Game.set_velocity(v.e, { d[1] / far * speed, d[2] / far * speed, 0.8 })
            return true
        end
        v.swallow, v.from = 0, at
        call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", v.e, false, false, false)
        Sound.play("grab", s.run.at)
    end
    Game.set_velocity(v.e, { 0, 0, 0 })
    v.swallow = v.swallow + dt
    local over = add(s.run.at, UP, 0.9)
    local now = add(v.from, sub(over, v.from), math.min(1, v.swallow / 0.25))
    place(v.e, add(now, UP, -math.max(0, v.swallow - 0.15) * SWALLOW_SPEED))
    if v.swallow < SWALLOW_SECONDS then return true end
    Lair.keep(v.e, s.run.at)
    if not Sound.speaking() then Sound.speak("creep", add(s.run.at, UP, 0.3)) end
    Lurk.pulled_in = Lurk.pulled_in + 1
    vise.log("giant_spider: pulled somebody into the manhole")
    return false
end

-- Whether a vehicle stands on the lid.
local function covered()
    local low = add(s.run.at, UP, 0.15)
    return Game.ray_cars(low, add(low, UP, 2)) ~= nil
end

-- Whether he is under the road with nothing else to do, so that he can go down to the lair, and
-- where the manhole is.
function Lurk.idle() return s ~= nil and (s.goal == "down" or s.goal == "peek") end
function Lurk.at() return s and s.run.at end

-- While he is in the lair the lid stays shut and the player is only held.
function Lurk.away(on)
    if s then s.goal, s.still = on and "away" or "down", 0 end
end

-- One frame in there. `keys`: out, grab pressed. `dir`: where the movement keys ask to go, level, or
-- nil. `ahead`: where the camera looks. Returns how far the costume is under the ground, or nil when
-- he is out, and something to tell the player.
function Lurk.update(ped, dt, keys, dir, sprint, ahead)
    local notice = nil
    s.age, look_in = s.age + dt, look_in - dt
    if s.goal == "away" then
        people, Lurk.prey = {}, nil
    elseif look_in <= 0 then
        look_in = LOOK_EVERY
        look_around()
    end
    local inside = s.goal == "down" or s.goal == "peek"
    if keys.out and inside then
        if covered() then
            notice = "A vehicle is on the lid"
        else
            s.goal = "out"
        end
    elseif keys.grab and inside then
        if Lurk.prey and Game.exists(Lurk.prey) then
            s.goal, s.victim = "grab", { e = Lurk.prey, t = 0, limp = 0 }
        else
            notice = "Nobody is close enough"
        end
    end

    if s.goal == "dive" and s.sink >= s.deep then s.goal = "down" end
    if s.goal == "peek" and (dir or not Settings.values.peek) then s.goal, s.still = "down", 0 end
    if s.goal == "down" then
        local hidden = s.sink >= s.deep - 0.05
        if hidden and s.lid < 0.4 then move(dir, sprint, dt) end
        s.still = dir and 0 or s.still + dt
        if Settings.values.peek and hidden and s.still > WAIT and len(s.run.velocity) < 0.2 then s.goal = "peek" end
    end
    local moving = s.goal == "down" and len(s.run.velocity) > 0.5

    -- The lid opens before he comes up, and shuts when he is down.
    local under = s.goal == "down" or s.goal == "away"
    local open = (not under or s.sink < s.deep - 0.05) and 1 or 0
    if open ~= s.lid and (s.lid == 0 or s.lid == 1) and s.age > 0.2 then Sound.play("lid", s.run.at) end
    s.lid = toward(s.lid, open, LID_SPEED * dt)
    if s.goal == "dive" then
        if s.lid > 0.6 then s.sink = toward(s.sink, s.deep, DIVE * dt) end
    elseif under then
        s.sink = toward(s.sink, s.deep, DUCK * dt)
    elseif s.lid > 0.85 then
        if s.goal == "peek" then
            s.sink = toward(s.sink, s.peek, RISE * dt)
        elseif s.goal == "out" then
            s.sink = toward(s.sink, 0, JUMP * dt)
        elseif not drag(s.victim, dt) then
            s.goal, s.victim, s.still = "down", nil, 0
        elseif s.victim.swallow then
            s.sink = toward(s.sink, s.deep, DRAG * dt)
        else
            s.sink = toward(s.sink, s.reach, REACH_UP * dt)
        end
    end

    if moving then
        turn(s.run.velocity, dt)
    elseif s.goal ~= "dive" then
        local best, face = WATCH, ahead
        for _, p in ipairs(people) do
            if p.far < best and p.far > 0.3 then best, face = p.far, sub(p.at, s.run.at) end
        end
        turn(face, dt)
    end

    place(ped, add(s.run.at, UP, PED_ORIGIN))
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-s.f[1], s.f[2]))
    -- Set every frame: the game and other mods may change it back.
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    if Set.ready(dt) then draw(s.run.at, s.n, s.f, s.lid) end

    if s.goal == "out" and s.sink <= 0 then
        local at = s.run.at
        Lurk.stop(ped, "jumped out")
        left.t = 0
        Sound.play("leap", at)
        Game.set_velocity(ped, { 0, 0, HOP })
        return nil, notice
    end
    return s.sink, notice, s.goal == "peek"
end

return Lurk
