-- Global durability multiplier.
--
-- Every use of a tool rolls a 1-in-N chance to lose a point of condition, where
-- N = ConditionLowerChanceOneIn x (how heavy the use is) + skill bonus.
-- Sharpness and head-condition rolls derive from the same stat. Multiplying
-- ConditionLowerChanceOneIn on the item definition therefore stretches tool life by
-- about the same factor for every kind of use (crafting, combat, chopping, digging).
--
-- Infinite durability sets the stat so high that a roll almost never comes up;
-- WearRefund gives back the rare point that still gets through.
--
-- The game resets item definitions and Lua together when you leave a save, so the
-- originals captured here always match the definitions being edited.

local Config = require "DurableTools/Config"

local ScriptScaling = {
    originals = {},   -- full type -> wear chance before this mod touched it
    knownValues = {}, -- full type -> set of values this mod has seen or applied
    applied = false,
    version = 0,      -- bumped on every apply() so held weapons get re-synced
    -- 1-in-a-million per use. Kept well below the integer limit because the game
    -- multiplies it (by up to 6 for light crafting uses).
    INFINITE_WEAR_CHANCE = 1000000,
}

function ScriptScaling.scaled(original, multiplier)
    return math.max(1, math.floor(original * multiplier + 0.5))
end

function ScriptScaling.apply()
    local manager = getScriptManager()
    if not manager then return end

    Config.resetCache()
    local infinite = Config.infiniteDurability()
    local multiplier = Config.durabilityMultiplier()
    local items = manager:getAllItems()
    local changed, eligible = 0, 0

    for i = 0, items:size() - 1 do
        local scriptItem = items:get(i)
        local fullType = scriptItem:getFullName()
        local original = ScriptScaling.originals[fullType]
        if original == nil then
            original = scriptItem:getConditionLowerChance()
            ScriptScaling.originals[fullType] = original
            ScriptScaling.knownValues[fullType] = { [original] = true }
        end

        if original > 0 then
            local target = original
            if Config.isScriptEligible(scriptItem) then
                if infinite then
                    target = ScriptScaling.INFINITE_WEAR_CHANCE
                else
                    target = ScriptScaling.scaled(original, multiplier)
                end
                eligible = eligible + 1
            end
            ScriptScaling.knownValues[fullType][target] = true
            if scriptItem:getConditionLowerChance() ~= target then
                scriptItem:setConditionLowerChance(target)
                changed = changed + 1
            end
        end
    end

    ScriptScaling.applied = true
    ScriptScaling.version = ScriptScaling.version + 1
    local mode = infinite and "infinite durability" or string.format("durability x%.2f", multiplier)
    print(Config.LOG_PREFIX .. string.format("%s applied to %d item types (%d updated)", mode, eligible, changed))
end

-- Weapons (axes, hammers, knives, screwdrivers...) copy the wear chance when they
-- are created, and the copy is not saved. One loaded before apply() ran still has
-- the vanilla value. Bring it in line, but only if it holds a value this mod knows
-- about, so per-item changes made by other mods are left alone.
function ScriptScaling.syncInstance(item)
    if not ScriptScaling.applied or not instanceof(item, "HandWeapon") then return end
    local scriptItem = item:getScriptItem()
    if not scriptItem then return end
    local target = scriptItem:getConditionLowerChance()
    local current = item:getConditionLowerChance()
    if current == target then return end
    local known = ScriptScaling.knownValues[scriptItem:getFullName()]
    if known and known[current] then
        item:setConditionLowerChance(target)
    end
end

return ScriptScaling
