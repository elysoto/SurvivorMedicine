for _,name in ipairs({"ISApplyBandage","ISCleanBurn","ISStitch","ISSplint","ISRemoveBullet","ISRemoveGlass","ISDisinfect",
    "ISPlantainCataplasm","ISGarlicCataplasm","ISComfreyCataplasm"}) do require("TimedActions/"..name) end
local M=require "SurvivorMedicine/Treatments"
local function inGroup(item,group)
    if not item then return false end
    for _,id in ipairs(M.T.items[group]) do if item:getFullType()==id then return true end end
    return false
end
local function carried(player,item)
    if not item then return false end
    for _,v in ipairs(M.T.inventory(player:getInventory())) do if v==item then return true end end
    return false
end
local function select(action,spec,preview)
    local player=action.character
    if not M.enabled then return end
    if not M.authority(player) then
        -- Client duration previews read a confirmed mirror; only authority may
        -- validate/commit treatment. Never create medical state just to time it.
        if not preview or not isClient() or not player:isLocalPlayer() or not M.Net.hasState(action.otherPlayer) then return end
    end
    -- Local co-op humans and connected server humans use the same adapter.
    -- NPC medical handlers and clients without our confirmed state stay native.
    if action.otherPlayer~=player then
        if not instanceof(action.otherPlayer,"IsoPlayer") then return end
        if isServer() then
            local record=M.Net.connections[action.otherPlayer:getOnlineID()]
            if not record or record.player~=action.otherPlayer then return end
        elseif not isClient() and not action.otherPlayer:isLocalPlayer() then return end
    end
    local state=M.state(action.otherPlayer)
    local key=spec.key(action)
    if action.smTOCStumpLimb and M.OnlyCure then
        -- TOC queues closure before the saw runs. Resolve its newly created
        -- stump now, rather than selecting an older wound on the same region.
        local w=M.OnlyCure.stump(player,action.smTOCStumpLimb)
        if w then action.smTreatmentId=w.id end
        return player,state,w,key,true
    end
    if action.smTreatmentId then
        local w=M.find(state,action.smTreatmentId)
        return player,state,w,key,true
    end
    local wounds=M.onPart(state,action.bodyPart:getIndex())
    for _,w in ipairs(wounds) do
        if M.T.eligible(state,w,key) and (not spec.accept or spec.accept(w,action)) then
            action.smTreatmentId=w.id;action.smTreatmentOwned=true
            return player,state,w,key,true
        end
    end
    -- Vanilla keeps a healed fracture's splint until the player removes it.
    -- Permit that native removal even if an unrelated wound shares the part;
    -- do not bypass an active fracture or another supported orthopedic injury.
    if spec.class==ISSplint and not action.doIt and M.Native.read(action.bodyPart,"isSplint")
        and M.Native.read(action.bodyPart,"getFractureTime")<=0 then
        local supported=false
        for _,w in ipairs(wounds) do
            if w.supported and M.catalog[w.kind].orthopedic then supported=true;break end
        end
        if not supported then return player,state,nil,key,false end
    end
    if #wounds>0 then action.smTreatmentOwned=true end
    return player,state,nil,key,action.smTreatmentOwned
end
local function plan(action,spec,player,w,key)
    if spec.plan then return spec.plan(action,player,w,key) end
    return M.T.plan(player,key,M.T.activeWork(w,key))
end
local function validate(action,spec,player,state,w,key)
    if spec.minigame~=false and M.requiresMinigame(w,key) then return false end
    if not w or not M.T.skillAllowed(player,key) or not M.T.eligible(state,w,key) or (spec.accept and not spec.accept(w,action)) then return false end
    if isServer() then
        if not M.Net.canNativeTreat(player,action.otherPlayer,action.bodyPart:getIndex()) then return false end
    elseif ISHealthPanel.DidPatientMove(player,action.otherPlayer,action.bandagedPlayerX,action.bandagedPlayerY) then return false end
    local supplies=plan(action,spec,player,w,key)
    if not supplies then return false end
    for _,entry in ipairs(supplies) do if not carried(player,entry.item) then return false end end
    return true,supplies
end
local function releaseManipulation(action)
    -- A failed terminal completion must release our manipulation lock without
    -- clearing a different doctor's lock that made validation fail.
    if not isServer() or action.bodyPart:manipulatingUsername()==action.character:getUsername() then
        action.bodyPart:setManipulatingUsername(nil)
    end
end
local function key(name) return function() return name end end
local function poulticePlan(a,p,w,k)
    if inGroup(a.item,k) then return {{item=a.item,consume=true,group=k}} end
end
local specs={
    {class=ISApplyBandage,key=function(a)
        if not a.doIt then return "remove" end
        return a.item and a.item:getFullType()=="Base.Bandaid" and "adhesive" or "ordinary"
    end,
        accept=function(w,a) return not a.doIt or w.dressing.kind=="none" end,
        plan=function(a,p,w,k)
            if k=="remove" then return {} end
            if a.item then return {{item=a.item,consume=true,group=k=="adhesive" and "adhesive" or "dressing"}} end
        end,
        finish=function(a,p,s,w,k,quality,supplies)
            local result=M.T.finish(p,s,w,k,quality,supplies)
            if result and k=="remove" then
                -- Vanilla removal covers a region. Our wound-specific menus
                -- still remove only their selected dressing; neither releases
                -- a separately applied tourniquet.
                for _,other in ipairs(M.onPart(s,w.part)) do
                    if other~=w and other.dressing.kind~="none" then M.T.apply(p,s,other,"remove",1,{clean=1}) end
                end
            end
            return result
        end},
    {class=ISCleanBurn,key=key("clean"),
        -- Dry mechanical burn cleaning is not surgical irrigation. It does not
        -- grant antisepsis or complete/pay a Careful irrigation checkpoint.
        minigame=false,
        accept=function(w) return w.kind=="burn" and M.burnNeedsWash(w) end,
        plan=function(a)
            if a.bandage and a.bandage:getBandagePower()>=2 then return {{item=a.bandage,consume=true,group="dressing"}} end
        end,
        finish=function(a,p,s,w,k,quality,supplies)
            local meta=M.T.materials(supplies,M.T.source(p,s,w));meta.mechanicalOnly=true
            -- Keep native ReplaceOnUse behavior: gauze can become dirty gauze.
            -- Generic dressing consumption would remove that replacement.
            a.bandage:UseAndSync()
            return M.T.apply(p,s,w,k,quality,meta)
        end},
    {class=ISStitch,key=function(a) return a.doIt and "close" or "rework" end,
        plan=function(a,p,w,k)
            if k=="rework" then return M.T.plan(p,k) end
            if not a.item then return end
            local group
            for _,g in ipairs({"suture","thread","needle"}) do if inGroup(a.item,g) then group=g;break end end
            if not group then return end
            local supplies=M.T.plan(p,k,M.T.activeWork(w,k),a.item)
            if not supplies then return end
            -- The native Thread action needs a reusable needle too. Honor the
            -- selected consumable unless its checkpoint was already paid.
            for _,entry in ipairs(supplies) do
                if entry.group==group and entry.item~=a.item then return end
            end
            return supplies
        end},
    {class=ISSplint,key=function(a) return a.doIt and "support" or "unsupport" end,
        accept=function(w) return w.kind=="fracture" end,
        plan=function(a,p,w,k)
            if k=="unsupport" then return {} end
            local work=M.T.activeWork(w,k)
            if work then return M.T.plan(p,k,work,a.plank) end
            if not a.plank then return end
            local id=a.plank:getFullType()
            if id=="Base.Splint" and not a.rippedSheet then return {{item=a.plank,consume=true,group="support"}} end
            local wood={['Base.Plank']=true,['Base.TreeBranch2']=true,['Base.WoodenStick2']=true,
                ['Base.TreeBranch']=true,['Base.WoodenStick']=true}
            if wood[id] and a.rippedSheet and a.rippedSheet:getFullType()=="Base.RippedSheets" then
                return {{item=a.plank,consume=true,group="support"},{item=a.rippedSheet,consume=true,group="dressing"}}
            end
        end,
        finish=function(a,p,s,w,k,quality,supplies)
            if k=="unsupport" then return M.T.apply(p,s,w,k,quality,{clean=1}) end
            -- A Careful alignment already in progress keeps its paid material
            -- ledger and finishes through the same Quick continuation path.
            if M.T.activeWork(w,k) then return M.T.finish(p,s,w,k,quality,supplies) end
            local meta=M.T.materials(supplies,M.T.source(p,s,w))
            if not M.T.consume(supplies,M.T.source(p,s,w)) then return false end
            local returns={};for _,entry in ipairs(supplies) do returns[#returns+1]=entry.item:getFullType() end
            local result=M.T.apply(p,s,w,k,quality,meta)
            w.supportReturns=returns
            return result
        end},
    {class=ISRemoveBullet,key=key("extract"),accept=function(w) return w.retained and not w.debris end},
    {class=ISRemoveGlass,key=key("extract"),accept=function(w) return w.retained and w.debris==true end},
    {class=ISDisinfect,key=key("disinfect"),
        plan=function(a,p,w,k)
            if not carried(p,a.alcohol) then return end
            local item=a.alcohol
            if item:hasComponent(ComponentType.FluidContainer) then
                local f=item:getFluidContainer();local amount=f:getAmount()
                if amount<=0 then return end
                local concentration=f:getProperties():getAlcohol()/amount
                if concentration+.001<.4 then return end
                return {{item=item,consume=true,group="fluid",fluidAmount=math.min(.15,amount),
                    power=M.clamp(concentration,0,1)*math.min(1,amount/.15)}}
            end
            if item:IsDrainable() and item:getAlcoholPower()>0 then
                return {{item=item,consume=true,group="fluid",power=M.clamp(item:getAlcoholPower()/4,0,1)}}
            end
        end,
        finish=function(a,p,s,w,k,quality,supplies)
            local entry=supplies[1];local item=entry.item
            if entry.fluidAmount then item:getFluidContainer():adjustAmount(item:getFluidContainer():getAmount()-entry.fluidAmount)
            else item:UseAndSync() end
            return M.T.apply(p,s,w,k,quality,{clean=1,antisepticStrength=entry.power})
        end},
    {class=ISPlantainCataplasm,key=key("plantain"),plan=poulticePlan},
    {class=ISGarlicCataplasm,key=key("garlic"),plan=poulticePlan},
    {class=ISComfreyCataplasm,key=key("comfrey"),plan=poulticePlan},
}
for _,spec in ipairs(specs) do
    local class=spec.class
    local originalNew,originalValid,originalDuration,originalComplete=class.new,class.isValid,class.getDuration,class.complete
    function class:isValid()
        local player,state,w,key,owned=select(self,spec)
        if not owned then return originalValid(self) end
        return validate(self,spec,player,state,w,key)
    end
    function class:getDuration()
        local player,state,w,key,owned=select(self,spec,true)
        if not owned then return originalDuration(self) end
        if player:isTimedActionInstant() then return 1 end
        local durationWound=w
        -- Mechanical burn cleaning cannot inherit the remaining-work discount
        -- from an interrupted Careful irrigation procedure on the same burn.
        if spec.minigame==false then durationWound=nil end
        return M.T.duration(player,key,false,durationWound,plan(self,spec,player,w,key) or {})*48
    end
    function class:new(...)
        local action=originalNew(self,...)
        -- The owning client can configure movement from its confirmed mirror;
        -- the server still validates and commits the treatment independently.
        local player,state,w,key,owned=select(action,spec,true)
        if owned then
            action.maxTime=action:getDuration()
            action.stopOnWalk=not M.canWalkTreatment(player,action.otherPlayer,w,key,false)
            action.stopOnRun=true;action.stopOnAim=true
        end
        return action
    end
    if class==ISApplyBandage then
        local nativeStart=class.start
        function class:start()
            nativeStart(self)
            local player,state,w,key,owned=select(self,spec,true)
            if owned and M.canWalkTreatment(player,self.otherPlayer,w,key,false) then
                self:setActionAnim("SMWalkTreat")
                self:setAnimVariable("BandageType",ISHealthPanel.getBandageType(self.bodyPart))
            end
        end
    end
    function class:complete()
        if self.smTreatmentFinished then return self.smTreatmentResult end
        local player,state,w,key,owned=select(self,spec)
        if not owned then return originalComplete(self) end
        self.smTreatmentFinished=true;self.smTreatmentResult=false
        local valid,supplies=validate(self,spec,player,state,w,key)
        if not valid then releaseManipulation(self);return false end
        local quality=M.T.preparation(player,w)
        if spec.finish then self.smTreatmentResult=spec.finish(self,player,state,w,key,quality,supplies)
        else self.smTreatmentResult=M.T.finish(player,state,w,key,quality,supplies) end
        releaseManipulation(self)
        return self.smTreatmentResult
    end
end
return M
