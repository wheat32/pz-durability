-- Maintenance bonus: each Maintenance level makes tools last longer, multiplicatively.
--
-- Item definitions are shared by every player, so a per-player bonus cannot be
-- written into them. Instead this watches the tools a player is using and, when one
-- loses condition, rolls a chance to give the point back. A refund chance p makes a
-- tool last 1 / (1 - p) times as long.
--
-- Runs where the game applies wear: in single-player, or on the server in
-- multiplayer (combat and crafting wear are server-side there). Clients do nothing,
-- so a point of wear is never rolled twice.

local Config = require "DurableTools/Config"
local ScriptScaling = require "DurableTools/ScriptScaling"

local WearRefund = {
    state = {},          -- item id -> { cond, head, sharp, seen, version }
    ticks = 0,
    PRUNE_EVERY_TICKS = 600,
    FORGET_AFTER_MS = 120000,
}

-- Overridable for tests.
WearRefund.random = function() return ZombRandFloat(0.0, 1.0) end
WearRefund.now = function() return getTimestampMs() end

function WearRefund.isActive()
    return not isClient()
end

-- Total life multiplier this player's Maintenance gives (1.0 = no bonus).
function WearRefund.lifeBonus(player)
    local perLevel = Config.maintenanceBonusPerLevel()
    if perLevel <= 0 or not player then return 1.0 end
    local level = player:getPerkLevel(Perks.Maintenance) or 0
    return 1.0 + perLevel * level
end

-- Chance to undo one point of wear so the tool lasts `bonus` times as long.
-- The point that breaks the tool can't be refunded (the game may already have
-- swapped the item for its broken parts), so for stats that break at zero the other
-- points carry slightly more: solving (max - 1) / (1 - p) + 1 = bonus * max for p.
function WearRefund.refundChance(bonus, maxValue)
    if bonus <= 1.0 then return 0.0 end
    if maxValue == nil then
        return 1.0 - 1.0 / bonus
    end
    if maxValue <= 1 then return 0.0 end
    return 1.0 - (maxValue - 1) / (bonus * maxValue - 1)
end

local function readState(item)
    local s = { cond = item:getCondition() }
    if item:hasHeadCondition() then s.head = item:getHeadCondition() end
    if item:hasSharpness() then s.sharp = item:getSharpness() end
    return s
end

local function rollPoints(lost, chance)
    if chance >= 1.0 then return lost end
    local refunded = 0
    for _ = 1, lost do
        if WearRefund.random() < chance then
            refunded = refunded + 1
        end
    end
    return refunded
end

-- Compare an item's current wear with what was recorded and refund some of the loss
-- (all of it with infinite durability). Returns true if anything was given back.
local function settle(player, item, before, after)
    local infinite = Config.infiniteDurability()
    local bonus = WearRefund.lifeBonus(player)
    if not infinite and bonus <= 1.0 then return false end
    local function chanceFor(maxValue)
        if infinite then return 1.0 end
        return WearRefund.refundChance(bonus, maxValue)
    end
    local refunded = false

    if after.cond < before.cond and after.cond > 0 then
        local points = rollPoints(before.cond - after.cond, chanceFor(item:getConditionMax()))
        if points > 0 then
            after.cond = after.cond + points
            item:setCondition(after.cond, false)
            refunded = true
        end
    end

    if before.head and after.head and after.head < before.head and after.head > 0 then
        local points = rollPoints(before.head - after.head, chanceFor(item:getHeadConditionMax()))
        if points > 0 then
            after.head = after.head + points
            item:setHeadCondition(after.head)
            refunded = true
        end
    end

    if before.sharp and after.sharp and after.sharp < before.sharp then
        local chance = chanceFor(nil)
        if chance >= 1.0 or WearRefund.random() < chance then
            after.sharp = before.sharp
            item:setSharpness(after.sharp)
            refunded = true
        end
    end

    if refunded and isServer() then
        item:syncItemFields()
    end
    return refunded
end

-- Record an item's wear, refunding any loss since the last time it was seen.
function WearRefund.observe(player, item)
    if not item or not Config.isItemEligible(item) then return end
    local id = item:getID()
    local before = WearRefund.state[id]
    if not before or before.version ~= ScriptScaling.version then
        ScriptScaling.syncInstance(item)
    end

    local after = readState(item)
    if before and player then
        settle(player, item, before, after)
    end
    after.seen = WearRefund.now()
    after.version = ScriptScaling.version
    WearRefund.state[id] = after
end

local function addUnique(list, seen, item)
    if not item then return end
    local id = item:getID()
    if not seen[id] then
        seen[id] = true
        list[#list + 1] = item
    end
end

local function addArrayList(list, seen, items)
    if not items then return end
    for i = 0, items:size() - 1 do
        addUnique(list, seen, items:get(i))
    end
end

local function collect(player, gatherLists)
    local items, seen = {}, {}
    addUnique(items, seen, player:getPrimaryHandItem())
    addUnique(items, seen, player:getSecondaryHandItem())
    for _, list in ipairs(gatherLists()) do
        addArrayList(items, seen, list)
    end
    return items
end

local function observeAll(player, items)
    for _, item in ipairs(items) do
        WearRefund.observe(player, item)
    end
end

local errorLogged = false
local function logErrorOnce(err)
    if errorLogged then return end
    errorLogged = true
    print("[DurableTools] tool watcher failed, vanilla wear still applies: " .. tostring(err))
end

-- Run fn(...) and refund wear it caused to the player's hand items and to the tools
-- gatherLists() returns (an array of ArrayLists of InventoryItem). A failure in this
-- mod's own code is logged and never stops fn from running.
function WearRefund.around(player, gatherLists, fn, ...)
    if not WearRefund.isActive() or not player then
        return fn(...)
    end

    local ok, items = pcall(collect, player, gatherLists)
    local err
    if ok then
        ok, err = pcall(observeAll, player, items)
    else
        err = items
    end
    if not ok then logErrorOnce(err) end

    local a, b, c = fn(...)

    if ok then
        local okAfter, errAfter = pcall(observeAll, player, items)
        if not okAfter then logErrorOnce(errAfter) end
    end
    return a, b, c
end

local function forEachPlayer(fn)
    if isServer() then
        local players = getOnlinePlayers()
        if not players then return end
        for i = 0, players:size() - 1 do
            fn(players:get(i))
        end
    else
        for i = 0, getNumActivePlayers() - 1 do
            local player = getSpecificPlayer(i)
            if player then fn(player) end
        end
    end
end

local function watchHands(player)
    if player:isDead() then return end
    local primary = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    if primary then WearRefund.observe(player, primary) end
    if secondary and secondary ~= primary then WearRefund.observe(player, secondary) end
end

function WearRefund.prune()
    local cutoff = WearRefund.now() - WearRefund.FORGET_AFTER_MS
    for id, entry in pairs(WearRefund.state) do
        if entry.seen < cutoff then
            WearRefund.state[id] = nil
        end
    end
end

-- Held tools wear in combat, chopping, digging, foraging, smashing and building.
-- Checking them every tick catches each lost point before the next swing.
function WearRefund.onTick()
    if not WearRefund.isActive() then return end
    forEachPlayer(watchHands)
    WearRefund.ticks = WearRefund.ticks + 1
    if WearRefund.ticks % WearRefund.PRUNE_EVERY_TICKS == 0 then
        WearRefund.prune()
    end
end

return WearRefund
