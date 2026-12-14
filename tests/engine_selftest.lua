-- In-engine self-test. tests/server_smoke.sh copies this into a throwaway copy of the
-- mod (never the shipped one) and boots a dedicated server, so the mod's Lua runs
-- against the real game classes. Results are printed with the prefix below.

local Config = require "DurableTools/Config"
local WearRefund = require "DurableTools/WearRefund"

local PREFIX = "[DurableTools-selftest] "
local passed, failed = 0, 0

local function check(label, ok, detail)
    if ok then passed = passed + 1 else failed = failed + 1 end
    print(PREFIX .. (ok and "PASS " or "FAIL ") .. label .. (detail and (" (" .. tostring(detail) .. ")") or ""))
end

local function wearChance(fullType)
    local scriptItem = getScriptManager():getItem(fullType)
    return scriptItem and scriptItem:getConditionLowerChance()
end

local fakePlayer = {
    getPerkLevel = function(self, perk) return 10 end,
    getPrimaryHandItem = function(self) return nil end,
    getSecondaryHandItem = function(self) return nil end,
}

-- Wear a fresh item to breaking, one point at a time, with the watcher looking after
-- each point. Returns the mean number of points of wear over `trials` items.
local function meanLife(fullType, trials, useHead)
    local total = 0
    for _ = 1, trials do
        local item = instanceItem(fullType)
        WearRefund.observe(fakePlayer, item)
        local events = 0
        while true do
            if useHead then
                if item:getHeadCondition() <= 0 then break end
                item:setHeadCondition(item:getHeadCondition() - 1)
            else
                if item:getCondition() <= 0 then break end
                item:setCondition(item:getCondition() - 1, false)
            end
            events = events + 1
            WearRefund.observe(fakePlayer, item)
        end
        total = total + events
    end
    return total / trials
end

local function setOption(name, value)
    local sandbox = getSandboxOptions()
    sandbox:set("DurableTools." .. name, value)
    sandbox:toLua()
end

-- Checks for DurableTools/Compat.lua against whichever of those mods are loaded.
local function compatChecks()
    local Compat = require "DurableTools/Compat"
    check("vehicle armor included by default", Config.includeVehicleArmor() == true)
    local activeIds = {}
    local mods = getActivatedMods()
    for i = 0, mods:size() - 1 do activeIds[#activeIds + 1] = tostring(mods:get(i)) end
    check("active mod ids readable", #activeIds > 0, table.concat(activeIds, ","))

    local realRandom = WearRefund.random
    local function withOptions(infinite, multiplier, fn)
        setOption("InfiniteDurability", infinite)
        setOption("DurabilityMultiplier", multiplier)
        local ok, err = pcall(fn)
        WearRefund.random = realRandom
        setOption("InfiniteDurability", false)
        setOption("DurabilityMultiplier", 2.0)
        if not ok then check("compat check crashed: " .. tostring(err), false) end
    end

    local loaded = 0
    for _, hook in ipairs(Compat.hooks) do
        local hooked = hook.install()
        if hooked then loaded = loaded + 1 end
        print(PREFIX .. hook.label .. ": " .. (hooked and "hooked" or "not loaded"))
    end

    -- Corpse Plow Attachment: its real damageBlade on a stand-in blade.
    if type(PlowBlade) == "table" then
        local blade = { cond = 100, item = instanceItem("Base.CorpsePlowBlade") }
        function blade:getCondition() return self.cond end
        function blade:setCondition(c) self.cond = c end
        function blade:getInventoryItem() return self.item end
        function blade:getId() return "Blade" end
        local vehicle = { transmitPartCondition = function() end }
        withOptions(false, 2.0, function()
            WearRefund.random = function() return 0.0 end
            PlowBlade.damageBlade(vehicle, blade, 12, "self-test impact")
            check("plow x2: every point given back", blade.cond == 100, blade.cond)
            WearRefund.random = function() return 0.99 end
            PlowBlade.damageBlade(vehicle, blade, 12, "self-test impact")
            check("plow x2: no point given back", blade.cond == 90, blade.cond)
        end)
    end

    -- tsarslib / SVU: only checkable as hooked here (the update needs a real vehicle).
    if type(ATATuning2) == "table" then
        check("vehicle protection update is still a function", type(ATATuning2.Update.Protection) == "function")
    end

    -- Knox Packs: the real chance for a full bag, with and without the hook.
    if type(KnoxPacks) == "table" and type(KnoxPacks.Wear) == "table" then
        local bag = instanceItem("KnoxPacks.KP_Bag_DayPack")
        check("made a Knox Packs bag", bag ~= nil)
        if bag then
            local inv = bag:getItemContainer()
            for _ = 1, 200 do
                if inv:getContentsWeight() >= inv:getCapacity() then break end
                inv:AddItem("Base.Plank")
            end
            withOptions(false, 2.0, function()
                setOption("IncludeClothing", false)
                local vanilla = KnoxPacks.Wear.chance(bag, 1)
                setOption("IncludeClothing", true)
                local ours = KnoxPacks.Wear.chance(bag, 1)
                check("bag chance halved at x2", vanilla > 0 and math.abs(ours - vanilla / 2) < 1e-9,
                    tostring(vanilla) .. " -> " .. tostring(ours))
            end)
        end
    end

    -- Timber! Chainsaw: its real applyWear on a real saw.
    if type(CSB42) == "table" then
        local saw = instanceItem(CSB42.FULLTYPE_OFF)
        check("made a chainsaw", saw ~= nil)
        if saw then
            local start = saw:getCondition()
            withOptions(true, 2.0, function()
                CSB42.applyWear(saw, 12)
                check("chainsaw: infinite durability keeps it whole", saw:getCondition() == start, saw:getCondition())
            end)
            withOptions(false, 1.0, function()
                CSB42.applyWear(saw, 3)
                check("chainsaw: x1 wears as the mod says", saw:getCondition() == start - 3, saw:getCondition())
            end)
        end
    end

    -- Neat Lockpicking: its real applyLockpickConsume on a real lockpick.
    if type(NeatLockpick_Unlock) == "table" then
        local made, player = pcall(function() return IsoPlayer.new(getCell()) end)
        local pick = instanceItem("NeatLockpicking.Lockpick")
        check("made a lockpick and a player", made and player ~= nil and pick ~= nil)
        if made and player and pick then
            player:getInventory():AddItem(pick)
            local start = pick:getCondition()
            withOptions(true, 2.0, function()
                local used = NeatLockpick_Unlock.applyLockpickConsume(player, pick, true)
                check("lockpick: infinite durability keeps it whole", used == true and pick:getCondition() == start,
                    pick:getCondition())
            end)
            withOptions(false, 1.0, function()
                NeatLockpick_Unlock.applyLockpickConsume(player, pick, true)
                check("lockpick: x1 loses 1", pick:getCondition() == start - 1, pick:getCondition())
            end)
        end
    end

    print(PREFIX .. loaded .. " other mods hooked")
end

local function run()
    print(PREFIX .. "starting; isServer=" .. tostring(isServer()) .. " isClient=" .. tostring(isClient()))

    -- Global multiplier on item definitions (defaults: x2, firearms included)
    check("Hammer 30 -> 60", wearChance("Base.Hammer") == 60, wearChance("Base.Hammer"))
    check("Axe 35 -> 70", wearChance("Base.Axe") == 70, wearChance("Base.Axe"))
    check("Saw 10 -> 20", wearChance("Base.Saw") == 20, wearChance("Base.Saw"))
    check("Screwdriver 6 -> 12", wearChance("Base.Screwdriver") == 12, wearChance("Base.Screwdriver"))
    check("Pistol 200 -> 400", wearChance("Base.Pistol") == 400, wearChance("Base.Pistol"))
    check("Generator untouched (30)", wearChance("Base.Generator") == 30, wearChance("Base.Generator"))
    check("Dust mask untouched (1)", wearChance("Base.Hat_DustMask") == 1, wearChance("Base.Hat_DustMask"))
    check("Shoes untouched (12, also the stomp foot-injury odds)", wearChance("Base.Shoes_Black") == 12,
        wearChance("Base.Shoes_Black"))

    -- Weapon instances
    local hammer = instanceItem("Base.Hammer")
    check("new Hammer instance uses 60", hammer:getConditionLowerChance() == 60, hammer:getConditionLowerChance())
    hammer:setConditionLowerChance(30)
    WearRefund.observe(fakePlayer, hammer)
    check("stale Hammer instance synced to 60", hammer:getConditionLowerChance() == 60, hammer:getConditionLowerChance())

    -- Eligibility with real item classes
    check("Saw eligible", Config.isItemEligible(instanceItem("Base.Saw")) == true)
    check("Hammer eligible", Config.isItemEligible(instanceItem("Base.Hammer")) == true)
    check("Shoes eligible (worn gear)", Config.isItemEligible(instanceItem("Base.Shoes_Black")) == true)
    check("Army helmet eligible (worn gear)", Config.isItemEligible(instanceItem("Base.Hat_Army")) == true)
    check("Generator not eligible", Config.isItemEligible(instanceItem("Base.Generator")) == false)

    -- Maintenance 10 at 5%/level -> 1.5x life, using real items and real RNG
    local sawLife = meanLife("Base.Saw", 4000, false)
    check("Saw life ~15 wear points at Maintenance 10", math.abs(sawLife - 15.0) < 0.4, sawLife)

    local axe = instanceItem("Base.Axe")
    check("Axe has head condition and sharpness", axe:hasHeadCondition() and axe:hasSharpness(),
        "head=" .. tostring(axe:hasHeadCondition()) .. " sharp=" .. tostring(axe:hasSharpness()))
    if axe:hasHeadCondition() then
        local headMax = axe:getHeadConditionMax()
        local headLife = meanLife("Base.Axe", 4000, true)
        check("Axe head life ~1.5x of " .. headMax, math.abs(headLife - 1.5 * headMax) < 0.5, headLife)
    end

    local knife = instanceItem("Base.HuntingKnife")
    WearRefund.observe(fakePlayer, knife)
    local refunds, trials = 0, 4000
    for _ = 1, trials do
        knife:setSharpness(1.0)
        WearRefund.observe(fakePlayer, knife)
        knife:setSharpness(0.9)
        WearRefund.observe(fakePlayer, knife)
        if knife:getSharpness() > 0.95 then refunds = refunds + 1 end
    end
    check("Knife sharpness refunded ~1/3 of the time", math.abs(refunds / trials - 1 / 3) < 0.03, refunds / trials)

    -- Worn gear: the x2 multiplier and Maintenance 10 (+50%) both come from refunds -> 3x
    local shoeLife = meanLife("Base.Shoes_Black", 2000, false)
    check("Shoes life ~72 wear points (x2, Maintenance 10)", math.abs(shoeLife - 72.0) < 1.5, shoeLife)

    local realRandom = WearRefund.random
    local shirt = instanceItem("Base.Tshirt_DefaultTEXTURE")
    local visual = shirt:getVisual()
    check("T-shirt has a visual to put holes in", visual ~= nil)
    if visual then
        WearRefund.random = function() return 0.0 end
        WearRefund.observe(fakePlayer, shirt)
        local full = shirt:getCondition()
        visual:setHole(BloodBodyPartType.Torso_Upper)
        shirt:setCondition(full - 3, false)
        WearRefund.observe(fakePlayer, shirt)
        check("hole: T-shirt has 1 hole", shirt:getHolesNumber() == 1, shirt:getHolesNumber())
        check("hole: condition lost to the hole kept", shirt:getCondition() == full - 3, shirt:getCondition())
        shirt:setCondition(full - 4, false)
        WearRefund.observe(fakePlayer, shirt)
        check("wear without a new hole is given back", shirt:getCondition() == full - 3, shirt:getCondition())
        WearRefund.random = realRandom
    end

    -- around() with a real ArrayList, as the crafting and building hooks use it
    local saw = instanceItem("Base.Saw")
    local list = ArrayList.new()
    list:add(saw)
    WearRefund.random = function() return 0.0 end
    local result = WearRefund.around(fakePlayer, function() return { list } end, function()
        saw:setCondition(saw:getCondition() - 1, false)
        return "crafted"
    end)
    WearRefund.random = realRandom
    check("around() passes the result through", result == "crafted", result)
    check("around() refunded the saw", saw:getCondition() == saw:getConditionMax(), saw:getCondition())

    -- Fewer holes from blocked attacks. It only runs in single-player, so check the
    -- pieces that touch real game classes.
    local HoleGuard = require "DurableTools/HoleGuard"
    check("hole guard stays off on a server", HoleGuard.isActive() == false)
    local torso = BloodBodyPartType.Torso_Upper:index()
    check("clothing and body part indices line up", torso == BodyPartType.ToIndex(BodyPartType.Torso_Upper), torso)
    check("17 body parts", BodyPartType.ToIndex(BodyPartType.MAX) == 17, BodyPartType.ToIndex(BodyPartType.MAX))
    local coat = instanceItem("Base.Jacket_LeatherBlack")
    local before = HoleGuard.snapshot(coat)
    local holeParts = 0
    for _ in pairs(before.holeParts) do holeParts = holeParts + 1 end
    check("snapshot of a real jacket", before.holes == 0 and holeParts == 0, before.holes)
    coat:getVisual():setHole(BloodBodyPartType.Torso_Upper)
    coat:setCondition(before.cond - 1, false)
    check("snapshot sees the new hole", HoleGuard.snapshot(coat).holeParts[torso] == true)
    HoleGuard.undo({ getEmitter = function() return nil end }, { item = coat, before = before, part = torso })
    check("undo removes the hole", coat:getHolesNumber() == 0, coat:getHolesNumber())
    check("undo restores condition", coat:getCondition() == before.cond, coat:getCondition())

    local made, zombie = pcall(function() return IsoZombie.new(getCell()) end)
    check("made a test zombie", made and zombie ~= nil, made and "" or zombie)
    if made and zombie then
        check("zombie counts as IsoZombie", instanceof(zombie, "IsoZombie"))
        zombie:setAttackDidDamage(true)
        check("getAttackDidDamage reads true", zombie:getAttackDidDamage() == true)
        zombie:setAttackDidDamage(false)
        check("getAttackDidDamage reads false", zombie:getAttackDidDamage() == false)
        check("getAttackedBy callable", (pcall(function() return zombie:getAttackedBy() end)))
        local emitter = zombie:getEmitter()
        check("emitter isPlaying(name) callable", emitter ~= nil
            and (pcall(function() return emitter:isPlaying("ZombieRipClothing") end)))
        check("emitter stopSoundByName callable", emitter ~= nil
            and (pcall(function() return emitter:stopSoundByName("ZombieRipClothing") end)))
    end

    -- Multiplayer clients resend clothing with the player's own syncVisuals(). Here, on
    -- the server, it only goes to nearby clients (none), but it shows Lua can call it.
    local madePlayer, testPlayer = pcall(function() return IsoPlayer.new(getCell()) end)
    check("made a test player", madePlayer and testPlayer ~= nil, madePlayer and "" or testPlayer)
    if madePlayer and testPlayer then
        local synced, err = pcall(function() testPlayer:syncVisuals() end)
        check("player:syncVisuals() callable", synced, synced and "" or err)
    end

    -- Other mods' own wear. With EXTRA_MOD_DIRS set, server_smoke.sh loads those mods
    -- too, and their real functions run through the hooks here.
    compatChecks()

    check("crafting hook installed", type(ISHandcraftAction) == "table" and type(ISHandcraftAction.performRecipe) == "function")
    check("building hook installed", type(ISBuildIsoEntity) == "table" and type(ISBuildIsoEntity.create) == "function")
end

local function finish()
    print(PREFIX .. string.format("DONE %d passed, %d failed", passed, failed))
end

-- Change sandbox settings the way the Admin Panel does, let the server tick, and
-- check the mod re-applied them. Each stage waits 400 ticks (the mod checks every 300).

local stages = {
    {
        change = function()
            setOption("DurabilityMultiplier", 3.0)
            check("SandboxVars sees the new multiplier", SandboxVars.DurableTools.DurabilityMultiplier == 3.0,
                SandboxVars.DurableTools.DurabilityMultiplier)
        end,
        verify = function()
            check("mid-game change picked up: Hammer 30 -> 90", wearChance("Base.Hammer") == 90, wearChance("Base.Hammer"))
            check("mid-game change picked up: Saw 10 -> 30", wearChance("Base.Saw") == 30, wearChance("Base.Saw"))
            check("mid-game change leaves Shoes at 12", wearChance("Base.Shoes_Black") == 12, wearChance("Base.Shoes_Black"))
        end,
    },
    {
        change = function()
            setOption("InfiniteDurability", true)
            setOption("MaintenanceBonusPerLevel", 0.0)
        end,
        verify = function()
            check("infinite: Hammer wear chance 1,000,000", wearChance("Base.Hammer") == 1000000, wearChance("Base.Hammer"))
            check("infinite: Pistol wear chance 1,000,000", wearChance("Base.Pistol") == 1000000, wearChance("Base.Pistol"))
            check("infinite: Dust mask untouched (1)", wearChance("Base.Hat_DustMask") == 1, wearChance("Base.Hat_DustMask"))
            local noSkill = {
                getPerkLevel = function(self, perk) return 0 end,
                getPrimaryHandItem = function(self) return nil end,
                getSecondaryHandItem = function(self) return nil end,
            }
            local axe = instanceItem("Base.Axe")
            WearRefund.observe(noSkill, axe)
            local cond, head = axe:getCondition(), axe:getHeadCondition()
            axe:setCondition(cond - 3, false)
            axe:setHeadCondition(head - 2)
            axe:setSharpness(axe:getSharpness() * 0.5)
            WearRefund.observe(noSkill, axe)
            check("infinite: Axe condition fully given back", axe:getCondition() == cond, axe:getCondition())
            check("infinite: Axe head fully given back", axe:getHeadCondition() == head, axe:getHeadCondition())
            check("infinite: Axe sharpness given back", axe:getSharpness() > 0.99, axe:getSharpness())
            local shoes = instanceItem("Base.Shoes_Black")
            WearRefund.observe(noSkill, shoes)
            local full = shoes:getCondition()
            shoes:setCondition(full - 3, false)
            WearRefund.observe(noSkill, shoes)
            check("infinite: shoe wear fully given back", shoes:getCondition() == full, shoes:getCondition())
            check("infinite: Shoes wear chance still 12", wearChance("Base.Shoes_Black") == 12, wearChance("Base.Shoes_Black"))
        end,
    },
}

local function startLiveChangeChecks()
    local stage, ticks = 1, 0
    stages[1].change()
    local function onTick()
        ticks = ticks + 1
        if ticks < 400 then return end
        ticks = 0
        local ok, err = pcall(stages[stage].verify)
        if not ok then check("stage " .. stage .. " crashed: " .. tostring(err), false) end
        stage = stage + 1
        if stages[stage] then
            ok, err = pcall(stages[stage].change)
            if not ok then check("stage " .. stage .. " setup crashed: " .. tostring(err), false) end
        else
            Events.OnTick.Remove(onTick)
            finish()
        end
    end
    Events.OnTick.Add(onTick)
end

Events.OnServerStarted.Add(function()
    local ok, err = pcall(run)
    if ok then
        ok, err = pcall(startLiveChangeChecks)
    end
    if not ok then
        check("self-test crashed: " .. tostring(err), false)
        finish()
    end
end)
