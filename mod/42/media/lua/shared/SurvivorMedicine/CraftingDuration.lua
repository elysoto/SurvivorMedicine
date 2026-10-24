require "Entity/TimedActions/ISHandcraftAction"
local M=require "SurvivorMedicine/ClinicCore"
local C=M.Clinic
-- Native crafting runs in both VMs. Keep its timing policy shared so server
-- completion and client progress use the same skill and sandbox modifiers.
local nativeCraftDuration=ISHandcraftAction.getDuration
function ISHandcraftAction:getDuration()
    local key=self.craftRecipe and M.Lab.recipeKeys[self.craftRecipe:getName()]
    if M.enabled and key and not self.character:isTimedActionInstant() then return C.duration(self.character,key) end
    return nativeCraftDuration(self)
end
return M
