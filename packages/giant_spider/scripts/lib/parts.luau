-- 3D bodies made of objects that are placed every frame: the spider (body.luau), costumes (costume.luau: Zifir, Pennywise).
-- Call from vise.on_tick or on_unload only.
--
-- The game gives no handle for an object it is asked for: it appears a little later where it was
-- wanted. So every piece is asked for at a place of its own, under the ground, and looked for there.
--
-- A model file the game does not like stops the game. So that this happens once at most, it is
-- noted down before loading that the models are being tried, and that they are fine afterwards.

local Gait = require("@/gait")
local Game = require("@/game")
local call = Game.call
local add = Gait.add

local Parts = {}

local ROT_ORDER = 2
local GRID, DEPTH = 3, 12 -- metres between the places, and how deep they are
local FIND_RADIUS = 1.4 -- a piece may have fallen a little before it is found
local LOAD_SECONDS, UNKNOWN_SECONDS = 12, 4 -- longest wait for the models; for ones the game does not know
local ANSWER_SECONDS, TRIES = 2.5, 4
local LATE_SECONDS = 15 -- a piece that comes this late is still found, and deleted
local DELETE_TRIES = 5
local WIDE, PATIENCE = 60, 0.6 -- metres round its place where a big piece is looked for when it is not there after so many seconds
local ASIDE = 40 -- metres below those places a big piece waits once it is found
local BIG_TRIES, ENOUGH = 2, 0.8 -- a set of big pieces is used when this share of them is there
local FINE_SECONDS = 4 -- shown this long without trouble, the models are fine

local owned = {} -- handle -> true: a piece of some body, so no other body may take it
local trying = {} -- note name -> true: noted since the game was started, so no sign of trouble

local function same(a, b)
    return a ~= nil and (a == b or tonumber(a) ~= nil and tonumber(a) == tonumber(b))
end

local function find(model, at, radius)
    for _, mission in ipairs({ false, true }) do
        local h = call("OBJECT::GET_CLOSEST_OBJECT_OF_TYPE", "v3,f32,u64,u64,b->h",
            at[1], at[2], at[3], radius or FIND_RADIUS, model, 0, mission)
        if Game.exists(h) and same(call("ENTITY::GET_ENTITY_MODEL", "h->u64", h), model) then return h end
    end
    return nil
end

-- Rotation angles (radians) of an object whose own x, y, z axes point along r, f, u.
function Parts.angles(r, f, u)
    if math.abs(f[3]) > 0.999999 then
        -- Straight up or down: only the sum of two angles is known.
        return f[3] > 0 and math.pi / 2 or -math.pi / 2, 0, math.atan2(r[2], r[1])
    end
    return math.asin(math.max(-1, math.min(1, f[3]))), math.atan2(-r[3], u[3]), math.atan2(-f[1], f[2])
end

-- A body of `pieces`: { model = name, ... }, small models first. `label`: what the log calls it.
-- `note_name`: in vise.storage, "trying" or "fine"; a new name for every new build of the models.
-- `folder`: where the models are, in mods/stream.
-- `spread`: for big pieces, metres between the places where those of one model are asked for. The game
-- finds an object by its shape, so a big one would be found at its neighbour's place too. Such a set
-- also makes do without a few pieces that do not come.
function Parts.new(label, note_name, folder, pieces, spread)

local Set = {}
local models, listed = {}, {} -- in the order they are loaded
local nth = {} -- piece number -> how many of its model come before it
for i, p in ipairs(pieces) do
    if not listed[p.model] then table.insert(models, p.model) end
    nth[i] = listed[p.model] or 0
    listed[p.model] = nth[i] + 1
end
local most = 1
for _, n in pairs(listed) do most = math.max(most, n) end
local across = math.max(3, math.ceil(math.sqrt(most))) -- so many beside each other where big pieces are asked for
local lines = math.max(3, math.ceil(most / across))
local patience = LOAD_SECONDS * math.max(1, #pieces / 80) -- the game makes only so many at a time

-- off: not wanted. load: models on their way. ask: objects on their way. ready. failed: given up.
local stage, waited = "off", 0
local hashes = nil -- model name -> hash
local known = false -- the game has heard of the models
local loading = 0 -- which of models is being loaded
local fine, shown_for, hidden_for = false, 0, 0
local objects = {} -- piece number -> handle
local seen = {} -- piece number -> it is in sight
local asked = {} -- { piece, at, t, tries }: not here yet
local late = {} -- { model, at, t }: no longer wanted, but may still come
local leftover = {} -- { h, tries }: would not go away
local checked, shown = 0, false
Set.problem = nil -- why it failed

local function hash_of(name)
    if hashes == nil then
        hashes = {}
        for _, model in ipairs(models) do hashes[model] = vise.mm3_64(model) end
    end
    return hashes[name]
end

local function delete(h, tries)
    if Game.exists(h) then
        call("OBJECT::DELETE_OBJECT", "buf->", buffer.fromstring(h))
        if Game.exists(h) then
            if tries < DELETE_TRIES then table.insert(leftover, { h = h, tries = tries + 1 }) end
            return
        end
    end
    owned[h] = nil
end

local noted = nil -- the last note

local function note(state)
    if not fine then pcall(vise.storage.set, note_name, state) end
    trying[note_name] = true
    noted = state
    fine = fine or state == "fine"
end

local function fail(why)
    Set.remove()
    stage, Set.problem = "failed", why
    vise.log("giant_spider: no " .. label .. " (" .. why .. ")")
end

-- Where the piece that has `n` of its own model before it is asked for.
local function apart(n) return add(Set.under, { (n % across - (across - 1) / 2) * spread, (math.floor(n / across) - (lines - 1) / 2) * spread, -DEPTH }) end

local function ask(piece, tries)
    local k = piece - 1
    local at = add(Set.under, { (k % 6 - 2.5) * GRID, (math.floor(k / 6) - 2) * GRID, -DEPTH })
    if spread then at = apart(nth[piece]) end
    local queued = call("VISE::_CREATE_OBJECT", "u64,v3,b->i32", hash_of(pieces[piece].model), at[1], at[2], at[3], false)
    -- 0: busy, ask again next frame.
    if queued == nil or queued == 0 then return nil end
    return { piece = piece, at = at, t = 0, tries = tries }
end

local function take(piece, h)
    objects[piece], seen[piece], owned[h] = h, false, true
    call("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
    call("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
    call("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
    -- Out of the way, so that the nearest of its model is one that nobody has yet.
    if spread then
        call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, Set.under[1], Set.under[2], Set.under[3] - DEPTH - ASIDE, false, false, false, 0)
    end
end

-- The same as find, but only one that is not a piece of this or another body already.
local function find_free(model, at, radius)
    local h = find(model, at, radius)
    return h and not owned[h] and h or nil
end

-- One of the big pieces that is not where it was asked for, and that nobody has yet: pieces of one
-- model are all alike, so any will do.
local function hunt(model, at)
    local h = find_free(model, at, WIDE)
    for n = 0, across * lines - 1 do
        if h then return h end
        h = find_free(model, apart(n), WIDE)
    end
    return h
end

local strayed, stray = 0, nil -- the farthest that one was from its place, and its name

local function load_models(dt)
    -- One after the other: if one stops the game, the log says which. All at once when they are known
    -- to be fine: one a frame takes seconds with many models.
    waited = waited + dt
    while loading <= #models and call("STREAMING::HAS_MODEL_LOADED", "u64->b", hashes[models[loading]]) == true do
        if not fine then vise.log("giant_spider: loaded " .. models[loading]) end
        loading = loading + 1
    end
    for i = loading, fine and #models or math.min(loading, #models) do call("STREAMING::REQUEST_MODEL", "u64,i32->", hashes[models[i]], 0) end
    if loading > #models then
        stage, waited, asked = "ask", 0, {}
        for piece = 1, #pieces do asked[piece] = { piece = piece, tries = 0 } end
    elseif waited > (known and LOAD_SECONDS or UNKNOWN_SECONDS) then
        fail(known and "the models did not load" or "the game does not know them: is mods/stream/" .. folder .. " there?")
    end
end

-- For the log: how many are there, which are not, and whether the game has one of them somewhere near.
-- Also the share that is there.
local function missing_ones()
    local there, names, count = 0, {}, {}
    for piece, p in ipairs(pieces) do
        if objects[piece] then
            there = there + 1
        else
            if not count[p.model] then table.insert(names, p.model) end
            count[p.model] = (count[p.model] or 0) + 1
        end
    end
    for i, name in ipairs(names) do
        names[i] = name .. " x" .. count[name] .. (find(hash_of(name), add(Set.under, { 0, 0, -DEPTH }), 60) and " (one is near)" or "")
    end
    return string.format("; %d of %d are there, not: %s", there, #pieces, table.concat(names, ", ")), there / #pieces
end

local function collect(dt)
    waited = waited + dt
    local missing, hunts, without = {}, 6, nil -- hunts: how many more in this frame; none after one in vain
    for _, a in ipairs(asked) do
        if a.at then
            a.t = a.t + dt
            local h = find_free(hash_of(pieces[a.piece].model), a.at)
            if h == nil and spread and a.t > PATIENCE and hunts > 0 then
                h = hunt(hash_of(pieces[a.piece].model), a.at)
                hunts = h and hunts - 1 or 0
                local p = h and Game.coords(h)
                local far = p and Gait.len(Gait.sub(p, a.at)) or 0
                if far > strayed then strayed, stray = far, pieces[a.piece].model end
            end
            if h then
                take(a.piece, h)
            else
                if a.t > ANSWER_SECONDS then
                    table.insert(late, { model = hash_of(pieces[a.piece].model), at = a.at, t = 0 })
                    a = { piece = a.piece, tries = a.tries }
                end
                table.insert(missing, a)
            end
        elseif a.tries >= (spread and BIG_TRIES or TRIES) or waited > patience then
            local which, share = missing_ones()
            if not spread or share < ENOUGH then
                fail("the game did not make " .. pieces[a.piece].model .. which)
                return
            end
            without = which
        else
            table.insert(missing, ask(a.piece, a.tries + 1) or a)
        end
    end
    asked = missing
    if #asked == 0 then
        stage, shown_for, hidden_for, shown = "ready", 0, 0, false
        vise.log(string.format("giant_spider: %s ready after %.1f s%s%s", label, waited, without or "", stray and string.format("; %s was up to %.1f m from its place", stray, strayed) or ""))
    end
end

-- Starts making the body near `at`. Does nothing when it is there already, or has failed.
function Set.want(at)
    Set.under = at
    if stage ~= "off" then return end
    local ok, state = pcall(vise.storage.get, note_name)
    fine = ok and state == "fine"
    if ok and state == "trying" and not trying[note_name] then
        fail("the game stopped while it was being loaded last time")
        return
    end
    note("trying")
    -- Only a hint: other mods load models although the game says it does not know them.
    known = call("STREAMING::IS_MODEL_VALID", "u64->b", hash_of(models[1])) == true
    stage, waited, loading = "load", 0, 1
end

-- "off", "load", "ask", "ready" or "failed".
function Set.stage() return stage end

-- True while the body is being made and will most likely come.
function Set.coming() return known and (stage == "load" or stage == "ask") end

-- Every frame, also while there is no spider: pieces that come too late must go.
function Set.tick(dt)
    local again = leftover
    leftover = {}
    for _, l in ipairs(again) do delete(l.h, l.tries) end
    -- Not while pieces are waited for: what comes late then is used.
    for i = stage == "ask" and 0 or #late, 1, -1 do
        local l = late[i]
        l.t = l.t + dt
        local h = find_free(l.model, l.at)
        if h == nil and spread and l.t > PATIENCE then h = hunt(l.model, l.at) end
        if h then delete(h, 1) end
        if h or l.t > LATE_SECONDS then table.remove(late, i) end
    end
    if stage == "load" then load_models(dt) elseif stage == "ask" then collect(dt) end
    -- Something that waits out of sight has not stopped the game: closing the game now is no sign of
    -- trouble. It is tried anew when it is seen.
    if stage == "ready" and not shown and noted == "trying" then
        hidden_for = hidden_for + dt
        if hidden_for > FINE_SECONDS then note("not known") end
    end
end

-- Before the first piece is seen.
local function try()
    if not fine and noted ~= "trying" then note("trying") end
end

function Set.remove()
    for _, h in pairs(objects) do delete(h, 1) end
    for _, a in ipairs(asked) do
        if a.at then table.insert(late, { model = hash_of(pieces[a.piece].model), at = a.at, t = 0 }) end
    end
    if stage ~= "off" and stage ~= "failed" then note("not known") end
    objects, asked, stage = {}, {}, "off"
end

-- Whether nothing of it is left, so that it can be forgotten.
function Set.gone() return stage == "off" and #late == 0 and #leftover == 0 end

-- The last chance: nothing can be looked for after this.
function Set.unload()
    Set.remove()
    for _, l in ipairs(late) do
        local h = find(l.model, l.at)
        if h then delete(h, DELETE_TRIES) end
    end
    for _, l in ipairs(leftover) do delete(l.h, DELETE_TRIES) end
    late, leftover = {}, {}
end

-- Forgets a failure, so that the next Set.want tries again. `all`: also that the game stopped.
function Set.retry(all)
    if stage == "failed" then stage, Set.problem = "off", nil end
    if all and not fine then note("not known") end
end

-- Every frame before placing. False when there is no body to show.
function Set.ready(dt)
    if stage ~= "ready" then return false end
    -- One piece a frame: the game or another mod may have deleted it.
    checked = checked % #pieces + 1
    if objects[checked] and not Game.exists(objects[checked]) then
        vise.log("giant_spider: a piece of the " .. label .. " is gone, making it again")
        Set.remove()
        return false
    end
    if not fine and shown then
        shown_for = shown_for + dt
        if shown_for > FINE_SECONDS then note("fine") end
    end
    return true
end

function Set.seen() return stage == "ready" and shown end

function Set.show(on)
    if on == shown then return end
    if on then try() end
    shown = on
    for piece, h in pairs(objects) do
        call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, on)
        seen[piece] = on
    end
end

-- The same for one piece, in a set whose pieces are not all seen at once.
function Set.show_piece(piece, on)
    if objects[piece] == nil or seen[piece] == on then return end
    if on and not shown then try() end
    seen[piece], shown = on, shown or on
    call("ENTITY::SET_ENTITY_VISIBLE", "h,b->", objects[piece], on)
end

-- The object of a piece, for commands that need one.
function Set.handle(piece) return objects[piece] end

-- Puts piece number `piece` at a place, its own x, y, z axes along r, f, u.
function Set.place(piece, at, r, f, u)
    local h = objects[piece]
    if h == nil then return end
    local x, y, z = Parts.angles(r, f, u)
    -- The flags stay false: one of them clears people and vehicles out of the way.
    call("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, at[1], at[2], at[3], false, false, false, 0)
    call("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", h, x, y, z, ROT_ORDER, true)
end

return Set

end

return Parts
