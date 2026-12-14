-- Sandbox settings and the rules for which items the mod touches.

local Config = {}

Config.LOG_PREFIX = "[DurableTools] "

Config.DEFAULTS = {
    InfiniteDurability = false,
    DurabilityMultiplier = 2.0,
    MaintenanceBonusPerLevel = 5.0,
    IncludeFirearms = true,
    IncludeClothing = true,
    FewerBlockedHoles = true,
    IncludeVehicleArmor = true,
}

local function clamp(value, low, high)
    if value < low then return low end
    if value > high then return high end
    return value
end

function Config.get(name)
    local vars = SandboxVars and SandboxVars.DurableTools
    local value = vars and vars[name]
    if value == nil then
        return Config.DEFAULTS[name]
    end
    return value
end

-- Tools never wear out. Overrides the multiplier and the Maintenance bonus.
function Config.infiniteDurability()
    return Config.get("InfiniteDurability") == true
end

-- How many times longer tools last for everyone (1.0 = vanilla).
function Config.durabilityMultiplier()
    return clamp(tonumber(Config.get("DurabilityMultiplier")) or Config.DEFAULTS.DurabilityMultiplier, 0.1, 10.0)
end

-- Extra tool life per Maintenance level, as a fraction (5% -> 0.05).
function Config.maintenanceBonusPerLevel()
    local percent = tonumber(Config.get("MaintenanceBonusPerLevel")) or Config.DEFAULTS.MaintenanceBonusPerLevel
    return clamp(percent, 0.0, 50.0) / 100.0
end

function Config.includeFirearms()
    return Config.get("IncludeFirearms") ~= false
end

-- Shoes, helmets, armor and other worn gear. Holes torn by attacks are left alone.
function Config.includeClothing()
    return Config.get("IncludeClothing") ~= false
end

-- Fewer tears when clothing blocks a zombie's attack. See HoleGuard.lua.
function Config.fewerBlockedHoles()
    return Config.get("FewerBlockedHoles") ~= false
end

-- Vehicle armor and plows from other mods. See Compat.lua.
function Config.includeVehicleArmor()
    return Config.get("IncludeVehicleArmor") ~= false
end

-- Which item definitions get their wear chance scaled. Clothing never does: a shoe's
-- wear chance also sets how often stomping hurts the foot, so clothing gets its
-- longer life from WearRefund instead. Generators are appliances, not tools.
function Config.isScriptEligible(scriptItem)
    if not scriptItem then return false end
    if ItemType and ItemType.CLOTHING and scriptItem:isItemType(ItemType.CLOTHING) then return false end
    if ItemTag and ItemTag.GENERATOR and scriptItem:hasTag(ItemTag.GENERATOR) then return false end
    if scriptItem:isRanged() and not Config.includeFirearms() then return false end
    return true
end

-- Whether an item's wear is watched (and refunded). Checked every tick for held
-- items, so the answer is cached per item type.
local eligibleByType = {}

function Config.resetCache()
    eligibleByType = {}
end

function Config.isItemEligible(item)
    if not item then return false end
    local fullType = item:getFullType()
    local cached = eligibleByType[fullType]
    if cached == nil then
        if instanceof(item, "Clothing") then
            cached = Config.includeClothing() and item:getConditionMax() > 0
        else
            cached = item:getConditionMax() > 0 and Config.isScriptEligible(item:getScriptItem())
        end
        eligibleByType[fullType] = cached
    end
    return cached
end

return Config
