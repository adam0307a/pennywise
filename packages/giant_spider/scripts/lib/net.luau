-- The spider's web traps: stretched between two things or lying on the ground, and the people who
-- stick to them. Call from vise.on_tick or on_unload only. Where a web goes: span.luau; how it
-- looks: model/web.py.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local Settings = require("@/settings")
local Sound = require("@/sound")
local Span = require("@/span")
local call = Game.call
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Net = {}

local UP = { 0, 0, 1 }
local SILK, AIM = { 0.92, 0.94, 0.98 }, { 1, 1, 1 }
local RANGE, NEAR = 35, 5.5 -- metres: how far he shoots; on ground nearer than this a web always lies
local AHEAD = 12 -- where a web is tried when he aims at the sky
local FIRST_SECONDS, FIRST_FAR = 25, 50 -- how long the first end waits for the second, and how far he may go
local HELP = { 1.3, -1.3, 2.6, -2.6, 3.9, -3.9, 5.2, -5.2 } -- degrees beside the aim where a tree may be
local SECONDS, MOST = 180, 3
local SHOOT, WEAVE = 0.3, 0.09 -- seconds: the ropes fly out; one cell after the other
local TREMBLE, CALM, QUIVER = 0.06, 2.2, 13 -- metres, and how fast it ends and goes

local STUCK_MOST = 6
local TOUCH = 0.35 -- metres from the web that count as touching it
local BESIDE = 0.2 -- how far from the web's plane somebody hangs; model/web.py: WEB_AT
local LIFT = 0.22 -- and how far off the ground
local PULL = 0.25 -- seconds until they hang there
local APART = 0.62 -- metres between two of them
local FEET_AT = -0.62 -- as in model/web.py
local WADE_LEAST, WADE_MOST = 0.3, 1.2 -- seconds somebody still walks on a web that lies
local KNEE = 1.7 -- metres over a lying web that still are in it
local PACE = 0.25 -- of those who are in it but do not stick
local CAR_DEEP, CAR_HIGH, BRAKE, HARD_BRAKE = 2.5, 2.5, 4, 7
local HEARD = 0.5

local webs = {} -- what Span gives, and { left, set, pieces, t, shake, lines, still, hidden }
local old = {} -- piece sets that are still being cleared away
local first = nil -- one end of a web to be: { at, n, t }
local stuck = {} -- ped -> { web, slot, from, to, f, t, put, check }
local wading = {} -- ped -> { t, sticks }: on a web that lies
local slowed = {} -- ped -> true
local seen = {} -- ped -> where they were a frame ago
local again = false -- the models failed: try them again
local all_stuck = 0

-- The silk round those who stick: four pieces for each, made beforehand.
local SILKS = {}
for _ = 1, STUCK_MOST do
    for _, model in ipairs({ "wb_grip", "wb_feet", "wb_wrap_1", "wb_wrap_2" }) do table.insert(SILKS, { model = model }) end
end
local Silk = Parts.new("silk", "Silk model, build 1", "web", SILKS, 6)

local function count(map)
    local n = 0
    for _ in pairs(map) do n = n + 1 end
    return n
end

function Net.count() return #webs end
-- Whether somebody sticks to a web.
function Net.holds(e) return stuck[e] ~= nil end

-- Where `at` is, seen from a web: across, through, up.
local function inside(web, at)
    local d = sub(at, web.at)
    return dot(d, web.x), dot(d, web.y), dot(d, web.z)
end

-- Whether a place is in a web, `deep` metres before or behind it, `high` over it.
local function within(web, at, deep, high)
    local x, y, z = inside(web, at)
    if web.lying then return math.abs(y) < high and x * x + z * z < web.half * web.half end
    if math.abs(y) > deep or math.abs(x) > web.half then return false end
    for _, orb in ipairs(web.orbs) do
        local over = at[3] - orb.at[3]
        if math.abs(x - orb.off) <= web.half / #web.orbs and over < orb.b + 0.3 and over > -orb.b - (web.low and 1 or 0.3) then return true end
    end
    return false
end

local function let_go(e)
    local s = stuck[e]
    stuck[e] = nil
    if s and Silk.stage() == "ready" then for k = 1, 4 do Silk.show_piece(s.slot * 4 - 4 + k, false) end end
    if not Game.exists(e) then return end
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, false)
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", e, true)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", e, false)
    call("PED::SET_PED_KEEP_TASK", "h,b->", e, false)
    if Game.dead(e) or Game.kept[e] then return end
    call("TASK::CLEAR_PED_TASKS", "h,b->", e, true)
    call("TASK::TASK_WANDER_STANDARD", "h,f32,i32->", e, 40000.0, 0) -- wherever they like
end

local function free_slot()
    local taken = {}
    for _, s in pairs(stuck) do taken[s.slot] = true end
    for slot = 1, STUCK_MOST do if not taken[slot] then return slot end end
    return nil
end

-- Where in a standing web somebody at `at` hangs, on the side `side` of it; nil when there is no room.
local function place_in(web, at, side)
    local x, _, _ = inside(web, at)
    local orb = web.orbs[1]
    for _, o in ipairs(web.orbs) do if math.abs(x - o.off) < math.abs(x - orb.off) then orb = o end end
    local z = at[3] + (web.low and LIFT or 0)
    local wide = math.max(0.1, Span.wide(orb, z - orb.at[3]) - 0.25)
    x = math.max(orb.off - wide, math.min(orb.off + wide, x))
    for i = 0, 12 do
        local aside = math.ceil(i / 2) * APART * (i % 2 == 0 and -1 or 1) -- 0, then ever further to both sides
        local there = add(add(web.at, web.x, x + aside), web.y, side * BESIDE)
        there[3] = z
        local room = math.abs(x + aside - orb.off) <= wide + 0.01
        for _, s in pairs(stuck) do
            if s.web == web and len(sub(s.to, there)) < APART - 0.02 then room = false end
        end
        if room then return there end
    end
    return nil
end

-- Holds somebody for good. `side`: from where they came into a standing web.
local function stick(web, e, at, side)
    local slot = free_slot()
    local to = web.lying and at or slot and place_in(web, at, side)
    if slot == nil or to == nil then return false end
    -- On their feet, and minding nothing; the same commands as in lair.luau.
    call("PED::SET_PED_CAN_RAGDOLL", "h,b->", e, false)
    call("PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", e, true)
    call("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h,b,b->", e, true, true)
    call("TASK::TASK_STAND_STILL", "h,i32->", e, -1)
    call("PED::SET_PED_KEEP_TASK", "h,b->", e, true)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", e, true)
    local f
    if web.lying then
        local heading = call("ENTITY::GET_ENTITY_HEADING", "h->f32", e) or 0 -- radians
        f = { -math.sin(heading), math.cos(heading), 0 }
    else
        f = { -side * web.y[1], -side * web.y[2], 0 }
        call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", e, 0, 0, math.atan2(-f[1], f[2]), 2, true)
    end
    stuck[e] = { web = web, slot = slot, from = at, to = to, f = f, t = 0, check = 0 }
    if slowed[e] then
        slowed[e] = nil
        Game.pace(e, 1)
    end
    wading[e] = nil
    web.shake = 1
    all_stuck = all_stuck + 1
    Sound.play("wrap", to, HEARD)
    vise.log(string.format("giant_spider: somebody sticks to the web (%d now, %d in all)", count(stuck), all_stuck))
    return true
end

-- Those who hang there: brought to their place once, then left alone, or they would tremble.
local function update_stuck(dt)
    local ready = Silk.ready(dt)
    for e, s in pairs(stuck) do
        s.t, s.check = s.t + dt, s.check - dt
        local gone = not Game.exists(e)
        if not gone and s.check <= 0 then
            s.check = 0.25
            local at = Game.coords(e)
            -- Dead: hangs no longer. Far away: another mod has them.
            gone = Game.dead(e) or at == nil or s.arrived and len(sub(at, s.to)) > 1.5
        end
        if gone then
            let_go(e)
        else
            if not s.arrived then
                local share = math.min(1, s.t / PULL)
                s.arrived = share == 1
                if not s.web.lying then
                    local at = add(s.from, sub(s.to, s.from), share * (2 - share))
                    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", e, at[1], at[2], at[3], false, false, false, 0)
                end
            end
            if not ready then
                s.put = false
            elseif s.arrived and not s.put then
                s.put = true
                local r = cross(s.f, UP)
                for k = 1, 4 do
                    local piece = s.slot * 4 - 4 + k
                    local wanted = k > 2 or (k == 2) == (s.web.lying == true)
                    if wanted then Silk.place(piece, k == 2 and add(s.to, UP, FEET_AT) or s.to, r, s.f, UP) end
                    Silk.show_piece(piece, wanted)
                end
            end
        end
    end
end

-- Who touches a web, and what becomes of them.
local function update_people(dt, people, busy)
    local slow, wade = {}, {}
    for _, p in ipairs(people) do
        local e = p.e
        local close = nil
        for _, web in ipairs(webs) do
            if len(sub(p.at, web.at)) < web.half + 6 then close = web end
        end
        local at = close and not stuck[e] and Game.exists(e) and Game.coords(e)
        if at then
            local before = seen[e] or p.at
            seen[e], p.at = at, at
            for _, web in ipairs(webs) do
                if stuck[e] or busy[e] then break end
                -- Those the game needs for its story are only held up, and so are animals.
                local sticks = p.sticks
                if sticks == nil then
                    sticks = call("PED::IS_PED_HUMAN", "h->b", e) ~= false and call("ENTITY::IS_ENTITY_A_MISSION_ENTITY", "h->b", e) ~= true
                    p.sticks = sticks
                end
                if web.lying then
                    if within(web, at, 0, KNEE) then
                        slow[e] = true
                        local w = wading[e] or { t = 0, sticks = WADE_LEAST + math.random() * (WADE_MOST - WADE_LEAST) }
                        w.t, wade[e] = w.t + dt, w
                        if sticks and w.t >= w.sticks and stick(web, e, at) then slow[e], wade[e] = nil, nil end
                    end
                else
                    local _, y0 = inside(web, before)
                    local _, y1 = inside(web, at)
                    local touches = math.abs(y1) < TOUCH or y0 * y1 < 0 and math.abs(y0) < 4 and math.abs(y1) < 4
                    if touches and within(web, at, 4, 0) then
                        if not (sticks and stick(web, e, at, y0 >= 0 and 1 or -1)) then slow[e] = true end
                    end
                end
            end
        else
            seen[e] = nil
        end
    end
    wading = wade
    for e in pairs(slowed) do
        if not slow[e] then
            slowed[e] = nil
            if Game.exists(e) then Game.pace(e, 1) end
        end
    end
    for e in pairs(slow) do
        slowed[e] = true
        Game.pace(e, PACE)
    end
end

local function update_cars(dt, cars)
    for _, e in ipairs(cars) do
        local at = Game.exists(e) and Game.coords(e)
        for _, web in ipairs(webs) do
            if at and within(web, at, CAR_DEEP, CAR_HIGH) then
                local v = Game.velocity(e)
                local keep = math.exp(-(web.lying and BRAKE or HARD_BRAKE) * dt)
                if len(v) > 1.5 then
                    Game.set_velocity(e, { v[1] * keep, v[2] * keep, v[3] })
                    if not web.lying then web.shake = 1 end
                end
                break
            end
        end
    end
end

-- Whether a vehicle at `at` could reach a web before the next look.
function Net.near(at)
    for _, web in ipairs(webs) do
        if len(sub(at, web.at)) < web.half + 21 then return true end
    end
    return false
end

local function drop(web)
    for e, s in pairs(stuck) do if s.web == web then let_go(e) end end
    if web.set then
        web.set.remove()
        table.insert(old, web.set)
        web.set = nil
    end
    for i = #webs, 1, -1 do if webs[i] == web then table.remove(webs, i) end end
end

-- The 3D web. Its ropes fly out first, then it is woven from the middle outwards; after that it is
-- only moved when it trembles.
local function show(web, dt, pos, slot)
    if not Settings.values.model then
        if web.set then
            web.set.remove()
            table.insert(old, web.set)
            web.set = nil
        end
        web.ready = false
        return
    end
    if web.set == nil then
        web.pieces = web.pieces or Span.pieces(web)
        -- Every size is tried on its own: a size nobody has seen yet may still be bad.
        web.set = Parts.new("web " .. web.size, "Web model " .. web.size .. ", build 1", "web", web.pieces, 6)
        if again then
            web.set.retry(true)
            again = false
        end
    end
    -- Every web's pieces come up at a place of their own.
    web.set.want({ pos[1] + (slot - 2) * 30, pos[2] + 25, pos[3] })
    web.ready = web.set.ready(dt)
    if not web.ready then
        web.t, web.still = 0, false
        return
    end
    web.t = web.t + dt
    web.shake = web.shake * math.exp(-CALM * dt)
    if web.shake < 0.03 then web.shake = 0 end
    if web.still and web.shake == 0 then return end
    local off = web.lying and 0 or TREMBLE * web.shake * math.sin(web.t * QUIVER)
    local out, all = math.min(1, web.t / SHOOT), true
    for i, p in ipairs(web.pieces) do
        local on = p.rope or web.t > SHOOT + p.first * WEAVE
        local at = p.rope and add(p.orb.at, sub(p.at, p.orb.at), out) or p.at
        if on then web.set.place(i, add(at, web.y, off), p.r, p.f, p.u) end
        web.set.show_piece(i, on == true)
        all = all and on
    end
    web.still = all and out == 1 and web.shake == 0
end

local function start(web)
    while #webs >= MOST do drop(webs[1]) end
    web.left, web.t, web.shake, web.ready, web.lines = SECONDS, 0, 0, false, Span.lines(web)
    web.id = 1
    for _ = 1, MOST do
        for _, w in ipairs(webs) do if w.id == web.id then web.id = web.id + 1 end end
    end
    table.insert(webs, web)
    Sound.play("trap", web.at)
    local ropes = 0
    for _, orb in ipairs(web.orbs) do ropes = ropes + #orb.ropes end
    web.size = web.orbs[1].size
    vise.log(string.format("giant_spider: web %s, %.1f m wide, size %s x%d, %d ropes", web.lying and "laid down" or "stretched", web.half * 2, web.size, #web.orbs, ropes))
end

local function stretch(a, na, b, nb)
    local web, why = Span.between(Game.ray, a, na, b, nb)
    if web then start(web) end
    return web ~= nil, why
end

-- Whether what is at `at` stands up: not a kerb or a step.
local function tall(at, n)
    if math.abs(n[3]) > 0.7 then return false end
    for _, h in ipairs({ 1, -1 }) do
        local p = add(at, UP, h)
        if Game.ray(add(p, n, 0.5), add(p, n, -0.7)) then return true end
    end
    return false
end

-- The other end, near where he aims: a trunk is thin.
local function second(s, from, dir)
    local why = nil
    for i = 0, #HELP do
        local a = math.rad(HELP[i] or 0)
        local c, k = math.cos(a), math.sin(a)
        local d = { dir[1] * c - dir[2] * k, dir[1] * k + dir[2] * c, dir[3] }
        local at, n = Game.ray(from, add(from, d, RANGE))
        if at and tall(at, n) then
            local apart = sub(at, first.at)
            if i == 0 and len(apart) < 3 and dot(n, first.n) > 0.9 and math.abs(dot(apart, n)) < 0.3 then
                start(Span.lying(at, n)) -- twice on the same wall: there
                first = nil
                return nil
            end
            local done, problem = stretch(first.at, first.n, at, n)
            if done then
                first = nil
                return nil
            end
            why = why or problem
        end
    end
    if why == nil and first.missed then -- the second time he means the ground
        first = nil
        return Net.press(s, from, dir)
    end
    first.missed = why == nil
    return why or "Aim at a tree or a wall"
end

-- The key. `from`, `dir`: the aim. Returns a notice or nil.
function Net.press(s, from, dir)
    if first then return second(s, from, dir) end
    local at, n = Game.ray(from, add(from, dir, RANGE))
    if at and n[3] <= 0.7 then
        if tall(at, n) then
            first = { at = at, n = n, t = 0 }
            Sound.play("web", s.pos)
            vise.log(string.format("giant_spider: web: one end is fixed, %.1f m away", len(sub(at, s.pos))))
            return "Aim at the other side, press G"
        end
        -- A kerb: what is meant is the ground there.
        if n[3] > -0.7 then
            local floor, up = Game.ray(add(add(at, n, 0.3), UP, 1), add(add(at, n, 0.3), UP, -2))
            if floor then at, n = floor, up end
        end
    end
    local level = at and n[3] > 0.7
    if at == nil or level and len(sub(at, s.pos)) > NEAR then
        local flat = Gait.along(dir, UP) or s.fwd
        local q = level and add(at, UP, 2) or add(add(s.pos, flat, AHEAD), UP, 0.5)
        local a, na, b, nb = Span.sides(Game.ray, q, dir)
        if a and stretch(a, na, b, nb) then return nil end
        if a == nil then vise.log(string.format("giant_spider: web: %d places to the left, %d to the right", na, b)) end
    end
    if at == nil then at, n = Game.ray(s.pos, add(s.pos, s.n, -4)) end
    if at == nil then return "No surface for a trap" end
    start(Span.lying(at, n))
    return nil
end

-- One frame as a spider. `people`: { e, at }, `cars`: vehicles near a web, `busy`: people who are wrapped up.
function Net.update(dt, s, people, cars, busy)
    if first then
        first.t = first.t + dt
        if first.t > FIRST_SECONDS or len(sub(first.at, s.pos)) > FIRST_FAR then first = nil end
    end
    for i = #webs, 1, -1 do
        webs[i].left = webs[i].left - dt
        if webs[i].left <= 0 then drop(webs[i]) end
    end
    for _, web in ipairs(webs) do show(web, dt, s.pos, web.id) end
    if #webs > 0 and Settings.values.model then
        Silk.want({ s.pos[1], s.pos[2] - 25, s.pos[3] })
    elseif Silk.stage() ~= "off" and (Silk.stage() ~= "failed" or not Settings.values.model) then
        Silk.remove()
    end
    update_people(dt, people, busy)
    update_cars(dt, cars)
    update_stuck(dt)
end

-- Looks which webs are out of sight: lines are drawn over everything. `hidden`: a place -> true or false.
function Net.look(hidden)
    for _, web in ipairs(webs) do web.hidden = not web.ready and hidden(add(web.at, web.y, 0.4)) end
end

-- Adds what is drawn as lines: a web that has no model yet, and the thread to its first end.
function Net.draw(s, camera, range, strands, marks)
    for _, web in ipairs(webs) do
        if not web.ready and not web.hidden and len(sub(web.at, camera)) < range then
            for _, points in ipairs(web.lines) do table.insert(strands, { points = points, width = 0.04, color = SILK }) end
        end
    end
    if first then
        table.insert(strands, { points = { Gait.to_world(s, 0, -2.6, 0.15), first.at }, width = 0.05, color = SILK })
        table.insert(marks, { at = first.at, size = 0.2, color = AIM })
    end
end

-- Every frame, also as a human: clears away what is left of old webs.
function Net.tick(dt)
    Silk.tick(dt)
    for _, web in ipairs(webs) do if web.set then web.set.tick(dt) end end
    for i = #old, 1, -1 do
        old[i].tick(dt)
        if old[i].gone() then table.remove(old, i) end
    end
end

-- Becoming a spider tries models again that have failed.
function Net.retry()
    again = true
    if Silk.stage() == "failed" then Silk.retry(true) end
end

-- Takes all webs away and lets everybody go.
function Net.clear()
    while #webs > 0 do drop(webs[1]) end
    for e in pairs(stuck) do let_go(e) end
    for e in pairs(slowed) do if Game.exists(e) then Game.pace(e, 1) end end
    slowed, wading, seen, first = {}, {}, {}, nil
    if Silk.stage() ~= "off" then Silk.remove() end
end

function Net.unload()
    Net.clear()
    for _, set in ipairs(old) do set.unload() end
    Silk.unload()
    old = {}
end

return Net
