-- Shared humanoid costume rig: places rigid 3D model pieces on the bones of the player,
-- who is hidden meanwhile. The game goes on moving the player; the costume does whatever the player does.
-- Call from vise.on_tick or on_unload only.
--
-- Only the places of bones are used, and for the head the places of points beside its bone: they
-- mean the same whatever way the bones are turned. The costumes are taller than a human, so all
-- places are moved away from the ground under the player by the same share.
--
-- It is not sure that the game moves the bones of somebody who is hidden. If it does not, the
-- player is shown again and the costume is worn over them, as tall as they are.

local Gait = require("@/gait")
local Game = require("@/game")
local Parts = require("@/parts")
local call = Game.call
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Costume = {}

local UP = { 0, 0, 1 }
local TALL = 1.15 -- times human size; the models are made for it
local PED_ORIGIN = 1.0 -- the player's origin above the soles, metres
local FAR = 2.5 -- no bone is further than this from the player
local WATCH_SECONDS, WATCH_SPEED = 1.5, 1.2 -- walking this long at least this fast shows whether the bones move
local STIFF = 0.2 -- metres the feet move about in that time when the bones stand still; walking: several

-- A bone is asked for by a number made from its name.
local function tag(name)
    local h = 0
    for i = 1, #name do
        h = (h * 16 + name:upper():byte(i)) % 4294967296
        local high = math.floor(h / 268435456)
        if high ~= 0 then h = bit32.bxor(h, high * 16) % 268435456 end
    end
    return h % 0xFE8F + 0x170
end

local BONES = { pelvis = "SKEL_Pelvis", neck = "SKEL_Neck1", head = "SKEL_Head" }
for _, s in ipairs({ "L", "R" }) do
    for name, bone in pairs({ shoulder = "UpperArm", elbow = "Forearm", wrist = "Hand", first = "Finger11", last = "Finger41",
        hip = "Thigh", knee = "Calf", ankle = "Foot", toe = "Toe0" }) do
        BONES[name .. s] = "SKEL_" .. s .. "_" .. bone
    end
end
local NEEDED = { "pelvis", "neck", "head", "shoulderL", "shoulderR", "elbowL", "elbowR", "wristL", "wristR", "hipL", "hipR",
    "kneeL", "kneeR", "ankleL", "ankleR" }
local TAGS = {}
for name, bone in pairs(BONES) do TAGS[name] = tag(bone) end

-- Shared across costumes: whether the game moves the bones of a hidden player is an engine fact.
local worn = nil
-- How much lower the toe bone is than the ankle while the sole is level, metres of a human. Measured
-- while the player stands, for a long shoe shows every degree.
local drop = 0.05
local DROP_LEAST, DROP_MOST = 0.01, 0.10

-- `v` without its share along the unit vector `n`, one long; nil when nothing is left.
local function square(v, n)
    local s = add(v, n, -dot(v, n))
    local l = len(s)
    if l < 0.15 * math.max(len(v), 1e-6) then return nil end
    return norm(s)
end

-- `spec`: list of { model = name, part = part_name } entries, small models first.
function Costume.new(label, note_name, folder, spec)
    local PIECES = {}
    local OF = {} -- what a piece belongs to -> its numbers
    for _, entry in ipairs(spec) do
        table.insert(PIECES, { model = entry.model })
        OF[entry.part] = OF[entry.part] or {}
        table.insert(OF[entry.part], #PIECES)
    end

    local Set = Parts.new(label, note_name, folder, PIECES)
    Set.PIECES, Set.tag = PIECES, tag

    local across = {} -- limb -> its last sideways direction
    local watched, moved, behind, last_feet = 0, 0, 0, nil
    local still = 0 -- seconds of standing so far
    -- The bones in the player's own directions: as they stand, and as he went into a manhole.
    local rest, rest_for, held = nil, 0, nil
    local head_height = nil -- of the head bone above the ground, as tall as the costume is
    local lift, wanted_lift = { L = 0, R = 0 }, { L = false, R = false } -- how far each forearm is raised to hold something: 0 to 1
    local grip = {} -- where each hand holds it
    local told = {}

    -- Logs something once. `name`: what counts as the same when the text changes.
    local function tell(text, name)
        if told[name or text] then return end
        told[name or text] = true
        vise.log("giant_spider: " .. label .. ": " .. text)
    end

    local function point(ped, bone, x, y, z)
        local a, b, c = call("PED::GET_PED_BONE_COORDS", "h,i32,v3->v3", ped, TAGS[bone], x or 0, y or 0, z or 0)
        if a == nil or a ~= a or (a == 0 and b == 0 and c == 0) then return nil end
        return { a, b, c }
    end

    -- Where the bones are; nil when the game does not tell.
    local function read_bones(ped, at)
        local b = {}
        for name in pairs(BONES) do
            b[name] = point(ped, name)
            -- A bone the game does not know gives a place far off.
            if b[name] and len(sub(b[name], at)) > FAR then b[name] = nil end
        end
        for _, name in ipairs(NEEDED) do
            if b[name] == nil then
                tell("no bone " .. name)
                return nil
            end
        end
        -- Or the same place for all.
        if len(sub(b.head, b.pelvis)) < 0.2 or len(sub(b.ankleL, b.pelvis)) < 0.1 then
            tell("the bones lie in one place")
            return nil
        end
        local function apart(one, two) return len(sub(b[one], b[two])) end
        if apart("neck", "head") > 0.35 or apart("neck", "head") < 0.03 then
            tell("no neck, so it goes by the shoulders")
            local middle = add(b.shoulderL, sub(b.shoulderR, b.shoulderL), 0.5)
            b.neck = add(middle, sub(b.head, middle), 0.35)
        end
        tell(string.format("bones: back %.2f, upper arm %.2f, forearm %.2f, thigh %.2f, calf %.2f, foot %s, ankle %.2f above the ground",
            apart("pelvis", "neck"), apart("shoulderR", "elbowR"), apart("elbowR", "wristR"), apart("hipR", "kneeR"), apart("kneeR", "ankleR"),
            b.toeR and string.format("%.2f", apart("ankleR", "toeR")) or "none", b.ankleR[3] - at[3] + PED_ORIGIN), "bones")
        -- The head's own directions: up its x axis, forward its y axis.
        local up, ahead = point(ped, "head", 1, 0, 0), point(ped, "head", 0, 1, 0)
        if up and ahead then
            up, ahead = sub(up, b.head), sub(ahead, b.head)
            if math.abs(len(up) - 1) < 0.1 and math.abs(len(ahead) - 1) < 0.1 and math.abs(dot(up, ahead)) < 0.1 then
                b.head_up, b.head_ahead = up, ahead
            end
        end
        return b
    end

    -- Whether the feet move about while the player walks; decides once.
    local function watch(b, at, velocity, dt)
        if worn ~= nil then return end
        -- Only what stays the same when the whole player turns: how far apart the feet are, along the
        -- ground and in height.
        local d, speed = sub(b.ankleL, b.ankleR), len(velocity)
        local feet = { math.sqrt(d[1] * d[1] + d[2] * d[2]), d[3], 0 }
        if last_feet and speed > WATCH_SPEED then
            watched = watched + dt
            behind = behind + dot(sub(at, b.pelvis), velocity) / speed * dt
            moved = moved + len(sub(feet, last_feet))
        end
        last_feet = feet
        if watched < WATCH_SECONDS then return end
        worn = moved < STIFF
        tell(string.format("the hidden player's feet moved %.2f m in %.1f s, the bones are %.2f m behind at %.1f m/s, %s", moved, watched,
            behind / watched, speed,
            worn and "so the player stays in sight under the costume" or "good"))
    end

    -- Somebody who stands has level soles.
    local function settle(b, at, velocity, dt)
        if len(velocity) > 0.1 or not (b.toeL and b.toeR) then return end
        local low = math.max(b.ankleL[3], b.ankleR[3]) - at[3] + PED_ORIGIN
        local now = (b.ankleL[3] - b.toeL[3] + b.ankleR[3] - b.toeR[3]) / 2
        if low > 0.14 or now < DROP_LEAST or now > DROP_MOST then return end
        still = still + dt
        drop = drop + (now - drop) * (1 - math.exp(-3 * dt))
        if still > 2 then tell(string.format("the toes are %.3f m lower than the ankles", drop), "drop") end
    end

    local function heading_of(ped)
        local h = call("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0 -- radians
        return math.cos(h), math.sin(h)
    end

    local DIRECTIONS = { head_up = true, head_ahead = true }

    -- Bones in the world as the player has them, and back again. `c`, `s`: cosine and sine of the heading.
    local function own(b, at, c, s)
        local r = {}
        for name, p in pairs(b) do
            local d = DIRECTIONS[name] and p or sub(p, at)
            r[name] = { d[1] * c + d[2] * s, d[2] * c - d[1] * s, d[3] }
        end
        return r
    end
    local function world(r, at, c, s)
        local b = {}
        for name, d in pairs(r) do
            local p = { d[1] * c - d[2] * s, d[1] * s + d[2] * c, d[3] }
            b[name] = DIRECTIONS[name] and p or add(p, at)
        end
        return b
    end

    -- Bones in the player's own directions, turned forwards about a point by `a` radians.
    local function bend(pose, names, pivot, a)
        local c, s = math.cos(a), math.sin(a)
        for _, name in ipairs(names) do
            local d = pose[name] and sub(pose[name], pivot)
            if d then pose[name] = { pose[name][1], pivot[2] + d[2] * c - d[3] * s, pivot[3] + d[2] * s + d[3] * c } end
        end
    end

    -- Makes the standing pose a step. `stride`: where in it, 2 pi for two steps; `swing`: how far, radians.
    local function step(pose, stride, swing)
        local low = math.min(pose.ankleL[3], pose.ankleR[3])
        for _, side in ipairs({ { "L", 0 }, { "R", math.pi } }) do
            local s, at = side[1], stride + side[2]
            bend(pose, { "knee" .. s, "ankle" .. s, "toe" .. s }, pose["hip" .. s], swing * math.sin(at))
            bend(pose, { "ankle" .. s, "toe" .. s }, pose["knee" .. s], -swing * (0.25 + 1.1 * math.max(0, math.cos(at))))
            bend(pose, { "elbow" .. s, "wrist" .. s, "first" .. s, "last" .. s }, pose["shoulder" .. s], -0.75 * swing * math.sin(at))
            bend(pose, { "wrist" .. s, "first" .. s, "last" .. s }, pose["elbow" .. s], 0.5 * swing)
        end
        -- One foot is always on the ground.
        local up = low - math.min(pose.ankleL[3], pose.ankleR[3])
        for name, d in pairs(pose) do
            if not DIRECTIONS[name] then pose[name] = add(d, UP, up) end
        end
    end

    -- The bones of a player who is held under the road. What the game does with them then is not
    -- known, so he keeps the pose he stood in; only his head sways a little. `where`: see Set.update.
    local function lurking(ped, at, dt, where)
        local c, s = heading_of(ped)
        if held == nil then
            local b = read_bones(ped, at)
            if b == nil and rest == nil then return nil end
            held = { t = 0, from = b and own(b, at, c, s) or rest }
        end
        held.t = held.t + dt
        local share, pose = math.min(1, held.t / 0.3), {}
        for name, d in pairs(held.from) do
            local to = rest and rest[name] or d
            pose[name] = add(d, sub(to, d), share)
        end
        if where then
            at, c, s = add(where.at, UP, PED_ORIGIN), math.cos(where.heading), math.sin(where.heading)
            if where.swing > 0.01 then step(pose, where.stride, where.swing) end
        end
        local b = world(pose, at, c, s)
        if b.head_up and b.head_ahead then
            b.head_up = norm(add(b.head_up, cross(b.head_ahead, b.head_up), 0.16 * share * math.sin(held.t * 1.1)))
        end
        return b
    end

    -- A limb from `a` to `b`: its sideways direction is `side`, or when the limb points that way the
    -- one it had before.
    local function limb(name, part, a, b, side, dt)
        local y = norm(sub(b, a))
        local before = across[name] and square(across[name], y)
        local now = square(side, y)
        local x = now and before and norm(add(before, sub(now, before), 1 - math.exp(-12 * dt))) or now or before or square(UP, y) or { 1, 0, 0 }
        x = square(x, y) or x
        across[name] = x
        local z = cross(x, y)
        for _, i in ipairs(OF[part]) do Set.place(i, a, x, y, z) end
    end

    -- A part that stands: `up` first, then `right` as near as can be.
    local function stand(part, at, right, up)
        local z = norm(up)
        local x = square(right, z) or square({ 1, 0, 0 }, z) or { 0, 1, 0 }
        local y = cross(z, x)
        for _, i in ipairs(OF[part]) do Set.place(i, at, x, y, z) end
        return x, y, z
    end

    -- Raises a forearm in front of him, thumb up: the left one across him, the right one out to somebody.
    -- Only while the arm hangs down: when the game does something with it, it is left alone.
    local RAISED = { L = { 0.70, -0.52, 0.36 }, R = { 0.88, 0.14, 0.30 } } -- ahead, to the right, up
    local function raise(p, side, right, ahead, dt)
        local e, w, goal = p["elbow" .. side], p["wrist" .. side], RAISED[side]
        local from = norm(sub(w, e))
        local hangs = math.max(0, math.min(1, (-from[3] - 0.2) / 0.45))
        lift[side] = lift[side] + ((wanted_lift[side] and not worn and hangs or 0) - lift[side]) * (1 - math.exp(-7 * dt))
        if lift[side] < 0.01 then return end
        local to = norm(add(add({ ahead[1] * goal[1], ahead[2] * goal[1], goal[3] }, right, goal[2]), from, 1 / lift[side] - 1))
        local c, turn = cross(from, to), 1 / (1 + math.max(-0.9, dot(from, to)))
        for _, name in ipairs({ "wrist" .. side, "first" .. side, "last" .. side }) do
            local d = p[name] and sub(p[name], e)
            if d then
                local once = cross(c, d)
                p[name] = add(e, add(add(d, once), cross(c, once), turn))
            end
        end
    end

    -- `sink`: how far under the ground.
    local function put(b, at, dt, sink)
        local tall = worn and 1 or TALL
        local ground = { b.pelvis[1], b.pelvis[2], at[3] - PED_ORIGIN }
        local p = {}
        local base = add(ground, UP, -(sink or 0))
        for name in pairs(BONES) do p[name] = b[name] and add(base, sub(b[name], ground), tall) end
        if sink == nil then head_height = p.head[3] - ground[3] end

        local spine = sub(p.neck, p.pelvis)
        local right, ahead = stand("chest", p.neck, sub(p.shoulderR, p.shoulderL), spine)
        local hips = stand("hips", p.pelvis, sub(p.hipR, p.hipL), add(norm(spine), UP, 0.4))

        local up, front = b.head_up, b.head_ahead
        if not (up and dot(front, ahead) > -0.7) then
            tell("the head goes by the chest")
            up, front = norm(sub(p.head, p.neck)), ahead
        end
        stand("head", p.head, cross(front, up), up)

        for _, s in ipairs({ "L", "R" }) do
            raise(p, s, right, ahead, dt)
            local wrist, first, last = p["wrist" .. s], p["first" .. s], p["last" .. s]
            grip[s] = first and last and add(wrist, sub(add(first, sub(last, first), 0.5), wrist), 0.9)
                or add(wrist, norm(sub(wrist, p["elbow" .. s])), 0.09)
        end

        for _, s in ipairs({ "L", "R" }) do
            limb("arm" .. s, "arm" .. s, p["shoulder" .. s], p["elbow" .. s], ahead, dt)
            limb("fore" .. s, "fore" .. s, p["elbow" .. s], p["wrist" .. s], ahead, dt)
            local wrist, first, last = p["wrist" .. s], p["first" .. s], p["last" .. s]
            local way, side = sub(wrist, p["elbow" .. s]), ahead
            if first and last and len(sub(first, last)) > 0.02 and len(sub(first, wrist)) < 0.3 then
                way, side = sub(add(first, sub(last, first), 0.5), wrist), sub(first, last)
            end
            limb("hand" .. s, "hand" .. s, wrist, add(wrist, way), side, dt)
            limb("thigh" .. s, "thigh" .. s, p["hip" .. s], p["knee" .. s], hips, dt)
            limb("calf" .. s, "calf" .. s, p["knee" .. s], p["ankle" .. s], hips, dt)

            local ankle, toe, shin = p["ankle" .. s], p["toe" .. s], norm(sub(p["knee" .. s], p["ankle" .. s]))
            local far = toe and len(sub(toe, ankle)) or 0
            local y = far > 0.05 and far < 0.35 and sub(toe, ankle) or cross(UP, hips)
            -- The toe is lower than the ankle although the sole is level.
            y = norm(add(y, shin, drop * tall))
            local x = square(cross(y, shin), y) or hips
            for _, i in ipairs(OF["foot" .. s]) do Set.place(i, ankle, x, y, cross(x, y)) end
        end
    end

    function Set.start() across, last_feet, rest, rest_for, held, lift, grip = {}, nil, nil, 0, nil, { L = 0, R = 0 }, {} end

    -- Whether a hand ("L" when nothing is said, or "R") is held up, and where something in it is held.
    function Set.hold(on, side) wanted_lift[side or "L"] = on end
    function Set.grip(side) return grip[side or "L"] end

    -- How high the head bone is above the ground; nil when he has not been seen yet.
    function Set.head() return head_height end

    -- Every frame while the player wears this costume. Returns whether the human should be seen,
    -- or nil and why when the costume cannot be shown at all.
    -- `sink`: metres under the ground, while he goes in or out of a manhole (lurk.luau).
    -- `where`: he is seen there, not where the player is: { at = his soles, heading, stride, swing } (lair.luau).
    function Set.update(ped, dt, sink, where)
        local at = Game.coords(ped)
        if at == nil then return true end
        Set.want(at)
        if Set.stage() == "failed" then return nil, Set.problem end
        if not Set.ready(dt) then return true end -- the human stays in sight until the costume is there
        if sink then
            local b = lurking(ped, at, dt, where)
            if where then at, sink = add(where.at, UP, PED_ORIGIN), 0 end
            if b then put(b, at, dt, sink) end
            Set.show(b ~= nil and sink < (head_height or 0) + 0.54)
            return false
        end
        held = nil
        -- A tall body and big headgear do not fit in a car.
        if Game.riding(ped) then
            Set.show(false)
            return true
        end
        local b = read_bones(ped, at)
        if b == nil then return nil, "the game does not tell where the bones are" end
        local velocity = Game.velocity(ped)
        watch(b, at, velocity, dt)
        settle(b, at, velocity, dt)
        rest_for = len(velocity) < 0.1 and rest_for + dt or 0
        if rest_for > 0.5 then rest = own(b, at, heading_of(ped)) end
        put(b, at, dt)
        Set.show(true)
        return worn == true
    end

    return Set
end

Costume.tag = tag

return Costume
