-- Timber! Chainsaw (mod id batman_TimberChainsaw).
--
-- On top of normal weapon wear (which the multiplier already covers), a running saw
-- loses points through CSB42.applyWear(item, amount): per zombie killed, and on some
-- tree hits. That runs on the server or in single-player, always with the saw in the
-- player's hands, where WearRefund already gives the Maintenance bonus, so here only
-- the multiplier is applied, to the amount before it's taken.

local ModWear = require "DurableTools/ModWear"

local Chainsaw = { label = "Timber! Chainsaw" }

function Chainsaw.scale(item, amount)
    local kept = ModWear.scaleLoss(amount, ModWear.factor())
    if kept ~= amount then
        ModWear.log(string.format("%s chainsaw wear %s -> %s", item:getFullType(), tostring(amount), tostring(kept)))
    end
    return kept
end

function Chainsaw.install()
    if type(CSB42) ~= "table" then return false, false end
    return ModWear.hook(CSB42, "applyWear", function(original)
        return function(item, amount, ...)
            if item ~= nil and type(amount) == "number" and amount > 0 then
                local kept = ModWear.safely("chainsaw wear", Chainsaw.scale, item, amount)
                if kept then amount = kept end
            end
            return original(item, amount, ...)
        end
    end)
end

return Chainsaw
