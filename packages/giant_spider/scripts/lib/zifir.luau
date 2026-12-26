-- Zifir, the jester: 26 objects of 21 models (model/zifir.py) on the bones
-- of the player, who is hidden meanwhile. Call from vise.on_tick or on_unload only.

local Costume = require("@/costume")

local SPEC = {}
local function piece(model, part) table.insert(SPEC, { model = model, part = part }) end

piece("zf_glow", "head")
piece("zf_hand_l", "handL")
piece("zf_hand_r", "handR")
for _, s in ipairs({ "L", "R" }) do
    piece("zf_arm", "arm" .. s)
    piece("zf_fore", "fore" .. s)
    piece("zf_thigh", "thigh" .. s)
    piece("zf_calf", "calf" .. s)
    piece("zf_foot", "foot" .. s)
end
for i = 1, 2 do
    piece("zf_ruff_" .. i, "chest")
    piece("zf_chest_" .. i, "chest")
    piece("zf_hips_" .. i, "hips")
    piece("zf_horns_" .. i, "head")
end
for i = 1, 4 do piece("zf_mask_" .. i, "head") end
piece("zf_cowl", "head")

return Costume.new("Zifir", "Zifir model, build 4", "zifir", SPEC)
