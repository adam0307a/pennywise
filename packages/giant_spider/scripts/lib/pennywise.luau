-- Pennywise (2017/2019 Bill Skarsgard): 26 objects of 21 models (model/pennywise.py) on the bones
-- of the player, who is hidden meanwhile. Call from vise.on_tick or on_unload only.

local Costume = require("@/costume")

local SPEC = {}
local function piece(model, part) table.insert(SPEC, { model = model, part = part }) end

piece("pw_glow", "head")
piece("pw_hand_l", "handL")
piece("pw_hand_r", "handR")
for _, s in ipairs({ "L", "R" }) do
    piece("pw_arm", "arm" .. s)
    piece("pw_fore", "fore" .. s)
    piece("pw_thigh", "thigh" .. s)
    piece("pw_calf", "calf" .. s)
    piece("pw_foot", "foot" .. s)
end
for i = 1, 2 do
    piece("pw_ruff_" .. i, "chest")
    piece("pw_chest_" .. i, "chest")
    piece("pw_hips_" .. i, "hips")
    piece("pw_hair_" .. i, "head")
end
for i = 1, 4 do piece("pw_mask_" .. i, "head") end
piece("pw_cowl", "head")

return Costume.new("Pennywise", "Pennywise model, build 4", "pennywise", SPEC)
