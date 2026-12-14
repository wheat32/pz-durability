-- Shared pieces for other mods' own wear code (see DurableTools/Compat.lua): how much
-- longer something should last, how many lost points to keep, and wrapping a mod's
-- function.

local Config = require "DurableTools/Config"
local WearRefund = require "DurableTools/WearRefund"

local ModWear = {
    INFINITE = math.huge,
}

-- How many times as long something should last: the durability multiplier, times this
-- player's Maintenance bonus when a player is given. ModWear.INFINITE with infinite
-- durability.
function ModWear.factor(player)
    if Config.infiniteDurability() then return ModWear.INFINITE end
    local factor = Config.durabilityMultiplier()
    if player then factor = factor * WearRefund.lifeBonus(player) end
    return factor
end

-- Items whose wear a hook here handles in full, Maintenance bonus included, so
-- WearRefund leaves them alone even in a player's hands.
function ModWear.handleWearOf(check)
    table.insert(WearRefund.skipChecks, check)
end

-- Of `points` about to be lost, how many to lose so that, on average, wear comes
-- `factor` times as slowly. Whole points are rolled one by one (each kept with chance
-- 1 - 1/factor, or each costing extra below 1.0); fractions are simply divided.
function ModWear.scaleLoss(points, factor)
    if type(points) ~= "number" or points <= 0 then return points end
    if factor == ModWear.INFINITE then return 0 end
    if math.abs(factor - 1.0) < 1e-9 then return points end
    if points ~= math.floor(points) then return points / factor end
    if factor > 1.0 then
        return points - WearRefund.rollPoints(points, 1.0 - 1.0 / factor)
    end
    return points + WearRefund.extraPoints(points, factor)
end

-- The condition something should end up at after dropping from `before` to `after`.
function ModWear.settle(before, after, factor)
    if after >= before then return after end
    return math.max(0, before - ModWear.scaleLoss(before - after, factor))
end

-- One console line per wrapped mod function, the first time it's wrapped.
function ModWear.log(message)
    print(Config.LOG_PREFIX .. message)
end

-- Replaces owner[key] with makeWrapper(original), unless the function there is already
-- one of ours. A mod that swaps in its own version later gets wrapped again on the next
-- call. Returns true when owner[key] is (now) wrapped, and whether it was just wrapped.
local ours = setmetatable({}, { __mode = "k" })

function ModWear.hook(owner, key, makeWrapper)
    if type(owner) ~= "table" then return false, false end
    local current = owner[key]
    if type(current) ~= "function" then return false, false end
    if ours[current] then return true, false end
    local wrapper = makeWrapper(current)
    ours[wrapper] = true
    owner[key] = wrapper
    return true, true
end

-- Runs fn(...) and logs (once per message) instead of raising, so a change in another
-- mod can never break it through us.
local reported = {}
function ModWear.safely(label, fn, ...)
    local ok, result = pcall(fn, ...)
    if ok then return result end
    local message = label .. " failed: " .. tostring(result)
    if not reported[message] then
        reported[message] = true
        ModWear.log(message)
    end
    return nil
end

return ModWear
