-- The settings, the F2 menu that changes them, and their file.
-- Settings.tick runs in vise.on_tick; Settings.hud only draws.

local Game = require("@/game")

local Settings = {}

local STORE = "settings"
-- What the arrow keys do in the game itself: phone, map size, character wheel, headlights... and,
-- for those who have put it on them, walking (the last two).
local ARROW_CONTROLS = { 0x4CF871D0, 0x0F39B3D4, 0x972F8D1E, 0xE8342FF2, 0x580C4473, 0xF1301666, 0x4D8FB4C1, 0xFDA83190 }

local function percent(v) return string.format("%d%%", v) end
local function on_off(v) return v and "On" or "Off" end

-- Switches have no `step`; the other rows go from `lo` to `hi`.
local ROWS = {
    { id = "model", label = "Spider look", default = true, show = function(v) return v and "3D model" or "Lines" end },
    { id = "far_camera", label = "Far camera (F1)", default = true, show = on_off },
    { id = "camera", label = "Camera distance", default = 8.5, lo = 5, hi = 14, step = 0.5,
        show = function(v) return string.format("%.1f m", v) end },
    { id = "volume", label = "Volume", default = 80, lo = 0, hi = 100, step = 10, show = percent },
    { id = "pace", label = "Running speed", default = 150, lo = 100, hi = 500, step = 50, show = percent },
    { id = "leap", label = "Leap strength", default = 100, lo = 50, hi = 200, step = 25, show = percent },
    { id = "bite", label = "Bite strength", default = 100, lo = 50, hi = 300, step = 50, show = percent },
    { id = "balloon", label = "Red balloon", default = true, show = on_off },
    { id = "money", label = "Money is seen from", default = 25, lo = 10, hi = 50, step = 5, show = function(v) return string.format("%d m", v) end },
    { id = "people", label = "People money draws", default = 2, lo = 1, hi = 12, step = 1, show = function(v) return string.format("%d", v) end },
    { id = "peek", label = "Peek out of manhole", default = false, show = on_off },
    -- Until v0.14.0 `sewer_light`: what was saved then was for lamps that were far too weak.
    { id = "sewer_lamps", label = "Light in the sewer", default = 100, lo = 20, hi = 400, step = 20, show = percent },
    { id = "help", label = "Help text", default = true, show = on_off },
    { label = "Reset everything", reset = true },
}

Settings.KEYS = { "F2", "UP", "DOWN", "LEFT", "RIGHT" }
Settings.values = {}
Settings.open = false
local row = 1

local function set_defaults()
    for _, r in ipairs(ROWS) do
        if r.id then Settings.values[r.id] = r.default end
    end
end

local function save() pcall(vise.storage.set, STORE, Settings.values) end

-- Takes over what was saved, except values that make no sense.
function Settings.load()
    set_defaults()
    local ok, saved = pcall(vise.storage.get, STORE)
    if not ok or type(saved) ~= "table" then return end
    for _, r in ipairs(ROWS) do
        local v = r.id and saved[r.id]
        if r.id and type(v) == type(r.default) and (not r.step or v >= r.lo and v <= r.hi) then Settings.values[r.id] = v end
    end
end

-- F1 does this too, without the menu.
function Settings.flip(id)
    Settings.values[id] = not Settings.values[id]
    save()
end

local function change(r, way)
    if r.reset then
        if way < 0 then return end
        set_defaults()
        save()
    elseif r.step then
        -- To the next whole step, also from a value saved when the steps were others.
        local at = (Settings.values[r.id] - r.lo) / r.step
        at = way > 0 and math.floor(at + 1e-6) + 1 or math.ceil(at - 1e-6) - 1
        Settings.values[r.id] = math.max(r.lo, math.min(r.hi, r.lo + at * r.step))
        save()
    else
        Settings.flip(r.id)
    end
end

-- Keeps the arrow keys from the game for this frame.
function Settings.hold_arrows()
    for _, control in ipairs(ARROW_CONTROLS) do
        Game.call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, control, true)
    end
end

-- `pressed`: key -> pressed since the last frame.
function Settings.tick(pressed)
    if pressed["F2"] then Settings.open = not Settings.open end
    if not Settings.open then return end
    Settings.hold_arrows()
    if pressed["UP"] then row = (row - 2) % #ROWS + 1 end
    if pressed["DOWN"] then row = row % #ROWS + 1 end
    if pressed["LEFT"] then change(ROWS[row], -1) end
    if pressed["RIGHT"] then change(ROWS[row], 1) end
end

-- `status`: a line about the 3D model.
function Settings.hud(status)
    if not Settings.open then return end
    local w, h = vise.ui.viewport_size()
    local width, line = 380, 28
    local x, y = w - width - 40, h * 0.18
    vise.ui.draw_rect(x, y, width, line * (#ROWS + 3) + 16, 0.05, 0.03, 0.03, 0.85, 8)
    vise.ui.draw_rect(x, y, width, 4, 0.75, 0.12, 0.08, 1, 2)
    vise.ui.draw_text(x + 16, y + 14, "SETTINGS", 1, 0.85, 0.75, 1)
    for i, r in ipairs(ROWS) do
        local at = y + 12 + line * i
        if i == row then vise.ui.draw_rect(x + 8, at - 3, width - 16, line - 2, 0.55, 0.10, 0.07, 0.75, 4) end
        vise.ui.draw_text(x + 16, at + 2, r.label, 1, 1, 1, 1)
        if r.id then vise.ui.draw_text(x + 250, at + 2, "< " .. r.show(Settings.values[r.id]) .. " >", 1, 0.85, 0.75, 1) end
    end
    vise.ui.draw_text(x + 16, y + 16 + line * (#ROWS + 1), status, 0.75, 0.75, 0.75, 1)
    vise.ui.draw_text(x + 16, y + 14 + line * (#ROWS + 2), "Arrow keys: choose, change  |  F2: close", 0.75, 0.75, 0.75, 1)
end

return Settings
