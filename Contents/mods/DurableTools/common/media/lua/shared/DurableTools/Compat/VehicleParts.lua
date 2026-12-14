-- Shared by the vehicle armor and plow hooks: settling a vehicle part that just lost
-- condition. Vehicle parts get the durability multiplier only; Maintenance is a skill
-- for gear you carry or wear.

local Config = require "DurableTools/Config"
local ModWear = require "DurableTools/ModWear"

local VehicleParts = {}

local function describe(part)
    local item = part:getInventoryItem()
    return item and item:getFullType() or tostring(part:getId())
end

-- A VehiclePart has no getConditionMax(); its item does.
local function conditionMax(part)
    local item = part:getInventoryItem()
    return item and item:getConditionMax() or 100
end

function VehicleParts.log(part, before, worn, final)
    print(Config.LOG_PREFIX .. string.format("%s lost %d condition (%d -> %d of %d); gave back %d",
        describe(part), before - worn, before, worn, conditionMax(part), math.max(0, final - worn)))
end

-- Where a part going from `before` to `condition` should end up instead.
function VehicleParts.target(part, before, condition)
    if condition >= before then return condition end
    local worn = math.max(0, condition)
    local final = ModWear.settle(before, worn, ModWear.factor())
    VehicleParts.log(part, before, worn, final)
    return final
end

-- After a mod lowered a part from `before`: give points back and send the result to
-- clients. Nothing happens when the part was taken off or didn't lose condition.
function VehicleParts.settle(vehicle, part, before)
    if not part:getInventoryItem() then return end
    local after = part:getCondition()
    if after >= before then return end
    local final = VehicleParts.target(part, before, after)
    if final == after then return end
    part:setCondition(final)
    local item = part:getInventoryItem()
    if item and part.doInventoryItemStats then
        pcall(function() part:doInventoryItemStats(item, 0) end)
    end
    if vehicle and vehicle.transmitPartCondition then
        pcall(function() vehicle:transmitPartCondition(part) end)
    end
end

return VehicleParts
