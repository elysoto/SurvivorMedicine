require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
local M=require "SurvivorMedicine/NetworkClient"
local A=ISBaseTimedAction:derive("SMGiveMedicineAction")
SMGiveMedicineAction=A
function A:new(doctor,patient,item)
    local o=ISBaseTimedAction.new(self,doctor)
    o.patient=patient;o.target=item;o.key="medicine";o.maxTime=-1
    o.stopOnWalk=true;o.stopOnRun=true;o.stopOnAim=true
    return o
end
function A:isValid() return not self.netFailed and M.Net.inReach(self.character,self.patient) end
function A:start()
    M.Net.startAction(self,"medicine")
end
function A:update() M.Net.actionTick(self) end
function A:stop() self.finished=true;M.Net.stopAction(self);ISBaseTimedAction.stop(self) end
function A:perform() self.finished=true;M.Net.stopAction(self);ISBaseTimedAction.perform(self) end
function A:complete() return self.committed==true end
function M.queueMedicine(doctor,patient,item)
    if not isClient() or not M.Net.inReach(doctor,patient) then return end
    ISTimedActionQueue.add(A:new(doctor,patient,item))
end
return M
