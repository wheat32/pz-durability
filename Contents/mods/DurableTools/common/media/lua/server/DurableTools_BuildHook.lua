-- Building from the build menu wears the tools its recipe keeps (hammers, saws...).

require "BuildingObjects/ISBuildIsoEntity"

local WearRefund = require "DurableTools/WearRefund"

local originalCreate = ISBuildIsoEntity.create
function ISBuildIsoEntity:create(...)
    local build = self
    local function gatherLists()
        local data = build.buildPanelLogic and build.buildPanelLogic:getRecipeData()
        if data then
            return { data:getAllKeepInputItems() }
        end
        return {}
    end
    return WearRefund.around(self.character, gatherLists, originalCreate, self, ...)
end
