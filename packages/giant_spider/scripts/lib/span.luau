-- Where a web goes: between which two things, how big it is, and what its ropes hold on to.
-- Pure logic: the caller passes ray(a, b) -> place, normal.
--
-- A web is { at, x, y, z, half, orbs }: its middle, its axes (x across, y through it, z up in it) and
-- half the way from one side to the other. An orb is { at, size, a, b, off, ropes }: a round web in it,
-- half as wide and high as `a` and `b`, `off` along x from the web's middle. A rope is { at, dir,
-- long }: where it sticks, its direction from the orb, and its length outside the orb.

local Gait = require("@/gait")
local add, sub, dot, len, norm, cross = Gait.add, Gait.sub, Gait.dot, Gait.len, Gait.norm, Gait.cross

local Span = {}

-- As in model/web.py: half width, half height, cells across, cells up.
Span.SIZES = { a = { 1.5, 1.7, 2, 1 }, b = { 2.3, 2.3, 2, 2 }, c = { 3.3, 2.7, 2, 2 }, d = { 4.6, 3.0, 4, 2 }, e = { 6.0, 3.2, 4, 2 },
    g = { 3.6, 3.6, 4, 2 } }
local BIG_FIRST = { "e", "d", "c", "b", "a" }
local CORNERS = { 0, 30, 65, 115, 150, 180, 210, 245, 295, 330 } -- degrees
local POWER = 3

local UP = { 0, 0, 1 }
local LEAST, MOST = 2.4, 30 -- metres between the two sides
local ONE = 15 -- a wider web is two orbs side by side
local SINK = 0.15 -- the web's line runs so far under the surfaces that were aimed at, so that it meets both
local EYE = 2 -- metres over the ground where the gap is measured
local LOW = 5.7 -- aimed at no higher than this, the web stands on the ground
local OVER = 0.15 -- the lowest thread is so far over it
local LONG, STEEP_LONG = 9, 5.5 -- longest ropes: to the sides, and up or down
local TURN, TURNS, ASIDE = math.rad(3), 16, 13 -- looking for things on either side

-- How far the edge of an orb is from its middle.
function Span.rim(size, angle)
    local s = Span.SIZES[size]
    return (math.abs(math.cos(angle) / s[1]) ^ POWER + math.abs(math.sin(angle) / s[2]) ^ POWER) ^ (-1 / POWER)
end

-- How far to the side an orb still is at `h` over or under its middle.
function Span.wide(orb, h)
    local t = math.min(0.97, math.abs(h) / orb.b)
    return orb.a * (1 - t ^ POWER) ^ (1 / POWER)
end

-- The two things on either side of `q` that a web across the direction `ahead` could hang between:
-- place, normal, place, normal. Or nil, and how many places were found left and right.
function Span.sides(ray, q, ahead)
    ahead = Gait.along(ahead, UP) or { 0, 1, 0 }
    local right = cross(ahead, UP)
    local found = { {}, {} }
    for side = 1, 2 do
        local out = side == 1 and -1 or 1
        for k = -TURNS, TURNS do
            local a = k * TURN
            local d = add({ 0, 0, 0 }, right, out * math.cos(a))
            d = add(d, ahead, math.sin(a))
            local p, n = ray(q, add(q, d, ASIDE))
            if p and math.abs(n[3]) < 0.6 then table.insert(found[side], { p = p, n = n, d = d, far = len(sub(p, q)) }) end
        end
    end
    local best, least = nil, math.huge
    for _, l in ipairs(found[1]) do
        for _, r in ipairs(found[2]) do
            local bend = 1 + dot(l.d, r.d) -- 0: straight through q
            -- Short and straight; of two alike, the one more square to the way he looks.
            local cost = (l.far + r.far) * (1 + 3 * bend) + 0.08 * math.abs(dot(sub(r.p, l.p), ahead))
            if bend < 0.25 and cost < least and len(sub(r.p, l.p)) > LEAST then best, least = { l, r }, cost end
        end
    end
    if best == nil then return nil, #found[1], #found[2] end
    return best[1].p, best[1].n, best[2].p, best[2].n
end

-- The free way from `p` to both sides along x: { left, right, middle } or nil when a side is open.
local function gap_at(ray, p, x, left, right)
    local l, r = ray(p, add(p, x, -left - 1)), ray(p, add(p, x, right + 1))
    if l == nil or r == nil then return nil end
    local far, near = len(sub(l, p)), len(sub(r, p))
    return { wide = far + near, at = add(p, x, (near - far) / 2) }
end

local function rope(orb, angle, at)
    local from = add(add(orb.at, orb.x, math.cos(angle) * Span.rim(orb.size, angle)), UP, math.sin(angle) * Span.rim(orb.size, angle))
    local way = sub(at, from)
    -- Shorter than nothing: the thing it holds on to is inside the edge.
    local spoke = norm(sub(from, orb.at))
    if dot(way, spoke) < 0.05 then return { at = at, dir = spoke, long = 0 } end
    return { at = at, dir = norm(way), long = len(way) }
end

-- The ropes of an orb. `open`: the side (-1, 1) where the other orb of the web is, or 0.
local function hold(ray, orb, half, open, ends)
    orb.ropes = {}
    local sides = { [-1] = 0, [1] = 0 }
    for _, degrees in ipairs(CORNERS) do
        local angle = math.rad(degrees)
        local c, s = math.cos(angle), math.sin(angle)
        local side, steep = c > 0 and 1 or -1, math.abs(s) > 0.7
        local dir = add(add({ 0, 0, 0 }, orb.x, c), UP, s)
        local rim = Span.rim(orb.size, angle)
        local wall = half / math.abs(c)
        local most = rim + (steep and STEEP_LONG or LONG)
        local at = ray(orb.at, add(orb.at, dir, math.min(most, side == open and wall or wall + 0.6)))
        if at == nil and not steep and wall <= most then
            local meets = add(orb.at, dir, wall)
            if side == open then
                at = meets -- tied to the other orb
            else
                -- The rope would pass just in front of the surface.
                local n = ends[side].n
                at = ray(add(meets, n, 0.8), add(meets, n, -0.8))
            end
        end
        if at then
            table.insert(orb.ropes, rope(orb, angle, at))
            if not steep then sides[side] = sides[side] + 1 end
        end
    end
    -- Whatever else fails, it holds where he aimed.
    for side = -1, 1, 2 do
        if side ~= open and sides[side] == 0 then table.insert(orb.ropes, rope(orb, side == 1 and 0 or math.pi, ends[side].at)) end
    end
end

-- A web between two places on surfaces, or nil and why not.
function Span.between(ray, a, na, b, nb)
    local pa, pb = add(a, na, -SINK), add(b, nb, -SINK)
    local way = { pb[1] - pa[1], pb[2] - pa[2], 0 }
    local width = len(way)
    if width < LEAST then return nil, "Too close together" end
    if width > MOST then return nil, "Too far apart" end
    local x = norm(way)
    local line = (a[3] + b[3]) / 2
    local middle = { (pa[1] + pb[1]) / 2, (pa[2] + pb[2]) / 2, line }
    local ground = ray(add(middle, UP, 1), add(middle, UP, -40)) or ray(add(middle, UP, 8), middle)
    local low = ground ~= nil and line - ground[3] <= LOW

    -- The widest free way between them.
    local best = nil
    for _, t in ipairs({ 0.5, 0.4, 0.6, 0.3, 0.7, 0.2, 0.8 }) do
        local p = add(pa, way, t)
        p[3] = low and ground[3] + EYE or line
        local gap = gap_at(ray, p, x, width * t, width * (1 - t))
        if gap and (best == nil or gap.wide > best.wide + 0.1) then best = gap end
        if best and t == 0.5 then break end
    end
    if best == nil then best = { wide = width, at = { middle[1], middle[2], low and ground[3] + EYE or line } } end
    if best.wide < LEAST - 0.4 then return nil, "Too close together" end

    local web = { at = best.at, x = x, y = cross(UP, x), z = UP, half = best.wide / 2, orbs = {}, low = low }
    local n = best.wide > ONE and 2 or 1
    local room = math.huge
    if low then
        local over = ray(add(best.at, UP, -0.5), add(best.at, UP, 7))
        if over then room = over[3] - best.at[3] + EYE end
    end
    local size = "a"
    for _, name in ipairs(BIG_FIRST) do
        local s = Span.SIZES[name]
        if s[1] <= web.half / n + 0.05 and room >= 1.5 * s[2] then size = name break end
    end
    local s = Span.SIZES[size]
    local ends = { [-1] = { at = a, n = na }, [1] = { at = b, n = nb } }
    for i = 1, n do
        local off = n == 1 and 0 or (i == 1 and -0.5 or 0.5) * web.half
        local at = add(best.at, x, off)
        if low then
            local floor = ray(add(at, UP, 1), add(at, UP, -6))
            at[3] = (floor and floor[3] or ground[3]) + s[2] + OVER
        end
        local orb = { at = at, x = x, size = size, a = s[1], b = s[2], off = off }
        hold(ray, orb, web.half / n, n == 1 and 0 or (i == 1 and 1 or -1), ends)
        table.insert(web.orbs, orb)
    end
    web.at = { best.at[1], best.at[2], web.orbs[1].at[3] }
    return web
end

-- A web that lies on a surface.
function Span.lying(at, n)
    local x = Gait.along({ 0.3, 1, 0.2 }, n) or { 1, 0, 0 }
    local s = Span.SIZES.g
    local web = { at = at, x = x, y = n, z = cross(x, n), half = s[1], lying = true }
    web.orbs = { { at = add(at, n, 0.07), x = x, size = "g", a = s[1], b = s[2], off = 0, ropes = {} } }
    return web
end

-- What an orb is made of: { model, at, r, f, u (its axes), first (its place in the order it is woven) }.
local ROPE, TIE, PIECE = 3.6, 1.6, 3.5 -- the lengths in model/web.py; and how much of a rope one piece adds
function Span.pieces(web)
    local list = {}
    for _, orb in ipairs(web.orbs) do
        local s = Span.SIZES[orb.size]
        local cells = {}
        for k = 0, s[3] * s[4] - 1 do
            local across, up = ((k % s[3] + 0.5) / s[3] * 2 - 1) * s[1], ((math.floor(k / s[3]) + 0.5) / s[4] * 2 - 1) * s[2]
            table.insert(cells, { model = string.format("wb_%s_%d", orb.size, k + 1), at = add(add(orb.at, web.x, across), web.z, up),
                r = web.x, f = web.y, u = web.z, orb = orb, far = across * across + up * up })
        end
        table.sort(cells, function(p, q) return p.far < q.far end)
        for i, c in ipairs(cells) do
            c.first = i
            table.insert(list, c)
        end
        for _, one in ipairs(orb.ropes) do
            local side = norm(cross(one.dir, math.abs(dot(one.dir, web.y)) < 0.9 and web.y or UP))
            local function part(model, long, from) -- `from`: metres from where it sticks
                table.insert(list, { model = model, at = add(one.at, one.dir, -from - long / 2), r = side, f = one.dir, u = cross(side, one.dir), orb = orb, rope = true })
            end
            local short = one.long < TIE - 0.1
            part(short and "wb_tie" or "wb_rope", short and TIE or ROPE, 0)
            local covered = ROPE
            while not short and covered < one.long do
                part("wb_line", ROPE, covered - (ROPE - PIECE))
                covered = covered + PIECE
            end
        end
    end
    return list
end

-- The same web as lines { points }, for as long as there are no models.
function Span.lines(web)
    local list = {}
    for _, orb in ipairs(web.orbs) do
        local function point(angle, share)
            local r = (web.lying and orb.a or Span.rim(orb.size, angle)) * share
            return add(add(orb.at, web.x, math.cos(angle) * r), web.z, math.sin(angle) * r)
        end
        local spokes = 12
        for i = 1, spokes do table.insert(list, { orb.at, point(i / spokes * 2 * math.pi, 1) }) end
        for _, share in ipairs({ 0.25, 0.5, 0.75, 1 }) do
            local points = {}
            for i = 0, spokes * 2 do table.insert(points, point(i / spokes * math.pi, i % 2 == 0 and share or share * 0.91)) end
            table.insert(list, points)
        end
        for _, one in ipairs(orb.ropes) do table.insert(list, { one.at, add(one.at, one.dir, -one.long) }) end
    end
    return list
end

return Span
