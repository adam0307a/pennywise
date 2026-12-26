-- What is heard of a costume: its greeting when it has appeared, and something creepy when it comes
-- close to somebody. Call from vise.on_tick only.

local Gait = require("@/gait")
local Game = require("@/game")
local Sound = require("@/sound")

local Voice = {}

local HELLO_AFTER = 0.9 -- seconds after the change, whose own sound is loudest before that
local MOUTH = { 0, 0, 0.8 } -- from the player's origin
local NEAR = 7 -- metres: somebody this close is creeped out
local QUIET_FIRST, QUIET_LEAST, QUIET_MOST = 12, 35, 60 -- seconds without the creepy sound
local PEEK_QUIET = 1.2 -- the same when he starts to peek out of a manhole
local LOOK_EVERY = 0.4 -- seconds between two looks for people

local age, quiet, look_in = 0, 0, 0
local greeting, greeted = "hello", false
local met = {} -- people who have been creeped out: once each

-- Everybody close by who is alive and on foot, and how far the nearest is.
local function close_by(at)
    local list, best = {}, nil
    for _, e in ipairs(Game.peds()) do
        local p = not met[e] and Game.coords(e)
        local far = p and Gait.len(Gait.sub(p, at))
        if far and far < NEAR and not Game.dead(e) and not Game.riding(e) then
            table.insert(list, e)
            best = math.min(best or far, far)
        end
    end
    return list, best
end

-- `name`: the sound of the greeting.
function Voice.start(name)
    greeting = name
    age, quiet, look_in, greeted, met = 0, name == "creep" and QUIET_LEAST or QUIET_FIRST, 0, false, {}
end

function Voice.stop() Sound.hush() end

-- He peeks out of a manhole: whoever is near hears him soon.
function Voice.peek() quiet = math.min(quiet, PEEK_QUIET) end

-- Every frame while the player, who is at `at`, wears a costume. `seen`: it is in sight.
function Voice.tick(at, seen, dt)
    local mouth = Gait.add(at, MOUTH)
    Sound.follow(mouth)
    age, quiet, look_in = age + dt, quiet - dt, look_in - dt
    if not seen then return end
    if not greeted then
        if age < HELLO_AFTER then return end
        greeted = true
        Sound.speak(greeting, mouth)
        return
    end
    if quiet > 0 or look_in > 0 or Sound.speaking() then return end
    look_in = LOOK_EVERY
    local people, far = close_by(at)
    if far == nil then return end
    for _, e in ipairs(people) do met[e] = true end
    quiet = QUIET_LEAST + math.random() * (QUIET_MOST - QUIET_LEAST)
    Sound.speak("creep", mouth)
    vise.log(string.format("giant_spider: creeps out %d, the nearest %.1f m away", #people, far))
end

return Voice
