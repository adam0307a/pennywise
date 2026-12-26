-- A fan of banknotes that a costume holds out in its right hand, or out of the manhole, or leaves on the
-- ground as a heap. Whoever is near comes for it, stands round it and stares, until it is put away.
-- Call from vise.on_tick or on_unload only.
--
-- The game does the walking: everybody is told once to follow to a place beside the player, or beside
-- the heap, and, once there, to stand still. They are not touched again while that goes well: what is set every frame
-- fights the game's own animation.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local Settings = require("@/settings")
local Sound = require("@/sound")
local call = Game.call
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Money = {}

local UP = { 0, 0, 1 }
local PED_ORIGIN = 1.0 -- people's origin above their soles, metres
local GRIP, FOOT = 0.095, 0.16 -- metres from the middle of the fan down to where the hand holds it, and to its lower end (model/money.py)
local HIGH = 5 -- metres: nobody comes from further up or down
local LOOK_EVERY = 0.3 -- seconds
local RUN_FROM, WALK_FROM = 9, 6 -- metres: from so far off they run, from so near they walk
local WALK, RUN = 1.0, 2.0 -- what the game calls these
local THERE, ALMOST, ALMOST_SECONDS = 0.55, 0.35, 1.5 -- metres from their place; or as near as this to the ring for so long
local AFTER = 1.6 -- metres further off than their ring: they go after it again
local AGAIN = 7 -- seconds until somebody on the way is told once more
local NEARER, STUCK_SECONDS, SULK = 0.5, 11, 20 -- who does not come this much nearer in that time gives up, for so long
local FACE_SECONDS, AWRY = 1.4, 0.9 -- turning to the money; radians off that are put right
local LET_BE = 1.35 -- times the reach: too far off, forgotten
local MOVE_SECONDS = 0.5 -- the fan goes from the hand to the hole and back in this time
local STORE, STORE_FAR = 14, 15 -- metres: how deep the fan waits, and how far it is left behind
local HOLD_SECONDS = 0.45 -- the key held this long leaves the money on the ground
local AHEAD, BESIDE, PICK_UP = 0.8, 0.3, 3.2 -- metres before him where he leaves it, or before the edge of the hole, and how near he must be to take it up again
local FALL_SECONDS = 0.35
local LEVEL = 0.75 -- the ground's normal points up at least this much
local OVER = 0.012 -- metres the heap lies over the ground, for no road is quite flat
local LEFT_BEHIND = 120 -- metres: further off the game forgets things and people
local OTHER_WAY = 2.5 -- seconds without coming nearer to the heap until somebody is told in another way
local STRAIGHT_MS, STRAIGHT_AGAIN = 6000, 5 -- how long the straight way holds, and when it is told again
local TELL_AFTER = 6 -- seconds until the log says how the first one does

local PIECES = { { model = "mn_fan_1" }, { model = "mn_fan_2" }, { model = "mn_fan_3" }, { model = "mn_heap_1" }, { model = "mn_heap_2" }, { model = "mn_heap_3" } }
local FAN, HEAP = { 1, 2, 3 }, { 4, 5, 6 }
local Set = Parts.new("money", "Money model, build 3", "money", PIECES)

-- Places round the player or the heap, in its own directions: { x, y, r }. It is the middle, y is ahead.
local PLACES = {}
for _, ring in ipairs({ { 1.6, 8, 0 }, { 2.6, 10, 0.3 } }) do
    for k = 0, ring[2] - 1 do
        local a = k / ring[2] * 2 * math.pi + ring[3]
        table.insert(PLACES, { ring[1] * math.sin(a), ring[1] * math.cos(a), ring[1] })
    end
end

local on = false
local clock, look_in, told = 0, 0, nil
local laid = nil -- the heap on the ground: { p, n, f, t }
local key_held, key_for = nil, nil -- seconds; "drop" what is in his hand, or call it "back" from far off
local dropping, picking = false, false -- to be done in the next update
local coming = {} -- handle -> { place, mode, at, run, best, since, near, straight }
local sulking = {} -- handle -> until when
local shown = nil -- { p, f, up, key, t }: where the fan is
local stored = {} -- group of pieces -> where it waits
local all, came, gave_up = 0, 0, 0 -- for the log
local first = nil -- { e, far, t }: how the first one does

local function count()
    local n = 0
    for _ in pairs(coming) do n = n + 1 end
    return n
end

-- Whether his hand is held out.
function Money.in_hand() return on and laid == nil end
function Money.count() return count() end

local function level(a, b)
    local x, y = a[1] - b[1], a[2] - b[2]
    return math.sqrt(x * x + y * y)
end

-- Gives somebody back to the game. `taken`: he is being pulled into the manhole, or lies there.
local function let_go(e, taken)
    coming[e] = nil
    if not Game.exists(e) or Game.kept[e] then return end
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", e, false)
    call("PED::SET_PED_KEEP_TASK", "h,b->", e, false)
    if taken or Game.dead(e) or Game.limp(e) or Game.riding(e) then return end
    call("TASK::CLEAR_PED_TASKS", "h,b->", e, true)
    call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", e, 40000.0, 0) -- wherever they like
end

local function let_all_go()
    local list = {}
    for e in pairs(coming) do table.insert(list, e) end
    for _, e in ipairs(list) do let_go(e) end
    first = nil
end

function Money.put_away()
    if on then
        vise.log(string.format("giant_spider: money away: %d wanted it, %d reached it, %d gave up", all, came, gave_up))
    end
    on, laid, key_held, dropping, picking = false, nil, nil, false, false
    let_all_go()
    sulking = {}
end

-- Takes it out. Returns why it cannot be.
local function take_out()
    if Set.stage() == "failed" then return "The money could not be loaded" end
    if Set.stage() ~= "ready" then return "The money is still loading" end
    on, look_in, told, all, came, gave_up = true, 0, false, 0, 0, 0
    return nil
end

-- The key, every frame. `pressed`: since the last frame, `down`: now. `at`: the player. A press takes the
-- money out, away again, or up from the ground; held, it is left on the ground. Returns something to tell.
function Money.key(pressed, down, at, dt)
    if pressed then
        key_held = 0
        if laid then
            key_for = "back"
            if level(laid.p, at) < PICK_UP then picking, key_held = true, nil end
        elseif on then
            key_for = "drop"
        else
            key_for = "out"
            local problem = take_out()
            if problem then
                key_held = nil
                return problem
            end
        end
        return nil
    end
    if key_held == nil then return nil end
    if not on then
        key_held = nil
    elseif not down then
        key_held = nil
        if key_for == "drop" then
            Money.put_away()
        elseif key_for == "back" and laid then
            return string.format("It lies %.0f m away. Hold N: take it back", level(laid.p, at))
        end
    else
        key_held = key_held + dt
        if key_held >= HOLD_SECONDS then
            key_held = nil
            if key_for == "back" then
                Money.put_away()
                return "You have the money back"
            end
            dropping = true
        end
    end
    return nil
end

-- When the models failed, choosing a costume again tries them again.
function Money.start()
    if Set.stage() == "failed" then Set.retry(true) end
end

local function world(place, at, f)
    return { at[1] + f[2] * place[1] + f[1] * place[2], at[2] - f[1] * place[1] + f[2] * place[2], at[3] }
end

-- The place that is easiest to reach for somebody at `p`; rather before the player than behind him.
local function choose(p, at, f)
    local best, cost = nil, math.huge
    for i, place in ipairs(PLACES) do
        local free = true
        for _, k in pairs(coming) do if k.place == i then free = false end end
        if free then
            local c = level(world(place, at, f), p) + (place[3] > 2 and 1.5 or 0) + 0.7 * (1 - place[2] / place[3])
            if c < cost then best, cost = i, c end
        end
    end
    return best
end

local way_out = buffer.create(80)

-- Sends somebody straight to a place, past nothing that is in between. The game wants the values as ten
-- numbers of eight bytes: where, how fast, for how many ms, and which way to look then (40000: any).
local function straight(e, p, run)
    buffer.fill(way_out, 0, 0)
    for i = 1, 3 do buffer.writef32(way_out, i * 4 - 4, p[i]) end
    buffer.writef32(way_out, 16, run and RUN or WALK)
    buffer.writei32(way_out, 20, STRAIGHT_MS)
    buffer.writef32(way_out, 32, 40000)
    local w = {}
    for i = 0, 9 do w[i + 1] = string.format("0x%08X%08X", buffer.readu32(way_out, i * 8 + 4), buffer.readu32(way_out, i * 8)) end
    call("TASK::TASK_GO_STRAIGHT_TO_COORD", "h,u64,u64,u64,u64,u64,u64,u64,u64,u64,u64->", e, w[1], w[2], w[3], w[4], w[5], w[6], w[7], w[8], w[9], w[10])
end

local function go(e, k, run)
    k.mode, k.run, k.at, k.near = "go", run, clock, 0
    local place = PLACES[k.place]
    if laid and k.straight then
        straight(e, world(place, add(laid.p, UP, PED_ORIGIN), laid.f), run)
        return
    end
    call("TASK::TASK_FOLLOW_TO_OFFSET_OF_ENTITY", "h,h,v3,f32,i32,f32,b,b,b,b,b->", e, laid and Set.handle(HEAP[1]) or Game.owner, place[1], place[2], 0.0,
        run and RUN or WALK, -1, 0.3, true, false, false, false, false)
end

-- The money is somewhere else now: whoever is on the way is told anew. Those who stand look for
-- themselves (mind).
local function moved()
    for e, k in pairs(coming) do
        k.best, k.since, k.straight = math.huge, 0, false
        if k.mode == "go" and Game.exists(e) then go(e, k, k.run) end
    end
end

-- Turns somebody to the money, from where he stands.
local function face(e, k, p, money)
    k.mode, k.at = "face", clock
    call("TASK::TASK_ACHIEVE_HEADING", "h,f32,i32->", e, math.atan2(-(money[1] - p[1]), money[2] - p[2]), math.floor(FACE_SECONDS * 1000))
end

local function call_over(e, p, at, f)
    local place = choose(p, at, f)
    if place == nil then return end
    local far = level(p, at)
    local k = { place = place, best = far, since = 0, near = 0 }
    coming[e], all = k, all + 1
    -- Or the game's own ideas, such as being afraid of a clown, come first.
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", e, true)
    call("PED::SET_PED_KEEP_TASK", "h,b->", e, true)
    call("TASK::CLEAR_PED_TASKS", "h,b->", e, true)
    go(e, k, far > RUN_FROM)
    if first == nil then first = { e = e, far = far, t = clock } end
end

-- Those who are on the way or there.
local function mind(e, k, at, f, money, taken, dt)
    local p = Game.exists(e) and Game.coords(e)
    if not p or Game.kept[e] then
        coming[e] = nil
        return
    end
    local far = level(p, at)
    if e == taken or Game.dead(e) or Game.limp(e) or Game.riding(e) or far > Settings.values.money * LET_BE + 3 or math.abs(p[3] - at[3]) > 2 * HIGH then
        let_go(e, e == taken)
        return
    end
    local ring = PLACES[k.place][3]
    if k.mode == "go" then
        if far < k.best - NEARER or far > k.best + 3 then k.best, k.since = far, 0 else k.since = k.since + dt end
        k.near = far < ring + ALMOST and k.near + dt or 0
        if level(p, world(PLACES[k.place], at, f)) < THERE or k.near > ALMOST_SECONDS then
            if not k.came then k.came, came = true, came + 1 end
            call("TASK::CLEAR_PED_TASKS", "h,b->", e, true)
            face(e, k, p, money)
        elseif k.since > STUCK_SECONDS then
            gave_up = gave_up + 1
            sulking[e] = clock + SULK
            let_go(e)
        elseif laid and k.since > OTHER_WAY and clock - k.at > OTHER_WAY then
            -- It is not known whether the game lets people follow to a thing.
            k.straight = not k.straight
            if not laid.told then
                laid.told = true
                vise.log(string.format("giant_spider: money: somebody came no nearer to the heap, now %s", k.straight and "sent straight" or "told to follow"))
            end
            go(e, k, k.run)
        elseif k.run and far < WALK_FROM or not k.run and far > RUN_FROM or clock - k.at > (laid and k.straight and STRAIGHT_AGAIN or AGAIN) then
            go(e, k, far > (k.run and WALK_FROM or RUN_FROM))
        end
    elseif far > ring + AFTER then
        local before = k.place
        k.place = nil
        k.place = choose(p, at, f) or before
        k.best, k.since = far, 0
        go(e, k, far > RUN_FROM)
    elseif k.mode == "face" then
        if clock - k.at > FACE_SECONDS then
            k.mode = "stand"
            call("TASK::TASK_STAND_STILL", "h,i32->", e, -1) -- or they walk on; -1: for good
        end
    else
        local h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", e)
        local way = { money[1] - p[1], money[2] - p[2], 0 }
        if h and len(way) > 0.3 and dot(norm(way), { -math.sin(h), math.cos(h), 0 }) < math.cos(AWRY) and clock - k.at > FACE_SECONDS + 1.5 then
            face(e, k, p, money)
        end
    end
end

-- Whoever sees it for the first time, the nearest first.
local function look_around(at, f, taken)
    local list = {}
    for _, e in ipairs(Game.peds()) do
        if not coming[e] and e ~= taken and (sulking[e] or 0) < clock and Game.exists(e) then
            local p = Game.coords(e)
            local far = p and level(p, at)
            if far and far < Settings.values.money and math.abs(p[3] - at[3]) < HIGH and not Game.dead(e) and not Game.riding(e) and not Game.limp(e)
                and call("PED::IS_PED_HUMAN", "h->b", e) ~= false
                -- Those the game's story needs are left alone.
                and call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", e) ~= true then
                table.insert(list, { e = e, p = p, far = far })
            end
        end
    end
    table.sort(list, function(a, b) return a.far < b.far end)
    local n = count()
    for i = 1, math.min(#list, Settings.values.people - n) do call_over(list[i].e, list[i].p, at, f) end
end

local function reveal(group, on_)
    for _, piece in ipairs(group) do Set.show_piece(piece, on_) end
end

-- Pieces that are not needed wait under the ground near the player.
local function store(group, at)
    if stored[group] and len(sub(stored[group], at)) < STORE_FAR then return end
    stored[group] = at
    reveal(group, false)
    for _, piece in ipairs(group) do Set.place(piece, add(at, UP, -STORE), { 1, 0, 0 }, { 0, 1, 0 }, UP) end
end

local function put(group, p, f, up)
    for _, piece in ipairs(group) do Set.place(piece, p, cross(f, up), f, up) end
    reveal(group, true)
    stored[group] = nil
end

-- Leaves it on the ground before him. Returns why it cannot be.
local function lay(at, f, spot)
    local from = spot.key == "hole" and add(add(spot.p, spot.f, BESIDE), UP, 0.3) or add(at, f, Game.ray(at, add(at, f, AHEAD + 0.5)) and 0 or AHEAD)
    local p, n = Game.ray(from, add(from, UP, -2.2))
    if p == nil or n[3] < LEVEL then return "Not here: the ground is not flat" end
    if Game.water(add(p, UP, 0.1), 3) then return "Not in the water" end
    laid = { p = add(p, n, OVER), n = n, f = Gait.along(f, n) or f, t = 0 }
    -- At once, though it is seen only when the fan has come down: people are told to go to it.
    for _, piece in ipairs(HEAP) do Set.place(piece, laid.p, cross(laid.f, n), laid.f, n) end
    first = nil
    moved()
    vise.log("giant_spider: money left on the ground")
    return nil, "The money stays here"
end

-- The fan falls, then the heap lies there.
local function lie(at, dt)
    laid.t = laid.t + dt
    if laid.t < FALL_SECONDS and shown then
        local share = laid.t / FALL_SECONDS
        local up = norm(add(shown.up, sub(laid.f, shown.up), share))
        local y = add(shown.f, sub(laid.n, shown.f), share)
        y = norm(add(y, up, -dot(y, up)))
        put(FAN, add(shown.p, sub(laid.p, shown.p), share * share), y, up)
        return
    end
    if shown then
        shown = nil
        Sound.play("money", laid.p)
        put(HEAP, laid.p, laid.f, laid.n)
    end
    reveal(HEAP, true)
    stored[HEAP] = nil
    reveal(FAN, false)
    store(FAN, at)
end

local function draw(spot, dt)
    if shown == nil then shown = { p = spot.p, f = spot.f, up = spot.up, key = spot.key, t = 0 } end
    if shown.key ~= spot.key then shown.key, shown.t = spot.key, MOVE_SECONDS end
    shown.t = math.max(0, shown.t - dt)
    local share = shown.t <= 0 and 1 or math.min(1, dt / shown.t)
    shown.p = add(shown.p, sub(spot.p, shown.p), share)
    shown.f = norm(add(shown.f, sub(spot.f, shown.f), share))
    shown.up = norm(add(shown.up, sub(spot.up, shown.up), share))
    -- He waves it a little.
    local side = norm(cross(shown.f, shown.up))
    local up = norm(add(shown.up, side, 0.13 * math.sin(clock * 3.1)))
    local y = norm(add(shown.f, up, -dot(shown.f, up)))
    put(FAN, add(shown.p, up, GRIP), y, up)
end

-- Every frame.
function Money.tick(dt)
    Set.tick(dt)
    clock = clock + dt
end

-- Every frame while a costume is worn. `at`: the player, `f`: where he looks, level. `spot`: where the
-- fan is held: { p, f, up, key }, or nil when he cannot hold it now. `taken`: who is being pulled into
-- the manhole. Returns something to tell the player.
function Money.update(at, f, spot, taken, dt)
    Set.want(at)
    if Set.stage() ~= "ready" then return nil end
    if on and not Set.ready(dt) then
        Money.put_away()
        stored = {}
        return nil
    end
    local word = nil
    if laid and level(laid.p, at) > LEFT_BEHIND then
        Money.put_away()
        word = "The money was too far away, it is gone"
    elseif picking and laid and spot then
        shown = { p = add(laid.p, UP, 0.1), f = spot.f, up = spot.up, key = "ground", t = 0 }
        laid = nil
        Sound.play("money", spot.p)
        moved()
    elseif dropping and on and laid == nil then
        local problem, done = "Not now", nil
        if spot and shown then problem, done = lay(at, f, spot) end
        word = problem or done
    end
    picking, dropping = false, false
    if not on or spot == nil and laid == nil then
        shown = nil
        if next(coming) then let_all_go() end
        reveal(FAN, false)
        reveal(HEAP, false)
        store(FAN, at)
        store(HEAP, at)
        return word
    end
    local money = nil
    if laid then
        lie(at, dt)
        at, f, money = add(laid.p, UP, PED_ORIGIN), laid.f, laid.p
    else
        if shown == nil then Sound.play("money", spot.p) end
        draw(spot, dt)
        reveal(HEAP, false)
        store(HEAP, at)
        money = shown.p
    end
    look_in = look_in - dt
    if look_in > 0 then return word end
    local list = {}
    for e, k in pairs(coming) do table.insert(list, { e, k }) end
    for _, one in ipairs(list) do mind(one[1], one[2], at, f, money, taken, LOOK_EVERY - look_in) end
    look_in = LOOK_EVERY
    look_around(at, f, taken)
    if first and clock - first.t > TELL_AFTER then
        local p = first.e and Game.exists(first.e) and Game.coords(first.e)
        if p then vise.log(string.format("giant_spider: money: the first was %.1f m away, %.0f s later %.1f m", first.far, TELL_AFTER, level(p, at))) end
        first = { t = math.huge }
    end
    if told then return word end
    told = true
    local n = count()
    vise.log(string.format("giant_spider: money out: %d people want it", n))
    return word or n == 0 and "Nobody is near enough to see it" or n == 1 and "Somebody wants the money" or n .. " people want the money"
end

-- No costume is worn.
function Money.idle()
    if on or next(coming) then Money.put_away() end
    if Set.stage() ~= "off" then Money.remove() end
end

function Money.remove()
    Money.put_away()
    shown, stored = nil, {}
    Set.remove()
end

function Money.unload()
    Money.remove()
    Set.unload()
end

-- How high over the ground it is held when its lower end stands there.
Money.FOOT = FOOT - GRIP

return Money
