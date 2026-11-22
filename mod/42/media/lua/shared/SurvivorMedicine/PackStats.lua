-- Refresh saved container statistics when a pack is carried. Contents are retained.
local M=require "SurvivorMedicine/Core"
local P={}
local nextScan=setmetatable({},{__mode="k"})
local function scan(container)
    if not container then return end
    local items=container:getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        if M.isMedicalPack(item) then
            if item:getCapacity()~=4 then item:setCapacity(4) end
            if item:getWeightReduction()~=90 then item:setWeightReduction(90) end
        end
        if instanceof(item,"InventoryContainer") then scan(item:getInventory()) end
    end
end
function P.update(player)
    if not player then return end
    local now=getTimestampMs()
    if nextScan[player] and now<nextScan[player] then return end
    nextScan[player]=now+5000
    scan(player:getInventory())
end
Events.OnPlayerUpdate.Add(P.update)
return P
