-- Other mods that wear things down in their own Lua, where the durability multiplier
-- on item definitions can't reach. Each hook wraps one function of that mod and does
-- nothing when the mod isn't loaded. install() is called whenever settings are applied
-- (world load, and every few seconds), so a mod loaded later, or one that swaps its
-- function out again, is still covered.

local ModWear = require "DurableTools/ModWear"

local Compat = {
    hooks = {
        require "DurableTools/Compat/Plow",
        require "DurableTools/Compat/KI5Armor",
        require "DurableTools/Compat/Tuning2Armor",
        require "DurableTools/Compat/Bags",
        require "DurableTools/Compat/Chainsaw",
        require "DurableTools/Compat/Lockpicks",
    },
}

local reported = {}

function Compat.install()
    for _, hook in ipairs(Compat.hooks) do
        local ok, hookedOrError, isNew = pcall(hook.install)
        if not ok then
            local message = hook.label .. ": couldn't hook its wear: " .. tostring(hookedOrError)
            if not reported[message] then
                reported[message] = true
                ModWear.log(message)
            end
        elseif isNew then
            ModWear.log(hook.label .. ": wear hooked")
        end
    end
end

return Compat
