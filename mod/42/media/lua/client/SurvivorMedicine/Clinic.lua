require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferAction"
local M=require "SurvivorMedicine/CraftingDuration"
require "SurvivorMedicine/ProcedureWindow"
local C=M.Clinic
local A=ISBaseTimedAction:derive("SMClinicAction")
SMClinicAction=A; C.Action=A
function A:new(player,target,key,careful)
    local o=ISBaseTimedAction.new(self,player)
    o.target=target; o.key=key; o.careful=careful and (key=="culture" or key=="test") and M.option("Minigames")
    o.maxTime=(isClient() or o.careful) and -1 or C.duration(player,key)
    o.stopOnWalk=true; o.stopOnRun=true; o.stopOnAim=true
    o.subject={part=0,kind="cut",severity=1,contamination=0,progress=0,stages={},bleed=0,clot=1,dressing={kind="none",security=1,saturation=0}}
    o.subjectLabel=C.labels[key]
    return o
end
function A:isValid()
    if M.requiresClinicMinigame(self.key) and not self.careful then return false end
    if isClient() then return not self.netFailed and not self.character:isDead() end
    if self.job then return self.job.committed or self.job:isValid() end
    return C.check(self.character,self.target,self.key)
end
function A:start()
    if isClient() then
        return M.Net.startAction(self,true)
    end
    if not self:isValid() then self:forceStop(); return end
    M.Audio.play(self.character,"handling")
    self:setActionAnim(CharacterActionAnims.Bandage); self:setOverrideHandModels(nil,nil)
    self.job=C.begin(self.character,self.target,self.key,self.careful)
    M.bindTreatmentAction(self,true)
    self:syncJob()
    if self.careful then
        self.game=M.ProcedureGame:new(self); self.game:initialise(); self.game:addToUIManager()
    end
end
-- The action owns animation/UI only. The shared job owns payments, work and
-- completion, exactly as it does for the server. These are live view references.
function A:syncJob()
    local job=self.job
    self.target=job.target;self.subject=job.subject;self.batch=job.batch
    self.work=job.work;self.traits=job.traits;self.committed=job.committed
end
function A:mistake(amount)
    if isClient() then return M.Net.fault(self,amount) end
    M.Audio.play(self.character,"mistake");self.job:mistake(amount)
end
function A:checkpoint(score)
    if isClient() then return M.Net.checkpoint(self,score) end
    local ok=self.job:checkpoint(score);self:syncJob();return ok
end
function A:update()
    if isClient() then return M.Net.actionTick(self) end
    if self.careful then
        if UIManager.getSpeedControls():getCurrentGameSpeed()>1 then setGameSpeed(1) end
        if self.committed then
            if not (self.game and self.game:hasFinishAnimation()) then self:forceComplete() end
        else self.action:setJobDelta(M.P.progress(self.work)) end
    end
    self.character:setMetabolicTarget(Metabolics.LightDomestic)
end
function A:cleanup()
    if isClient() then M.Net.stopAction(self) else M.releaseTreatmentAction(self) end
    self.finished=true
    if self.game then self.game:removeFromUIManager() end
end
function A:stop()
    self.cancelled=true
    if self.job then self.job.finished=true end
    self:cleanup();ISBaseTimedAction.stop(self)
end
function A:perform() self:cleanup(); ISBaseTimedAction.perform(self) end
function A:complete()
    if isClient() then return self.committed==true end
    if self.cancelled then return self.committed==true end
    if self.completionAttempted then return self.committed==true end
    self.completionAttempted=true
    if not self.careful then self.job:finish() end
    -- B42 calls perform() before complete(). Presentation cleanup must not
    -- cancel this still-unpaid Quick job; only stop() is cancellation.
    self.job.finished=true
    self:syncJob()
    if self.committed then M.Audio.play(self.character,"checkpoint") end
    self:cleanup(); return self.committed==true
end
function C.queue(player,target,key,careful)
    careful=careful or M.requiresClinicMinigame(key)
    local ok,reason=C.check(player,target,key)
    if not ok then M.tell(player,reason); return end
    ISTimedActionQueue.add(A:new(player,target,key,careful))
end
function C.addColdPackOption(context,doctor,patient,index,pack)
    if doctor~=patient or not M.Cold.available(patient,index) then return end
    if not pack then
        for _,item in ipairs(C.items(doctor)) do if item:getFullType()=="Base.Coldpack" then pack=item;break end end
    end
    local option=context:addOption(getText("UI_SM_ColdPack"),doctor,pack and C.queue or nil,pack,"coldpack"..index,false)
    -- Vanilla hides an empty region menu before our extra action is appended.
    context:setVisible(true)
    option.notAvailable=not pack
    option.iconTexture=pack and pack:getTex() or getTexture("media/textures/Item_Coldpack.png")
    local tip=ISToolTip:new();tip:initialise();tip.name=getText("UI_SM_ColdPack");tip.maxLineWidth=360
    tip.description=getText("UI_SM_ColdPackHelp").." <LINE> "..getItemName("Base.Coldpack").." x1"
    option.toolTip=tip
end
function C.menu(context,player,item)
    -- Container ModData packets update the batch, not its localized display.
    -- Refresh from that authoritative state before constructing inventory care.
    M.Lab.refresh(item)
    local keys={}; local id=item:getFullType(); local batch=item:getModData().SM_Batch
    if id=="Base.Coldpack" then
        for index=0,16 do
            if M.Cold.available(player,index) then
                local option=context:addOption(M.partNames[index+1])
                option.iconTexture=item:getTex()
                local sub=ISContextMenu:getNew(context);context:addSubMenu(option,sub)
                C.addColdPackOption(sub,player,player,index,item)
            end
        end
        return
    end
    if M.S.preparable(item) then
        keys={"wash","disinfect","sterilize"}
        context:addOption(getText("UI_SM_316")..M.preparationName(M.S.condition(item).state)).notAvailable=true
    elseif M.Lab.produce(item) then keys={"collect"}
    elseif id=="SurvivorMedicine.ClinicManual" then keys={"study"}
    elseif id=="SurvivorMedicine.Sample" then keys={"culture","discard"}
    elseif id=="SurvivorMedicine.Culture" then keys={"culture"}
    elseif batch then
        keys=batch.phase=="preparing" and {"culture","discard"}
            or batch.phase=="grown" and {"process","discard"}
            or batch.phase=="untested" and {"test","discard"}
            or batch.phase=="tested" and {"backup","package","discard"} or {"discard"}
    end
    local status=M.Lab.status(item)
    if status then context:addOption(status).notAvailable=true end
    if #keys==0 then return end
    -- This snapshot lives only for menu construction. Jobs validate live items
    -- and the current crafting surface again before consuming any supplies.
    local snapshot={items=C.items(player),carried={}}
    for _,supply in ipairs(snapshot.items) do snapshot.carried[supply]=true end
    for _,key in ipairs(keys) do
        if C.surfaceKeys[key] then snapshot.surface=C.surface(player);break end
    end
    local disinfectMenu
    for _,key in ipairs(keys) do
        do
            local ok,reason,plan=C.check(player,item,key,snapshot)
            local required=M.requiresClinicMinigame(key)
            local target=context;local label=C.labels[key]
            if M.S.preparable(item) and (key=="disinfect" or key=="sterilize") then
                if not disinfectMenu then
                    local parent=context:addOption(getText("UI_SM_SupplyDisinfect"))
                    parent.iconTexture=getTexture(M.P.actionIcons.disinfect)
                    disinfectMenu=ISContextMenu:getNew(context);context:addSubMenu(parent,disinfectMenu)
                end
                target=disinfectMenu
                label=getText(key=="disinfect" and "UI_SM_WithAlcohol" or "UI_SM_WithHotWater")
            end
            local option=target:addOption(label..(required and getText("UI_SM_003") or "")..(ok and "" or " - "..reason),player,C.queue,item,key,required)
            option.notAvailable=not ok
            if target==disinfectMenu then
                local tip=ISToolTip:new();tip:initialise();tip.name=label;tip.maxLineWidth=360
                tip.description=getText("UI_SM_SupplyDisinfectHelp")
                if plan and plan[1] then
                    local supply=plan[1]
                    option.iconTexture=supply.item.getTex and supply.item:getTex() or getTexture(M.P.actionIcons.disinfect)
                    tip.description=tip.description.." <LINE> "..getItemName(supply.item:getFullType()).." - "..getText("UI_SM_TipLitres",string.format("%g",supply.fluidAmount))
                elseif key=="sterilize" then
                    option.iconTexture=getTexture(M.P.actionIcons.warm)
                    tip.description=tip.description.." <LINE> "..getText("UI_SM_WithHotWater").." - "..getText("UI_SM_TipLitres","0.5")
                end
                if not ok then tip.description=tip.description.." <LINE> "..reason end
                option.toolTip=tip
            end
            if not required and ok and (key=="culture" or key=="test") and M.option("Minigames") then
                context:addOption(C.labels[key]..getText("UI_SM_003"),player,C.queue,item,key,true)
            end
        end
    end
end
Events.OnPlayerUpdate.Add(C.tick)
require "SurvivorMedicine/InventoryActions"
return M
