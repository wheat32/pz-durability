-- Corpse Plow Attachment (mod id PlowAttachment): the Heavy Duty Plow.
--
-- That mod wears its blade down in its own Lua, on the server or in single-player:
-- hard impacts, the hood and engine hits the blade takes instead, and bodies hit at
-- speed all go through PlowBlade.damageBlade. After each call, the points the blade
-- lost are kept or given back so it lasts `multiplier` times as long.

local Config = require "DurableTools/Config"
local ModWear = require "DurableTools/ModWear"
local VehicleParts = require "DurableTools/Compat/VehicleParts"

local Plow = { label = "Corpse Plow Attachment (Heavy Duty Plow)" }

-- nil unless `part` is a vehicle part (the plow mod's ash code passes other arguments).
local function conditionOf(part)
    if part == nil then return nil end
    local ok, cond = pcall(function() return part:getCondition() end)
    if ok and type(cond) == "number" then return cond end
    return nil
end

function Plow.install()
    return ModWear.hook(PlowBlade, "damageBlade", function(original)
        return function(vehicle, part, amount, why, ...)
            local before = Config.includeVehicleArmor() and conditionOf(part) or nil
            local result = original(vehicle, part, amount, why, ...)
            if before then
                ModWear.safely("plow wear", VehicleParts.settle, vehicle, part, before)
            end
            return result
        end
    end)
end

return Plow
