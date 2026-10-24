require "TimedActions/ISTakePillAction"
require "TimedActions/ISEatFoodAction"
local M=require "SurvivorMedicine/Medicines"
local pillComplete=ISTakePillAction.complete
function ISTakePillAction:complete()
    if not M.enabled or not M.authority(self.character) then return pillComplete(self) end
    if self.smMedicineFinished then return self.smMedicineResult end
    self.smMedicineFinished=true
    if not self.item:getContainer() then self.smMedicineResult=false; return false end
    local snapshot=M.medicineSnapshot(self.item)
    self.smMedicineResult=M.observeMedicine(self.character,self.item,1,function() return pillComplete(self) end,
        function() return M.medicineConsumed(self.item,snapshot) end)
    return self.smMedicineResult
end
local foodComplete=ISEatFoodAction.complete
function ISEatFoodAction:complete()
    if not M.enabled or not M.authority(self.character) then return foodComplete(self) end
    if self.smMedicineFinished then return self.smMedicineResult end
    self.smMedicineFinished=true
    local snapshot=M.medicineSnapshot(self.item)
    self.smMedicineResult=M.observeMedicine(self.character,self.item,M.foodMedicineFraction(self.item,self.percentage),
        function() return foodComplete(self) end,function() return M.medicineConsumed(self.item,snapshot) end)
    return self.smMedicineResult
end
local foodEat=ISEatFoodAction.eat
function ISEatFoodAction:eat(food,percentage)
    if not M.enabled or not M.authority(self.character) then return foodEat(self,food,percentage) end
    if self.smMedicineFinished then return end
    self.smMedicineFinished=true
    local progress=percentage>.95 and 1 or percentage
    local snapshot=M.medicineSnapshot(self.item)
    return M.observeMedicine(self.character,self.item,M.foodMedicineFraction(self.item,self.percentage*progress),
        function() return foodEat(self,food,percentage) end,function() return M.medicineConsumed(self.item,snapshot) end)
end

return M
