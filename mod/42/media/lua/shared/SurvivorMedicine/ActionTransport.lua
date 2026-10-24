if not isServer() then return end
require "TimedActions/ISBaseTimedAction"
local M=require "SurvivorMedicine/Core"
-- Register the transport classes in both VMs. Medical effects are committed by
-- NetworkAuthority, never by replaying the client action's complete callback.
SMTreatmentAction=ISBaseTimedAction:derive("SMTreatmentAction")
SMClinicAction=ISBaseTimedAction:derive("SMClinicAction")
SMGiveMedicineAction=ISBaseTimedAction:derive("SMGiveMedicineAction")
for _,class in ipairs({SMTreatmentAction,SMClinicAction,SMGiveMedicineAction}) do
    function class:isValid() return M.enabled and not self.character:isDead() end
    function class:getDuration() return self.maxTime end
    function class:complete() return true end
    function class:serverStop()
        if M.Net and M.Net.stopFor then M.Net.stopFor(self.character) end
    end
end
return M
