local M=require "SurvivorMedicine/Supplies"
M.Lab={}
local B=M.Lab
B.preferred={['Base.Orange']=true,['Base.Lemon']=true,['Base.Watermelon']=true}
function B.produce(item)
    if not instanceof(item,"Food") then return false end
    local kind=item:getFoodType()
    return item:isRotten() and (kind=="Fruits" or kind=="Citrus" or kind=="Vegetables")
end
function B.initSample(item)
    item:getModData().SM_Sample={suitable=ZombRand(10000)<2000,source="foraged",chance=.2}
end
function B.assignSample(item,source)
    local chance=B.preferred[source:getFullType()] and .6 or .25
    item:getModData().SM_Sample={suitable=ZombRand(10000)<chance*10000,source=source:getFullType(),chance=chance}
end
function B.sourceLayout(item)
    local data=item:getModData()
    -- An unpaid attempt still owns its layout. Reopening must not reroll it.
    if not data.SM_CultureLayout then data.SM_CultureLayout=M.P.newColonyLayout(ZombRand(1000000)+1) end
    return data.SM_CultureLayout
end
function B.newBatch(now,quality,sample,layout)
    return {phase="growing",progress=0,last=now,quality=quality,work={},paid={},faults=0,
        sample=sample and {suitable=sample.suitable,source=sample.source} or nil,
        colonyLayout=layout or M.P.newColonyLayout(ZombRand(1000000)+1)}
end
function B.advance(batch,now)
    local elapsed=math.max(0,now-batch.last); batch.last=now
    if batch.phase=="growing" then
        batch.progress=math.min(1440,batch.progress+elapsed)
        if batch.progress>=1440 then batch.phase="grown" end
    end
end
function B.process(batch,quality)
    if batch.phase~="grown" then return false end
    batch.quality=math.min(batch.quality,quality); batch.phase="untested"; return true
end
function B.test(batch,quality)
    if batch.phase~="untested" then return false end
    -- Suitability belongs to the collected sample, not a reroll at testing.
    batch.usable=batch.quality>=.4 and quality>=.35 and (not batch.sample or batch.sample.suitable)
    batch.yield=batch.usable and math.max(0,math.floor(4+batch.quality*6)) or 0
    batch.phase="tested"; return true
end
function B.reserve(batch)
    if batch.phase~="tested" or not batch.usable or batch.backupReserved or batch.yield<2 then return false end
    batch.backupReserved=true;batch.yield=batch.yield-2
    return true
end
function B.work(batch,key)
    if not batch.work[key] then
        batch.work[key]={kind=key=="culture" and "isolate" or key,total=3,units={},paid={},faults={},clean=1,sterile=false,seed=batch.colonyLayout and batch.colonyLayout.seed or 83,attempts=0,
            colonyLayout=key=="culture" and batch.colonyLayout or nil}
    end
    return batch.work[key]
end
function B.quality(player)
    return M.T.preparation(player,{contamination=0})
end
function B.status(item)
    local b=item:getModData().SM_Batch
    if b then
        if b.phase=="growing" then return string.format(getText("UI_SM_170"),b.progress/14.4) end
        if b.phase=="tested" then return b.usable and (getText("UI_SM_496")..b.yield..getText("UI_SM_022")) or getText("UI_SM_152") end
        return ({preparing=getText("UI_SM_315"),grown=getText("UI_SM_171"),untested=getText("UI_SM_326")})[b.phase]
    end
    local s=item:getModData().SM_Sample
    if s then return getText("UI_SM_490") end
end
function B.refresh(item)
    local b=item:getModData().SM_Batch
    if not b then return end
    local stem=getText("UI_SM_035")
    local label=B.status(item)
    item:setName(stem.." - "..label); item:setCustomName(true)
    local icon="ProductionBatch"
    if b.phase=="tested" then icon=b.usable and "Verified" or "Failed" end
    item:setTexture(getTexture("media/textures/Item_SM_"..icon..".png"))
end
return M
