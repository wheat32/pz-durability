-- Fewer holes from blocked zombie attacks.
--
-- When clothing blocks a zombie's attack, the game may still tear the outermost layer
-- at that spot: a hole, some lost condition, and the "ZombieRipClothing" sound. All of
-- that happens in the frame's animation pass, after every character has updated, and a
-- new sound only starts at the player's next update. OnTick runs in between, so a tear
-- found here can be undone before its sound starts or the hole is ever drawn.
--
-- Attacks that get through (a scratch, cut or bite) always keep their holes, and so
-- does a spot that had a patch, which Lua can't put back exactly.
--
-- Multiplayer: a zombie's attack is worked out on the computer of the player who owns
-- that zombie, which the server normally makes the player it is attacking. A blocked
-- tear stays on that computer until the game next sends the player's clothing to the
-- server (mostly from the dirt update, which runs before attacks in a frame), and
-- clients never lower clothing condition, so this runs on each player's own computer
-- for their own characters, and resends their clothing after an undo in case anything
-- sent it in between. A hit that gets through is only wounded later, by the server, so
-- there the zombie's own record of whether its attack did damage decides. The server
-- does nothing here: its rolls for hits that got through are left as in vanilla.

local Config = require "DurableTools/Config"
local WearRefund = require "DurableTools/WearRefund"

local HoleGuard = {
    RIP_SOUND = "ZombieRipClothing",
    snapshots = {}, -- worn item id -> { holes, patches, cond, holeParts, patchParts }
}

function HoleGuard.isActive()
    return not isServer() and Config.includeClothing() and Config.fewerBlockedHoles()
end

-- Chance to undo a blocked-attack tear, so blocked attacks tear `factor` times less
-- often (never with infinite durability).
function HoleGuard.undoChance(player, item)
    if Config.infiniteDurability() then return 1.0 end
    local factor = WearRefund.lifeFactor(player, item)
    if factor <= 1.0 then return 0.0 end
    return 1.0 - 1.0 / factor
end

function HoleGuard.snapshot(item)
    local s = {
        holes = item:getHolesNumber(),
        patches = item:getPatchesNumber(),
        cond = item:getCondition(),
        holeParts = {},
        patchParts = {},
    }
    local visual = item:getVisual()
    if visual then
        for i = 0, BloodBodyPartType.MAX:index() - 1 do
            local part = BloodBodyPartType.FromIndex(i)
            if visual:getHole(part) > 0 then s.holeParts[i] = true end
            if item:getPatchType(part) then s.patchParts[i] = true end
        end
    end
    return s
end

local function changedSince(item, s)
    return item:getHolesNumber() ~= s.holes or item:getPatchesNumber() ~= s.patches
        or item:getCondition() ~= s.cond
end

local function zombieAttacker(player)
    local attacker = player:getAttackedBy()
    if attacker ~= nil and instanceof(attacker, "IsoZombie") then return attacker end
    return nil
end

-- In single-player an attack that gets through wounds that body part in the same
-- frame, so no wound there means clothing blocked it. In multiplayer it also keeps
-- holes over older wounds. Body part indices match clothing part indices. Anything
-- unclear counts as wounded, which keeps the hole.
local function partIsWounded(player, index)
    if index >= BodyPartType.ToIndex(BodyPartType.MAX) then return true end
    local part = player:getBodyDamage():getBodyPart(BodyPartType.FromIndex(index))
    if not part then return true end
    return part:scratched() or part:isCut() or part:bitten()
end

-- Put the garment back the way it was a frame ago and cancel the queued rip sound.
-- A multiplayer client never lowers condition for a tear, so there only the hole goes,
-- and the clothing is sent to the server again (the global syncVisuals() does nothing
-- on a client; the player's own method sends it).
function HoleGuard.undo(player, tear)
    local item = tear.item
    item:getVisual():removeHole(tear.part)
    if not isClient() and item:getCondition() < tear.before.cond then
        item:setCondition(tear.before.cond, false)
    end
    local emitter = player:getEmitter()
    if emitter then emitter:stopSoundByName(HoleGuard.RIP_SOUND) end
    if isClient() then player:syncVisuals() end
end

-- Set by the zombie right after its attack: false when clothing blocked it.
local function attackDidDamage(attacker)
    local ok, didDamage = pcall(function() return attacker:getAttackDidDamage() end)
    if not ok then return nil end
    return didDamage
end

local function describe(tear, didDamage)
    return string.format("%s (part %d, zombie says attack did damage: %s)",
        tear.item:getFullType(), tear.part, tostring(didDamage))
end

local function guardPlayer(player, nextSnapshots)
    if player:isDead() then return end
    local worn = player:getWornItems()
    if not worn then return end

    local torn = {}
    for i = 0, worn:size() - 1 do
        local item = worn:getItemByIndex(i)
        if item and instanceof(item, "Clothing") then
            local id = item:getID()
            local before = HoleGuard.snapshots[id]
            if before and not changedSince(item, before) then
                nextSnapshots[id] = before
            else
                local now = HoleGuard.snapshot(item)
                nextSnapshots[id] = now
                if before then
                    for part in pairs(now.holeParts) do
                        if not before.holeParts[part] then
                            torn[#torn + 1] = { item = item, before = before, part = part }
                        end
                    end
                end
            end
        end
    end

    -- A blocked attack tears exactly one spot on the outermost garment. More than one
    -- new hole means the attack got through every layer, or something else tore it.
    if #torn ~= 1 then return end
    local tear = torn[1]
    local emitter = player:getEmitter()
    if not (emitter and emitter:isPlaying(HoleGuard.RIP_SOUND)) then return end
    local attacker = zombieAttacker(player)
    if not attacker or partIsWounded(player, tear.part) then return end
    local didDamage = attackDidDamage(attacker)
    if isClient() and didDamage ~= false then return end
    if tear.before.patchParts[tear.part] then return end
    if tear.item:getCondition() <= 0 then return end

    local chance = HoleGuard.undoChance(player, tear.item)
    if chance <= 0.0 then return end
    if chance < 1.0 and WearRefund.random() >= chance then
        print(Config.LOG_PREFIX .. "blocked attack tore " .. describe(tear, didDamage) .. ", kept")
        return
    end
    HoleGuard.undo(player, tear)
    nextSnapshots[tear.item:getID()] = HoleGuard.snapshot(tear.item)
    print(Config.LOG_PREFIX .. "blocked attack tore " .. describe(tear, didDamage) .. ", undone")
end

-- Runs every tick, before WearRefund, so the condition watcher never sees an undone
-- tear. Only this computer's own characters: in multiplayer, those are the players
-- whose attackers it normally runs.
function HoleGuard.onTick()
    if not HoleGuard.isActive() then
        HoleGuard.snapshots = {}
        return
    end
    local nextSnapshots = {}
    for i = 0, getNumActivePlayers() - 1 do
        local player = getSpecificPlayer(i)
        if player then guardPlayer(player, nextSnapshots) end
    end
    HoleGuard.snapshots = nextSnapshots
end

return HoleGuard
