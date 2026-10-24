require "TimedActions/ISTransferAction"
require "TimedActions/ISDropWorldItemAction"
local M=require "SurvivorMedicine/ClinicCore"
local C=M.Clinic
-- The shared transfer implementation is called by single-player inventory
-- actions and server item transactions. Do not hook the UI's nonexistent complete().
local transfer=ISTransferAction.transferItem
function ISTransferAction:transferItem(character,item,srcContainer,destContainer,dropSquare)
    local result=transfer(self,character,item,srcContainer,destContainer,dropSquare)
    if M.enabled and M.authority(character) and result then C.registerLocation(result,character) end
    return result
end
local drop=ISDropWorldItemAction.complete
function ISDropWorldItemAction:complete()
    local result=drop(self)
    if result and M.enabled and M.authority(self.character) and self.item then C.registerLocation(self.item,self.character) end
    return result
end
return M
