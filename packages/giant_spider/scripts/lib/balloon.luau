-- A red balloon on a string, held in a costume's left hand. From time to time, or when the player
-- asks for it, he lets it go: it rises, and after a while he blows up another one.
-- Call from vise.on_tick or on_unload only.
--
-- The string is a chain of points, each PIECE away from the next; the first is the balloon's knot.
-- The hand holds one place of the chain. There are two balloons, so one may still be in the sky
-- while the next is in his hand.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local Sound = require("@/sound")
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Balloon = {}

local UP = { 0, 0, 1 }
local PIECE, PIECES = 0.16, 6 -- the string (model/balloon.py)
local OUT = 5 -- so many pieces are above the hand; the rest hangs out of it
local MIDDLE, RADIUS = 0.23, 0.18 -- metres from the knot to the balloon's middle, and from there to its skin
-- Upwards, metres a second squared, and how fast the air slows it. A balloon weighs next to nothing:
-- held it pulls straight up and hardly swings; free it rises PULL / AIR metres a second.
local HELD_PULL, HELD_AIR = 55, 12
local FREE_PULL, FREE_AIR = 6.6, 3
local STRING_FALLS, STRING_AIR = -2.5, 2.5
local GIVES = 0.25 -- the balloon's share when it and its string are pulled together
local STEP, ROUNDS = 1 / 60, 8 -- seconds; how often the lengths are put right in each
local BLOW_SECONDS, OUT_SPEED = 0.8, 3.5 -- blowing it up; pieces of string a second let out after that
local FIRST_AFTER = 1.5 -- seconds after he has appeared
local KEEP_LEAST, KEEP_MOST = 40, 80 -- seconds until he lets it go by himself
local NEXT_LEAST, NEXT_MOST = 5, 8 -- and until he blows up the next one
local FLY_SECONDS, FLY_FAR = 22, 130 -- a free one is gone after this
local EARLY = 9 -- or already after this long when both are needed
local UNDER_SECONDS = 5 -- a free one that is caught under a roof bursts
local JUMP = 2.5 -- metres: when the hand is this far off all at once, everything comes along
local BODY, HEAD_ROOM, SOFT = 0.42, 0.85, 0.3 -- metres kept from the middle of the body; up to this far over the head bone
local STORE, STORE_FAR = 14, 15 -- metres: how deep what is not needed waits, and how far it is left behind
local LET_GO_ARM = 0.7 -- the arm stays up this long after he has let go

local PUFFS = { "bl_puff_a", "bl_puff_b", "bl_puff_c" }
local SPEC = {}
for _, model in ipairs(PUFFS) do table.insert(SPEC, { model = model }) end

-- `state`: nil: not there, "blow", "held" or "free", for `t` seconds; `p`, `v`: the points and their
-- speeds; `out`: pieces of string above the hand; `wall`: what it would touch; `full`: its first piece.
local kits = {}
for k = 1, 2 do
    kits[k] = { full = #SPEC + 1, seed = k * 2.4 }
    table.insert(SPEC, { model = "bl_balloon" })
    for _ = 1, PIECES do table.insert(SPEC, { model = "bl_string" }) end
end
local Set = Parts.new("balloon", "Balloon model, build 1", "balloon", SPEC)

local clock = 0
local next_in, keep, arm = FIRST_AFTER, 0, 0
local last_hand = nil
local stored = nil -- where what is not needed waits

local function between(a, b) return a + math.random() * (b - a) end

local function hide(kit)
    kit.state = nil
    for i = 0, PIECES do Set.show_piece(kit.full + i, false) end
end

local function hide_puffs()
    for i = 1, #PUFFS do Set.show_piece(i, false) end
end

local function held()
    for _, kit in ipairs(kits) do if kit.state == "blow" or kit.state == "held" then return kit end end
end

-- One that can be blown up: not in use, or so high up that it is not missed.
local function spare()
    local best = nil
    for _, kit in ipairs(kits) do
        if kit.state == nil then return kit end
        if kit.state == "free" and kit.t > EARLY and (best == nil or kit.t > best.t) then best = kit end
    end
    return best
end

-- He should hold his arm up.
function Balloon.raised() return held() ~= nil or arm > 0 end

function Balloon.held() return held() ~= nil end

-- A costume has been put on. When the models failed, choosing one again tries them again.
function Balloon.start()
    next_in, last_hand = FIRST_AFTER, nil
    if Set.stage() == "failed" then Set.retry(true) end
end

function Balloon.let_go()
    local kit = held()
    if kit == nil then return end
    if kit.state == "blow" and kit.t < BLOW_SECONDS then
        hide_puffs()
        hide(kit)
        return
    end
    kit.state, kit.t, kit.under = "free", 0, 0
    next_in, arm = between(NEXT_LEAST, NEXT_MOST), LET_GO_ARM
    vise.log("giant_spider: let the balloon go")
end

local function blow_up(hand)
    local kit = spare()
    if kit == nil then return end
    hide(kit)
    kit.state, kit.t, kit.out, kit.spin, kit.wall = "blow", 0, 0, math.random() * 6, nil
    kit.p, kit.v = {}, {}
    for i = 1, PIECES + 1 do
        kit.p[i], kit.v[i] = add(hand, UP, -(i - 1) * PIECE), { 0, 0, 0 }
    end
    keep = between(KEEP_LEAST, KEEP_MOST)
    Sound.play("blow", hand)
end

local function middle(kit) return add(kit.p[1], norm(sub(kit.p[1], kit.p[2])), MIDDLE) end

-- Moves the knot so that the balloon's middle does not get into walls, ceilings or the body.
local function keep_out(kit, body)
    local p, m = kit.p[1], middle(kit)
    local w = kit.wall
    if w then
        local deep = RADIUS - dot(sub(m, w.p), w.n)
        if deep > 0 then for k = 1, 3 do p[k] = p[k] + w.n[k] * deep end end
    end
    local below = body and body[3] + HEAD_ROOM - m[3] or 0
    if below > 0 then
        local room = BODY * math.min(1, below / SOFT) -- not all at once when it comes from above
        local x, y = m[1] - body[1], m[2] - body[2]
        local far = math.sqrt(x * x + y * y)
        if far < room and far > 1e-3 then
            local push = (room - far) / far
            p[1], p[2] = p[1] + x * push, p[2] + y * push
        end
    end
end

-- One small step. `hand`: where the string is held, or nil.
local function step(kit, h, hand, body)
    local old = {}
    local t = clock + kit.seed
    local wind = { 0.5 * math.sin(0.7 * t) + 0.25 * math.sin(1.9 * t + 1), 0.5 * math.sin(0.9 * t + 2) + 0.25 * math.sin(1.6 * t), 0 }
    for i = 1, PIECES + 1 do
        local p, v = kit.p[i], kit.v[i]
        old[i] = { p[1], p[2], p[3] }
        local up, slow = STRING_FALLS, STRING_AIR
        if i == 1 then up, slow = hand and HELD_PULL or FREE_PULL, hand and HELD_AIR or FREE_AIR end
        local share = math.exp(-slow * h)
        v[3] = v[3] + up * h
        for k = 1, 3 do
            v[k] = wind[k] + (v[k] - wind[k]) * share
            p[k] = p[k] + v[k] * h
        end
    end
    local at = math.min(PIECES, math.floor(kit.out) + 1)
    local f = kit.out - (at - 1)
    local a, b = 1 - f, f
    local whole = a * a + b * b
    for _ = 1, ROUNDS do
        for i = 1, PIECES do
            local p, q = kit.p[i], kit.p[i + 1]
            local x, y, z = q[1] - p[1], q[2] - p[2], q[3] - p[3]
            local l = math.sqrt(x * x + y * y + z * z)
            if l > 1e-6 then
                local mine = i == 1 and (hand and GIVES or 0) or 0.5
                local d = (l - PIECE) / l
                p[1], p[2], p[3] = p[1] + x * d * mine, p[2] + y * d * mine, p[3] + z * d * mine
                d = d * (1 - mine)
                q[1], q[2], q[3] = q[1] - x * d, q[2] - y * d, q[3] - z * d
            end
        end
        keep_out(kit, body)
        if hand then
            local p, q = kit.p[at], kit.p[at + 1]
            for k = 1, 3 do
                local off = (hand[k] - p[k] * a - q[k] * b) / whole
                p[k], q[k] = p[k] + off * a, q[k] + off * b
            end
        end
    end
    -- The rounds only come near the right lengths. This makes them exact, from the hand, or from the
    -- balloon when it is free.
    local from = 1
    if hand then
        from = at + 1
        local along = norm(sub(kit.p[at + 1], kit.p[at]))
        kit.p[at] = add(hand, along, -f * PIECE)
        kit.p[at + 1] = add(hand, along, a * PIECE)
        for i = at - 1, 1, -1 do kit.p[i] = add(kit.p[i + 1], norm(sub(kit.p[i], kit.p[i + 1])), PIECE) end
    end
    for i = from, PIECES do kit.p[i + 1] = add(kit.p[i], norm(sub(kit.p[i + 1], kit.p[i])), PIECE) end
    for i = 1, PIECES + 1 do
        for k = 1, 3 do kit.v[i][k] = (kit.p[i][k] - old[i][k]) / h end
    end
end

-- What the balloon is about to touch: walls, ceilings, a bridge. Looked for every other frame.
local function look_out(kit, hand)
    kit.turn = (kit.turn or 0) + 1
    if kit.turn % 2 ~= 0 then return end
    local m = middle(kit)
    local from = hand or m
    local way = hand and sub(m, hand) or add(UP, kit.v[1], 0.2)
    if len(way) < 0.05 then return end
    local p, n = Game.ray(from, add(m, norm(way), RADIUS + 0.6))
    kit.wall = p and { p = p, n = n } or nil
end

local function move(kit, dt, hand, body)
    look_out(kit, hand)
    local from = hand and (last_hand or hand)
    if hand and len(sub(hand, from)) > JUMP then
        for _, p in ipairs(kit.p) do for k = 1, 3 do p[k] = p[k] + hand[k] - from[k] end end
        from, kit.wall = hand, nil
    end
    local steps = math.max(1, math.ceil(dt / STEP - 1e-6))
    for i = 1, steps do step(kit, dt / steps, hand and add(from, sub(hand, from), i / steps), body) end
end

local function draw(kit)
    local size = kit.full
    if kit.state == "blow" and kit.t < BLOW_SECONDS then
        size = math.min(#PUFFS, math.floor(kit.t / BLOW_SECONDS * #PUFFS) + 1)
    end
    for i = 1, #PUFFS do
        if kit.state == "blow" then Set.show_piece(i, i == size) end
    end
    local p = kit.p
    local u = norm(add(norm(sub(p[1], p[2])), UP, kit.state == "blow" and kit.t < BLOW_SECONDS and 2 or 0.3))
    kit.spin = kit.spin + 0.006
    local x = Gait.along({ math.cos(kit.spin), math.sin(kit.spin), 0 }, u) or { 1, 0, 0 }
    Set.place(size, p[1], x, cross(u, x), u)
    Set.show_piece(kit.full, size == kit.full)
    for i = 1, PIECES do
        local y = norm(sub(p[i + 1], p[i]))
        local side = Gait.along({ 1, 0, 0 }, y) or Gait.along({ 0, 1, 0 }, y)
        Set.place(kit.full + i, p[i], side, y, cross(side, y))
        Set.show_piece(kit.full + i, true)
    end
    stored = nil
end

local function burst(kit)
    Sound.play("pop", middle(kit))
    hide(kit)
end

-- Every frame, with or without a costume: balloons that are free go on rising.
function Balloon.tick(dt)
    Set.tick(dt)
    clock, arm = clock + dt, math.max(0, arm - dt)
    if not (kits[1].state or kits[2].state) then return end
    if not Set.ready(dt) then
        kits[1].state, kits[2].state = nil, nil
        return
    end
    for _, kit in ipairs(kits) do
        if kit.state == "free" then
            kit.t = kit.t + dt
            local before = kit.p[1][3]
            move(kit, dt)
            kit.under = kit.wall and kit.p[1][3] - before < 0.3 * dt and kit.under + dt or 0
            if kit.under > UNDER_SECONDS then
                burst(kit)
            elseif kit.t > FLY_SECONDS then
                hide(kit)
            else
                draw(kit)
            end
        end
    end
end

-- Every frame in a costume with a balloon, whose player is at `at`. `hand`: where he holds it, or nil
-- when he cannot. `body`: his head. `asked`: the player wants it let go, or a new one.
function Balloon.update(at, hand, body, asked, dt)
    Set.want(at)
    if Set.stage() ~= "ready" then return end
    local kit = held()
    if hand == nil then
        Balloon.let_go()
        last_hand = nil
        return
    end
    if kit == nil then
        next_in = next_in - dt
        if next_in <= 0 or asked then blow_up(hand) end
        kit = held()
    elseif kit.state == "held" then
        keep = keep - dt
        if asked or keep <= 0 then
            Balloon.let_go()
            kit = nil
        end
    end
    for _, k in ipairs(kits) do
        if k.state == "free" and len(sub(k.p[1], at)) > FLY_FAR then hide(k) end
    end
    if kit then
        kit.t = kit.t + dt
        if kit.state == "blow" and kit.t > BLOW_SECONDS then
            hide_puffs()
            kit.state = "held"
        end
        if kit.state == "held" then
            -- Under a low roof he holds it shorter.
            local w, most = kit.wall, OUT
            if w and w.n[3] < -0.5 then
                most = math.max(0.5, math.min(OUT, (w.p[3] - hand[3] - MIDDLE - RADIUS - 0.05) / PIECE))
            end
            local change = OUT_SPEED * dt
            kit.out = math.max(kit.out - change, math.min(kit.out + change, most))
        end
        move(kit, dt, hand, body)
        draw(kit)
    elseif not (kits[1].state or kits[2].state) and (stored == nil or len(sub(stored, at)) > STORE_FAR) then
        stored = at
        for piece = 1, #SPEC do Set.place(piece, add(at, UP, -STORE), { 1, 0, 0 }, { 0, 1, 0 }, UP) end
    end
    last_hand = hand
end

-- No costume with a balloon is worn. What is in the sky goes on.
function Balloon.idle()
    Balloon.let_go()
    last_hand = nil
    if Set.stage() ~= "off" and not (kits[1].state or kits[2].state) then Balloon.remove() end
end

function Balloon.remove()
    kits[1].state, kits[2].state, stored, last_hand, arm = nil, nil, nil, nil, 0
    Set.remove()
end

function Balloon.unload()
    Balloon.remove()
    Set.unload()
end

return Balloon
