-- Neat Lockpicking (mod id NeatLockpicking): the store-bought lockpick.
--
-- A store lockpick loses 1 condition per use through
-- NeatLockpick_Unlock.applyLockpickConsume(player, item, sync); at its last point it's
-- used up instead, as are bobby pins, which this leaves alone. In multiplayer the
-- client runs it too, as a prediction, and the server decides: the roll happens on the
-- server (or in single-player), which sends the client the result when it differs.
-- A lockpick is a tool, so it lasts multiplier x Maintenance bonus times as long.

local ModWear = require "DurableTools/ModWear"

local Lockpicks = { label = "Neat Lockpicking lockpicks" }

local function unlock()
    if type(NeatLockpick_Unlock) == "table" then return NeatLockpick_Unlock end
    return nil
end

function Lockpicks.isStoreLockpick(item)
    local U = unlock()
    return U ~= nil and type(U.isStoreLockpick) == "function" and U.isStoreLockpick(item) == true
end

-- WearRefund leaves store lockpicks to this hook, even in a player's hands.
ModWear.handleWearOf(Lockpicks.isStoreLockpick)

-- Points this use should cost (0, 1, or more below a 1.0 multiplier).
function Lockpicks.cost(player)
    return ModWear.scaleLoss(1, ModWear.factor(player))
end

local function syncToOwner(item)
    if isServer() then pcall(function() item:syncItemFields() end) end
end

function Lockpicks.install()
    local U = unlock()
    if not U then return false, false end
    return ModWear.hook(U, "applyLockpickConsume", function(original)
        return function(player, item, sync, ...)
            -- Only a store lockpick with a point to spare loses condition; the rest is
            -- used up as usual. A multiplayer client only predicts.
            if isClient() or not player or not item or not Lockpicks.isStoreLockpick(item)
                    or item:getConditionMax() <= 0 or item:getCondition() <= 1 then
                return original(player, item, sync, ...)
            end
            local cost = ModWear.safely("lockpick wear", Lockpicks.cost, player)
            if cost == nil or cost == 1 then return original(player, item, sync, ...) end
            local cond = item:getCondition()
            if cost <= 0 then
                syncToOwner(item)
                ModWear.log(string.format("%s kept its condition (%d of %d)",
                    item:getFullType(), cond, item:getConditionMax()))
                return true
            end
            local result = original(player, item, sync, ...)
            item:setCondition(math.max(1, cond - cost), false) -- the mod's own -1 already made the sound
            syncToOwner(item)
            return result
        end
    end)
end

return Lockpicks
