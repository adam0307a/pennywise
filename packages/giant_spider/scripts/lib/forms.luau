-- What the player can turn into, and the F3 menu to choose it.
-- Forms.tick runs in vise.on_tick; Forms.hud only draws.

local Settings = require("@/settings")

local Forms = {}

-- A new creature gets a line here. `next`: what the menu offers first while being this.
local LIST = {
    { id = "human", label = "Human", next = "zifir" },
    { id = "zifir", label = "Zifir", next = "spider" },
    { id = "kasvet", label = "Kasvet", next = "spider" },
    { id = "pennywise", label = "Pennywise", next = "spider" },
    { id = "spider", label = "Giant Spider", next = "zifir" },
}
local OPEN_SECONDS = 6 -- closes by itself after this long without a key
local ENTER = 0x0D

Forms.LIST = LIST
Forms.KEYS = { ENTER }
Forms.open = false
Forms.row = 1 -- the line that is lit
Forms.now = "human"
local left = 0

local function number(id)
    for i, f in ipairs(LIST) do if f.id == id then return i end end
end

-- `now`: the form the player has. Returns the chosen one, or nil.
function Forms.tick(pressed, now, dt)
    Forms.now = now
    left = left - dt
    if Settings.open or left <= 0 then Forms.open = false end
    if pressed["F3"] and not Forms.open then
        Forms.open, Settings.open = true, false
        Forms.row, left = number(LIST[number(now)].next), OPEN_SECONDS
        Settings.hold_arrows()
        return nil
    end
    if not Forms.open then return nil end
    Settings.hold_arrows()
    if pressed["UP"] then Forms.row, left = (Forms.row - 2) % #LIST + 1, OPEN_SECONDS end
    if pressed["DOWN"] then Forms.row, left = Forms.row % #LIST + 1, OPEN_SECONDS end
    if pressed["LEFT"] or pressed["F3"] then Forms.open = false end
    if pressed[ENTER] or pressed["RIGHT"] then
        Forms.open = false
        if LIST[Forms.row].id ~= now then return LIST[Forms.row].id end
    end
    return nil
end

function Forms.hud()
    if not Forms.open then return end
    local w, h = vise.ui.viewport_size()
    local width, line = 360, 34
    local x, y = (w - width) / 2, h * 0.30
    vise.ui.draw_rect(x, y, width, line * #LIST + 78, 0.04, 0.02, 0.06, 0.88, 8)
    vise.ui.draw_rect(x, y, width, 4, 0.50, 0.90, 0.20, 1, 2)
    vise.ui.draw_text(x + 16, y + 14, "TURN INTO", 0.75, 1, 0.55, 1)
    for i, f in ipairs(LIST) do
        local at = y + 10 + line * i
        if i == Forms.row then vise.ui.draw_rect(x + 8, at - 4, width - 16, line - 4, 0.36, 0.14, 0.44, 0.9, 4) end
        vise.ui.draw_text(x + 20, at + 3, f.label .. (f.id == Forms.now and "  (now)" or ""), 1, 1, 1, 1)
    end
    vise.ui.draw_text(x + 16, y + line * #LIST + 52, "Up / Down: choose  |  ENTER: turn  |  F3: close", 0.75, 0.75, 0.75, 1)
end

return Forms
