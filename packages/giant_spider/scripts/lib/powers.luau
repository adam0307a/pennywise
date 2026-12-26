-- What the spider does to others: wrapping people up and the poisonous bite; its webs are in net.luau.

local Gait = require("@/gait")
local Game = require("@/game")
local Net = require("@/net")
local Settings = require("@/settings")
local Sound = require("@/sound")
local add, sub, dot, len, norm = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm

local Powers = {}

local UP = { 0, 0, 1 }
local LOOK_EVERY = 0.25 -- seconds between looks at who is around
local WRAP_RANGE, WRAP_CONE = 30, 0.94 -- metres, cosine from the aim
local NEAR_RANGE, NEAR_CONE = 12, 0.4 -- the same for people close by
local WRAP_SECONDS, WRAP_MOST, SHOT_SECONDS = 30, 6, 0.25
local BITE_REACH, BITE_EVERY, BITE_SHARE = 3.6, 0.5, 0.15 -- share of the full health
local VENOM_SECONDS, VENOM_EVERY, VENOM_SHARE = 8, 0.5, 0.06
local HEAD, LEFT_FOOT, RIGHT_FOOT = 21030, 45454, 33646 -- bone tags
local DRAW_RANGE = 60
local SILK, POISON, AIM = { 0.92, 0.94, 0.98 }, { 0.35, 1, 0.25 }, { 1, 1, 1 }

local people, cars = {}, {} -- { e, at }: alive and on foot; vehicles
local look_in = 0
local wrapped = {} -- ped -> { left, t, check, shot }
local poisoned = {} -- ped -> { left, next }
local bite_in, lunge = 0, nil
local target = nil
local eye = nil -- where the last picture was taken from

local function count(map)
    local n = 0
    for _ in pairs(map) do n = n + 1 end
    return n
end

-- Lines are drawn over everything, so what is behind a wall must be left out.
local function hidden(at)
    return eye ~= nil and Game.ray(eye, at) ~= nil
end

local function look_around()
    Net.look(hidden)
    for e, w in pairs(wrapped) do
        local at = Game.exists(e) and Game.coords(e)
        w.hidden = at and hidden(add(at, UP, 0.3))
    end
    people, cars = {}, {}
    for _, e in ipairs(Game.peds()) do
        if Game.exists(e) and not Game.dead(e) and not Game.riding(e) then
            local at = Game.coords(e)
            if at then table.insert(people, { e = e, at = at }) end
        end
    end
    if Net.count() > 0 then
        for _, e in ipairs(Game.vehicles()) do
            local at = Game.exists(e) and Game.coords(e)
            if at and Net.near(at) then table.insert(cars, e) end
        end
    end
end

-- Whom a shot would wrap: nearest to the aim and in sight, else somebody close by.
local function pick(s, from, dir)
    local found = {}
    for _, p in ipairs(people) do
        local far = len(sub(p.at, s.pos))
        local along = dot(norm(sub(p.at, from)), dir)
        if not wrapped[p.e] and not Net.holds(p.e) and far < WRAP_RANGE and (along > WRAP_CONE or far < NEAR_RANGE and along > NEAR_CONE) then
            table.insert(found, { e = p.e, at = p.at, score = along > WRAP_CONE and 1 - along or 1 + far })
        end
    end
    table.sort(found, function(a, b) return a.score < b.score end)
    for i = 1, math.min(3, #found) do
        if not Game.ray(s.pos, found[i].at) then return found[i] end
    end
    return nil
end

-- What a bite takes, `share` of the full health at the normal setting.
local function hurt(e, share) Game.hurt(e, share * Settings.values.bite / 100) end

local function bite(s)
    bite_in, lunge = BITE_EVERY, 0
    local head = add(s.pos, s.fwd, 1)
    Sound.play("bite", head)
    local best, near = nil, BITE_REACH
    for _, p in ipairs(people) do
        local d = sub(p.at, head)
        if len(d) < near and dot(d, s.fwd) > -0.8 then best, near = p.e, len(d) end
    end
    if best then
        hurt(best, BITE_SHARE)
        poisoned[best] = { left = VENOM_SECONDS, next = VENOM_EVERY }
        vise.log("giant_spider: bit somebody")
    end
end

local function update_wrapped(dt)
    for e, w in pairs(wrapped) do
        w.t, w.left, w.check = w.t + dt, w.left - dt, w.check - dt
        if w.left <= 0 or not Game.exists(e) then
            wrapped[e] = nil
        elseif w.t >= SHOT_SECONDS and w.check <= 0 then
            w.check = 0.5
            if not Game.dead(e) and not Game.limp(e) then Game.go_limp(e) end
        end
    end
end

local function update_poisoned(dt)
    for e, p in pairs(poisoned) do
        p.left, p.next = p.left - dt, p.next - dt
        if p.left <= 0 or not Game.exists(e) or Game.dead(e) then
            poisoned[e] = nil
        elseif p.next <= 0 then
            p.next = p.next + VENOM_EVERY
            hurt(e, VENOM_SHARE)
        end
    end
end

-- One frame. `from`, `dir`: the aim. `keys`: wrap, trap, bite pressed. Returns a notice or nil.
function Powers.update(dt, s, from, dir, keys)
    look_in = look_in - dt
    if look_in <= 0 then
        look_in = LOOK_EVERY
        look_around()
        target = pick(s, from, dir)
    end
    bite_in = math.max(0, bite_in - dt)
    if lunge then
        lunge = lunge + dt / 0.22
        if lunge >= 1 then lunge = nil end
    end

    local notice = nil
    if keys.wrap then
        local who = pick(s, from, dir)
        if who == nil then
            notice = "Nobody to wrap up"
        elseif count(wrapped) >= WRAP_MOST then
            notice = "Out of silk, wait a bit"
        else
            wrapped[who.e] = { left = WRAP_SECONDS, t = 0, check = 0, shot = true }
            target = nil
            Sound.play("wrap", who.at)
            vise.log("giant_spider: wraps somebody up")
        end
    end
    if keys.trap then
        notice = Net.press(s, from, dir) or notice
        look_in = 0
    end
    if keys.bite and bite_in <= 0 then bite(s) end
    Sound.follow(add(s.pos, s.fwd, 1))

    update_wrapped(dt)
    update_poisoned(dt)
    Net.update(dt, s, people, cars, wrapped)
    return notice
end

-- How far the body lunges forward now, metres.
function Powers.lunge()
    return lunge and math.sin(lunge * math.pi) * 0.9 or 0
end

local function bone(e, tag)
    local x, y, z = Game.call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", e, tag, 0, 0, 0)
    if x == nil or (x == 0 and y == 0 and z == 0) then return nil end
    return { x, y, z }
end

-- Silk wound round somebody from head to feet.
local function cocoon(e, at, shown)
    local head, left, right = bone(e, HEAD), bone(e, LEFT_FOOT), bone(e, RIGHT_FOOT)
    local top, bottom = add(at, UP, 0.65), add(at, UP, -0.85)
    if head and left and right then
        local feet = { (left[1] + right[1]) / 2, (left[2] + right[2]) / 2, (left[3] + right[3]) / 2 }
        -- A tag the game does not know gives a place far off, or the same place for all.
        if len(sub(head, at)) < 2 and len(sub(feet, at)) < 2 and len(sub(head, feet)) > 0.4 then top, bottom = head, feet end
    end
    local axis = norm(sub(bottom, top))
    local a = Gait.along({ 0.2, 1, 0.1 }, axis) or { 1, 0, 0 }
    local b = Gait.cross(axis, a)
    local points, turns, steps = {}, 8, 5
    for i = 0, math.floor(turns * steps * shown) do
        local t = i / (turns * steps)
        local angle, r = i / steps * 2 * math.pi, 0.17 + 0.2 * math.sin(math.min(1, t * 1.15 + 0.1) * math.pi)
        table.insert(points, add(add(add(top, sub(bottom, top), t), a, math.cos(angle) * r), b, math.sin(angle) * r))
    end
    return { points = points, width = 0.17, color = SILK }
end

-- What to draw: strands { points, width, color } and marks { at, size, color }.
function Powers.draw(s, camera)
    eye = camera
    local strands, marks = {}, {}
    Net.draw(s, camera, DRAW_RANGE, strands, marks)
    for e, w in pairs(wrapped) do
        local at = not w.hidden and Game.coords(e)
        if at and len(sub(at, camera)) < DRAW_RANGE then
            local t = w.t / SHOT_SECONDS
            if t < 1.6 then
                local from = Gait.to_world(s, 0, 0.9, 0)
                local tip = add(from, sub(at, from), math.min(1, t))
                table.insert(strands, { points = { from, tip }, width = 0.07, color = SILK })
            end
            if t > 1 then table.insert(strands, cocoon(e, at, math.min(1, (w.t - SHOT_SECONDS) / 0.5))) end
        end
    end
    for e in pairs(poisoned) do
        local at = Game.coords(e)
        if at then table.insert(marks, { at = add(at, UP, 1.15), size = 0.16, color = POISON }) end
    end
    if target and not wrapped[target.e] then
        table.insert(marks, { at = add(target.at, UP, 0.3), size = 0.14, color = AIM })
    end
    return strands, marks
end

-- Lets everybody go.
function Powers.reset()
    Net.clear()
    people, cars, wrapped, poisoned = {}, {}, {}, {}
    look_in, bite_in, lunge, target, eye = 0, 0, nil, nil, nil
    Sound.hush()
end

return Powers
