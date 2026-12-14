-- tsarslib's vehicle tuning (mod id tsarslib) and Standardized Vehicle Upgrades 3,
-- which builds on it: bullbars, plows, bumpers and other protection.
--
-- Each protection part runs ATATuning2.Update.Protection as its update, on the server
-- or in single-player (SVU replaces tsarslib's version with its own). When a part it
-- protects drops below 80, the protection loses 1 and that part goes back to full. The
-- game finds the function by name on every update, so wrapping it works even though
-- SVU swaps it in after tsarslib.

local Config = require "DurableTools/Config"
local ModWear = require "DurableTools/ModWear"
local VehicleParts = require "DurableTools/Compat/VehicleParts"

local Tuning2Armor = { label = "Standardized Vehicle Upgrades / tsarslib protection" }

function Tuning2Armor.install()
    if type(ATATuning2) ~= "table" then return false, false end
    return ModWear.hook(ATATuning2.Update, "Protection", function(original)
        return function(vehicle, part, elapsedMinutes, ...)
            local before = nil
            if part ~= nil and Config.includeVehicleArmor() then before = part:getCondition() end
            local result = original(vehicle, part, elapsedMinutes, ...)
            if before then
                ModWear.safely("vehicle protection wear", VehicleParts.settle, vehicle, part, before)
            end
            return result
        end
    end)
end

return Tuning2Armor
