-- Minimal stand-ins for the Project Zomboid Lua API the mod uses, so its logic can
-- be tested with a plain Lua 5.1 interpreter. Not shipped with the mod.

local Mock = {}

local MOD_LUA = "Contents/mods/DurableTools/common/media/lua/"
package.path = MOD_LUA .. "shared/?.lua;" .. MOD_LUA .. "server/?.lua;" .. package.path

function Mock.ArrayList(values)
    local list = { values = values or {} }
    function list:size() return #self.values end
    function list:get(i) return self.values[i + 1] end
    return list
end

-- Item definition (zombie.scripting.objects.Item)
function Mock.ScriptItem(fullName, opts)
    opts = opts or {}
    local s = {
        fullName = fullName,
        clc = opts.clc or 10,
        itemType = opts.itemType or "weapon",
        tags = opts.tags or {},
        ranged = opts.ranged or false,
    }
    function s:getFullName() return self.fullName end
    function s:getConditionLowerChance() return self.clc end
    function s:setConditionLowerChance(v)
        assert(v == math.floor(v), "wear chance must be an integer")
        self.clc = v
    end
    function s:isItemType(t) return self.itemType == t end
    function s:hasTag(t) return self.tags[t] == true end
    function s:isRanged() return self.ranged end
    return s
end

local nextId = 1000

-- Item instance (zombie.inventory.InventoryItem / HandWeapon)
function Mock.Item(scriptItem, opts)
    opts = opts or {}
    nextId = nextId + 1
    local it = {
        id = nextId,
        script = scriptItem,
        class = opts.class or "HandWeapon",
        cond = opts.cond or opts.condMax or 10,
        condMax = opts.condMax or 10,
        head = opts.head,
        headMax = opts.headMax,
        sharp = opts.sharp,
        clc = scriptItem:getConditionLowerChance(), -- weapons and clothing copy it at creation
        holes = opts.holes or 0,
        syncs = 0,
    }
    function it:getID() return self.id end
    function it:getFullType() return self.script:getFullName() end
    function it:getScriptItem() return self.script end
    function it:getCondition() return self.cond end
    function it:getConditionMax() return self.condMax end
    function it:setCondition(v, doSound)
        assert(doSound == false, "refunds must not play sounds")
        self.cond = math.max(0, math.min(v, self.condMax))
    end
    function it:hasHeadCondition() return self.head ~= nil end
    function it:getHeadCondition() return self.head end
    function it:getHeadConditionMax() return self.headMax end
    function it:setHeadCondition(v) self.head = v end
    function it:hasSharpness() return self.sharp ~= nil end
    function it:getSharpness() return self.sharp end
    function it:setSharpness(v) self.sharp = v end
    function it:getConditionLowerChance()
        if self.class == "HandWeapon" or self.class == "Clothing" then return self.clc end
        return self.script:getConditionLowerChance()
    end
    -- Clothing visual: holes and patches per body part index.
    it.visual = { holes = {} }
    it.patches = {}
    function it.visual:getHole(part) return self.holes[part:index()] and 1 or 0 end
    function it.visual:setHole(part) self.holes[part:index()] = true end
    function it.visual:removeHole(index) self.holes[index] = nil end
    function it:getVisual() return self.visual end
    function it:getHolesNumber()
        local n = self.holes
        for _ in pairs(self.visual.holes) do n = n + 1 end
        return n
    end
    function it:getPatchesNumber()
        local n = 0
        for _ in pairs(self.patches) do n = n + 1 end
        return n
    end
    function it:getPatchType(part) return self.patches[part:index()] end
    function it:setConditionLowerChance(v) self.clc = v end
    function it:syncItemFields() self.syncs = self.syncs + 1 end
    return it
end

-- A character's sound emitter: sounds queued this frame, and the ones stopped.
function Mock.Emitter()
    local e = { queued = {}, stopped = {} }
    function e:isPlaying(name) return self.queued[name] == true end
    function e:stopSoundByName(name)
        if self.queued[name] then self.stopped[name] = (self.stopped[name] or 0) + 1 end
        self.queued[name] = nil
        return 0
    end
    function e:queue(name) self.queued[name] = true end
    return e
end

function Mock.Zombie(attackDidDamage)
    local z = { class = "IsoZombie", vars = { AttackDidDamage = attackDidDamage } }
    function z:getAttackDidDamage() return self.vars.AttackDidDamage == true end
    return z
end

function Mock.Player(maintenance)
    local p = { class = "IsoPlayer", maintenance = maintenance or 0, primary = nil, secondary = nil, worn = {}, wounds = {} }
    function p:isDoShove() return self.shoving == true end
    p.emitter = Mock.Emitter()
    function p:getEmitter() return self.emitter end
    function p:getAttackedBy() return self.attackedBy end
    p.visualSyncs = 0
    function p:syncVisuals() self.visualSyncs = self.visualSyncs + 1 end
    function p:getBodyDamage()
        local player = self
        return {
            getBodyPart = function(_, partType)
                local w = player.wounds[partType] or {}
                return {
                    scratched = function() return w.scratched == true end,
                    isCut = function() return w.cut == true end,
                    bitten = function() return w.bitten == true end,
                }
            end,
        }
    end
    function p:getPerkLevel(perk)
        assert(perk == Perks.Maintenance)
        return self.maintenance
    end
    function p:getPrimaryHandItem() return self.primary end
    function p:getSecondaryHandItem() return self.secondary end
    function p:isDead() return false end
    function p:getWornItems()
        local list = Mock.ArrayList(self.worn)
        function list:getItemByIndex(i) return self:get(i) end
        return list
    end
    return p
end

function Mock.install()
    Mock.scriptItems = {}
    Mock.players = {}
    Mock.handlers = {}
    Mock.clock = 0
    Mock.client, Mock.server = false, false

    SandboxVars = {}
    ItemType = { CLOTHING = "clothing", WEAPON = "weapon", NORMAL = "normal" }
    ItemTag = { GENERATOR = "generator" }
    Perks = { Maintenance = "Maintenance" }

    local bloodParts = {}
    local function bloodPart(i)
        bloodParts[i] = bloodParts[i] or { index = function() return i end }
        return bloodParts[i]
    end
    BloodBodyPartType = { MAX = bloodPart(17), FromIndex = bloodPart }
    BodyPartType = {
        MAX = "MAX",
        FromIndex = function(i) return "part" .. i end,
        ToIndex = function(t) assert(t == "MAX"); return 17 end,
    }

    function instanceof(obj, className) return obj.class == className end
    function isClient() return Mock.client end
    function isServer() return Mock.server end
    function ZombRandFloat(lo, hi) return lo + math.random() * (hi - lo) end
    function getTimestampMs() return Mock.clock end
    function getNumActivePlayers() return #Mock.players end
    function getSpecificPlayer(i) return Mock.players[i + 1] end
    function getOnlinePlayers() return Mock.ArrayList(Mock.players) end
    function getScriptManager()
        return { getAllItems = function() return Mock.ArrayList(Mock.scriptItems) end }
    end

    Events = setmetatable({}, {
        __index = function(t, name)
            local event = {
                Add = function(fn)
                    Mock.handlers[name] = Mock.handlers[name] or {}
                    table.insert(Mock.handlers[name], fn)
                end,
            }
            rawset(t, name, event)
            return event
        end,
    })

    -- Vanilla classes the mod wraps.
    ISHandcraftAction = {}
    function ISHandcraftAction:performRecipe()
        if self.wear then self.wear() end
        return "crafted"
    end
    ISBuildIsoEntity = {}
    function ISBuildIsoEntity:create()
        if self.wear then self.wear() end
        return "built"
    end

    -- Other mods Durable Gear hooks into: absent unless a test sets them up.
    PlowBlade, DAMN, ATATuning2, KnoxPacks, CSB42, NeatLockpick_Unlock = nil, nil, nil, nil, nil, nil

    -- Fresh copies of the mod's modules for every test.
    for name in pairs(package.loaded) do
        if name:find("^DurableTools") then package.loaded[name] = nil end
    end
    package.loaded["Entity/TimedActions/ISHandcraftAction"] = true
    package.loaded["BuildingObjects/ISBuildIsoEntity"] = true
end

function Mock.fire(eventName, ...)
    for _, fn in ipairs(Mock.handlers[eventName] or {}) do fn(...) end
end

return Mock
