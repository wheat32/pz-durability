-- Maintenance bonus: each Maintenance level makes tools last longer, multiplicatively.
-- Also the whole of the clothing bonus (multiplier and Maintenance together), since
-- clothing definitions are never scaled.
--
-- Item definitions are shared by every player, so a per-player bonus cannot be
-- written into them. Instead this watches the tools a player is using and the gear
-- they wear and, when one loses condition, rolls a chance to give the point back. A
-- refund chance p makes an item last 1 / (1 - p) times as long. Holes torn in
-- clothing by attacks are never given back.
--
-- Runs where the game keeps the real item: in single-player, or on the server in
-- multiplayer (combat and crafting wear are server-side there, and the game sends
-- clothing wear from clients to it). Clients do nothing, so a point of wear is
-- never rolled twice.

local Config = require "DurableTools/Config"
local ScriptScaling = require "DurableTools/ScriptScaling"

local WearRefund = {
    state = {},          -- item id -> { cond, head, sharp, holes, seen, version }
    hits = {},           -- held weapon id -> zombie hits since it last lost condition
    ticks = 0,
    PRUNE_EVERY_TICKS = 600,
    WORN_EVERY_TICKS = 10,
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

-- How many times as long this item should last for this player. Clothing's own wear
-- chance is never scaled, so the durability multiplier is applied here instead.
function WearRefund.lifeFactor(player, item)
    local factor = WearRefund.lifeBonus(player)
    if instanceof(item, "Clothing") then
        factor = factor * Config.durabilityMultiplier()
    end
    return factor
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
    if instanceof(item, "Clothing") then s.holes = item:getHolesNumber() end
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

-- Clothing below a 1.0 multiplier wears faster: each lost point costs extra points,
-- 1 / factor in all on average.
local function extraPoints(lost, factor)
    local perPoint = 1.0 / factor - 1.0
    local whole = math.floor(perPoint)
    local extra = 0
    for _ = 1, lost do
        extra = extra + whole
        if WearRefund.random() < perPoint - whole then
            extra = extra + 1
        end
    end
    return extra
end

-- Compare an item's current wear with what was recorded and refund some of the loss
-- (all of it with infinite durability). Returns true if the item was changed.
local function settle(player, item, before, after)
    -- A new hole means an attack tore the garment. That damage stays as in vanilla.
    if before.holes and after.holes and after.holes > before.holes then return false end

    local infinite = Config.infiniteDurability()
    local factor = WearRefund.lifeFactor(player, item)
    if not infinite and math.abs(factor - 1.0) < 1e-9 then return false end
    local function chanceFor(maxValue)
        if infinite then return 1.0 end
        return WearRefund.refundChance(factor, maxValue)
    end
    local refunded = false

    if after.cond < before.cond and after.cond > 0 then
        local lost = before.cond - after.cond
        if not infinite and factor < 1.0 then
            local extra = extraPoints(lost, factor)
            if extra > 0 then
                after.cond = math.max(0, after.cond - extra)
                item:setCondition(after.cond, false)
                refunded = true
            end
        else
            local points = rollPoints(lost, chanceFor(item:getConditionMax()))
            if points > 0 then
                after.cond = after.cond + points
                item:setCondition(after.cond, false)
                refunded = true
            end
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

-- One line per lost point of a tool or weapon, so wear can be checked in console.txt
-- against the wear chance: a weapon loses a point about once in (wear chance +
-- Maintenance) hits, before any is given back.
local function logWear(player, item, from, to, final)
    local id = item:getID()
    local hits = WearRefund.hits[id]
    WearRefund.hits[id] = nil
    local fullType = item:getFullType()
    print(Config.LOG_PREFIX .. string.format(
        "%s lost %d condition (%d -> %d of %d)%s; wear chance %d (vanilla %s), Maintenance %d; gave back %d",
        fullType, from - to, from, to, item:getConditionMax(),
        hits and string.format(" after %d hits", hits) or "",
        item:getConditionLowerChance(), tostring(ScriptScaling.originals[fullType]),
        player:getPerkLevel(Perks.Maintenance) or 0, final - to))
end

-- Record an item's wear, refunding any loss since the last time it was seen.
-- Checks (item -> true) for items whose wear another hook handles in full (see
-- ModWear.handleWearOf): Knox Packs bags and store lockpicks.
WearRefund.skipChecks = {}

function WearRefund.isSkipped(item)
    for i = 1, #WearRefund.skipChecks do
        local ok, skip = pcall(WearRefund.skipChecks[i], item)
        if ok and skip then return true end
    end
    return false
end

function WearRefund.observe(player, item)
    if not item or not Config.isItemEligible(item) or WearRefund.isSkipped(item) then return end
    local id = item:getID()
    local before = WearRefund.state[id]
    if not before or before.version ~= ScriptScaling.version then
        ScriptScaling.syncInstance(item)
    end

    local after = readState(item)
    if before and player then
        local worn = after.cond
        settle(player, item, before, after)
        if worn < before.cond and not instanceof(item, "Clothing") then
            logWear(player, item, before.cond, worn, after.cond)
        end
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

-- Logged once when a tool comes into the hands, to show the wear chance in use.
local function observeHeld(player, item)
    local firstLook = WearRefund.state[item:getID()] == nil
    WearRefund.observe(player, item)
    if firstLook and WearRefund.state[item:getID()] ~= nil and not instanceof(item, "Clothing") then
        local fullType = item:getFullType()
        print(Config.LOG_PREFIX .. string.format("holding %s (condition %d of %d): wear chance %d (vanilla %s)",
            fullType, item:getCondition(), item:getConditionMax(), item:getConditionLowerChance(),
            tostring(ScriptScaling.originals[fullType])))
    end
end

local function watchHands(player)
    if player:isDead() then return end
    local primary = player:getPrimaryHandItem()
    local secondary = player:getSecondaryHandItem()
    if primary then observeHeld(player, primary) end
    if secondary and secondary ~= primary then observeHeld(player, secondary) end
end

-- Counts a player's weapon hits on zombies for the wear log (not shoves or stomps).
function WearRefund.countHit(attacker, target, weapon)
    if not WearRefund.isActive() or not attacker or not weapon then return end
    if not instanceof(attacker, "IsoPlayer") or not instanceof(target, "IsoZombie") then return end
    if attacker:isDoShove() then return end
    local id = weapon:getID()
    if WearRefund.state[id] == nil then return end
    WearRefund.hits[id] = (WearRefund.hits[id] or 0) + 1
end

-- Worn gear wears more rarely (stomping in shoes, hits on armor that can't tear),
-- so it is checked every few ticks rather than every tick.
local function watchWorn(player)
    if player:isDead() or not Config.includeClothing() then return end
    local worn = player:getWornItems()
    if not worn then return end
    for i = 0, worn:size() - 1 do
        local item = worn:getItemByIndex(i)
        if item and instanceof(item, "Clothing") then
            WearRefund.observe(player, item)
        end
    end
end

function WearRefund.prune()
    local cutoff = WearRefund.now() - WearRefund.FORGET_AFTER_MS
    for id, entry in pairs(WearRefund.state) do
        if entry.seen < cutoff then
            WearRefund.state[id] = nil
            WearRefund.hits[id] = nil
        end
    end
end

-- Held tools wear in combat, chopping, digging, foraging, smashing and building.
-- Checking them every tick catches each lost point before the next swing.
function WearRefund.onTick()
    if not WearRefund.isActive() then return end
    forEachPlayer(watchHands)
    if WearRefund.ticks % WearRefund.WORN_EVERY_TICKS == 0 then
        forEachPlayer(watchWorn)
    end
    WearRefund.ticks = WearRefund.ticks + 1
    if WearRefund.ticks % WearRefund.PRUNE_EVERY_TICKS == 0 then
        WearRefund.prune()
    end
end

-- Shared with ModWear.
WearRefund.rollPoints = rollPoints
WearRefund.extraPoints = extraPoints

return WearRefund
