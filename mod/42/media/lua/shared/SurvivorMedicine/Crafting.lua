local M=require "SurvivorMedicine/Laboratory"
function M.preparedRecipe(data,player)
    local cleanliness=1
    local consumed=data:getAllConsumedItems()
    for i=0,consumed:size()-1 do
        local item=consumed:get(i)
        if M.S.preparable(item) then cleanliness=math.min(cleanliness,M.S.condition(item).clean) end
    end
    local created=data:getAllCreatedItems()
    for i=0,created:size()-1 do
        created:get(i):getModData().SM_Preparation={state="clean",clean=cleanliness,sterile=false}
    end
end

local function remove(item) item:getContainer():Remove(item) end
function M.Lab.apply(player,target,key,quality,careful)
    if M.requiresClinicMinigame(key) and not careful then return false end
    local data=target:getModData(); local batch=data.SM_Batch
    if key=="wash" or key=="disinfect" or key=="sterilize" then return M.S.prepare(target,key)
    elseif key=="study" then
        M.state(player).clinicKnowledge=true
        for _,name in ipairs(M.Lab.recipeNames) do
            if not player:getKnownRecipes():contains(name) then player:learnRecipe(name) end
        end
    elseif key=="collect" then
        local sample=player:getInventory():AddItem("SurvivorMedicine.Sample"); M.Lab.assignSample(sample,target); remove(target)
    elseif key=="culture" then batch.quality=quality; batch.phase="growing"; batch.last=M.now(); M.Lab.refresh(target)
    elseif key=="process" then
        if not M.Lab.process(batch,quality) then return false end
        M.Lab.refresh(target)
    elseif key=="test" then
        if not M.Lab.test(batch,quality) then return false end
        M.Lab.refresh(target)
        M.tell(player,batch.usable and getText("UI_SM_462") or getText("UI_SM_461"))
    elseif key=="backup" then
        if not M.Lab.reserve(batch) then return false end
        player:getInventory():AddItem("SurvivorMedicine.Culture"); M.Lab.refresh(target)
    elseif key=="package" then
        local bottle=player:getInventory():AddItem("Base.Antibiotics"); bottle:setCurrentUses(batch.yield); remove(target)
    elseif key=="discard" then remove(target) end
    return true
end

M.Lab.recipeKeys={SM_CollectSample="collect",SM_PrepareCulture="culture",SM_ProcessCulture="process",
    SM_TestCulture="test",SM_BackupStarter="backup",SM_PackageAntibiotics="package",SM_SterilizeMedicalSupplies="sterilize"}
M.Lab.recipeNames={"SM_PrepareCulture","SM_ProcessCulture","SM_TestCulture","SM_BackupStarter","SM_PackageAntibiotics"}
function M.initForageSamples(character,inventory,definition,items)
    for i=0,items:size()-1 do
        local item=items:get(i)
        if not item:getModData().SM_Sample then M.Lab.initSample(item) end
    end
end
function M.spoiledProduce(item) return not instanceof(item,"Food") or M.Lab.produce(item) end
local function input(data,kind)
    local all=data:getAllInputItems()
    for i=0,all:size()-1 do if all:get(i):getFullType()==kind then return all:get(i) end end
end
local function output(data)
    return data:getAllCreatedItems():get(0)
end
local function phaseTest(item,phase)
    if not item then return true end
    local id=item:getFullType()
    if id~="SurvivorMedicine.ProductionBatch" and id~="SurvivorMedicine.Sample" then return true end
    local b=item:getModData().SM_Batch
    if not b then return phase=="sample" and item:getModData().SM_Sample~=nil end
    -- Resume paid partial Careful work through its context action, rather than
    -- charge the full native recipe ingredients a second time.
    for _,work in pairs(b.work) do if #work.units>0 and #work.units<work.total then return false end end
    return b.phase==phase
end
function M.canPrepareCulture(item)
    if M.requiresClinicMinigame("culture") then return false end
    if not item then return true end
    local id=item:getFullType()
    if id~="SurvivorMedicine.Sample" and id~="SurvivorMedicine.Culture" then return true end
    if item:getModData().SM_Batch then return false end
    return id=="SurvivorMedicine.Culture" or item:getModData().SM_Sample~=nil
end
function M.canProcess(item) return phaseTest(item,"grown") end
function M.canTest(item) return not M.requiresClinicMinigame("test") and phaseTest(item,"untested") end
function M.canPackage(item)
    if not item then return true end
    return phaseTest(item,"tested") and (not item:getModData().SM_Batch or item:getModData().SM_Batch.usable)
end
function M.canBackup(item)
    if not item then return true end
    local b=item:getModData().SM_Batch
    return phaseTest(item,"tested") and (not b or (b.usable and not b.backupReserved and b.yield>=2))
end
function M.craftCollect(data,player)
    local all=data:getAllConsumedItems()
    for i=0,all:size()-1 do if M.Lab.produce(all:get(i)) then M.Lab.assignSample(output(data),all:get(i)); return end end
end
function M.craftPrepareCulture(data,player)
    if M.requiresClinicMinigame("culture") then return false end
    local source=input(data,"SurvivorMedicine.Sample") or input(data,"SurvivorMedicine.Culture")
    local item=output(data)
    item:getModData().SM_Batch=M.Lab.newBatch(M.now(),M.Lab.quality(player),source:getModData().SM_Sample,M.Lab.sourceLayout(source))
    source:getModData().SM_CultureLayout=nil
    -- The union source is kept by the native recipe so established starters
    -- remain reusable. Only the collected specimen is consumed here.
    if source:getFullType()=="SurvivorMedicine.Sample" then remove(source) end
    M.Lab.refresh(item)
end
local function cultureInput(data)
    return input(data,"SurvivorMedicine.ProductionBatch")
end
function M.craftProcess(data,player) return M.Lab.apply(player,cultureInput(data),"process",M.Lab.quality(player)) end
function M.craftTest(data,player) return M.Lab.apply(player,cultureInput(data),"test",M.Lab.quality(player)) end
function M.craftBackup(data,player)
    local target=cultureInput(data); assert(M.Lab.reserve(target:getModData().SM_Batch)); M.Lab.refresh(target)
end
function M.craftPackage(data,player)
    local target=cultureInput(data); output(data):setCurrentUses(target:getModData().SM_Batch.yield)
end
function M.canSterilize(item,player)
    if not item then return true end
    if M.S.preparable(item) then return M.S.condition(item).state~="used" end
    return RecipeCodeOnTest.hotFluidContainer(item,player)
end
function M.craftSterilize(data,player)
    local items=data:getAllInputItems()
    for i=0,items:size()-1 do local item=items:get(i); if M.S.preparable(item) then M.S.prepare(item,"sterilize") end end
end
return M
