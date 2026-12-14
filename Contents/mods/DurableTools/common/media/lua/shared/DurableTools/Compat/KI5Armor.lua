-- KI5 vehicles (damnlib, mod id damnlib): bumper, window and windshield armor.
--
-- Each KI5 vehicle's armor script runs on the driver's computer: when a protected part
-- (a door, the hood, a window) takes damage, it puts that part back and takes a few
-- points off the armor instead, both through DAMN.Armor:setPartCondition, which then
-- sends the result to the server. Every call that lowers a part is armor wear (the
-- other calls only raise parts back), so the new condition is adjusted before it's set.

local Config = require "DurableTools/Config"
local ModWear = require "DurableTools/ModWear"
local VehicleParts = require "DurableTools/Compat/VehicleParts"

local KI5Armor = { label = "KI5 vehicle armor (damnlib)" }

function KI5Armor.adjust(part, condition)
    return VehicleParts.target(part, part:getCondition(), condition)
end

function KI5Armor.install()
    if type(DAMN) ~= "table" then return false, false end
    return ModWear.hook(DAMN.Armor, "setPartCondition", function(original)
        return function(self, part, condition, ...)
            if type(condition) == "number" and part ~= nil and Config.includeVehicleArmor() then
                local adjusted = ModWear.safely("KI5 armor wear", KI5Armor.adjust, part, condition)
                if adjusted then condition = adjusted end
            end
            return original(self, part, condition, ...)
        end
    end)
end

return KI5Armor
