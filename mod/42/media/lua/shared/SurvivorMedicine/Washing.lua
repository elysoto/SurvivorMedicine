require "TimedActions/ISWashYourself"
local M=require "SurvivorMedicine/Treatments"
local PARTS={"Hand_L","Hand_R","ForeArm_L","ForeArm_R","UpperArm_L","UpperArm_R","Torso_Upper","Torso_Lower","Head","Neck","Groin","UpperLeg_L","UpperLeg_R","LowerLeg_L","LowerLeg_R","Foot_L","Foot_R"}
local washPart=ISWashYourself.washPart
function ISWashYourself:washPart(visual,part)
    -- Native complete() runs on the server in multiplayer. Only that authority
    -- may update medical state; NPC washing handlers keep their native behavior.
    local own=M.enabled and M.authority(self.character)
        and (not isServer() or instanceof(self.character,"IsoPlayer"))
    local soap=own and ISWashYourself.GetSoapRemaining(self.soaps) or 0
    local water
    if own then
        local source=instanceof(self.sink,"IsoWorldInventoryObject") and self.sink:getItem() or self.sink
        water=source:getFluidContainer()
    end
    local clean=water and water:contains(Fluid.Water) and not water:contains(Fluid.TaintedWater)
        and water:getPrimaryFluidAmount()>=water:getAmount()-.0001 and water:getAmount()>0
    local result=washPart(self,visual,part)
    if not result or not clean then return result end
    local worn=self.character:getWornItems()
    for i=0,worn:size()-1 do
        local covered=BloodClothingType.getCoveredParts(worn:get(i):getItem():getBloodClothingType())
        if covered and covered:contains(part) then return result end
    end
    self.smWashedParts=self.smWashedParts or {}
    local state=M.state(self.character)
    for i,name in ipairs(PARTS) do
        if part==BloodBodyPartType[name] and not self.smWashedParts[i] then
            self.smWashedParts[i]=true
            for _,w in ipairs(M.onPart(state,i-1)) do
                if M.T.eligible(state,w,"wash") then M.Care.wash(w,ISWashYourself.GetSoapRemaining(self.soaps)<soap) end
            end
        end
    end
    return result
end
return M
