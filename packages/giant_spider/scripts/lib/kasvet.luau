-- Kasvet, a clown of our own: 34 objects of 33 models (model/kasvet.py) on the bones of the player,
-- who is hidden meanwhile. Call from vise.on_tick or on_unload only.

local Costume = require("@/costume")

local SPEC = {}
local function piece(model, part) table.insert(SPEC, { model = model, part = part }) end

piece("kv_glow", "head")
-- His two sides are of different cloth.
for side, s in pairs({ l = "L", r = "R" }) do
    for _, limb in ipairs({ "hand", "arm", "fore", "thigh", "calf" }) do piece("kv_" .. limb .. "_" .. side, limb .. s) end
    piece("kv_foot", "foot" .. s)
end
for i = 1, 2 do
    piece("kv_ruff_" .. i, "chest")
    piece("kv_hips_" .. i, "hips")
    piece("kv_hat_" .. i, "head")
end
for i = 1, 3 do piece("kv_chest_" .. i, "chest") end
for i = 1, 4 do piece("kv_hair_" .. i, "head") end
for i = 1, 8 do piece("kv_head_" .. i, "head") end

return Costume.new("Kasvet", "Kasvet model, build 1", "kasvet", SPEC)
