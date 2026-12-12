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
    function it:getHolesNumber() return self.holes end
    function it:setConditionLowerChance(v) self.clc = v end
    function it:syncItemFields() self.syncs = self.syncs + 1 end
    return it
end

function Mock.Player(maintenance)
    local p = { maintenance = maintenance or 0, primary = nil, secondary = nil, worn = {} }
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

    -- Fresh copies of the mod's modules for every test.
    for name in pairs(package.loaded) do
        if name:find("^DurableTools") then package.loaded[name] = nil end
    end
    package.loaded["Entity/TimedActions/ISHandcraftAction"] = true
    package.loaded["BuildingObjects/ISBuildIsoEntity"] = true
end

function Mock.fire(eventName)
    for _, fn in ipairs(Mock.handlers[eventName] or {}) do fn() end
end

return Mock
