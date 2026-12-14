-- Shows the Include Vehicle Armor & Plows checkbox only when a mod it covers is active:
-- KI5 vehicles (damnlib), tsarslib or Standardized Vehicle Upgrades (tsarslib), or
-- Corpse Plow Attachment.
--
-- Sandbox option files can't be conditional, but the game builds one table of
-- sandbox pages (SettingsTable, in ServerSettingsScreen.lua) each time its Lua loads,
-- and the new-game sandbox screen, the host's server settings and the Admin Panel all
-- draw their checkboxes from it. Vanilla Lua loads before any mod's, Lua reloads when
-- the mod list changes, and the menus are built after that, so taking the option out
-- of the table hides it everywhere. A screen skips an option it has no checkbox for,
-- so a hidden option keeps its default and, without those mods, has nothing to act on.

-- Option -> mod ids, any one of which shows it.
local CONDITIONAL = {
    ["DurableTools.IncludeVehicleArmor"] = { "damnlib", "tsarslib", "PlowAttachment" },
}

local SandboxPage = {}

-- Active mod ids can carry a prefix ending in a backslash.
function SandboxPage.modActive(modId)
    local mods = getActivatedMods()
    if not mods then return false end
    for i = 0, mods:size() - 1 do
        local id = tostring(mods:get(i))
        if id == modId or id:match("([^\\]+)$") == modId then return true end
    end
    return false
end

function SandboxPage.hideOption(optionName)
    if type(SettingsTable) ~= "table" or type(SettingsTable[2]) ~= "table" then return end
    for _, page in ipairs(SettingsTable[2].pages or {}) do
        local settings = page.settings
        if type(settings) == "table" then
            for i = #settings, 1, -1 do
                if type(settings[i]) == "table" and settings[i].name == optionName then
                    table.remove(settings, i)
                end
            end
        end
    end
end

function SandboxPage.anyActive(modIds)
    for _, modId in ipairs(modIds) do
        if SandboxPage.modActive(modId) then return true end
    end
    return false
end

function SandboxPage.apply()
    for option, modIds in pairs(CONDITIONAL) do
        if not SandboxPage.anyActive(modIds) then
            SandboxPage.hideOption(option)
        end
    end
end

local function applySafely()
    local ok, err = pcall(SandboxPage.apply)
    if not ok then print("[DurableTools] couldn't hide a sandbox option: " .. tostring(err)) end
end

-- Now, and again once all Lua has loaded (OnGameBoot comes before the main menu is
-- built, at startup and after every reload), in case the load order ever changes.
applySafely()
Events.OnGameBoot.Add(applySafely)

return SandboxPage
