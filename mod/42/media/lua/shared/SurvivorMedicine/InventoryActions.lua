require "TimedActions/ISTransferAction"
require "TimedActions/ISDropWorldItemAction"
local M=require "SurvivorMedicine/ClinicCore"
local C=M.Clinic
-- The shared transfer implementation is called by single-player inventory
-- actions and server item transactions. Do not hook the UI's nonexistent complete().
local transfer=ISTransferAction.transferItem
function ISTransferAction:transferItem(character,item,srcContainer,destContainer,dropSquare)
    local result=transfer(self,character,item,srcContainer,destContainer,dropSquare)
    if M.enabled and result then
        -- Instant transfers can bypass the client's timed-action queue. Only
        -- a completed transfer releases pressure; previews/failed moves do not.
        if M.releasePressureFor and instanceof(character,"IsoPlayer") and character:isLocalPlayer() then
            M.releasePressureFor({character=character})
        end
        if M.authority(character) then C.registerLocation(result,character) end
    end
    return result
end
local drop=ISDropWorldItemAction.complete
function ISDropWorldItemAction:complete()
    local result=drop(self)
    if result and M.enabled and M.authority(self.character) and self.item then C.registerLocation(self.item,self.character) end
    return result
end
return M
