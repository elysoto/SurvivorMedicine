local M=require "SurvivorMedicine/ClinicCore"
local N={module="SurvivorMedicine",version=1}
M.Net=N
function N.number(value,low,high)
    return type(value)=="number" and value==value and value>=low and value<=high
end
function N.copy(value)
    if type(value)~="table" then return value end
    local out={};for k,v in pairs(value) do out[k]=N.copy(v) end;return out
end
function N.replace(target,source)
    for k in pairs(target) do target[k]=nil end
    for k,v in pairs(source) do target[k]=N.copy(v) end
    return target
end
function N.inReach(doctor,patient)
    return doctor and patient and not doctor:isDead() and not patient:isDead()
        and doctor:getZ()==patient:getZ() and (doctor:getX()-patient:getX())^2+(doctor:getY()-patient:getY())^2<=4
end
function N.position(player) return {x=player:getX(),y=player:getY(),z=player:getZ()} end
function N.still(player,position)
    return player:getZ()==position.z and (player:getX()-position.x)^2+(player:getY()-position.y)^2<.0225
end
function N.snapshotValid(s)
    if type(s)~="table" then return false end
    for _,key in ipairs({"deep","scratch","cut","bite","burn","fracture","bleeding","stitch","infection"}) do
        if not N.number(s[key],0,10000) then return false end
    end
    if not N.number(s.health,0,100) then return false end
    if not N.number(s.bandageLife,-10000,10000) then return false end
    for _,key in ipairs({"bullet","glass","infected","burnWash","covered","dirty","splint"}) do
        if type(s[key])~="boolean" then return false end
    end
    if s.infectionDelta~=nil then
        if not N.number(s.infectionDelta,-100,0) then return false end
        for _,key in ipairs({"deep","scratch","cut","bite","burn","fracture","bleeding","stitch","infection"}) do
            if s[key]~=0 then return false end
        end
        if s.bullet or s.glass or s.infected then return false end
    end
    return (s.dressingType==nil or (type(s.dressingType)=="string" and #s.dressingType<160))
        and (s.splintItem==nil or (type(s.splintItem)=="string" and #s.splintItem<160))
end
function N.findItem(player,id)
    for _,item in ipairs(M.T.inventory(player:getInventory())) do if item:getID()==id then return item end end
end
function N.inventory(player)
    local result={};for _,item in ipairs(M.T.inventory(player:getInventory())) do result[item:getID()]={item=item,container=item:getContainer()} end
    return result
end
function N.markInventoryItem(item)
    if N.inventoryChanges and item then N.inventoryChanges[item:getID()]=true end
end
function N.syncInventory(player,before,dirty,full)
    local after=N.inventory(player)
    for id,entry in pairs(before) do
        if not after[id] or after[id].container~=entry.container then sendRemoveItemFromContainer(entry.container,entry.item) end
    end
    for id,entry in pairs(after) do
        local item=entry.item
        local added=not before[id] or before[id].container~=entry.container
        if added then sendAddItemToContainer(entry.container,item) end
        if added or full or (dirty and dirty[id]) then item:syncItemFields();syncItemModData(player,item) end
    end
end
function N.transaction(player,invoke,full)
    local before=N.inventory(player)
    local previous,previousChanges=N.operator,N.inventoryChanges
    local dirty={};N.operator=player;N.inventoryChanges=dirty
    local ok,result=pcall(invoke)
    N.operator=previous;N.inventoryChanges=previousChanges
    if previousChanges then for id in pairs(dirty) do previousChanges[id]=true end end
    -- A callback may fail after spending a supply. Publish that partial outcome
    -- as well as successful work; never roll paid items back or leave a ghost copy.
    local synced,syncError=pcall(N.syncInventory,player,before,dirty,full or not ok)
    if not ok then
        if not synced then print("[SurvivorMedicine] inventory synchronization failed: "..tostring(syncError)) end
        error(result,0)
    end
    if not synced then error(syncError,0) end
    return result
end
function N.patient(doctor,patient) return patient or doctor end
return M
