-- Durable Gear (mod id DurableTools): wiring. See DurableTools/ScriptScaling.lua (everyone's multiplier),
-- DurableTools/WearRefund.lua (Maintenance bonus and worn gear) and
-- DurableTools/HoleGuard.lua (fewer tears from blocked attacks) and DurableTools/Compat.lua
-- (other mods' own wear: vehicle armor and plows, bags, a chainsaw, lockpicks).

require "Entity/TimedActions/ISHandcraftAction"

local Config = require "DurableTools/Config"
local ScriptScaling = require "DurableTools/ScriptScaling"
local WearRefund = require "DurableTools/WearRefund"
local HoleGuard = require "DurableTools/HoleGuard"
local Compat = require "DurableTools/Compat"

-- Sandbox settings are known once a world loads. Applying is idempotent, so it is
-- hooked on every startup event a client, a server or single-player might see.
local lastSettings = nil
local function applyScaling()
    Compat.install() -- other mods' wear functions, once their Lua has loaded
    local settings = tostring(Config.infiniteDurability()) .. "/" .. tostring(Config.durabilityMultiplier())
        .. "/" .. tostring(Config.includeFirearms()) .. "/" .. tostring(Config.includeClothing())
    if settings == lastSettings then return end
    lastSettings = settings
    ScriptScaling.apply()
end

Events.OnInitGlobalModData.Add(applyScaling)
Events.OnGameStart.Add(applyScaling)
if Events.OnServerStarted then
    Events.OnServerStarted.Add(applyScaling)
end

-- Admins can change sandbox settings mid-game (Admin Panel, or the debug menu in
-- single-player). Look for a new value every few seconds and re-apply it.
local SETTINGS_CHECK_TICKS = 300
local ticksSinceCheck = 0

local function onTick()
    ticksSinceCheck = ticksSinceCheck + 1
    if ticksSinceCheck >= SETTINGS_CHECK_TICKS and lastSettings ~= nil then
        ticksSinceCheck = 0
        applyScaling()
    end
    HoleGuard.onTick()
    WearRefund.onTick()
end

Events.OnWeaponHitCharacter.Add(function(attacker, target, weapon)
    pcall(WearRefund.countHit, attacker, target, weapon)
end)

local tickErrorLogged = false
Events.OnTick.Add(function()
    local ok, err = pcall(onTick)
    if not ok and not tickErrorLogged then
        tickErrorLogged = true
        print(Config.LOG_PREFIX .. "tick handler failed: " .. tostring(err))
    end
end)

-- Crafting: tools the recipe keeps (saws, needles, can openers...) may sit in the
-- inventory or a nearby container rather than in the player's hands.
local originalPerformRecipe = ISHandcraftAction.performRecipe
function ISHandcraftAction:performRecipe(...)
    local action = self
    local function gatherLists()
        local lists = {}
        local data = action.logic and action.logic:getRecipeData()
        if data then
            lists[#lists + 1] = data:getAllKeepInputItems()
        end
        if action.items and type(action.items) ~= "table" then
            lists[#lists + 1] = action.items
        end
        return lists
    end
    return WearRefund.around(self.character, gatherLists, originalPerformRecipe, self, ...)
end
