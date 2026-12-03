require "TimedActions/ISBaseTimedAction"
require "TimedActions/ISTimedActionQueue"
require "TimedActions/ISInventoryTransferUtil"
require "TimedActions/ISQueueActionsAction"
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
function A:new(player,id,key,careful,patient,material)
    local o=ISBaseTimedAction.new(self,player)
    o.patient=patient or player
    local w=M.find(M.state(o.patient),id)
    o.material=material
    o.id=id; o.key=key; o.careful=careful and w and M.P.kind(w,key)~=nil
    o.stopOnWalk=not M.canWalkTreatment(player,o.patient,w,key,o.careful)
    o.stopOnRun=true; o.stopOnAim=true
    -- LuaTimedActionNew advances at GameTime multiplier per update (48 units/s
    -- at 1x). This is unrelated to the sandbox's game-minutes-per-day setting.
    -- Native -1 is an indefinite action, completed only by finished work.
    o.maxTime=(key=="direct" or isClient() or o.careful) and -1 or M.T.duration(player,key,false,w,M.T.plan(player,key,M.T.activeWork(w,key),nil,nil,material,w))*48
    return o
end
function A:patientAvailable()
    if self.character:isDead() or self.patient:isDead() then return false end
    if self.patient==self.character then return true end
    return M.Net.inReach(self.character,self.patient)
        and (not self.patientPosition or M.Net.still(self.patient,self.patientPosition))
end
local function waitingForTreatment(player,action)
    local pending=M.runtimeFor(player).pendingTreatmentCompletion
    return pending~=nil and pending~=action and not pending.completionAttempted and not pending.cancelled
end
function A:waitToStart()
    -- B42 may advance the native queue in perform() before delivering the
    -- preceding treatment's complete(). Do not reserve its still-unspent
    -- supplies or inspect stale fracture state during that handoff.
    return waitingForTreatment(self.character,self)
end
function A:isValid()
    if self.finished or self.cancelled then return false end
    if self.key=="direct" and self.smPressureBound and M.runtimeFor(self.character).treatmentAction~=self then return false end
    if not M.enabled or not self:patientAvailable() then return false end
    if isClient() then return not self.netFailed end
    if self.careful and self.committed then return true end
    local state=M.state(self.patient)
    return M.T.check(self.character,state,M.find(state,self.id),self.key,self.careful,nil,nil,self.material)
end
-- Each treatment plays a looped, slowed clip from media/AnimSets/player/
-- actions/SM*.xml: vanilla's one-shot clips end long before our timers.
-- Hold Pressure ("SMPress") picks its clip by body part: an upper-body-only
-- node so the player can keep walking, or kneeling (SMTreat) for lower legs
-- and feet. Every treatment key must be listed here; startTreatmentAnim errors
-- on an unmapped key rather than guess. SMTreat also needs BandageType.
M.treatmentAnim={
    adhesive="SMTreat",ordinary="SMTreat",pressure="SMTreat",packing="SMTreat",tourniquet="SMTreat",remove="SMTreat",release="SMTreat",
    close="SMSew",repair="SMSew",rework="SMSew",
    extract="SMHandwork",debride="SMHandwork",explore="SMHandwork",control="SMHandwork",drain="SMHandwork",reduce="SMHandwork",warm="SMHandwork",
    wash="SMApply",washSoap="SMApply",disinfect="SMApply",iodine="SMApply",clean="SMApply",
    elastic="SMTie",sling="SMTie",stabilize="SMTie",support="SMTie",unsupport="SMTie",cast="SMTie",uncast="SMTie",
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
    if name=="SMTreat" and not action.stopOnWalk then name="SMWalkTreat" end
    if name=="SMPress" then name=M.pressureKneels(bodyPart) and "SMTreat" or M.pressureAnim(bodyPart) end
    action:setActionAnim(name)
    action:setOverrideHandModels(nil,nil)
    if name=="SMTreat" or name=="SMWalkTreat" then action:setAnimVariable("BandageType",ISHealthPanel.getBandageType(bodyPart)) end
    action.character:reportEvent("EventBandage")
end
function A:start()
    if not self:patientAvailable() then self:forceStop();return end
    if isClient() then
        return M.Net.startAction(self,false)
    end
    local state=M.state(self.patient)
    local w=M.find(state,self.id)
    local ok,reason,plan=M.T.check(self.character,state,w,self.key,self.careful,nil,nil,self.material)
    if not ok then M.tell(self.character,reason); self:forceStop(); return end
    if self.patient~=self.character then self.patientPosition=M.Net.position(self.patient) end
    M.Audio.play(self.character,"handling")
    self.plan=plan
    self.baseQuality=M.T.preparation(self.character,w)
    M.bindTreatmentAction(self,true)
    M.startTreatmentAnim(self)
    if self.careful then
        self.work=M.T.beginCareful(w,self.key)
        self.traits=M.T.traits(self.character,w,self.key,plan)
        self.game=M.ProcedureGame:new(self)
        self.game:initialise(); self.game:addToUIManager()
    end
end
function A:checkpoint(score)
    if isClient() then return M.Net.checkpoint(self,score) end
    if self.finished or self.completionAttempted or not self:isValid() then return false end
    local state=M.state(self.patient)
    local w=M.find(state,self.id)
    local ok=M.T.commitWork(self.character,state,w,self.key,self.work,score,self.traits.preparation,self.material)
    if not ok then self:forceStop(); return false end
    -- Supplies are re-evaluated at checkpoints. Keep the next fragment's
    -- illustrated instrument in sync if the available tool has changed.
    self.plan=M.T.plan(self.character,self.key,self.work,nil,nil,self.material,M.find(M.state(self.patient),self.id))
    M.Audio.play(self.character,"checkpoint")
    if #self.work.units==self.work.total then
        if self.key=="repair" and self.work.kind=="control" then
            self.work=M.T.beginCareful(w,"repair")
            self.plan=M.T.plan(self.character,self.key,self.work,nil,nil,self.material,w)
        else self.committed=true end
    end
    return true
end
function A:mistake(amount)
    if isClient() then return M.Net.fault(self,amount) end
    if self.finished or self.committed then return end
    local w=M.find(M.state(self.patient),self.id)
    if w then M.T.fault(w,self.work,amount);M.Audio.play(self.character,"mistake") end
end
function A:update()
    if self.finished or self.cancelled then return end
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
    if self.finished then return end
    if isClient() then M.Net.stopAction(self) else M.releaseTreatmentAction(self) end
    self.finished=true
    if self.game then self.game:removeFromUIManager() end
end
function A:stop()
    if self.finished then return end
    -- Doors temporarily interrupt with a native retrigger reference. Never
    -- replay this retired Lua action; remember the target for a fresh hold.
    local returning=self.key=="direct" and self.action
        and self.character:getTimedActionToRetrigger()==self.action
    if returning then self.character:setTimedActionToRetrigger(nil) end
    self.cancelled=true
    self:cleanup()
    ISBaseTimedAction.stop(self)
    if returning then M.runtimeFor(self.character).pressureReturn={id=self.id,patient=self.patient or self.character} end
end
function A:perform()
    if self.cancelled or self.performed or (self.key=="direct" and self.finished) then return end
    self.performed=true
    if not isClient() and self.key~="direct" and not self.completionAttempted then
        M.runtimeFor(self.character).pendingTreatmentCompletion=self
    end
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
    local runtime=M.runtimeFor(self.character)
    if runtime.pendingTreatmentCompletion==self then runtime.pendingTreatmentCompletion=nil end
    if self.careful then
        -- Checkpoints already committed physical work and materials. Never
        -- apply them again when B42 delivers complete()/perform() separately.
        self.committed=self.committed==true and self.work and #self.work.units==self.work.total
    else
        local state=M.state(self.patient)
        local w=M.find(state,self.id)
        self.committed=M.enabled and self:patientAvailable() and w~=nil and self.plan~=nil
            and M.T.check(self.character,state,w,self.key,false,nil,nil,self.material)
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
local function queuePreparedTreatment(player,id,key,patient,material)
    -- Resolve again when this reaches the front of the queue: earlier care may
    -- have spent supplies, healed the injury, or moved its original container.
    local w=M.find(M.state(patient),id)
    local ok,reason,plan=M.T.check(player,M.state(patient),w,key,false,nil,nil,material)
    if not ok then M.tell(player,reason);return end
    local pack=M.T.packForTreatment(player,key,w,plan)
    local inventory=player:getInventory();local origin=pack and pack:getContainer()
    local nested=origin and origin~=inventory
    if nested then
        ISTimedActionQueue.add(ISInventoryTransferUtil.newInventoryTransferAction(player,pack,origin,inventory))
    end
    ISTimedActionQueue.add(A:new(player,id,key,false,patient,material))
    if nested then
        -- Queue only the whole pack. Tools and partly used supplies stay inside;
        -- their normal per-item consumption/preparation remains authoritative.
        ISTimedActionQueue.queueActions(player,returnMedicalPack,pack,origin)
    end
end
-- Pressure occupies the timed-action queue. Switch before enqueueing another
-- real action, but never release it for a rejected/no-op inventory request.
local function acceptedAction(action)
    if action.ignoreAction then return false end
    local player=action.character
    if instanceof(player,"IsoGameCharacter") and player:isAsleep() then return false end
    if instanceof(player,"IsoPlayer") and player:isLocalPlayer() and player:isDraggingCorpse()
        and not action.allowedWhileDraggingCorpses then return false end
    if action.isValidStart and not action:isValidStart() then return false end
    if action.smTreatmentOwned and not action:isValid() then return false end
    if action.Type=="ISInventoryTransferAction" then
        local item,src,dest=action.item,action.srcContainer,action.destContainer
        if not item or not src or not dest or src==dest or not src:contains(item) or dest:contains(item) then return false end
        if item:isFavorite() and not dest:isInCharacterInventory(player) then return false end
        if not src:isRemoveItemAllowed(item) or not dest:isItemAllowed(item)
            or dest:isInside(item) or not dest:hasRoomFor(player,item) then return false end
        if not action:isValid() then return false end
    end
    return true
end
function M.pressureState(player,id,patient)
    patient=patient or player
    local runtime=M.runtimeFor(player)
    local active=runtime.treatmentAction
    if active and active.key=="direct" and not active.finished and active.id==id
        and (active.patient or player)==patient then return "holding" end
    local pending=runtime.pressureReturn
    if pending and pending.id==id and pending.patient==patient then return "pending" end
end
function M.cancelPressureReturn(player)
    if player and player.getPlayerNum then M.runtimeFor(player).pressureReturn=nil end
end
-- Explicit cancellation must also cancel a scheduled return. Normal queue
-- completion only calls clearQueue(), so it does not erase the return intent.
local queueClear=ISTimedActionQueue.clear
function ISTimedActionQueue.clear(player)
    M.cancelPressureReturn(player)
    return queueClear(player)
end
local queueReset=ISTimedActionQueue.resetQueue
function ISTimedActionQueue:resetQueue()
    M.cancelPressureReturn(self.character)
    return queueReset(self)
end
-- The native stack can outlive Lua ownership/queue entries. Inspect both so a
-- retired hold cannot leave an animation/progress bar blocking the next action.
local function pressureActions(player)
    local result,seen={},{}
    local function add(action)
        if action and action.character==player and action.key=="direct" and not seen[action] then
            seen[action]=true;result[#result+1]=action
        end
    end
    add(M.runtimeFor(player).treatmentAction)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    for _,action in ipairs(queue.queue) do if action.Type=="SMTreatmentAction" then add(action) end end
    local native=player:getCharacterActions()
    for i=0,native:size()-1 do
        local action=native:get(i)
        if instanceof(action,"LuaTimedActionNew") then
            local table=action:getTable()
            if table and table.Type=="SMTreatmentAction" then add(table) end
        end
    end
    return result,queue,native
end
local function retirePressure(player,actions,queue,native)
    if #actions==0 then return false end
    local current=queue.current
    for _,action in ipairs(actions) do
        action.cancelled=true;action:cleanup()
        local engine=action.action
        if engine and player:getTimedActionToRetrigger()==engine then player:setTimedActionToRetrigger(nil) end
        if engine and native:contains(engine) then
            -- stop() clears the native animation/progress immediately. Its Lua
            -- stop callback sees finished=true and cannot wipe a newer queue.
            if engine:isStarted() then engine:stop() else engine:forceStop() end
            native:remove(engine)
        end
        queue:removeFromQueue(action)
        if queue.current==action then queue.current=nil end
    end
    -- Preserve pending clothing/drinking/transfer actions and start them once.
    if (current and current.key=="direct") or (not queue.current and native:isEmpty()) then
        queue.current=queue.queue[1]
        if queue.current and not queue.current:isStarted() then queue.current:begin() end
    end
    return true
end
function M.stopPressure(player)
    M.runtimeFor(player).pressureReturn=nil
    return retirePressure(player,pressureActions(player))
end
function M.reconcilePressure(player)
    local actions,queue,native=pressureActions(player);local stale={}
    for _,action in ipairs(actions) do
        if action.finished or action.cancelled
            or (action.smPressureBound and M.runtimeFor(player).treatmentAction~=action)
            or (action.smPressureBound and queue:indexOf(action)==-1 and not native:contains(action.action)) then
            stale[#stale+1]=action
        end
    end
    retirePressure(player,stale,queue,native)
end
function M.releasePressureFor(action)
    if not M.enabled or action.key=="direct" or not action.character or not action.character.getPlayerNum then return false end
    if not acceptedAction(action) then return false end
    local runtime=M.runtimeFor(action.character)
    local active=runtime.treatmentAction
    local returning=active and active.key=="direct" and not active.finished
        and {id=active.id,patient=active.patient or action.character}
    local released=retirePressure(action.character,pressureActions(action.character))
    if released and returning then runtime.pressureReturn=returning end
    return released
end
local queueAdd=ISTimedActionQueue.add
function ISTimedActionQueue.add(action)
    M.releasePressureFor(action)
    return queueAdd(action)
end
-- Some inventory/mod actions enqueue directly or insert after an existing
-- action. Those routes must follow the same handoff rule as ordinary add().
local queueAddTo=ISTimedActionQueue.addToQueue
function ISTimedActionQueue:addToQueue(action)
    M.releasePressureFor(action)
    return queueAddTo(self,action)
end
local queueAddAfter=ISTimedActionQueue.addAfter
function ISTimedActionQueue.addAfter(previous,action)
    -- Insert first so selective retirement preserves native ordering and every
    -- pending reservation; never clear and replay a batch to remove one hold.
    local queue,added=queueAddAfter(previous,action)
    if queue then M.releasePressureFor(action) end
    return queue,added
end
function M.togglePressure(player,id,patient)
    patient=patient or player
    local runtime=M.runtimeFor(player)
    local state=M.pressureState(player,id,patient)
    if state=="holding" then return M.stopPressure(player) end
    if state=="pending" then M.stopPressure(player);return true end
    local wound=M.find(M.state(patient),id)
    local ok,reason=M.T.check(player,M.state(patient),wound,"direct",false)
    if not ok then M.tell(player,reason);return false end
    -- A deliberate new target replaces the previous target, never stacks it.
    M.stopPressure(player)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    if #queue.queue>0 or not player:getCharacterActions():isEmpty() then
        runtime.pressureReturn={id=id,patient=patient}
    else ISTimedActionQueue.add(A:new(player,id,"direct",false,patient)) end
    return true
end
function M.resumePressure(player)
    if not player:isLocalPlayer() then return end
    M.reconcilePressure(player)
    local runtime=M.runtimeFor(player);local pending=runtime.pressureReturn
    if not pending then return end
    if not M.enabled or player:isDead() or player:isAsleep() or player:isRunning()
        or player:isSprinting() or player:isAiming() or player:isAttacking() or player:isDriving() then
        runtime.pressureReturn=nil;return
    end
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    if #queue.queue>0 or not player:getCharacterActions():isEmpty() then pending.idle=nil;return end
    -- B42 may call perform() before complete(). Wait for an idle update boundary
    -- so the final treatment/transfer commits before deciding whether to resume.
    if not pending.idle then pending.idle=true;return end
    local patient=pending.patient
    if patient:isDead() or (patient~=player and not M.Net.inReach(player,patient)) then runtime.pressureReturn=nil;return end
    if isClient() and not M.Net.hasState(patient) then return end
    local receiving=M.runtimeFor(patient).action
    if receiving and not receiving.finished and receiving.character~=player then runtime.pressureReturn=nil;return end
    local wound=M.find(M.state(patient),pending.id)
    local moving=player:isPlayerMoving() or patient:isPlayerMoving()
    if not wound or (moving and not M.canWalkTreatment(player,patient,wound,"direct",false)) then runtime.pressureReturn=nil;return end
    runtime.pressureReturn=nil
    if M.T.check(player,M.state(patient),wound,"direct",false) then M.togglePressure(player,pending.id,patient) end
end
local function queuedTreatment(player,id,key,patient)
    local queue=ISTimedActionQueue.getTimedActionQueue(player)
    local actions=queue and queue.queue or {}
    for _,action in ipairs(actions) do
        local request=action.smTreatmentRequest
        if request and request.active and request.id==id and request.key==key and request.patient==patient then return true end
        if action.Type=="SMTreatmentAction" and not action.cancelled and not action.finished
            and action.id==id and action.key==key and (action.patient or player)==patient then return true end
    end
    local active=M.runtimeFor(player).treatmentAction
    return active and not active.cancelled and not active.finished and active.id==id and active.key==key
        and (active.patient or player)==patient
end
function M.queue(player,id,key,careful,patient,material)
    patient=patient or player
    if key=="direct" then return M.togglePressure(player,id,patient) end
    local state=M.state(patient)
    local w=M.find(state,id)
    careful=careful or M.requiresMinigame(w,key)
    if queuedTreatment(player,id,key,patient) then M.tell(player,getText("UI_SM_TreatmentAlreadyQueued"));return false end
    local ok,reason,plan,steps=M.T.preview(player,state,w,key,careful,nil,material)
    if not ok then M.tell(player,reason); return end
    if #steps>0 then
        local step=steps[1]
        local removal=A:new(player,step.id,step.key,false,patient)
        local request={id=id,key=key,patient=patient,active=true}
        local nextAction=ISQueueActionsAction:new(player,function(actor)
            request.active=false
            if removal.committed then M.queue(actor,id,key,careful,patient,material) end
        end)
        nextAction.smTreatmentRequest=request
        -- perform() can advance the queue before complete() commits removal.
        -- The continuation waits for that acknowledgement, then replans from
        -- live state (including regional casts, lost tools and new wounds).
        nextAction.waitToStart=function()
            return not removal.committed and not removal.completionAttempted and not removal.cancelled and not removal.netFailed
        end
        nextAction.stopOnWalk=not M.canWalkTreatment(player,patient,w,key,careful)
        nextAction.stopOnRun=true;nextAction.stopOnAim=true
        ISTimedActionQueue.add(removal)
        ISTimedActionQueue.add(nextAction)
        return
    end
    if (key=="remove" or key=="release") and M.bleedRate(w,false,state)<.02
        and M.clotCapacity(w)<M.unclottedBleed(w)*.95 then
        -- Explicit menu wording and this warning precede removing hemostasis.
        M.tell(player,getText("UI_SM_356"))
    end
    local pack=not careful and M.T.packForTreatment(player,key,w,plan)
    if pack and pack:getContainer()~=player:getInventory() then
        local request={id=id,key=key,patient=patient,active=true}
        local function prepare(actor,...)
            request.active=false
            queuePreparedTreatment(actor,...)
        end
        ISTimedActionQueue.queueActions(player,prepare,id,key,patient,material)
        local queue=ISTimedActionQueue.getTimedActionQueue(player)
        for _,action in ipairs(queue and queue.queue or {}) do
            if action.addActionsFunction==prepare then
                action.smTreatmentRequest=request
                action.waitToStart=function(self) return waitingForTreatment(player,self) end
                break
            end
        end
    else
        ISTimedActionQueue.add(A:new(player,id,key,careful==true,patient,material))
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
    return M.T.eligible(state,w,key,true)
end
function M.hasMenuTreatments(player,w)
    local state=M.state(player)
    for _,key in ipairs(M.T.order) do if M.menuAvailable(state,w,key) then return true end end
    return false
end
local GROUP_TITLES={bandage="UI_SM_124",clean="UI_SM_MenuClean",topical="UI_SM_MenuPoultice",wash="UI_SM_MenuWash",disinfect="UI_SM_112",
    support="UI_SM_424",reduce="UI_SM_340",extract="UI_SM_351",drain="UI_SM_120",debride="UI_SM_347",
    control="UI_SM_093",explore="UI_SM_144",repair="UI_SM_360",close="UI_SM_081"}
local GROUP_ICONS={bandage="ordinary",clean="clean",topical="plantain",wash="wash",disinfect="disinfect",support="support",reduce="reduce",
    extract="extract",drain="drain",debride="debride",control="control",explore="explore",repair="repair",close="close"}
local GROUPED={
    adhesive={"bandage",false},ordinary={"bandage","UI_SM_MenuOrdinary"},pressure={"bandage","UI_SM_320"},packing={"bandage","UI_SM_301"},
    tourniquet={"bandage","UI_SM_474"},release={"bandage","UI_SM_344"},remove={"bandage","UI_SM_348"},
    wash={"clean","UI_SM_MenuWater",false,"wash"},washSoap={"clean","UI_SM_MenuWaterSoap",false,"wash"},clean={"clean","UI_SM_MenuIrrigate"},
    support={"support","UI_SM_424",true},reduce={"reduce","UI_SM_340",true},extract={"extract","UI_SM_351",true},
    drain={"drain","UI_SM_120",true},debride={"debride","UI_SM_347",true},control={"control","UI_SM_093",true},
    explore={"explore","UI_SM_144",true},repair={"repair","UI_SM_360",true},close={"close","UI_SM_081",true},
    disinfect={"clean","UI_SM_MenuAlcohol",false,"disinfect"},iodine={"clean","UI_SM_209",false,"disinfect"},
    plantain={"topical","UI_SM_311"},garlic={"topical","UI_SM_165"},comfrey={"topical","UI_SM_086"},
}
-- Preview the execution planner, including its complete-pack preference and
-- paid checkpoints. Never prepare, transfer or consume supplies while hovering.
function M.treatmentTooltip(player,w,key,careful,ok,reason,patient,material)
    patient=patient or player
    local lines={getText(key=="clean" and w.kind=="burn" and "UI_SM_Help_cleanBurn" or "UI_SM_Help_"..key)}
    if (key=="clean" or key=="wash" or key=="washSoap") and M.Care.needsCleaning(w) then
        lines[#lines+1]=getText((w.cavityOpen and not w.cavityClean) and "UI_SM_DirtyCavity" or "UI_SM_DirtyWound")
    end
    if careful then lines[#lines+1]=getText("UI_SM_TipCareful") end
    local _,missing,plan,steps=M.T.preview(player,M.state(patient),w,key,careful,nil,material)
    if #steps>0 then
        local labels={};local cast=false
        for _,step in ipairs(steps) do labels[#labels+1]=M.T.defs[step.key].label;cast=cast or step.key=="uncast" end
        lines[#lines+1]=getText("UI_SM_TipAccessFirst",table.concat(labels,", "))
        if cast then lines[#lines+1]=getText("UI_SM_TipCastSpent") end
    end
    if plan then
        local combined={};local kept={}
        for _,step in ipairs(steps) do
            for _,entry in ipairs(step.plan or {}) do
                if entry.consume or not kept[entry.item] then combined[#combined+1]=entry;if not entry.consume then kept[entry.item]=true end end
            end
        end
        for _,entry in ipairs(plan) do
            if entry.consume or not kept[entry.item] then combined[#combined+1]=entry;if not entry.consume then kept[entry.item]=true end end
        end
        plan=combined
        lines[#lines+1]="<RGB:0.65,0.82,0.9> "..getText(#plan==0 and "UI_SM_TipNoSupplies" or "UI_SM_TipSelected")
        local rows,order={},{}
        for _,v in ipairs(plan) do
            local item=v.item
            local unit="UI_SM_TipItems";local amount=1
            if v.group=="tourniquetWindlass" then unit="UI_SM_TipWindlass"
            elseif not v.consume then unit="UI_SM_TipKept"
            elseif v.group=="washWater" then unit="UI_SM_TipLitres";amount=v.amount
            elseif (v.group=="fluid" or v.group=="antiseptic") and item:getFluidContainer() then unit="UI_SM_TipLitres";amount=v.fluidAmount or .05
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
            local count=math.max(0,(key=="stabilize" and M.T.stabilizationCount(w) or need[2])-(paid[need[1]] or 0))
            if key=="tourniquet" and M.T.improvisedTourniquet(material) then count=M.T.tourniquetCount(material) end
            if count>0 then lines[#lines+1]=((need[1]=="dressing" and material) and getItemName(material) or M.materialName(need[1])).." x"..count end
        end
        if key=="tourniquet" then lines[#lines+1]=getText("UI_SM_TourniquetNeedWindlass") end
        if key=="clean" then lines[#lines+1]=getText("UI_SM_TipIrrigationAlternative") end
        if key=="support" and not (work and work.supportType and work.supportType~="Base.Splint") then
            lines[#lines+1]=getText("UI_SM_SplintAlternative",getItemName("Base.Splint"))
        end
        for _,group in ipairs({def.tool or false,def.secondTool or false}) do
            if group then lines[#lines+1]=M.materialName(group).." - "..getText("UI_SM_TipKept",1) end
        end
        if def.suture then lines[#lines+1]=getText("UI_SM_TipSuture") end
    end
    if not ok then lines[#lines+1]="<RGB:1,0.65,0.55> "..(reason or missing) end
    return table.concat(lines," <LINE> ")
end
local function entry(context,player,w,key,careful,labelKey,patient,items,material,labelOverride)
    patient=patient or player
    if not careful and M.requiresMinigame(w,key) then return end
    local ok,reason,plan=M.T.preview(player,M.state(patient),w,key,careful,items,material)
    local label=careful and getText("UI_SM_Carefully_"..key) or (labelKey and getText(labelKey) or M.T.defs[key].label)
    if key=="clean" and w.kind=="burn" then label=getText(careful and "UI_SM_Carefully_cleanBurn" or "UI_SM_CleanBurn") end
    if labelOverride then label=labelOverride end
    local pressure=key=="direct" and M.pressureState(player,w.id,patient)
    if pressure then label=getText(pressure=="holding" and "UI_SM_ReleasePressure" or "UI_SM_CancelPressureReturn") end
    local work=w.procedures and w.procedures[key]
    if work and #work.units>0 and #work.units<work.total then label=getText("UI_SM_ResumeTreatment")..": "..(labelOverride or (careful and getText("UI_SM_Carefully_"..key) or M.treatmentLabels[key])) end
    local option=context:addOption(label,player,M.queue,w.id,key,careful,patient,material)
    local itemType=material or (key=="adhesive" and M.T.items.adhesive[1])
    if key=="disinfect" then
        for _,supply in ipairs(plan or {}) do if supply.group=="antiseptic" then itemType=supply.item:getFullType();break end end
    end
    if itemType then
        for _,item in ipairs(items or M.T.inventory(player:getInventory())) do
            if item:getFullType()==itemType then option.iconTexture=item:getTex();break end
        end
    end
    option.iconTexture=option.iconTexture or getTexture(M.P.actionIcons[key])
    option.notAvailable=not pressure and not ok
    local tip=ISToolTip:new();tip:initialise();tip.name=pressure and label or (key=="clean" and w.kind=="burn" and getText("UI_SM_CleanBurn") or M.T.defs[key].label);tip.maxLineWidth=360
    tip.description=pressure and getText(pressure=="holding" and "UI_SM_Help_releasePressure" or "UI_SM_Help_cancelPressure") or M.treatmentTooltip(player,w,key,careful,ok,reason,patient,material)
    option.toolTip=tip
end
-- These methods differ in compression/depth. Their children choose the
-- actual material; adhesive strips are a low-strength Bandage option.
local materialMethods={ordinary=true,pressure=true,packing=true,tourniquet=true}
local function materialMenu(context,player,w,key,patient,items)
    local labelKey=GROUPED[key][2]
    local option=context:addOption(getText(labelKey))
    option.iconTexture=getTexture(M.P.actionIcons[key])
    local menu=ISContextMenu:getNew(context);context:addSubMenu(option,menu)
    if key=="ordinary" and M.menuAvailable(M.state(patient),w,"adhesive") then
        entry(menu,player,w,"adhesive",false,nil,patient,items,nil,nil)
    end
    local choices={}
    for _,id in ipairs(M.T.items.dressing) do
        for _,item in ipairs(items) do
            if item:getFullType()==id and (key~="tourniquet" or M.T.validDressingMaterial(key,id)) then choices[#choices+1]=id;break end
        end
    end
    if key=="tourniquet" then
        for _,id in ipairs(M.T.tourniquetMaterials) do
            for _,item in ipairs(items) do
                if item:getFullType()==id then choices[#choices+1]=id;break end
            end
        end
    end
    -- Keep unavailable care discoverable, with its usual requirements tooltip.
    if #choices==0 then entry(menu,player,w,key,false,labelKey,patient,items,nil,nil) end
    local work=M.T.activeWork(w,key)
    local count=math.max(0,M.T.defs[key].materials[1][2]-(work and work.paid.dressing or 0))
    for _,id in ipairs(choices) do
        local selectedCount=count
        if key=="tourniquet" and M.T.improvisedTourniquet(id) then selectedCount=M.T.tourniquetCount(id) end
        entry(menu,player,w,key,false,nil,patient,items,id,getItemName(id).." x"..selectedCount)
    end
    local automatic=M.T.plan(player,key,M.T.activeWork(w,key),nil,items)
    local first,mixed
    for _,supply in ipairs(automatic or {}) do
        if supply.group=="dressing" then
            local id=supply.item:getFullType()
            if first and first~=id then mixed=true end
            first=first or id
        end
    end
    if mixed then entry(menu,player,w,key,false,"UI_SM_MixedDressings",patient,items,nil,nil) end
    if M.P.kind(w,key) then
        local careful=menu:addOption(getText("UI_SM_Carefully_"..key))
        careful.iconTexture=getTexture(M.P.actionIcons[key])
        local sub=ISContextMenu:getNew(menu);menu:addSubMenu(careful,sub)
        if #choices==0 then entry(sub,player,w,key,true,nil,patient,items,nil,nil) end
        if mixed then entry(sub,player,w,key,true,nil,patient,items,nil,getText("UI_SM_MixedDressings")) end
        for _,id in ipairs(choices) do entry(sub,player,w,key,true,nil,patient,items,id,getItemName(id).." x"..count) end
    end
end
function M.addTreatmentMenus(context,player,w,patient,onlyGroup)
    patient=patient or player
    local state=M.state(patient);local groups={};local targets={}
    -- Snapshot only for this menu build; execution always replans from live inventory.
    local items=M.T.inventory(player:getInventory())
    -- Dressing type/condition lives in the Health list and its hover. A
    -- notAvailable info row here renders red like an error, so it is not added.
    for _,key in ipairs(M.T.order) do
        if key~="adhesive" and (not onlyGroup or (GROUPED[key] and (GROUPED[key][1]==onlyGroup or (onlyGroup=="disinfect" and GROUPED[key][4]=="disinfect"))))
            and (M.menuAvailable(state,w,key) or (key=="direct" and M.pressureState(player,w.id,patient))) then
            local grouped=GROUPED[key]
            if grouped and grouped[3] and not M.P.kind(w,key) then grouped=nil end
            local target=context
            if grouped then
                local name=grouped[1]
                if not groups[name] then
                    if onlyGroup==name or onlyGroup=="disinfect" then groups[name]=context
                    else
                        local option=context:addOption(getText(GROUP_TITLES[name]))
                        option.iconTexture=getTexture(M.P.actionIcons[GROUP_ICONS[name]])
                        groups[name]=ISContextMenu:getNew(context);context:addSubMenu(option,groups[name])
                    end
                end
                target=groups[name]
                if grouped[4] and onlyGroup~=grouped[4] then
                    local child=grouped[4];local groupKey=name..":"..child
                    if not groups[groupKey] then
                        local option=target:addOption(getText(GROUP_TITLES[child]))
                        option.iconTexture=getTexture(M.P.actionIcons[GROUP_ICONS[child]])
                        groups[groupKey]=ISContextMenu:getNew(target);target:addSubMenu(option,groups[groupKey])
                    end
                    target=groups[groupKey]
                end
            end
            if materialMethods[key] then materialMenu(target,player,w,key,patient,items)
            else
                targets[key]=target
                entry(target,player,w,key,false,grouped and grouped[2],patient,items,nil,nil)
            end
        end
    end
    -- All normal treatments come first; related Careful choices are appended
    -- last in their own treatment menu, never in a global mode submenu.
    for _,key in ipairs(M.T.order) do
        if targets[key] and M.P.kind(w,key) then entry(targets[key],player,w,key,true,nil,patient,items,nil,nil) end
    end
end
function M.addDressingOptions(context,player,w,patient)
    patient=patient or player
    local state=M.state(patient);local careful={}
    local items=M.T.inventory(player:getInventory())
    for _,key in ipairs(M.T.order) do
        local grouped=GROUPED[key]
        if key~="adhesive" and grouped and grouped[1]=="bandage" and M.menuAvailable(state,w,key) then
            if materialMethods[key] then materialMenu(context,player,w,key,patient,items)
            else
                entry(context,player,w,key,false,grouped[2],patient,items,nil,nil)
                if M.P.kind(w,key) then careful[#careful+1]=key end
            end
        end
    end
    for _,key in ipairs(careful) do entry(context,player,w,key,true,nil,patient,items,nil,nil) end
end
return M
