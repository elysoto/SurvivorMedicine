local M=require "SurvivorMedicine/ColdCare"
local C={};M.Clinic=C
C.labels={wash=getText("UI_SM_500"),disinfect=getText("UI_SM_113"),sterilize=getText("UI_SM_434"),
    study=getText("UI_SM_439"),collect=getText("UI_SM_083"),
    culture=getText("UI_SM_318"),process=getText("UI_SM_325"),test=getText("UI_SM_463"),
    backup=getText("UI_SM_319"),package=getText("UI_SM_302"),discard=getText("UI_SM_111")}
for index=0,16 do C.labels["coldpack"..index]=getText("UI_SM_ColdPack") end
C.surfaceKeys={culture=true,process=true,test=true,backup=true,package=true,sterilize=true}
function C.surface(player)
    local a=player:getCurrentSquare()
    if not a then return nil end
    for dx=-1,1 do for dy=-1,1 do
        local square=getCell():getGridSquare(a:getX()+dx,a:getY()+dy,a:getZ())
        if square and (square==a or not a:isSomethingTo(square)) then
            local objects=square:getObjects()
            for i=0,objects:size()-1 do
                local object=objects:get(i)
                if object:isGenericCraftingSurface() then return object end
            end
        end
    end end
end
function C.items(player) return M.T.inventory(player:getInventory()) end
function C.plan(player,target,key,snapshot)
    if M.Cold.part(key) then return {{item=target,consume=true,group="supply"}} end
    local plan,used={},{}
    local items=snapshot and snapshot.items or C.items(player)
    local function need(id,count,consume)
        for n=1,count do
            local found
            for _,item in ipairs(items) do
                if item~=target and not used[item] and item:getFullType()==id and (id~="SurvivorMedicine.AssayKit" or item:getCurrentUses()>0) and (id~="Base.EmptyJar" or not item:getFluidContainer() or item:getFluidContainer():getAmount()<.0001) and (id~="Base.Disinfectant" or (item:getFluidContainer() and item:getFluidContainer():contains(Fluid.Alcohol) and item:getFluidContainer():getAmount()>=.05)) then found=item; break end
            end
            if not found then return false end
            used[found]=true; plan[#plan+1]={item=found,consume=consume,group=id=="SurvivorMedicine.AssayKit" and "assay" or ((id=="Base.Disinfectant" or id=="Base.Soap2") and "fluid" or "supply")}
        end
        return true
    end
    local batch=target:getModData().SM_Batch
    local paid=batch and batch.paid[key]
    if key=="wash" or key=="sterilize" then
        local amount=key=="wash" and .25 or .5
        for _,item in ipairs(items) do
            if item~=target and M.Care.water(item,amount)
                and (key=="wash" or RecipeCodeOnTest.hotFluidContainer(item,player)) then plan.water=item; break end
        end
        if not plan.water then return nil,key=="wash" and getText("UI_SM_252") or getText("UI_SM_254") end
        plan.waterAmount=amount
        if key=="wash" and not need("Base.Soap2",1,true) then return nil,getText("UI_SM_261") end
        if key=="sterilize" and M.S.condition(target).state=="used" then return nil,getText("UI_SM_499") end
    elseif key=="disinfect" then
        if M.S.condition(target).state=="used" then return nil,getText("UI_SM_499") end
        local alcohol
        for _,item in ipairs(items) do
            if item~=target then alcohol=M.Care.alcoholEntry(item,.1);if alcohol then break end end
        end
        if not alcohol then return nil,getText("UI_SM_259") end
        plan[#plan+1]=alcohol
    elseif key=="collect" then
        if not need("Base.EmptyJar",1,true) then return nil,getText("UI_SM_257") end
    elseif key=="culture" and not paid then
        if not need("Base.Yeast",1,true) or not need("Base.Sugar",2,true) or not need("Base.Disinfectant",1,true)
            or not need("Base.EmptyJar",1,true) or not need("Base.RippedSheets",1,true) then return nil,getText("UI_SM_262") end
    elseif key=="test" and not paid then
        if not need("SurvivorMedicine.AssayKit",1,true) then return nil,getText("UI_SM_256") end
    elseif key=="package" or key=="backup" then
        if not need("Base.EmptyJar",1,true) or not need("Base.RippedSheets",1,true) then return nil,getText("UI_SM_258") end
    end
    return plan
end
function C.check(player,target,key,snapshot)
    if not M.enabled or player:isDead() then return false,getText("UI_SM_485") end
    local carried=snapshot and snapshot.carried[target] or (not snapshot and player:getInventory():contains(target,true))
    if not carried then return false,getText("UI_SM_073") end
    local coldPart=M.Cold.part(key)
    if coldPart then
        if target:getFullType()~="Base.Coldpack" or not M.Cold.available(player,coldPart) then return false,getText("UI_SM_ColdUnavailable") end
    end
    if C.surfaceKeys[key] then
        local surface=snapshot and snapshot.surface or (not snapshot and C.surface(player))
        if not surface then return false,getText("UI_SM_366") end
    end
    local batch=target:getModData().SM_Batch
    if C.surfaceKeys[key] and key~="sterilize" and not M.state(player).clinicKnowledge then
        local known=player:getKnownRecipes()
        if not known or not known:contains("SM_PrepareCulture") then
            return false,getText("UI_SM_438")
        end
    end
    if key=="collect" and not M.Lab.produce(target) then return false,getText("UI_SM_373") end
    if key=="culture" then
        local id=target:getFullType()
        local source=id=="SurvivorMedicine.Culture" or (id=="SurvivorMedicine.Sample" and target:getModData().SM_Sample~=nil)
        local resumed=id=="SurvivorMedicine.ProductionBatch" and batch and batch.phase=="preparing"
        if not source and not resumed then return false,getText("UI_SM_364") end
    end
    if key=="process" and (not batch or batch.phase~="grown") then return false,getText("UI_SM_097") end
    if key=="test" and (not batch or batch.phase~="untested") then return false,getText("UI_SM_324") end
    if key=="package" and (not batch or batch.phase~="tested" or not batch.usable) then return false,getText("UI_SM_374") end
    if key=="backup" and (not batch or batch.phase~="tested" or not batch.usable or batch.backupReserved or batch.yield<2) then return false,getText("UI_SM_369") end
    if key=="discard" and not batch and not target:getModData().SM_Sample then return false,getText("UI_SM_268") end
    local plan,reason=C.plan(player,target,key,snapshot); return plan~=nil,reason,plan
end
function C.apply(player,target,key,quality,careful)
    local index=M.Cold.part(key)
    if index then return M.Cold.apply(player,index) end
    return M.Lab.apply(player,target,key,quality,careful)
end
function C.duration(player,key)
    return (M.Cold.part(key) and 12 or key=="sterilize" and 180 or key=="study" and 120 or 45)*12*M.option("Duration")/(1+.3*player:getPerkLevel(Perks.Doctor))
end
C.Job={}
function C.Job:isValid() return (self.careful or not M.requiresClinicMinigame(self.key)) and C.check(self.character,self.target,self.key) end
function C.Job:pay()
    local ok,reason,plan=C.check(self.character,self.target,self.key)
    if not ok then M.tell(self.character,reason); return false end
    if not M.T.consume(plan) then return false end
    if plan.water then
        if M.Net and M.Net.markInventoryItem then M.Net.markInventoryItem(plan.water) end
        plan.water:getFluidContainer():adjustAmount(plan.water:getFluidContainer():getAmount()-plan.waterAmount)
    end
    if self.key=="culture" and self.target:getFullType()~="SurvivorMedicine.ProductionBatch" then
        local vessel=self.character:getInventory():AddItem("SurvivorMedicine.ProductionBatch")
        vessel:getModData().SM_Batch=self.batch
        -- The paid vessel now owns this layout; a reusable starter's next batch
        -- should get a new one, while interrupted work resumes on the vessel.
        self.target:getModData().SM_CultureLayout=nil
        if self.target:getFullType()=="SurvivorMedicine.Sample" then self.target:getContainer():Remove(self.target) end
        self.target=vessel
    end
    if self.batch and (self.key=="culture" or self.key=="test") then self.batch.paid[self.key]=true end
    return true
end
function C.Job:checkpoint(score)
    if self.finished or self.committed or not self:pay() then return false end
    local n=#self.work.units+1
    self.work.units[n]={quality=M.P.quality(self.quality,score,self.work.faults[n]),mode="careful",time=M.now()}
    if #self.work.units==self.work.total then self.committed=self:apply(M.P.mean(self.work)) end
    return true
end
function C.Job:mistake(amount)
    if self.finished or self.committed or not self.work then return end
    local n=#self.work.units+1
    self.work.faults[n]=(self.work.faults[n] or 0)+amount
end
function C.Job:apply(quality)
    return C.apply(self.character,self.target,self.key,quality,self.careful)
end
function C.begin(player,target,key,careful)
    local job=setmetatable({character=player,target=target,key=key,careful=careful},{__index=C.Job})
    job.subject={part=0,kind="cut",severity=1,contamination=0,progress=0,stages={},bleed=0,clot=1,dressing={kind="none",security=1,saturation=0}}
    job.quality=M.T.preparation(player,job.subject)
    local data=target:getModData();job.batch=data.SM_Batch
    if key=="culture" and not job.batch then
        job.batch=M.Lab.newBatch(M.now(),job.quality,data.SM_Sample,M.Lab.sourceLayout(target));job.batch.phase="preparing"
    end
    if careful then
        job.work=M.Lab.work(job.batch,key);job.traits=M.T.traits(player,job.subject,key)
        job.traits.preparation=job.quality
        if key=="culture" then
            local stats=player:getStats();local pain=M.clamp(stats:get(CharacterStat.PAIN)/100,0,1)
            job.traits.wobble=math.max(.001,.010-job.traits.skill*.0008+(1-job.quality)*.005
                +stats:get(CharacterStat.FATIGUE)*.008+stats:get(CharacterStat.STRESS)*.006+pain*.010)
        end
    end
    return job
end
function C.Job:finish()
    if M.requiresClinicMinigame(self.key) then return self.committed==true end
    if self.finished or self.committed then return self.committed==true end
    if not self:pay() then return false end
    local work=self.batch and self.batch.work[self.key];local quality=self.quality
    if work then
        while #work.units<work.total do work.units[#work.units+1]={quality=quality,mode="quick"} end
        quality=M.P.mean(work)
    end
    self.committed=self:apply(quality);return self.committed
end
-- Timers run once per game minute, never per frame. Only live item references
-- seen during this session accrue time; a newly loaded item gets no catch-up.
local tracking={}
local observed={}
local lastPrune
function C.forgetPlayer(player) tracking[M.playerKey(player)]=nil end
local function prune(now)
    if lastPrune and now>=lastPrune and now-lastPrune<1 then return end
    lastPrune=now
    for item,observation in pairs(observed) do
        if now-observation.seen>2 then
            local retained=false
            for _,record in pairs(tracking) do
                if record.batches and record.batches[item] then retained=true;break end
            end
            if not retained then observed[item]=nil end
        end
    end
end
function C.tick(player)
    if not M.enabled or not M.authority(player) then return end
    local id=M.playerKey(player);local record=tracking[id]
    if not record or record.player~=player then record={player=player};tracking[id]=record end
    local lastScan=record.lastScan
    local now=M.now();if lastScan and now-lastScan<1 and now>=lastScan then return end
    record.lastScan=now
    local items=C.items(player)
    local state=M.state(player); state.cultureLocations=state.cultureLocations or {}
    if isServer() then
        -- Observe only nearby loaded squares, once per minute. Client inventory
        -- transfer actions are not loaded by a dedicated server.
        local origin=player:getCurrentSquare()
        if origin then for dx=-1,1 do for dy=-1,1 do
            local square=getCell():getGridSquare(origin:getX()+dx,origin:getY()+dy,origin:getZ())
            if square then
                local key=square:getX()..":"..square:getY()..":"..square:getZ()
                state.cultureLocations[key]={x=square:getX(),y=square:getY(),z=square:getZ()}
            end
        end end end
    end
    for locationKey,position in pairs(state.cultureLocations) do
        local sq=getCell():getGridSquare(position.x,position.y,position.z)
        if sq then
            local first=#items+1
            local objects=sq:getObjects()
            for i=0,objects:size()-1 do
                local object=objects:get(i)
                for n=0,object:getContainerCount()-1 do M.T.inventory(object:getContainerByIndex(n),items) end
            end
            local world=sq:getWorldObjects()
            for i=0,world:size()-1 do
                local item=world:get(i):getItem(); items[#items+1]=item
                if instanceof(item,"InventoryContainer") then M.T.inventory(item:getInventory(),items) end
            end
            local active=false
            for n=first,#items do
                local b=items[n]:getModData().SM_Batch
                if b and b.phase=="growing" then active=true end
            end
            if not active then state.cultureLocations[locationKey]=nil end
        end
    end
    local present,batches={},{}
    for _,item in ipairs(items) do
        if not present[item] then
            present[item]=true
            local b=item:getModData().SM_Batch
            if b and b.phase=="growing" then
                batches[item]=true
                local observation=observed[item]
                if not observation then
                    -- First observation of a loaded item excludes offline time.
                    -- Another player's first sighting must not reset this clock.
                    observation={updated=now,seen=now};observed[item]=observation;b.last=now
                end
                observation.seen=now
                if now<observation.updated then observation.updated=now;b.last=now end
                local progress,phase=b.progress,b.phase
                if now-observation.updated>=1 then
                    observation.updated=now;M.Lab.advance(b,now);M.Lab.refresh(item)
                end
                if isServer() and (b.progress~=progress or b.phase~=phase) then
                    -- Batch state lives on the item, outside medical-state RPCs.
                    -- Publish growth as well as readiness so client menus agree.
                    local world=item:getWorldItem()
                    if world then
                        -- Native SyncItemModData requires an ItemContainer; a
                        -- loose world item has none. Address that item by square
                        -- and ID, preserving the existing world object on clients.
                        local square=world:getSquare()
                        sendServerCommand(M.Net.module,"culture",{item=item:getID(),x=square:getX(),y=square:getY(),z=square:getZ(),batch=b})
                    else item:syncItemFields();syncItemModData(player,item) end
                end
            end
        end
    end
    record.batches=batches;prune(now)
end
function C.registerLocation(item,player)
    local active=item:getModData().SM_Batch~=nil
    if not active and instanceof(item,"InventoryContainer") then
        for _,inside in ipairs(M.T.inventory(item:getInventory())) do
            if inside:getModData().SM_Batch then active=true; break end
        end
    end
    if not active then return end
    local container=item:getContainer()
    local world=item:getWorldItem()
    local square=world and world:getSquare() or container and container:getSourceGrid()
    if not square then return end
    if not player then return end
    if isClient() then return end
    local state=M.state(player); state.cultureLocations=state.cultureLocations or {}
    local key=square:getX()..":"..square:getY()..":"..square:getZ()
    state.cultureLocations[key]={x=square:getX(),y=square:getY(),z=square:getZ()}
end
return M
