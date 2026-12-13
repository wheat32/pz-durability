-- Run from the repository root:  lua5.1 tests/run_tests.lua

package.path = "tests/?.lua;" .. package.path
local Mock = require "mock_game"

local tests, failures = {}, 0
local function test(name, fn) tests[#tests + 1] = { name = name, fn = fn } end

local function eq(actual, expected, label)
    if actual ~= expected then
        error(string.format("%s: expected %s, got %s", label or "value", tostring(expected), tostring(actual)), 2)
    end
end

local function near(actual, expected, tolerance, label)
    if math.abs(actual - expected) > tolerance then
        error(string.format("%s: expected %.3f +/- %.3f, got %.3f", label or "value", expected, tolerance, actual), 2)
    end
end

-- Loads the whole mod the way the game does: modules, then wiring files.
local function loadMod()
    Mock.install()
    local mod = {
        Config = require "DurableTools/Config",
        ScriptScaling = require "DurableTools/ScriptScaling",
        WearRefund = require "DurableTools/WearRefund",
    }
    dofile("Contents/mods/DurableTools/common/media/lua/shared/DurableTools_Main.lua")
    dofile("Contents/mods/DurableTools/common/media/lua/server/DurableTools_BuildHook.lua")
    return mod
end

local function vanillaItems()
    local items = {
        hammer = Mock.ScriptItem("Base.Hammer", { clc = 30 }),
        axe = Mock.ScriptItem("Base.Axe", { clc = 35 }),
        saw = Mock.ScriptItem("Base.Saw", { clc = 10, itemType = "normal" }),
        screwdriver = Mock.ScriptItem("Base.Screwdriver", { clc = 6 }),
        tongs = Mock.ScriptItem("Base.KitchenTongs", { clc = 1, itemType = "normal" }),
        pistol = Mock.ScriptItem("Base.Pistol", { clc = 200, ranged = true }),
        shirt = Mock.ScriptItem("Base.Tshirt", { clc = 20, itemType = "clothing" }),
        shoes = Mock.ScriptItem("Base.Shoes_Black", { clc = 12, itemType = "clothing" }),
        helmet = Mock.ScriptItem("Base.Hat_Army", { clc = 10, itemType = "clothing" }),
        generator = Mock.ScriptItem("Base.Generator", { clc = 30, itemType = "normal", tags = { generator = true } }),
        apple = Mock.ScriptItem("Base.Apple", { clc = 0, itemType = "normal" }),
    }
    for _, s in pairs(items) do table.insert(Mock.scriptItems, s) end
    return items
end

-- Wear the held tool one point at a time until it breaks; return how many points of
-- wear it took. Mirrors the game: wear happens, then the next tick the watcher runs.
local function usesUntilBroken(mod, player, item, stat)
    player.primary = item
    mod.WearRefund.onTick()
    local events = 0
    while true do
        if stat == "head" then
            if item.head <= 0 then break end
            item.head = item.head - 1
        else
            if item.cond <= 0 then break end
            item.cond = item.cond - 1
        end
        events = events + 1
        Mock.clock = Mock.clock + 16
        mod.WearRefund.onTick()
    end
    return events
end

---------------------------------------------------------------------------
-- Global multiplier

test("default multiplier doubles the wear chance of tools, weapons and firearms", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    eq(s.hammer.clc, 60, "hammer")
    eq(s.axe.clc, 70, "axe")
    eq(s.saw.clc, 20, "saw")
    eq(s.screwdriver.clc, 12, "screwdriver")
    eq(s.tongs.clc, 2, "tongs")
    eq(s.pistol.clc, 400, "pistol")
end)

test("clothing, generators and items that never wear keep their wear chance", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    eq(s.shoes.clc, 12, "shoes (also sets the stomp foot-injury chance)")
    eq(s.helmet.clc, 10, "helmet")
    eq(s.generator.clc, 30, "generator")
    eq(s.apple.clc, 0, "apple")
end)

test("firearms can be excluded", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { IncludeFirearms = false }
    Mock.fire("OnInitGlobalModData")
    eq(s.pistol.clc, 200, "pistol")
    eq(s.hammer.clc, 60, "hammer")
end)

test("applying again never stacks, and a new multiplier starts from vanilla", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    Mock.fire("OnGameStart")
    Mock.fire("OnServerStarted")
    mod.ScriptScaling.apply()
    eq(s.hammer.clc, 60, "hammer after repeated applies")
    SandboxVars.DurableTools = { DurabilityMultiplier = 1.5 }
    mod.ScriptScaling.apply()
    eq(s.hammer.clc, 45, "hammer at x1.5")
    SandboxVars.DurableTools = { DurabilityMultiplier = 0.5 }
    mod.ScriptScaling.apply()
    eq(s.hammer.clc, 15, "hammer at x0.5")
    SandboxVars.DurableTools = { DurabilityMultiplier = 1.0 }
    mod.ScriptScaling.apply()
    eq(s.hammer.clc, 30, "hammer back at vanilla")
end)

test("a multiplier changed mid-game is picked up within a few seconds", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    Mock.fire("OnTick")
    eq(hammer.clc, 60, "held hammer at x2")
    SandboxVars.DurableTools = { DurabilityMultiplier = 3.0 }
    for _ = 1, 300 do Mock.fire("OnTick") end
    eq(s.hammer.clc, 90, "hammer definition at x3")
    eq(hammer.clc, 90, "held hammer at x3")
end)

test("the console shows each lost point with its hits and wear chance", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    local messages = {}
    local realPrint = print
    print = function(msg) messages[#messages + 1] = tostring(msg) end
    Mock.fire("OnTick")
    local zombie = Mock.Zombie(true)
    for _ = 1, 12 do Mock.fire("OnWeaponHitCharacter", player, zombie, hammer, 1.0) end
    player.shoving = true
    Mock.fire("OnWeaponHitCharacter", player, zombie, hammer, 0.0)
    hammer.cond = 9
    Mock.fire("OnTick")
    print = realPrint
    local log = table.concat(messages, "\n")
    assert(log:find("holding Base.Hammer (condition 10 of 10): wear chance 60 (vanilla 30)", 1, true), log)
    assert(log:find("Base.Hammer lost 1 condition (10 -> 9 of 10) after 12 hits; wear chance 60 (vanilla 30), Maintenance 0; gave back 0", 1, true), log)
    eq(mod.WearRefund.hits[hammer.id], nil, "hit count starts over")
end)

test("multiplier is clamped to the sandbox range", function()
    local mod = loadMod()
    SandboxVars.DurableTools = { DurabilityMultiplier = 500 }
    eq(mod.Config.durabilityMultiplier(), 10.0, "upper clamp")
    SandboxVars.DurableTools = { DurabilityMultiplier = -3 }
    eq(mod.Config.durabilityMultiplier(), 0.1, "lower clamp")
end)

test("weapons loaded before scaling pick up the new wear chance when used", function()
    local mod = loadMod()
    local s = vanillaItems()
    local oldHammer = Mock.Item(s.hammer)          -- created with vanilla 30
    local custom = Mock.Item(s.axe); custom.clc = 99 -- another mod's per-item value
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    player.primary, player.secondary = oldHammer, custom
    mod.WearRefund.onTick()
    eq(oldHammer.clc, 60, "old hammer synced")
    eq(custom.clc, 99, "custom value left alone")
    local newHammer = Mock.Item(s.hammer)           -- created after scaling
    eq(newHammer.clc, 60, "new hammer")
end)

---------------------------------------------------------------------------
-- Infinite durability

test("infinite durability makes wear a one-in-a-million roll", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    eq(s.hammer.clc, 1000000, "hammer")
    eq(s.saw.clc, 1000000, "saw")
    eq(s.pistol.clc, 1000000, "pistol")
    eq(s.generator.clc, 30, "generator untouched")
    eq(s.apple.clc, 0, "apple untouched")
end)

test("infinite durability respects the firearms toggle", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true, IncludeFirearms = false }
    Mock.fire("OnInitGlobalModData")
    eq(s.pistol.clc, 200, "pistol")
    eq(s.hammer.clc, 1000000, "hammer")
end)

test("infinite durability gives back every lost point, with no Maintenance at all", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true, MaintenanceBonusPerLevel = 0 }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    mod.WearRefund.random = function() error("infinite mode should not roll") end
    local axe = Mock.Item(s.axe, { condMax = 13, head = 10, headMax = 10, sharp = 1.0 })
    player.primary = axe
    mod.WearRefund.onTick()
    axe.cond, axe.head, axe.sharp = 10, 8, 0.7
    mod.WearRefund.onTick()
    eq(axe.cond, 13, "condition")
    eq(axe.head, 10, "head condition")
    eq(axe.sharp, 1.0, "sharpness")
end)

test("infinite durability does not repair tools that were already damaged", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer, { cond = 4 })
    player.primary = hammer
    mod.WearRefund.onTick()
    mod.WearRefund.onTick()
    eq(hammer.cond, 4, "condition")
end)

test("turning infinite durability off mid-game brings back the multiplier", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    Mock.fire("OnTick")
    eq(hammer.clc, 1000000, "held hammer while infinite")
    SandboxVars.DurableTools = { InfiniteDurability = false }
    for _ = 1, 300 do Mock.fire("OnTick") end
    eq(s.hammer.clc, 60, "hammer definition back at x2")
    eq(hammer.clc, 60, "held hammer back at x2")
end)

---------------------------------------------------------------------------
-- Maintenance bonus

test("refund chance formula hits the target life exactly", function()
    local mod = loadMod()
    local f = mod.WearRefund.refundChance
    eq(f(1.0, 10), 0.0, "no bonus")
    near(f(1.5, nil), 1 / 3, 1e-9, "no-break stat at 1.5x")
    near(f(1.5, 10), 1 - 9 / 14, 1e-9, "10-point tool at 1.5x")
    eq(f(2.0, 1), 0.0, "1-point tool cannot be refunded")
end)

test("Maintenance 0 means vanilla wear: no refunds", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    for _ = 1, 50 do
        eq(usesUntilBroken(mod, player, Mock.Item(s.hammer)), 10, "wear events")
    end
end)

test("Maintenance 10 at 5%/level makes tools last 1.5x as long", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    math.randomseed(42)
    local trials, total = 20000, 0
    for _ = 1, trials do
        total = total + usesUntilBroken(mod, player, Mock.Item(s.hammer, { condMax = 10 }))
    end
    near(total / trials, 15.0, 0.15, "mean wear events for a 10-condition hammer")
end)

test("bonus scales with level and setting (Maintenance 4 at 10% -> 1.4x)", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { MaintenanceBonusPerLevel = 10 }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(4)
    Mock.players = { player }
    math.randomseed(7)
    local trials, total = 20000, 0
    for _ = 1, trials do
        total = total + usesUntilBroken(mod, player, Mock.Item(s.axe, { condMax = 13 }))
    end
    near(total / trials, 13 * 1.4, 0.2, "mean wear events for a 13-condition axe")
end)

test("head condition gets the same bonus", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    math.randomseed(3)
    local trials, total = 20000, 0
    for _ = 1, trials do
        local item = Mock.Item(s.axe, { condMax = 13, head = 10, headMax = 10 })
        total = total + usesUntilBroken(mod, player, item, "head")
    end
    near(total / trials, 15.0, 0.15, "mean head wear events")
end)

test("sharpness loss is refunded about a third of the time at 1.5x", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    local knife = Mock.Item(s.screwdriver, { sharp = 1.0 })
    player.primary = knife
    mod.WearRefund.onTick()
    math.randomseed(11)
    local trials, refunds = 20000, 0
    for _ = 1, trials do
        knife.sharp = 1.0
        mod.WearRefund.onTick()
        knife.sharp = 0.9
        mod.WearRefund.onTick()
        if knife.sharp == 1.0 then refunds = refunds + 1 end
    end
    near(refunds / trials, 1 / 3, 0.015, "refund rate")
end)

test("the point that breaks a tool is never refunded", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    mod.WearRefund.random = function() return 0.0 end -- every roll would succeed
    local item = Mock.Item(s.hammer, { cond = 1 })
    player.primary = item
    mod.WearRefund.onTick()
    item.cond = 0
    mod.WearRefund.onTick()
    eq(item.cond, 0, "broken tool stays broken")
end)

test("repairs are not mistaken for wear", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    local rolls = 0
    mod.WearRefund.random = function() rolls = rolls + 1; return 0.99 end
    local item = Mock.Item(s.hammer, { cond = 4 })
    player.primary = item
    mod.WearRefund.onTick()
    item.cond = 9
    mod.WearRefund.onTick()
    eq(rolls, 0, "rolls after repair")
    eq(item.cond, 9, "condition")
end)

---------------------------------------------------------------------------
-- Clothing and armor

-- Stomp in the worn shoes until they fall apart; count points of wear.
local function stompsUntilWornOut(mod, player, shoes)
    player.worn = { shoes }
    for _ = 1, mod.WearRefund.WORN_EVERY_TICKS do mod.WearRefund.onTick() end
    local events = 0
    while shoes.cond > 0 do
        shoes.cond = shoes.cond - 1
        events = events + 1
        Mock.clock = Mock.clock + 16
        for _ = 1, mod.WearRefund.WORN_EVERY_TICKS do mod.WearRefund.onTick() end
    end
    return events
end

local function meanShoeLife(mod, s, maintenance, seed)
    local player = Mock.Player(maintenance)
    Mock.players = { player }
    math.randomseed(seed)
    local trials, total = 10000, 0
    for _ = 1, trials do
        total = total + stompsUntilWornOut(mod, player, Mock.Item(s.shoes, { class = "Clothing", condMax = 24 }))
    end
    return total / trials
end

test("worn shoes last twice as long by default", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    near(meanShoeLife(mod, s, 0, 5), 48.0, 0.4, "wear events for 24-condition shoes")
end)

test("worn shoes get the Maintenance bonus on top (Maintenance 10 -> 3x)", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    near(meanShoeLife(mod, s, 10, 6), 72.0, 0.6, "wear events for 24-condition shoes")
end)

test("a multiplier below 1 makes worn gear wear faster", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { DurabilityMultiplier = 0.5, MaintenanceBonusPerLevel = 0 }
    Mock.fire("OnInitGlobalModData")
    eq(meanShoeLife(mod, s, 0, 7), 12, "0.5x: every point of wear costs two")

    SandboxVars.DurableTools = { DurabilityMultiplier = 0.4, MaintenanceBonusPerLevel = 0 }
    Mock.fire("OnTick") -- not enough ticks to notice; apply directly
    mod.ScriptScaling.apply()
    local player = Mock.Player(0)
    Mock.players = { player }
    math.randomseed(9)
    local trials, lost = 20000, 0
    for _ = 1, trials do
        local shoes = Mock.Item(s.shoes, { class = "Clothing", condMax = 24 })
        player.worn = { shoes }
        for _ = 1, 10 do mod.WearRefund.onTick() end
        shoes.cond = 23
        for _ = 1, 10 do mod.WearRefund.onTick() end
        lost = lost + (24 - shoes.cond)
    end
    near(lost / trials, 2.5, 0.03, "0.4x: points lost per point of wear")
end)

test("a multiplier of 1 with no Maintenance bonus leaves worn gear vanilla", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { DurabilityMultiplier = 1.0, MaintenanceBonusPerLevel = 0 }
    Mock.fire("OnInitGlobalModData")
    mod.WearRefund.random = function() error("should not roll") end
    eq(meanShoeLife(mod, s, 10, 8), 24, "wear events")
end)

test("holes torn by attacks are never given back", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    local shirt = Mock.Item(s.shirt, { class = "Clothing", condMax = 10 })
    player.worn = { shirt }
    for _ = 1, 10 do mod.WearRefund.onTick() end
    shirt.holes, shirt.cond = 1, 7
    for _ = 1, 10 do mod.WearRefund.onTick() end
    eq(shirt.cond, 7, "condition after a hole")
    eq(shirt.holes, 1, "hole stays")
end)

test("infinite durability gives back worn-gear wear that isn't a hole", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { InfiniteDurability = true }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(0)
    Mock.players = { player }
    local helmet = Mock.Item(s.helmet, { class = "Clothing", condMax = 10 })
    player.worn = { helmet }
    for _ = 1, 10 do mod.WearRefund.onTick() end
    helmet.cond = 9
    for _ = 1, 10 do mod.WearRefund.onTick() end
    eq(helmet.cond, 10, "helmet condition")
end)

test("excluded clothing is left completely alone", function()
    local mod = loadMod()
    local s = vanillaItems()
    SandboxVars.DurableTools = { IncludeClothing = false }
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    mod.WearRefund.random = function() return 0.0 end
    local shoes = Mock.Item(s.shoes, { class = "Clothing", condMax = 24 })
    player.worn = { shoes }
    for _ = 1, 10 do mod.WearRefund.onTick() end
    shoes.cond = 23
    for _ = 1, 10 do mod.WearRefund.onTick() end
    eq(shoes.cond, 23, "no refund")
end)

---------------------------------------------------------------------------
-- Fewer holes from blocked attacks (single-player)

local TORN_PART = 3

local function guardSetup(sandbox, maintenance)
    local mod = loadMod()
    mod.HoleGuard = require "DurableTools/HoleGuard"
    local s = vanillaItems()
    SandboxVars.DurableTools = sandbox or {}
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(maintenance or 0)
    Mock.players = { player }
    local jacket = Mock.Item(s.shirt, { class = "Clothing", condMax = 10 })
    player.worn = { jacket }
    mod.HoleGuard.onTick() -- first look at what's worn
    return mod, player, jacket, s
end

-- What the game does when clothing blocks an attack but the outer layer still tears.
-- An attack that gets through also wounds that body part, in the same frame.
local function blockedTear(player, item, part, gotThrough)
    part = part or TORN_PART
    item.visual.holes[part] = true
    item.cond = item.cond - 1
    player.emitter:queue("ZombieRipClothing")
    player.attackedBy = Mock.Zombie(gotThrough == true)
    if gotThrough then player.wounds["part" .. part] = { scratched = true } end
end

local function undone(item) return item:getHolesNumber() == 0 end

test("infinite durability undoes a blocked tear and cancels its sound", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 0, "holes")
    eq(jacket.cond, 10, "condition")
    eq(player.emitter.stopped.ZombieRipClothing, 1, "rip sound cancelled")
    eq(player.visualSyncs, 0, "nothing sent in single-player")
end)

local function undoRate(mod, player, jacket, seed)
    math.randomseed(seed)
    local trials, count = 4000, 0
    for _ = 1, trials do
        blockedTear(player, jacket)
        mod.HoleGuard.onTick()
        if undone(jacket) then count = count + 1 end
        jacket.visual.holes, jacket.cond = {}, 10
        player.emitter.queued = {}
        mod.HoleGuard.onTick()
    end
    return count / trials
end

test("by default blocked attacks tear half as often", function()
    local mod, player, jacket = guardSetup()
    near(undoRate(mod, player, jacket, 11), 0.5, 0.03, "share of tears undone")
end)

test("Maintenance 10 makes blocked attacks tear a third as often", function()
    local mod, player, jacket = guardSetup(nil, 10)
    near(undoRate(mod, player, jacket, 12), 2 / 3, 0.03, "share of tears undone")
end)

test("a kept tear leaves the hole, the condition loss and the sound", function()
    local mod, player, jacket = guardSetup()
    mod.WearRefund.random = function() return 0.99 end
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
    eq(jacket.cond, 9, "condition")
    eq(player.emitter.stopped.ZombieRipClothing, nil, "sound not cancelled")
end)

test("attacks that got through keep their holes", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    blockedTear(player, jacket, TORN_PART, true)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
    eq(player.emitter.stopped.ZombieRipClothing, nil, "sound not cancelled")
end)

test("a spot with an older wound keeps its hole", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    player.wounds["part" .. TORN_PART] = { cut = true }
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("tears in more than one layer are kept", function()
    local mod, player, jacket, s = guardSetup({ InfiniteDurability = true })
    local shirt = Mock.Item(s.shirt, { class = "Clothing", condMax = 10 })
    player.worn = { shirt, jacket }
    mod.HoleGuard.onTick()
    blockedTear(player, jacket)
    shirt.visual.holes[TORN_PART] = true
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "jacket holes")
    eq(shirt:getHolesNumber(), 1, "shirt holes")
end)

test("a patched spot keeps its hole", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    jacket.patches[TORN_PART] = { fabric = 1 }
    mod.HoleGuard.onTick()
    jacket.patches[TORN_PART] = nil -- the tear takes the patch with it
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("holes with no zombie attacker are left alone", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    blockedTear(player, jacket)
    player.attackedBy = nil
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("holes that come without a rip sound are left alone", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    blockedTear(player, jacket)
    player.emitter.queued = {}
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("a tear that ruins the garment is kept", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    jacket.cond = 1
    mod.HoleGuard.onTick()
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("a multiplier of 1 with no Maintenance bonus keeps every tear", function()
    local mod, player, jacket = guardSetup({ DurabilityMultiplier = 1.0, MaintenanceBonusPerLevel = 0 }, 10)
    mod.WearRefund.random = function() error("should not roll") end
    blockedTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

-- Multiplayer: the victim's computer runs the attack. A blocked tear there doesn't
-- lower condition, and a hit that gets through isn't wounded until the server says so.
local function clientSetup(sandbox, maintenance)
    local mod, player, jacket, s = guardSetup(sandbox, maintenance)
    Mock.client = true
    mod.HoleGuard.onTick()
    return mod, player, jacket, s
end

local function clientTear(player, item, gotThrough)
    item.visual.holes[TORN_PART] = true
    player.emitter:queue("ZombieRipClothing")
    player.attackedBy = Mock.Zombie(gotThrough == true)
end

test("multiplayer client: a blocked tear is undone and the clothing resent", function()
    local mod, player, jacket = clientSetup({ InfiniteDurability = true })
    clientTear(player, jacket)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 0, "holes")
    eq(jacket.cond, 10, "condition")
    eq(player.emitter.stopped.ZombieRipClothing, 1, "rip sound cancelled")
    eq(player.visualSyncs, 1, "clothing sent to the server")
end)

test("multiplayer client: a hit that got through keeps its hole before the wound arrives", function()
    local mod, player, jacket = clientSetup({ InfiniteDurability = true })
    clientTear(player, jacket, true)
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
    eq(player.emitter.stopped.ZombieRipClothing, nil, "sound not cancelled")
    eq(player.visualSyncs, 0, "nothing sent")
end)

test("multiplayer client: an unreadable attack flag keeps the hole", function()
    local mod, player, jacket = clientSetup({ InfiniteDurability = true })
    clientTear(player, jacket)
    player.attackedBy.getAttackDidDamage = function() error("not exposed") end
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 1, "holes")
end)

test("multiplayer client: condition is left to the server", function()
    local mod, player, jacket = clientSetup({ InfiniteDurability = true })
    clientTear(player, jacket)
    jacket.cond = 9 -- the server's own wear arriving in the same tick
    mod.HoleGuard.onTick()
    eq(jacket:getHolesNumber(), 0, "holes")
    eq(jacket.cond, 9, "condition not touched")
end)

test("multiplayer client: by default blocked attacks tear half as often", function()
    local mod, player, jacket = clientSetup()
    math.randomseed(13)
    local trials, count = 4000, 0
    for _ = 1, trials do
        clientTear(player, jacket)
        mod.HoleGuard.onTick()
        if undone(jacket) then count = count + 1 end
        jacket.visual.holes = {}
        player.emitter.queued = {}
        mod.HoleGuard.onTick()
    end
    near(count / trials, 0.5, 0.03, "share of tears undone")
end)

test("off on a server, and when the option or clothing coverage is off", function()
    local cases = {
        { server = true },
        { sandbox = { InfiniteDurability = true, FewerBlockedHoles = false } },
        { sandbox = { InfiniteDurability = true, IncludeClothing = false } },
    }
    for n, case in ipairs(cases) do
        local mod, player, jacket = guardSetup(case.sandbox or { InfiniteDurability = true })
        Mock.client, Mock.server = case.client == true, case.server == true
        blockedTear(player, jacket)
        mod.HoleGuard.onTick()
        eq(jacket:getHolesNumber(), 1, "holes, case " .. n)
        eq(player.emitter.stopped.ZombieRipClothing, nil, "sound, case " .. n)
    end
end)

test("through the game's tick: an undone tear isn't refunded twice", function()
    local mod, player, jacket = guardSetup({ InfiniteDurability = true })
    local messages = {}
    local realPrint = print
    print = function(msg) messages[#messages + 1] = tostring(msg) end
    for _ = 1, 20 do Mock.fire("OnTick") end
    blockedTear(player, jacket)
    for _ = 1, 20 do Mock.fire("OnTick") end
    print = realPrint
    eq(jacket:getHolesNumber(), 0, "holes")
    eq(jacket.cond, 10, "condition")
    for _, msg in ipairs(messages) do
        assert(not msg:find("failed"), "tick handler error: " .. msg)
    end
end)

---------------------------------------------------------------------------
-- Crafting, building and multiplayer

test("crafting refunds wear on tools kept by the recipe, even if not held", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    mod.WearRefund.random = function() return 0.0 end
    local saw = Mock.Item(s.saw, { class = "InventoryItem" })
    local action = setmetatable({
        character = player,
        logic = { getRecipeData = function() return { getAllKeepInputItems = function() return Mock.ArrayList({ saw }) end } end },
        wear = function() saw.cond = saw.cond - 1 end,
    }, { __index = ISHandcraftAction })
    eq(action:performRecipe(), "crafted", "craft result passes through")
    eq(saw.cond, 10, "saw wear refunded")
end)

test("a held tool used in a craft is rolled once, not twice", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    mod.WearRefund.onTick()
    local rolls = 0
    mod.WearRefund.random = function() rolls = rolls + 1; return 0.99 end -- never refund
    local action = setmetatable({
        character = player,
        items = Mock.ArrayList({ hammer }),
        logic = { getRecipeData = function() return { getAllKeepInputItems = function() return Mock.ArrayList({ hammer }) end } end },
        wear = function() hammer.cond = hammer.cond - 1 end,
    }, { __index = ISHandcraftAction })
    action:performRecipe()
    mod.WearRefund.onTick()
    mod.WearRefund.onTick()
    eq(rolls, 1, "refund rolls for one point of wear")
    eq(hammer.cond, 9, "condition")
end)

test("building refunds wear on the recipe's tools", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    mod.WearRefund.random = function() return 0.0 end
    local saw = Mock.Item(s.saw, { class = "InventoryItem" })
    local build = setmetatable({
        character = player,
        buildPanelLogic = { getRecipeData = function() return { getAllKeepInputItems = function() return Mock.ArrayList({ saw }) end } end },
        wear = function() saw.cond = saw.cond - 1 end,
    }, { __index = ISBuildIsoEntity })
    eq(build:create(), "built", "build result passes through")
    eq(saw.cond, 10, "saw wear refunded")
end)

test("a broken hook never blocks crafting", function()
    local mod = loadMod()
    local player = Mock.Player(10)
    local action = setmetatable({
        character = player,
        logic = { getRecipeData = function() error("boom") end },
    }, { __index = ISHandcraftAction })
    eq(action:performRecipe(), "crafted", "craft still happens")
end)

test("multiplayer clients never refund (the server does)", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    Mock.client = true
    local player = Mock.Player(10)
    Mock.players = { player }
    mod.WearRefund.random = function() return 0.0 end
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    mod.WearRefund.onTick()
    hammer.cond = 9
    mod.WearRefund.onTick()
    eq(hammer.cond, 9, "client leaves wear alone")
end)

test("the server refunds online players' tools and syncs the item", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnServerStarted")
    Mock.server = true
    local player = Mock.Player(10)
    Mock.players = { player }
    mod.WearRefund.random = function() return 0.0 end
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    mod.WearRefund.onTick()
    hammer.cond = 9
    mod.WearRefund.onTick()
    eq(hammer.cond, 10, "refunded")
    eq(hammer.syncs, 1, "synced to the owner")
end)

test("items not seen for two minutes are forgotten", function()
    local mod = loadMod()
    local s = vanillaItems()
    Mock.fire("OnInitGlobalModData")
    local player = Mock.Player(10)
    Mock.players = { player }
    local hammer = Mock.Item(s.hammer)
    player.primary = hammer
    mod.WearRefund.onTick()
    player.primary = nil
    Mock.clock = Mock.clock + 121000
    mod.WearRefund.prune()
    eq(mod.WearRefund.state[hammer.id], nil, "stale entry")
end)

---------------------------------------------------------------------------

for _, t in ipairs(tests) do
    local ok, err = pcall(t.fn)
    if ok then
        print("ok   " .. t.name)
    else
        failures = failures + 1
        print("FAIL " .. t.name .. "\n     " .. tostring(err))
    end
end
print(string.format("\n%d tests, %d failed", #tests, failures))
os.exit(failures == 0 and 0 or 1)
