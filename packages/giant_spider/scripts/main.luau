-- Zifir: become a horror jester who turns into creatures. The first is a giant spider that walks on
-- walls and ceilings, spins webs and bites.
-- Single player only. The 3D models are two more folders, mods/stream/giant_spider and
-- mods/stream/zifir; without the first the spider is drawn with lines.
--
--   F3    : choose what to be, ENTER to turn into it (lib/forms.luau). F5 to F11 belong to the program that runs the game.
--   F2    : settings
--
-- In a costume:
--   G     : down a manhole, and out of it again (lib/lurk.luau)
--   B     : let the red balloon go, or blow up a new one (lib/balloon.luau); Zifir and Kasvet
--   N     : hold out money, or put it away; whoever is near comes for it (lib/money.luau). Held: leave
--           it on the ground; N beside it takes it up again
--   there : arrow keys or W/A/S/D along under the road, SHIFT faster; the lid stays shut, or he peeks out when he
--           stands still (a setting); LEFT MOUSE pulls
--           somebody in; E goes down to those who were pulled in, E or G up again (lib/lair.luau)
--
-- As the spider:
--   Arrow keys or W/A/S/D towards a wall: climb it. Walk over an edge: climb down. SHIFT: faster on walls
--   SPACE : leap where the camera looks; off a wall or a web too. Flying into a wall holds on
--   RIGHT MOUSE (hold): swing on a web. SHIFT: shorter, CTRL: longer
--   CTRL  : on a wall or ceiling or in the air: hang on a thread and go down. SHIFT: up again
--   E     : wrap up whoever is aimed at. G: web trap. LEFT MOUSE: bite
--   F1    : far camera on / off
--
-- Natives are called from vise.on_tick (and on_unload) only, never from the HUD callback.

local Gait = require("@/gait")
local Climb = require("@/climb")
local Web = require("@/web")
local Game = require("@/game")
local Net = require("@/net")
local Powers = require("@/powers")
local Sketch = require("@/sketch")
local Body = require("@/body")
local Settings = require("@/settings")
local Sound = require("@/sound")
local Run = require("@/run")
local Zifir = require("@/zifir")
local Pennywise = require("@/pennywise")
local Kasvet = require("@/kasvet")
local Forms = require("@/forms")
local Voice = require("@/voice")
local Lurk = require("@/lurk")
local Lair = require("@/lair")
local Balloon = require("@/balloon")
local Money = require("@/money")
local call, coords = Game.call, Game.coords

local COSTUMES = {
    zifir = { mod = Zifir, name = "Zifir", failed = false, balloon = true },
    pennywise = { mod = Pennywise, name = "Pennywise", failed = false },
    -- He is somebody else, so he does not say the sentence.
    kasvet = { mod = Kasvet, name = "Kasvet", failed = false, greeting = "creep", balloon = true },
}

local UP = { 0, 0, 1 }
local PED_ORIGIN = 1.0 -- the player's origin above the soles, metres
local ROT_ORDER = 2
local CAMERA_NEAREST = 1.5
local CAMERA_RAISE = 1.4 -- the spider is this far below the middle of the picture, where it aims
local LEAP_FORWARD, LEAP_UP, LEAP_AIM, LEAP_UP_MOST = 15, 8, 10, 15
local GRAVITY = 9.8
local GAME_PACE = 200 -- percent; the most the game itself is asked for
local LEAP_HOLD = 0.12 -- the leap is kept up this long, against the game's own jump
local LEAP_AIRBORNE = 0.3 -- counted as in the air at least this long
local PUSH_SECONDS = 0.12 -- walking at a wall this long climbs it
local FAST = 12 -- metres a second: at this speed at once
local CLIMB_PACE = 150 -- the running speed setting at which Climb.SPEED and Climb.FAST hold
local LET_GO_SECONDS = 0.35 -- after a leap or a fall off a wall, no holding on again for this long
local SETTLE_SECONDS = 0.25 -- after climbing onto a floor, not counted as falling
local GUARD_MOST = 10 -- longest protection for a human dropped from a wall, seconds
local THREAD_UP = 45 -- a thread shot up in the air sticks to something this near
local HELP_SECONDS, NOTICE_SECONDS = 14, 1.5
local CHANGE_SECONDS = 1.2 -- the human stays in sight this long while the 3D model is being made
local LAND_SECONDS = 0.35 -- a landing is heard after this long in the air
local SPIDER_CREEP_AFTER = 0.9 -- seconds after turning into the spider, past the change sound
local LEFT_MOUSE, RIGHT_MOUSE, CTRL = 0x01, 0x02, 0x11
local KEYS = { "F3", "F1", "SPACE", "E", "G", "B", "N", LEFT_MOUSE, RIGHT_MOUSE, CTRL }
local SILK, AIM = { 0.92, 0.94, 0.98 }, { 1, 1, 1 }

local spider = nil -- Gait state while transformed
local owner = nil -- the ped that was hidden
local jester = nil -- the ped wearing a humanoid costume (Zifir, Pennywise or Kasvet)
local costume_id = nil -- "zifir", "pennywise" or "kasvet"
local climb = nil -- Climb state while on a wall; the ped is frozen then
local swing = nil -- Web state while hanging on a web or thread; the ped is frozen then too
local run = nil -- Run state while running faster than the game; the ped is frozen then too
local told = {} -- running speeds written to the log
local leap = nil -- { t, x, y, z }: leaping, or just let go of something
local push, let_go, settle = 0, 0, 0 -- timers, seconds
local guard = nil -- { ped, t }: a human on the way down, still invincible
local camera = nil -- script camera handle
local camera_far, camera_fov = 8.5, 50
local camera_at = nil -- where the last picture was taken from
local camera_failed = false -- the game makes no camera for us
local had_model = true -- the setting, a frame ago
local age, air_time = 0, 0 -- seconds as a spider; seconds in the air
local spider_greeted = false
local help_left, notice, notice_left = 0, "", 0
local restore_wanted = false
local pressed = {} -- key -> pressed since the last frame

Settings.load()
local set = Settings.values

local foothold = Climb.probe(Game.ray)

-- All keys, every frame, also as a human: a press nobody asks about is kept by the mod host,
-- and would bite or leap much later.
local function read_keys()
    for _, keys in ipairs({ KEYS, Settings.KEYS, Forms.KEYS }) do
        for _, key in ipairs(keys) do pressed[key] = vise.input.just_pressed(key) == true end
    end
end

local function say(text) notice, notice_left = text, NOTICE_SECONDS end

-- Camera pitch and yaw (radians), and where it looks.
local function look()
    local pitch, _, yaw = call("CAMERA::GET_GAMEPLAY_CAM_ROT", "i32->v3", ROT_ORDER)
    if pitch == nil then return 0, 0, { 0, 1, 0 } end
    return pitch, yaw, { -math.sin(yaw) * math.cos(pitch), math.cos(yaw) * math.cos(pitch), math.sin(pitch) }
end

-- What the middle of the screen points at: from beside the spider, along the camera.
local function aim()
    local _, _, dir = look()
    local from = camera_at or spider.pos
    return Gait.add(from, dir, math.max(0, Gait.dot(Gait.sub(spider.pos, from), dir))), dir
end

-- Direction the movement keys ask for on a surface; nil when none is held. Also a number that
-- tells which keys are held, and the camera's yaw.
local function wish(n)
    -- Both sets of keys: some have the game itself on the arrows. In a menu those choose a line.
    local free = not (Settings.open or Forms.open)
    local function key(letter, arrow) return (vise.input.is_down(letter) or free and vise.input.is_down(arrow)) and 1 or 0 end
    local forward, right = key("W", "UP") - key("S", "DOWN"), key("D", "RIGHT") - key("A", "LEFT")
    if forward == 0 and right == 0 then return nil end
    local _, yaw = look()
    local ahead, aside = { -math.sin(yaw), math.cos(yaw), 0 }, { math.cos(yaw), math.sin(yaw), 0 }
    return Climb.wish(n, ahead, aside, forward, right), forward * 3 + right, yaw
end

local function drop_camera()
    if camera == nil then return end
    call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 250, true, false, 0)
    call("CAMERA::SET_CAM_ACTIVE", "i32,b->", camera, false)
    call("CAMERA::DESTROY_CAM", "i32,b->", camera, false)
    camera = nil
end

local function game_fov()
    local fov = call("CAMERA::GET_GAMEPLAY_CAM_FOV", "->f32")
    if fov == nil or not (fov >= 15 and fov <= 120) then fov = 55 end
    return fov
end

-- Moves the far camera, making it if needed. Returns where the picture is taken from, and its fov.
local function update_camera(dt)
    if set.far_camera and not camera_failed then
        local pitch, yaw, dir = look()
        -- Closer when something is in the way: at once going in, slowly going out again.
        local base = Gait.add(spider.pos, spider.up, 0.8)
        local raise = { math.sin(yaw) * math.sin(pitch), -math.cos(yaw) * math.sin(pitch), math.cos(pitch) }
        local focus = Gait.add(base, raise, CAMERA_RAISE)
        local above = Game.ray(base, Gait.add(focus, raise, 0.4))
        if above then focus = Gait.add(base, raise, math.max(0, Gait.len(Gait.sub(above, base)) - 0.4)) end
        local room = set.camera
        local wall = Game.ray(focus, Gait.add(focus, dir, -set.camera - 0.4))
        if wall then room = math.max(CAMERA_NEAREST, Gait.len(Gait.sub(wall, focus)) - 0.4) end
        camera_far = math.min(room, camera_far + 6 * dt)
        local at = Gait.add(focus, dir, -camera_far)
        if camera == nil then
            local made = call("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32",
                vise.joaat("DEFAULT_SCRIPTED_CAMERA"), at[1], at[2], at[3], pitch, 0, yaw, camera_fov, true, ROT_ORDER)
            if made ~= nil and made ~= 0 then
                camera = made
                call("CAMERA::SET_CAM_ACTIVE", "i32,b->", camera, true)
                call("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 250, true, false, 0)
            else
                camera_failed = true
                vise.log("giant_spider: no far camera, using the game's own")
            end
        end
        if camera ~= nil then
            call("CAMERA::SET_CAM_COORD", "i32,v3,b->", camera, at[1], at[2], at[3], false)
            call("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", camera, pitch, 0, yaw, ROT_ORDER, false)
            call("CAMERA::SET_CAM_FOV", "i32,f32->", camera, camera_fov)
            return at, camera_fov
        end
    end
    drop_camera()
    local x, y, z = call("CAMERA::GET_GAMEPLAY_CAM_COORD", "->v3")
    if x == nil then return Gait.add(spider.pos, { 0, -4, 1 }), game_fov() end
    return { x, y, z }, game_fov()
end

local function place(ped, at)
    -- The flags stay false: one of them clears people and vehicles out of the way.
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, at[1], at[2], at[3], false, false, false, 0)
end

-- On a wall, on a web or running fast the player is frozen without collision, and placed every frame.
local function hold(ped, at)
    leap, push = nil, 0
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, false, false, false)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
    place(ped, at)
end

local function grab(ped, c, how)
    climb, swing, run = c, nil, nil
    hold(ped, Climb.hold(c))
    vise.log(string.format("giant_spider: climbs (%s), normal %.2f %.2f %.2f", how, c.n[1], c.n[2], c.n[3]))
end

-- Another mod (web shooters, flight) carries the player: keep off until it lets go.
local function carried(ped)
    return call("ENTITY::IS_ENTITY_ATTACHED", "h->b", ped) == true
end

-- Gives the player back to the game.
local function thaw(ped)
    climb, swing, run = nil, nil, nil
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ped, true, true, false)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
end

local function free(ped, why)
    thaw(ped)
    let_go = LET_GO_SECONDS
    vise.log("giant_spider: let go (" .. why .. ")")
end

local function release(ped, at, velocity, why)
    place(ped, at)
    free(ped, why)
    Game.set_velocity(ped, velocity)
end

local function falling(at, velocity, f)
    return { at = Gait.add(at, UP, -PED_ORIGIN), n = UP, f = f, velocity = velocity, airborne = true, jump = true }
end

-- Lets go in mid-air at speed `v`. Returns what Gait.update needs, like all update_ functions.
local function fly_off(ped, at, v, why)
    release(ped, at, v, why)
    leap = { t = 0, x = v[1], y = v[2], z = v[3] }
    return falling(at, v, Gait.len(v) > 2 and v or spider.f)
end

local function make_vulnerable(ped)
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
    guard = nil
end

local function held_at()
    return climb and Climb.hold(climb) or swing and swing.pos or run and Gait.add(run.at, UP, PED_ORIGIN)
end

-- `soft`: a human let go of high up stays invincible until the landing. `silent`: another form
-- follows, which is heard itself.
local function become_human(reason, soft, silent)
    if spider == nil then return end
    local ped = owner
    local at = held_at()
    local high = at ~= nil or spider.airborne
    if at then release(ped, at, { 0, 0, 0 }, reason) end
    Powers.reset()
    Body.remove()
    if not silent then Sound.play("change", spider.pos, 0.6) end
    spider, owner, leap, Game.owner = nil, nil, nil, nil
    Sketch.clear()
    drop_camera()
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
    Game.pace(ped, 1)
    if soft and high then guard = { ped = ped, t = 0 } else make_vulnerable(ped) end
    vise.log("giant_spider: human (" .. reason .. ")")
end

local function update_guard(ped, dt)
    if guard == nil then return end
    guard.t = guard.t + dt
    local landed = guard.t > 0.5 and call("ENTITY::IS_ENTITY_IN_AIR", "h->b", guard.ped) ~= true
    if landed or guard.t > GUARD_MOST or ped ~= guard.ped then make_vulnerable(guard.ped) end
end

local peeking = false

local function become_costume(id, ped)
    local c = COSTUMES[id]
    jester, costume_id, Game.owner, help_left = ped, id, ped, set.help and HELP_SECONDS or 0
    c.mod.start()
    Lurk.retry()
    Lair.retry()
    Balloon.start()
    Money.start()
    Voice.start(c.greeting or "hello")
    -- After "the game stopped while it was being loaded" choosing it again tries it again.
    c.mod.retry(c.failed)
    Game.empty_hands(ped)
    local at = coords(ped)
    if at then Sound.play("change", at) end
    vise.log("giant_spider: " .. c.name)
end

local function leave_costume(reason, silent)
    if jester == nil then return end
    local ped, c, at = jester, COSTUMES[costume_id], coords(jester)
    Lair.remove()
    Lurk.stop(ped, reason)
    Lurk.remove()
    Money.put_away()
    jester, costume_id, Game.owner = nil, nil, nil
    Voice.stop()
    c.mod.remove()
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
    if at and not silent then Sound.play("change", at, 0.6) end
    vise.log("giant_spider: no longer " .. c.name .. " (" .. reason .. ")")
end

local caught = 0 -- how many have been pulled in, a frame ago

-- How far the costume is under the road, or nil when it is not; and where it is when it is not even
-- there but in the lair.
local function update_lurk(ped, c, dt)
    if not Lurk.active() then
        if not pressed["G"] or not c.mod.seen() or carried(ped) or Game.riding(ped) then return nil end
        local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0 -- radians
        local problem = Lurk.start(ped, { -math.sin(heading), math.cos(heading), 0 }, c.mod.head())
        if problem then say(problem) end
        help_left = set.help and Lurk.active() and HELP_SECONDS or help_left
        if not Lurk.active() then return nil end
    elseif carried(ped) or Game.riding(ped) then
        Lair.stop()
        Lurk.stop(ped, "taken away")
        say("Another mod took over: switch it off")
        return nil
    end
    Lair.want(Lurk.at())
    local pitch, yaw, dir = look()
    local out, down = pressed["G"], pressed["E"]
    if Lair.active() then
        if out or down then Lair.leave() end
        out = false
    elseif down and Lurk.idle() then
        local problem = Lair.enter(Lurk.at(), yaw)
        if problem then say(problem) end
        if Lair.active() then
            Lurk.away(true)
            help_left = set.help and HELP_SECONDS or help_left
        end
    end
    local where = nil
    if Lair.active() then
        local room
        where, room = Lair.update(dt, wish(UP), vise.input.is_down("SHIFT"), pitch, yaw, dir)
        if room then say(room) end
        if not Lair.active() then Lurk.away(false) end
    end
    local free = not Lair.active()
    local sink, notice, peeks = Lurk.update(ped, dt, { out = out, grab = free and pressed[LEFT_MOUSE] }, free and wish(UP) or nil,
        vise.input.is_down("SHIFT"), { -math.sin(yaw), math.cos(yaw), 0 })
    if caught ~= Lurk.pulled_in then
        caught = Lurk.pulled_in
        notice = "E: go down and look"
    end
    if notice then say(notice) end
    if peeks and not peeking then Voice.peek() end
    peeking = peeks == true
    return sink, where
end

local hand = nil -- where the string of the balloon was held
local pulled_in = 0

-- The balloon of those who have one. Under the road its string comes out at the edge of the hole.
local function update_balloon(ped, c, at, dt)
    if not (c.balloon and set.balloon) then
        c.mod.hold(false)
        Balloon.idle()
        return
    end
    local goal = nil
    if Lurk.active() then
        goal = Lurk.rim()
    elseif c.mod.seen() and not Game.limp(ped) and not Game.dead(ped) then
        goal = c.mod.grip()
    end
    -- From the hand to the hole and back it does not jump.
    local moved = goal and hand and Gait.sub(goal, hand.at) or nil
    if goal == nil then
        hand = nil
    elseif hand == nil or hand.lurks == Lurk.active() and hand.t <= 0 then
        hand = { at = goal, lurks = Lurk.active(), t = 0 }
    else
        if hand.lurks ~= Lurk.active() then hand.t, hand.lurks = 0.6, Lurk.active() end
        hand.t = hand.t - dt
        hand.at = Gait.add(hand.at, moved, hand.t <= 0 and 1 or math.min(1, dt / hand.t))
    end
    local asked = pressed["B"] and not Lair.active()
    if Lurk.pulled_in ~= pulled_in then
        pulled_in = Lurk.pulled_in
        asked = asked or Balloon.held()
    end
    local head = { at[1], at[2], at[3] - PED_ORIGIN + (Lurk.active() and 0.3 or c.mod.head() or 1.8) }
    Balloon.update(at, hand and hand.at, head, asked, dt)
    -- It stays up at the manhole when he goes down to the lair.
    c.mod.hold(Balloon.raised() and not Lair.inside())
end

-- The money in his right hand, or at the edge of the hole.
local function update_money(ped, c, at, dt)
    if not Lair.active() then
        local word = Money.key(pressed["N"], vise.input.is_down("N"), at, dt)
        if word then say(word) end
    end
    local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0 -- radians
    local f = { -math.sin(heading), math.cos(heading), 0 }
    local spot = nil
    if Lair.active() then
        spot = nil
    elseif Lurk.active() then
        local p, ahead, up = Lurk.front()
        spot = { p = Gait.add(p, up, Money.FOOT), f = ahead, up = up, key = "hole" }
    elseif c.mod.seen() and not Game.limp(ped) and not Game.dead(ped) and not Game.riding(ped) then
        local p = c.mod.grip("R")
        spot = p and { p = p, f = f, up = Gait.norm(Gait.add(UP, f, 0.22)), key = "hand" }
    end
    local notice = Money.update(at, f, spot, Lurk.victim(), dt)
    if notice then say(notice) end
    c.mod.hold(Money.in_hand() and not Lurk.active(), "R")
end

local function update_costume(ped, dt)
    local c = COSTUMES[costume_id]
    local here = coords(ped)
    if here then Lurk.want(here) end
    local sink, where = update_lurk(ped, c, dt)
    local human, why = c.mod.update(ped, dt, sink, where)
    if human == nil then
        c.failed = true
        leave_costume(why)
        say(c.name .. " could not be loaded")
        return
    end
    -- Set every frame: the game and other mods may change it back.
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, human)
    local at = coords(ped)
    if at then
        update_balloon(ped, c, at, dt)
        update_money(ped, c, at, dt)
        Voice.tick(where and Gait.add(where.at, UP, PED_ORIGIN) or at, c.mod.seen() and not Lair.active(), dt)
    end
end

local function facing(ped)
    local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0 -- radians
    return { -math.sin(heading), math.cos(heading), 0 }
end

local function become_spider(ped)
    local at = coords(ped)
    if at == nil then return end
    owner, guard, Game.owner = ped, nil, ped
    push, let_go, settle = 0, 0, 0
    camera_far, camera_fov, camera_at = set.camera, game_fov(), nil
    age, air_time, spider_greeted = 0, 0, false
    Body.retry()
    Net.retry()
    Game.empty_hands(ped)
    spider = Gait.new(Gait.add(at, UP, -PED_ORIGIN), UP, facing(ped), foothold)
    help_left = set.help and HELP_SECONDS or 0
    Sound.play("change", spider.pos)
    vise.log("giant_spider: spider")
end

local function on_wall(jump)
    return { at = climb.at, n = climb.n, f = climb.f, velocity = climb.velocity, airborne = false, jump = jump }
end

local function onto_floor(ped, at, f, velocity)
    settle = SETTLE_SECONDS
    release(ped, Gait.add(at, UP, PED_ORIGIN), velocity, "floor")
    let_go = 0 -- the other side may be one step away
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-f[1], f[2]))
    return { at = at, n = UP, f = f, velocity = velocity, airborne = false, jump = true }
end

-- Leaping speed for a leap that goes as far as the settings say.
local function leap_speed(v) return v * math.sqrt(set.leap / 100) end

local function update_climb(ped, dt)
    if pressed["SPACE"] then
        local _, _, dir = look()
        Sound.play("leap", spider.pos)
        return fly_off(ped, Climb.hold(climb), Climb.leap(climb, dir, leap_speed(LEAP_FORWARD)), "leap")
    end
    local speed = (vise.input.is_down("SHIFT") and Climb.FAST or Climb.SPEED) * set.pace / CLIMB_PACE
    local way = Climb.steer(climb, wish(climb.n))
    local state = Climb.run(climb, Game.ray, way, speed, dt)
    if state == "floor" then
        return onto_floor(ped, climb.at, climb.f, climb.velocity)
    elseif state == "lost" then
        return fly_off(ped, Climb.hold(climb), { 0, 0, 0 }, "nothing to hold on to")
    end
    place(ped, Climb.hold(climb))
    return on_wall(climb.jump)
end

local function update_swing(ped, dt)
    if pressed["SPACE"] then
        local _, _, dir = look()
        Sound.play("leap", spider.pos)
        return fly_off(ped, swing.pos, Gait.add(Gait.add(swing.vel, dir, 5), UP, 6), "leap off the web")
    end
    if not swing.thread and not vise.input.is_down(RIGHT_MOUSE) then
        return fly_off(ped, swing.pos, swing.vel, "web")
    end
    local steer = wish(UP)
    local state, wall = Web.step(swing, Game.ray, steer, vise.input.is_down("SHIFT"), vise.input.is_down(CTRL), dt)
    if state == "wall" then
        grab(ped, wall, "from the web")
        return on_wall(true)
    elseif state == "floor" then
        return onto_floor(ped, Gait.add(swing.pos, UP, -PED_ORIGIN), spider.f, { 0, 0, 0 })
    end
    place(ped, swing.pos)
    local n = Web.up(swing)
    local f = spider.f
    local level = { swing.vel[1], swing.vel[2], 0 }
    if swing.thread then f = steer or f elseif Gait.len(level) > 2 then f = level end
    return { at = Gait.add(swing.pos, n, -PED_ORIGIN), n = n, f = f, velocity = swing.vel, airborne = true }
end

-- `speed`: how fast the spider is already going.
local function start_leap(speed)
    local _, yaw, dir = look()
    local forward = math.max(leap_speed(LEAP_FORWARD), speed)
    leap = {
        t = 0,
        x = -math.sin(yaw) * forward,
        y = math.cos(yaw) * forward,
        z = leap_speed(math.min(LEAP_UP_MOST, LEAP_UP + math.max(0, dir[3]) * LEAP_AIM)),
    }
    Sound.play("leap", spider.pos)
end

-- A wall ahead to climb, or the far side of an edge.
local function find_climb(feet, dir, velocity, dt)
    if dir == nil then
        push = 0
        return nil
    end
    local speed = Gait.dot(velocity, dir)
    local more = math.max(0, speed * dt * 1.5 - 0.3)
    local found = Climb.over_edge(Game.ray, feet, dir, more)
    if found then return found, "over an edge" end
    found = Climb.from_floor(Game.ray, feet, dir, more)
    push = found and push + dt or 0
    if push < PUSH_SECONDS and speed < FAST then return nil end
    return found, "walked at it"
end

-- Once for each speed: how fast it really goes, and whether the game keeps the player elsewhere.
local function report(ped, dt)
    local name = string.format("%s at %d %%", run.sprint > 0 and "sprints" or "runs", set.pace)
    run.time = run.name == name and run.time + dt or 0
    run.name = name
    if told[name] or run.time < 1 then return end
    told[name] = true
    local off = Gait.len(Gait.sub(coords(ped) or run.at, Gait.add(run.at, UP, PED_ORIGIN)))
    vise.log(string.format("giant_spider: %s: %.0f m/s, the player is %.1f m off", name, Gait.len(run.velocity), off))
end

local function update_run(ped, dt)
    if pressed["SPACE"] then
        start_leap(Gait.len(run.velocity))
        return fly_off(ped, held_at(), { leap.x, leap.y, leap.z }, "leap")
    end
    local dir = wish(UP)
    if let_go <= 0 then
        local found, how = find_climb(run.at, dir, run.velocity, dt)
        if found then
            grab(ped, found, how)
            return on_wall(true)
        end
    end
    report(ped, dt)
    local state = Run.step(run, Game.ray_cars, dir, set.pace / 100, vise.input.is_down("SHIFT"), dt)
    if state == "fall" then return fly_off(ped, held_at(), run.velocity, "the ground ends") end
    local f = Gait.len(run.velocity) > 1 and Gait.norm(run.velocity) or spider.f
    local to = { at = run.at, n = UP, f = f, velocity = run.velocity, airborne = false, step = run.step }
    place(ped, held_at())
    call("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, math.atan2(-f[1], f[2]))
    if state == "stop" or Game.deep(run.at) then
        settle = SETTLE_SECONDS
        thaw(ped)
        Game.set_velocity(ped, { 0, 0, 0 })
    end
    return to
end

local function update_foot(ped, dt)
    local at = coords(ped)
    if at == nil then return nil end
    local feet = Gait.add(at, UP, -PED_ORIGIN)
    local airborne = settle <= 0 and call("ENTITY::IS_ENTITY_IN_AIR", "h->b", ped) == true
    if leap == nil and not airborne and pressed["SPACE"] then start_leap(0) end
    if leap ~= nil then
        if leap.t < LEAP_HOLD then Game.set_velocity(ped, { leap.x, leap.y, leap.z - GRAVITY * leap.t }) end
        leap.t = leap.t + dt
        if leap.t < LEAP_AIRBORNE then
            airborne = true
        elseif not airborne then
            leap = nil
        end
    end
    local velocity = Game.velocity(ped)
    local mine = not carried(ped)
    local dir = wish(UP)

    if let_go <= 0 and mine then
        local found, how
        if airborne then
            found, how = Climb.from_air(Game.ray, at, velocity, dt), "flew into it"
        else
            found, how = find_climb(feet, dir, velocity, dt)
        end
        if found then
            grab(ped, found, how)
            return on_wall(true)
        end
    end
    -- At 100 % the game runs by itself.
    if set.pace > 100 and mine and dir and not airborne and leap == nil
        and Run.clear(Game.ray_cars, feet, dir) and not Game.deep(feet) then
        run = Run.new(Game.ray_cars, feet, velocity)
        if run then
            local held = push
            hold(ped, held_at())
            push = held
            return update_run(ped, dt)
        end
    end
    return { at = feet, n = UP, f = facing(ped), velocity = velocity, airborne = airborne }
end

local function shoot_web(ped)
    local from, dir = aim()
    local stick, n = Web.aim(Game.ray, from, dir)
    if stick == nil then
        say("Nothing for the web to stick to")
        return
    end
    local at, velocity = coords(ped), nil
    if swing then
        at, velocity = swing.pos, swing.vel
    elseif climb then
        at, velocity = Climb.hold(climb), Gait.add({ 0, 0, 0 }, climb.n, 4)
    elseif run then
        at, velocity = held_at(), Gait.add(run.velocity, UP, 5)
    elseif at == nil then
        return
    else
        velocity = Game.velocity(ped)
        if not spider.airborne then velocity = Gait.add(velocity, UP, 5) end
    end
    climb, run, swing = nil, nil, Web.swing(Game.ray, stick, n, at, velocity)
    hold(ped, at)
    Sound.play("web", spider.pos)
    vise.log(string.format("giant_spider: web, %.0f m away, %.0f m up", Gait.len(Gait.sub(stick, at)), stick[3] - at[3]))
end

local function start_thread(ped)
    if climb then
        -- Down along a floor-like surface there is nowhere to go.
        if climb.n[3] > 0.5 then return end
        local at = Climb.hold(climb)
        swing, climb = Web.thread(climb.at, climb.n, at, { 0, 0, 0 }), nil
        hold(ped, at)
        Sound.play("thread", spider.pos)
        vise.log("giant_spider: thread")
    elseif swing == nil and spider.airborne then
        local at = coords(ped)
        local stick, n = nil, nil
        if at then stick, n = Game.ray(at, Gait.add(at, UP, THREAD_UP)) end
        if stick == nil then return end
        local v = Game.velocity(ped)
        swing = Web.thread(stick, n, at, { v[1] * 0.3, v[2] * 0.3, v[3] * 0.3 })
        hold(ped, at)
        Sound.play("thread", spider.pos)
        vise.log("giant_spider: thread, caught in the air")
    end
end

-- The web in the air, from the spider to where it sticks; it hangs through when slack.
local function web_strand()
    local from = swing.thread and Gait.to_world(spider, 0, -2.6, 0.15) or Gait.to_world(spider, 0, -0.3, 0.9)
    local slack = math.max(0, swing.len - Gait.len(Gait.sub(swing.anchor, swing.pos)))
    local points, pieces = {}, 14
    for i = 0, pieces do
        local t = (i / pieces) ^ 2 -- short pieces near the spider, where the width changes fast
        local p = Gait.add(from, Gait.sub(swing.stick, from), t)
        table.insert(points, Gait.add(p, UP, -math.min(2, slack) * math.sin(t * math.pi)))
    end
    return { points = points, width = 0.08, color = SILK }
end

-- Shows the 3D model, or while there is none the lines. Returns whether the lines are not
-- needed, and whether the human should still be seen because the model is on its way.
local function update_body(dt)
    if set.model and not had_model then Body.retry(true) end -- switched on by hand: try again
    had_model = set.model
    if set.model then Body.want(spider.pos) elseif Body.stage() ~= "off" then Body.remove() end
    local shown = Body.put(spider, dt)
    local coming = not shown and Body.coming() and age < CHANGE_SECONDS
    return shown or coming, coming
end

local function update_sounds(dt, to)
    Sound.steps(spider, dt, Gait.len(to.velocity))
    if air_time > LAND_SECONDS and not to.airborne then Sound.play("land", spider.pos) end
    air_time = to.airborne and not swing and air_time + dt or 0
    if not spider_greeted and age >= SPIDER_CREEP_AFTER then
        spider_greeted = true
        Sound.speak("creep", Gait.add(spider.pos, spider.fwd, 1))
    end
end

local function update_spider(ped, dt)
    age = age + dt
    -- Set every frame: the game and other mods may change them back.
    call("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, true)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, false)
    Game.pace(ped, math.min(set.pace, GAME_PACE) / 100)

    let_go, settle = math.max(0, let_go - dt), math.max(0, settle - dt)
    local to
    if held_at() and carried(ped) then
        free(ped, "another mod took the player")
        to = falling(coords(ped) or spider.pos, { 0, 0, 0 }, facing(ped))
    else
        local shoot, down = pressed[RIGHT_MOUSE], pressed[CTRL]
        if not carried(ped) then
            if shoot then shoot_web(ped) elseif down then start_thread(ped) end
        end
        local update = swing and update_swing or climb and update_climb or run and update_run or update_foot
        to = update(ped, dt)
    end
    if to == nil then
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, false)
        return
    end

    local from, dir = aim()
    local problem = Powers.update(dt, spider, from, dir, {
        wrap = pressed["E"],
        trap = pressed["G"],
        bite = pressed[LEFT_MOUSE],
    })
    if problem then say(problem) end
    to.reach = Powers.lunge()
    Gait.update(spider, dt, to, foothold)

    update_sounds(dt, to)
    local bare, human = update_body(dt)
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, human)

    local fov
    camera_at, fov = update_camera(dt)
    local strands, marks = Powers.draw(spider, camera_at)
    if swing then table.insert(strands, web_strand()) end
    Sketch.build(spider, camera_at, fov, strands, marks, bare)
end

vise.events.on("vise.mods.restore_all", function() restore_wanted = true end)

vise.on_tick(function(dt)
    if not vise.native.available() then return end
    dt = math.max(0.001, math.min(0.1, dt))
    help_left, notice_left = math.max(0, help_left - dt), math.max(0, notice_left - dt)

    read_keys()
    Settings.tick(pressed)
    Body.tick(dt)
    Net.tick(dt)
    Zifir.tick(dt)
    Pennywise.tick(dt)
    Kasvet.tick(dt)
    Lurk.tick(dt)
    Lair.tick(dt)
    Balloon.tick(dt)
    Money.tick(dt)
    if jester == nil then
        Balloon.idle()
        Money.idle()
    end
    if spider ~= nil or jester ~= nil then
        local _, yaw = look()
        Sound.tick(dt, spider and camera_at or jester and (Lair.ear() or coords(jester)), yaw)
    else
        Sound.tick(dt)
    end

    local ped = Game.player()
    if restore_wanted then
        restore_wanted = false
        become_human("restore_all")
        leave_costume("restore_all")
        Lair.free_all()
        Balloon.remove()
        Money.remove()
        if guard ~= nil then make_vulnerable(guard.ped) end
    end
    if spider ~= nil and ped ~= owner then
        become_human("the player changed")
        return
    end
    if jester ~= nil and ped ~= jester then
        leave_costume("the player changed")
        return
    end
    if ped == nil then return end
    update_guard(ped, dt)

    -- While held the player is frozen in mid-air, so what the game calls it does not matter.
    local on_foot = held_at() ~= nil or call("PED::IS_PED_ON_FOOT", "h->b", ped) == true
    if spider ~= nil and not on_foot then
        become_human("not on foot")
        return
    end
    local form = Forms.tick(pressed, spider and "spider" or costume_id or "human", dt)
    if form and form ~= "human" and not on_foot then
        say("Get out of the vehicle first")
    elseif form then
        become_human("F3", true, form ~= "human")
        leave_costume("F3", form ~= "human")
        if form == "spider" then become_spider(ped) elseif COSTUMES[form] then become_costume(form, ped) end
    end
    if jester ~= nil then update_costume(ped, dt) end
    if spider == nil then return end
    if pressed["F1"] then Settings.flip("far_camera") end
    update_spider(ped, dt)
end)

local COSTUME_HELP = {
    "%s  |  F3: transform  |  F2: settings",
    "G: slip into a manhole, G again: jump out",
    "B: let the red balloon go, B again: a new one",
    "N: hold out money, people come for it  |  Hold N: leave it on the ground",
}
local LURK_HELP = {
    "IN THE MANHOLE  |  Arrows or W/A/S/D: move under the road  |  SHIFT: faster",
    "The lid stays shut while you wait  |  Left mouse: pull somebody in",
    "E: go down into the sewer  |  G: jump out",
    "N: hold money out of the hole  |  Hold N: leave it on the ground",
}
local LAIR_HELP = {
    "IN THE SEWER  |  Arrows or W/A/S/D: walk  |  SHIFT: faster",
    "Whoever you pull in stands here, under the spell of the three lights",
    "Three tunnels lead on: to the hoard, the cistern and the engine room  |  E or G: back up, from anywhere",
}
local HELP = {
    "SPIDER  |  F3: transform  |  F2: settings  |  SPACE: leap  |  Walk at a wall: climb",
    "Right mouse (hold): swing on a web  |  CTRL: down on a thread  |  SHIFT: shorter",
    "Left mouse: bite  |  E: wrap up  |  G: web trap, between two things if there are any",
    "G at a tree or a wall, then G at another one: a web between them",
}

local MODEL_STATUS = {
    off = "3D model: comes with the spider", load = "3D model: loading", ask = "3D model: loading",
    ready = "3D model: ready", failed = "3D model: not loaded, drawing lines",
}

vise.ui.on_hud(function()
    local w, h = vise.ui.viewport_size()
    if Lair.black > 0 then vise.ui.draw_rect(0, 0, w, h, 0, 0, 0, Lair.black, 0) end
    Settings.hud(MODEL_STATUS[Body.stage()])
    Forms.hud()
    if spider ~= nil then
        Sketch.hud()
        vise.ui.draw_rect(w / 2 - 2, h / 2 - 2, 4, 4, AIM[1], AIM[2], AIM[3], 0.7, 2)
    end
    if help_left > 0 and (spider or jester) then
        local lines = spider and HELP or Lair.active() and LAIR_HELP or Lurk.active() and LURK_HELP or COSTUME_HELP
        vise.ui.draw_rect(24, 24, 580, 9 + 21 * #lines, 0, 0, 0, 0.6, 6)
        for i, line in ipairs(lines) do
            if jester and i == 1 and not Lurk.active() then line = string.format(line, COSTUMES[costume_id].name:upper()) end
            if jester and i == 3 and not Lurk.active() and not (COSTUMES[costume_id].balloon and set.balloon) then
                line = "He hides while you drive and comes back when you get out"
            end
            vise.ui.draw_text(34, 8 + i * 21, line, 1, 0.85, 0.75, 1)
        end
    end
    local word = notice_left > 0 and notice or Lurk.active() and not Lair.active() and Lurk.prey and "Left mouse: pull in"
    if word then
        vise.ui.draw_rect(w / 2 - 130, h * 0.62, 260, 26, 0, 0, 0, 0.6, 6)
        vise.ui.draw_text(w / 2 - 114, h * 0.62 + 5, word, 1, 0.85, 0.75, 1)
    end
end)

vise.on_unload(function()
    become_human("unload")
    leave_costume("unload")
    Body.unload()
    Net.unload()
    Zifir.unload()
    Pennywise.unload()
    Kasvet.unload()
    Lurk.unload()
    Lair.unload()
    Balloon.unload()
    Money.unload()
    if guard ~= nil then make_vulnerable(guard.ped) end
end)

vise.log("giant_spider: ready (F3)")
