-- The mod's sounds, played at places in the world. sounds/spec.py and sounds/recorded.py make the
-- files in assets/sounds.
-- Call from vise.on_tick only.

local Settings = require("@/settings")

local Sound = {}

local TAKES = { step = 8, web = 3, thread = 2, wrap = 2, trap = 2, bite = 3, grab = 3, leap = 2, land = 3, change = 1, lid = 2, blow = 1, pop = 1, money = 2,
    drip = 4, pace = 4, wade = 4,
    hello = 1, creep = 1 }
local NEAR, FAR = 14, 90 -- metres: full loudness, silence
local QUEUE_MOST, QUEUE_SECONDS = 6, 0.25
local STEP_GAP = 0.06 -- seconds between two footsteps

local queue = {} -- { file, at, loud, t }: one starts every frame, because starting one takes a while
local last = {} -- name -> the take played last
local swinging = {} -- leg -> its foot was in the air
local step_in = 0
local gone, failed = {}, 0 -- files that could not be played; how many in a row
local FAILED_MOST = 3 -- so many different ones in a row: it is not the files, so nothing is tried any more
local broken = false
local voice = nil -- the long sound that is being played

local function take_of(name)
    local takes = TAKES[name]
    local take = math.random(takes)
    if take == last[name] then take = take % takes + 1 end
    last[name] = take
    return "@/assets/sounds/" .. name .. (takes > 1 and "_" .. take or "") .. ".wav"
end

local function begin(file, at, loud)
    if gone[file] then return nil end
    local ok, answer = pcall(vise.audio.play_at, file, at[1], at[2], at[3],
        { volume = math.min(4, loud * Settings.values.volume / 50), near = NEAR, far = FAR })
    if ok then
        failed = 0
        return answer
    end
    gone[file], failed = true, failed + 1
    broken = failed >= FAILED_MOST
    vise.log("giant_spider: no sound: " .. tostring(answer))
    return nil
end

-- `loud`: 1 as recorded.
function Sound.play(name, at, loud)
    if Settings.values.volume <= 0 or #queue >= QUEUE_MOST then return end
    table.insert(queue, { file = take_of(name), at = at, loud = loud or 1, t = 0 })
end

-- One long sound at a time, which goes along with whoever makes it (Sound.follow) and can be cut off.
function Sound.speak(name, at, loud)
    Sound.hush()
    if broken or Settings.values.volume <= 0 then return end
    voice = begin(take_of(name), at, loud or 1)
end

function Sound.follow(at)
    if voice == nil then return end
    local ok, going = pcall(vise.audio.move, voice, at[1], at[2], at[3])
    if not (ok and going) then voice = nil end
end

function Sound.hush()
    if voice ~= nil then pcall(vise.audio.stop, voice) end
    voice = nil
end

function Sound.speaking() return voice ~= nil end

-- A tap for every foot of the spider `s` that comes down.
function Sound.steps(s, dt, speed)
    step_in = math.max(0, step_in - dt)
    for i, leg in ipairs(s.legs) do
        local down = swinging[i] and not leg.swing and not s.airborne
        swinging[i] = leg.swing ~= nil
        if down and step_in <= 0 then
            step_in = STEP_GAP
            Sound.play("step", leg.tip, 0.5 + math.min(0.5, speed / 12))
        end
    end
end

-- Every frame, with the place and the yaw of the camera.
function Sound.tick(dt, eye, yaw)
    if broken then return end
    if eye then pcall(vise.audio.listener, eye[1], eye[2], eye[3], yaw) end
    for i = #queue, 1, -1 do
        queue[i].t = queue[i].t + dt
        if queue[i].t > QUEUE_SECONDS then table.remove(queue, i) end
    end
    local q = table.remove(queue, 1)
    if q then begin(q.file, q.at, q.loud) end
end

return Sound
