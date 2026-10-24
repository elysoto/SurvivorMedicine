require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferUtil"
require "ISUI/ISToolTip"
local M=require "SurvivorMedicine/Network"
require "SurvivorMedicine/ProcedureWindow"
require "SurvivorMedicine/Audio"
local A=ISBaseTimedAction:derive("SMTreatmentAction")
SMTreatmentAction=A
M.Action=A
-- Pressing a lower leg or foot means kneeling, which cannot be done on the move.
function M.pressureKneels(bodyPart)
    local t=bodyPart:getType()
    return t==BodyPartType.LowerLeg_L or t==BodyPartType.LowerLeg_R or t==BodyPartType.Foot_L or t==BodyPartType.Foot_R
end
-- Hold Pressure puts a hand on the injured area: one SMPress* node per vanilla
-- pain clip (media/AnimSets/player/actions). Kneeling parts never reach here.
function M.pressureAnim(bodyPart)
    local t=bodyPart:getType()
    if t==BodyPartType.Head or t==BodyPartType.Neck then return "SMPressHead" end
    if t==BodyPartType.Torso_Upper then return "SMPressTorso" end
    if t==BodyPartType.Torso_Lower or t==BodyPartType.Groin then return "SMPressStomach" end
    if t==BodyPartType.Hand_L then return "SMPressHandL" end
    if t==BodyPartType.Hand_R then return "SMPressHandR" end
    if t==BodyPartType.ForeArm_L or t==BodyPartType.UpperArm_L then return "SMPressArmL" end
    if t==BodyPartType.ForeArm_R or t==BodyPartType.UpperArm_R then return "SMPressArmR" end
    if t==BodyPartType.UpperLeg_L then return "SMPressLegL" end
    if t==BodyPartType.UpperLeg_R then return "SMPressLegR" end
end
function A:new(player,id,key,careful,patient)
    local o=ISBaseTimedAction.new(self,player)
    o.patient=patient or player
    local w=M.find(M.state(o.patient),id)
    o.id=id; o.key=key; o.careful=careful and w and M.P.kind(w,key)~=nil
    -- Self-pressure can be maintained while walking; treating somebody else
    -- still requires both people to stay in place, as does pressing a lower
    -- leg or foot (the player kneels). Running/aiming interrupts.
    o.stopOnWalk=key~="direct" or o.patient~=player
        or (w~=nil and M.pressureKneels(o.patient:getBodyDamage():getBodyParts():get(w.part)))
    o.stopOnRun=true; o.stopOnAim=true
    -- LuaTimedActionNew advances at GameTime multiplier per update (48 units/s
    -- at 1x). This is unrelated to the sandbox's game-minutes-per-day setting.
    -- Native -1 is an indefinite action, completed only by finished work.
    o.maxTime=(isClient() or o.careful) and -1 or M.T.duration(player,key,false,w)*48
    return o
end
function A:patientAvailable()
    if self.character:isDead() or self.patient:isDead() then return false end
    if self.patient==self.character then return true end
    return M.Net.inReach(self.character,self.patient)
        and (not self.patientPosition or M.Net.still(self.patient,self.patientPosition))
end
function A:isValid()
    if not M.enabled or not self:patientAvailable() then return false end
    if isClient() then return not self.netFailed end
    if self.careful and self.committed then return true end
    local state=M.state(self.patient)
    return M.T.check(self.character,state,M.find(state,self.id),self.key,self.careful)
end
-- Each treatment plays a looped, slowed clip from media/AnimSets/player/
-- actions/SM*.xml: vanilla's one-shot clips end long before our timers.
-- Hold Pressure ("SMPress") picks its clip by body part: an upper-body-only
-- node so the player can keep walking, or kneeling (SMTreat) for lower legs
-- and feet. Every treatment key must be listed here; startTreatmentAnim errors
-- on an unmapped key rather than guess. SMTreat also needs BandageType.
M.treatmentAnim={
    ordinary="SMTreat",pressure="SMTreat",packing="SMTreat",tourniquet="SMTreat",remove="SMTreat",release="SMTreat",dress="SMTreat",
    close="SMSew",repair="SMSew",rework="SMSew",
    extract="SMHandwork",debride="SMHandwork",explore="SMHandwork",control="SMHandwork",drain="SMHandwork",reduce="SMHandwork",warm="SMHandwork",
    wash="SMApply",washSoap="SMApply",disinfect="SMApply",iodine="SMApply",clean="SMApply",
    elastic="SMTie",sling="SMTie",support="SMTie",unsupport="SMTie",cast="SMTie",uncast="SMTie",
    plantain="SMGrind",garlic="SMGrind",comfrey="SMGrind",
    examine="SMExamine",
    direct="SMPress",
}
-- Single entry point so the server/host and client paths cannot diverge.
function M.startTreatmentAnim(action)
    local name=M.treatmentAnim[action.key]
    assert(name,"no treatment animation mapped for "..tostring(action.key))
    local w=M.find(M.state(action.patient or action.character),action.id)
    local bodyPart=action.character:getBodyDamage():getBodyParts():get(w.part)
    if name=="SMPress" then name=M.pressureKneels(bodyPart) and "SMTreat" or M.pressureAnim(bodyPart) end
    action:setActionAnim(name)
    action:setOverrideHandModels(nil,nil)
    if name=="SMTreat" then action:setAnimVariable("BandageType",ISHealthPanel.getBandageType(bodyPart)) end
    action.character:reportEvent("EventBandage")
end
function A:start()
    if not self:patientAvailable() then self:forceStop();return end
    if isClient() then
        return M.Net.startAction(self,false)
    end
    local state=M.state(self.patient)
    local w=M.find(state,self.id)
    local ok,reason,plan=M.T.check(self.character,state,w,self.key,self.careful)
    if not ok then M.tell(self.character,reason); self:forceStop(); return end
    if self.patient~=self.character then self.patientPosition=M.Net.position(self.patient) end
    M.Audio.play(self.character,"handling")
    self.plan=plan
    self.baseQuality=M.T.preparation(self.character,w)
    M.bindTreatmentAction(self,true)
    M.startTreatmentAnim(self)
    if self.careful then
        self.work=M.T.beginCareful(w,self.key)
        self.traits=M.T.traits(self.character,w,self.key)
        self.game=M.ProcedureGame:new(self)
        self.game:initialise(); self.game:addToUIManager()
    end
end
function A:checkpoint(score)
    if isClient() then return M.Net.checkpoint(self,score) end
    if self.finished or self.completionAttempted or not self:isValid() then return false end
    local state=M.state(self.patient)
    local w=M.find(state,self.id)
    local ok=M.T.commitWork(self.character,state,w,self.key,self.work,score,self.traits.preparation)
    if not ok then self:forceStop(); return false end
    -- Supplies are re-evaluated at checkpoints. Keep the next fragment's
    -- illustrated instrument in sync if the available tool has changed.
    self.plan=M.T.plan(self.character,self.key,self.work)
    M.Audio.play(self.character,"checkpoint")
    if #self.work.units==self.work.total then self.committed=true end
    return true
end
function A:mistake(amount)
    if isClient() then return M.Net.fault(self,amount) end
    if self.finished or self.committed then return end
    local w=M.find(M.state(self.patient),self.id)
    if w then M.T.fault(w,self.work,amount);M.Audio.play(self.character,"mistake") end
end
function A:update()
    if isClient() then return M.Net.actionTick(self) end
    if self.careful then
        local controls=UIManager.getSpeedControls()
        if controls:getCurrentGameSpeed()>1 then setGameSpeed(1) end
        if self.committed then
            -- The final stitch is already paid and physically complete. Let its
            -- local knot animation finish before removing the procedure window.
            if not (self.game and self.game:hasFinishAnimation()) then self:forceComplete() end
            return
        end
        self.action:setJobDelta(M.P.progress(self.work))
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
    self:cleanup()
    ISBaseTimedAction.stop(self)
end
function A:perform()
    self:cleanup()
    ISBaseTimedAction.perform(self)
end
function A:complete()
    if isClient() then return self.committed==true end
    -- perform() also marks presentation finished before B42 calls complete().
    -- Only an explicit stop cancels unpaid work; finished alone is not a veto.
    if self.cancelled then return self.committed==true end
    if self.completionAttempted then return self.committed==true end
    self.completionAttempted=true
    if self.careful then
        -- Checkpoints already committed physical work and materials. Never
        -- apply them again when B42 delivers complete()/perform() separately.
        self.committed=self.committed==true and self.work and #self.work.units==self.work.total
    else
        local state=M.state(self.patient)
        local w=M.find(state,self.id)
        self.committed=self:isValid() and w~=nil and self.plan~=nil
            and M.T.finish(self.character,state,w,self.key,self.baseQuality,self.plan)
    end
    if self.committed then M.Audio.play(self.character,"checkpoint") end
    self:cleanup()
    return self.committed==true
end
local function returnMedicalPack(player,pack,origin)
    local inventory=player:getInventory()
    -- Never chase a dropped backpack or force a pack into a now-full container.
    -- Cancellation clears this queued return normally, keeping emergency care interruptible.
    if pack:getContainer()~=inventory or not origin:isInCharacterInventory(player)
        or not origin:hasRoomFor(player,pack) then return end
    ISTimedActionQueue.add(ISInventoryTransferUtil.newInventoryTransferAction(player,pack,inventory,origin))
end
local function queuePreparedTreatment(player,id,key,patient)
    -- Resolve again when this reaches the front of the queue: earlier care may
    -- have spent supplies, healed the injury, or moved its original container.
    local w=M.find(M.state(patient),id)
    local ok,reason,plan=M.T.check(player,M.state(patient),w,key,false)
    if not ok then M.tell(player,reason);return end
    local pack=M.T.packForTreatment(player,key,w,plan)
    local inventory=player:getInventory();local origin=pack and pack:getContainer()
    local nested=origin and origin~=inventory
    if nested then
        ISTimedActionQueue.add(ISInventoryTransferUtil.newInventoryTransferAction(player,pack,origin,inventory))
    end
    ISTimedActionQueue.add(A:new(player,id,key,false,patient))
    if nested then
        -- Queue only the whole pack. Tools and partly used supplies stay inside;
        -- their normal per-item consumption/preparation remains authoritative.
        ISTimedActionQueue.queueActions(player,returnMedicalPack,pack,origin)
    end
end
-- Hold Pressure cannot finish on its own (3600 s), so any other action queued
-- behind it would wait forever. Vanilla actions (Rip Clothing, eating, ...) go
-- straight to ISTimedActionQueue.add, so the switch has to happen here and not
-- only in M.queue. Clear BEFORE adding so stop() cannot clear the new action.
-- stop() runs synchronously, so later adds from the same click (e.g. medical
-- pack transfers) find no active pressure and queue normally.
function M.releasePressureFor(action)
    if action.key=="direct" then return end
    local runtime=M.runtimeFor(action.character)
    local active=runtime.treatmentAction
    if active and active.key=="direct" and not active.finished then ISTimedActionQueue.clear(action.character) end
end
local queueAdd=ISTimedActionQueue.add
function ISTimedActionQueue.add(action)
    M.releasePressureFor(action)
    return queueAdd(action)
end
function M.queue(player,id,key,careful,patient)
    patient=patient or player
    -- Holding pressure is one ongoing action, never a repeatable queued buff.
    local active=M.runtimeFor(player).treatmentAction
    if key=="direct" and (M.runtimeFor(patient).pressure==id
        or (active and active.key=="direct" and not active.finished)) then return end
    local state=M.state(patient)
    local w=M.find(state,id)
    careful=careful or M.requiresMinigame(w,key)
    local ok,reason,plan=M.T.check(player,state,w,key,careful)
    if not ok then M.tell(player,reason); return end
    if (key=="remove" or key=="release") and M.bleedRate(w,false,state)<.02
        and M.clotCapacity(w)<M.unclottedBleed(w)*.95 then
        -- Explicit menu wording and this warning precede removing hemostasis.
        M.tell(player,getText("UI_SM_356"))
    end
    local pack=not careful and M.T.packForTreatment(player,key,w,plan)
    if pack and pack:getContainer()~=player:getInventory() then
        ISTimedActionQueue.queueActions(player,queuePreparedTreatment,id,key,patient)
    else
        ISTimedActionQueue.add(A:new(player,id,key,careful==true,patient))
    end
end
function M.treatmentKnown(state,w,key)
    if state.examined[w.id] then return true end
    if M.catalog[w.kind].internal then return key=="examine" end
    if key=="extract" or key=="drain" then return false end
    if key=="debride" then return w.kind=="necrosis" end
    return true
end
-- Presentation filters add no treatment effects. A completed examination is
-- not a repeat menu action, and diagnosed sources should not offer closure.
function M.menuAvailable(state,w,key)
    if not w or not M.treatmentKnown(state,w,key) then return false end
    if key=="examine" and state.examined[w.id]~=nil then return false end
    return M.T.eligible(state,w,key)
end
function M.hasMenuTreatments(player,w)
    local state=M.state(player)
    for _,key in ipairs(M.T.order) do if M.menuAvailable(state,w,key) then return true end end
    return false
end
local GROUP_TITLES={bandage="UI_SM_Bandage",clean="UI_SM_MenuClean",topical="UI_SM_MenuTopical",
    support="UI_SM_424",reduce="UI_SM_340",extract="UI_SM_351",drain="UI_SM_120",debride="UI_SM_347",
    control="UI_SM_093",explore="UI_SM_144",repair="UI_SM_360",close="UI_SM_081"}
local GROUP_ICONS={bandage="ordinary",clean="clean",topical="disinfect",support="support",reduce="reduce",
    extract="extract",drain="drain",debride="debride",control="control",explore="explore",repair="repair",close="close"}
local GROUPED={
    ordinary={"bandage","UI_SM_MenuOrdinary"},pressure={"bandage","UI_SM_320"},packing={"bandage","UI_SM_301"},
    tourniquet={"bandage","UI_SM_474"},release={"bandage","UI_SM_344"},remove={"bandage","UI_SM_348"},
    dress={"bandage","UI_SM_156"},
    wash={"clean","UI_SM_MenuWater"},washSoap={"clean","UI_SM_MenuWaterSoap"},clean={"clean","UI_SM_MenuIrrigate"},
    support={"support","UI_SM_424",true},reduce={"reduce","UI_SM_340",true},extract={"extract","UI_SM_351",true},
    drain={"drain","UI_SM_120",true},debride={"debride","UI_SM_347",true},control={"control","UI_SM_093",true},
    explore={"explore","UI_SM_144",true},repair={"repair","UI_SM_360",true},close={"close","UI_SM_081",true},
    disinfect={"topical","UI_SM_MenuAlcohol"},iodine={"topical","UI_SM_209"},
    plantain={"topical","UI_SM_311"},garlic={"topical","UI_SM_165"},comfrey={"topical","UI_SM_086"},
}
-- Preview the execution planner, including its complete-pack preference and
-- paid checkpoints. Never prepare, transfer or consume supplies while hovering.
function M.treatmentTooltip(player,w,key,careful,ok,reason)
    local lines={getText("UI_SM_Help_"..key)}
    if careful then lines[#lines+1]=getText("UI_SM_TipCareful") end
    local plan,missing=M.T.plan(player,key,M.T.activeWork(w,key))
    if plan then
        lines[#lines+1]="<RGB:0.65,0.82,0.9> "..getText(#plan==0 and "UI_SM_TipNoSupplies" or "UI_SM_TipSelected")
        local rows,order={},{}
        for _,v in ipairs(plan) do
            local item=v.item
            local unit="UI_SM_TipItems";local amount=1
            if not v.consume then unit="UI_SM_TipKept"
            elseif v.group=="washWater" then unit="UI_SM_TipLitres";amount=v.amount
            elseif (v.group=="fluid" or v.group=="antiseptic") and item:getFluidContainer() then unit="UI_SM_TipLitres";amount=.05
            elseif v.group=="thread" or v.group=="soap" or v.group=="iodine" or v.group=="assay" or v.group=="fluid" or v.group=="antiseptic" then unit="UI_SM_TipUses" end
            local name=item:getDisplayName();local id=name..":"..unit
            if not rows[id] then rows[id]={name=name,unit=unit,amount=0};order[#order+1]=id end
            rows[id].amount=rows[id].amount+amount
        end
        for _,id in ipairs(order) do
            local row=rows[id]
            lines[#lines+1]="<RGB:0.9,0.9,0.85> "..row.name.." - "..getText(row.unit,string.format("%g",row.amount))
        end
    else
        -- A failed plan does not identify a complete usable selection. Show
        -- requirements instead, without presenting partial stock as reserved.
        lines[#lines+1]="<RGB:0.65,0.82,0.9> "..getText("UI_SM_TipRequired")
        local def=M.T.defs[key];local work=M.T.activeWork(w,key)
        local paid=work and work.paid or {}
        if key=="wash" or key=="washSoap" then
            lines[#lines+1]=getText("UI_SM_TipWater")
            if key=="washSoap" then lines[#lines+1]=getText("UI_SM_TipSoap") end
        end
        for _,need in ipairs(def.materials or {}) do
            local count=math.max(0,need[2]-(paid[need[1]] or 0))
            if count>0 then lines[#lines+1]=M.materialName(need[1]).." x"..count end
        end
        for _,group in ipairs({def.tool or false,def.secondTool or false}) do
            if group then lines[#lines+1]=M.materialName(group).." - "..getText("UI_SM_TipKept",1) end
        end
        if def.suture then lines[#lines+1]=getText("UI_SM_TipSuture") end
    end
    if not ok then lines[#lines+1]="<RGB:1,0.65,0.55> "..(reason or missing) end
    return table.concat(lines," <LINE> ")
end
local function entry(context,player,w,key,careful,labelKey,patient,items)
    patient=patient or player
    if not careful and M.requiresMinigame(w,key) then return end
    local ok,reason=M.T.check(player,M.state(patient),w,key,careful,items)
    local label=careful and getText("UI_SM_Carefully_"..key) or (labelKey and getText(labelKey) or M.T.defs[key].label)
    local holding=key=="direct" and M.runtimeFor(patient).pressure==w.id
    if holding then label=getText("UI_SM_HoldingPressure") end
    local work=w.procedures and w.procedures[key]
    if work and #work.units>0 and #work.units<work.total then label=getText("UI_SM_ResumeTreatment")..": "..(careful and getText("UI_SM_Carefully_"..key) or M.treatmentLabels[key]) end
    if not ok and not holding then label=label.." - "..reason end
    local option=context:addOption(label,player,not holding and M.queue or nil,w.id,key,careful,patient)
    option.iconTexture=getTexture(M.P.actionIcons[key]);option.notAvailable=holding or not ok
    local tip=ISToolTip:new();tip:initialise();tip.name=M.T.defs[key].label;tip.maxLineWidth=360
    tip.description=M.treatmentTooltip(player,w,key,careful,ok,reason)
    option.toolTip=tip
end
function M.addTreatmentMenus(context,player,w,patient)
    patient=patient or player
    local state=M.state(patient);local groups={};local targets={}
    -- Snapshot only for this menu build; execution always replans from live inventory.
    local items=M.T.inventory(player:getInventory())
    -- Dressing type/condition lives in the Health list and its hover. A
    -- notAvailable info row here renders red like an error, so it is not added.
    for _,key in ipairs(M.T.order) do
        if M.menuAvailable(state,w,key) or (key=="direct" and M.runtimeFor(patient).pressure==w.id) then
            local grouped=GROUPED[key]
            if grouped and grouped[3] and not M.P.kind(w,key) then grouped=nil end
            local target=context
            if grouped then
                local name=grouped[1]
                if not groups[name] then
                    local option=context:addOption(getText(GROUP_TITLES[name]))
                    option.iconTexture=getTexture(M.P.actionIcons[GROUP_ICONS[name]])
                    groups[name]=ISContextMenu:getNew(context);context:addSubMenu(option,groups[name])
                end
                target=groups[name]
            end
            targets[key]=target
            entry(target,player,w,key,false,grouped and grouped[2],patient,items)
        end
    end
    -- All normal treatments come first; related Careful choices are appended
    -- last in their own treatment menu, never in a global mode submenu.
    for _,key in ipairs(M.T.order) do
        if targets[key] and M.P.kind(w,key) then entry(targets[key],player,w,key,true,nil,patient,items) end
    end
end
function M.addDressingOptions(context,player,w,patient)
    patient=patient or player
    local state=M.state(patient);local careful={}
    local items=M.T.inventory(player:getInventory())
    for _,key in ipairs(M.T.order) do
        local grouped=GROUPED[key]
        if grouped and grouped[1]=="bandage" and M.menuAvailable(state,w,key) then
            entry(context,player,w,key,false,grouped[2],patient,items)
            if M.P.kind(w,key) then careful[#careful+1]=key end
        end
    end
    for _,key in ipairs(careful) do entry(context,player,w,key,true,nil,patient,items) end
end
return M
