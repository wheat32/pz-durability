-- Knox Packs (mod id KnoxPacks): bags worn on the back or carried in a hand.
--
-- With the mod's own Enable Wear option on, it checks every ten in-game minutes, on the
-- server or in single-player, whether each bag a moving player carries loses a point,
-- with the chance KnoxPacks.Wear.chance(bag, move) returns. That chance is divided by
-- the multiplier and the carrier's Maintenance bonus, like clothing. Bags follow the
-- Include Clothing & Armor option.

local Config = require "DurableTools/Config"
local ModWear = require "DurableTools/ModWear"

local Bags = { label = "Knox Packs bags" }

local function knoxPacks()
    if type(KnoxPacks) == "table" and type(KnoxPacks.Wear) == "table" then return KnoxPacks end
    return nil
end

-- Bags this hook wears. WearRefund leaves them alone, so a bag carried in the hands
-- doesn't get the Maintenance bonus twice.
function Bags.handles(item)
    local KP = knoxPacks()
    return KP ~= nil and instanceof(item, "InventoryContainer") and KP.wears(item) == true
end
ModWear.handleWearOf(Bags.handles)

function Bags.factor(bag)
    local container = bag:getContainer()
    local carrier = container and container:getCharacter() or nil
    return ModWear.factor(carrier)
end

function Bags.install()
    local KP = knoxPacks()
    if not KP then return false, false end
    return ModWear.hook(KP.Wear, "chance", function(original)
        return function(bag, move, ...)
            local chance = original(bag, move, ...)
            if type(chance) ~= "number" or chance <= 0 or not Config.includeClothing() then return chance end
            local factor = ModWear.safely("bag wear", Bags.factor, bag)
            if not factor then return chance end
            if factor == ModWear.INFINITE then return 0 end
            return chance / factor
        end
    end)
end

return Bags
