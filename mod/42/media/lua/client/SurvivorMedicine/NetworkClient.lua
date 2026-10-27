local M=require "SurvivorMedicine/Network"
local N=M.Net
N.clients={};N.mirrors={};N.pending={};N.counter=0
function N.hasState(player)
    local mirror=N.mirrors[player:getOnlineID()]
    if not mirror then return false end
    if player:isLocalPlayer() then
        local rec=N.clients[player:getPlayerNum()]
        return rec~=nil and rec.player==player and rec.epoch~=nil and mirror.epoch==rec.epoch
    end
    return getTimestampMs()-mirror.received<4000
end
function N.reset(player)
    N.clients[player:getPlayerNum()]=nil;N.mirrors[player:getOnlineID()]=nil
    for id,entry in pairs(N.pending) do if entry.player:getPlayerNum()==player:getPlayerNum() then N.pending[id]=nil end end
    for _,entry in ipairs(player:getModData().SM_NativeOutbox or {}) do entry.sending=nil end
end
local function record(player)
    local key=player:getPlayerNum();N.clients[key]=N.clients[key] or {player=player}
    return N.clients[key]
end
function N.request(player,command,args,callback)
    local rec=record(player)
    if command=="hello" and rec.hello and N.pending[rec.hello] then return rec.hello end
    if command~="hello" and not rec.epoch then
        -- Actions already entered their waiting state. Reject through the same
        -- callback as other failures rather than leaving an unsent action stuck.
        if callback then callback({ok=false,reason="unavailable"}) end
        return
    end
    N.counter=N.counter+1;local rid=tostring(player:getOnlineID())..":"..N.counter
    args=args or {};args.rid=rid;args.epoch=rec.epoch
    N.pending[rid]={player=player,command=command,args=args,callback=callback,last=getTimestampMs(),attempts=1}
    if command=="hello" then rec.hello=rid;rec.lastHello=getTimestampMs() end
    sendClientCommand(player,N.module,command,args)
    return rid
end
local function fail(action,reason)
    if reason and reason~="interrupted" then
        local coded={busy=true,unavailable=true,invalid=true,early=true,expired=true,timeout=true}
        M.tell(action.character,coded[reason] and getText("UI_SM_Net_"..reason) or reason)
    end
    action.netFailed=true;action:forceStop()
end
function N.watch(doctor,patient)
    if not isClient() then return end
    local rt=M.runtimeFor(doctor);rt.watches=rt.watches or {}
    local id=patient:getOnlineID();local now=getTimestampMs()
    if not rt.watches[id] or now-rt.watches[id]>1000 then
        rt.watches[id]=now;N.request(doctor,"watch",{patient=id})
    end
end
local function sendInjury(player,entry)
    entry.sending=true
    N.request(player,"injury",{part=entry.part,snapshot=entry.snapshot,vehicle=entry.vehicle,initial=entry.initial,sequence=entry.sequence},function(data)
        entry.sending=nil
        if data.ok then
            entry.accepted=true
            if data.discarded then M.tell(player,getText("UI_SM_Net_InjuryDiscarded")) end
        end
    end)
end
function N.reportInjury(player,index,s,days,options)
    local rec=record(player);assert(rec.epoch,"Survivor Medicine: injury capture before server handshake")
    local data=player:getModData();data.SM_NativeSequence=math.max(data.SM_NativeSequence or 0,rec.injurySeq or 0)+1
    data.SM_NativeOutbox=data.SM_NativeOutbox or {}
    local entry={part=index,snapshot=s,vehicle=days~=nil,initial=options and options.initial==true,sequence=data.SM_NativeSequence}
    data.SM_NativeOutbox[#data.SM_NativeOutbox+1]=entry;sendInjury(player,entry)
    return entry.sequence
end
function N.reportInfectionReduction(player,index,part,delta)
    local snapshot={health=part:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
        bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
        burnWash=false,covered=false,dirty=false,splint=false,infectionDelta=delta}
    local sequence=N.reportInjury(player,index,snapshot)
    -- Survive reconnects and accepted-but-still-buffered updates.
    local data=player:getModData();data.SM_InfectionAdjustments=data.SM_InfectionAdjustments or {}
    data.SM_InfectionAdjustments[sequence]={part=index,delta=delta}
end
local function receiveAction(action,data)
    if action.finished then
        if data.token and not data.committed then N.request(action.character,"cancel",{token=data.token}) end
        return
    end
    if not data.ok then return fail(action,data.reason or "unavailable") end
    action.netPending=nil;action.netToken=data.token;action.netStarted=getTimestampMs()
    action.netDuration=data.duration;action.traits=data.traits;action.baseQuality=data.traits and data.traits.preparation
    action.subject=data.subject;action.work=data.work;action.careful=data.careful==true
    if data.target then action.target=N.findItem(action.character,data.target) or action.target end
    if action.id then action.plan=M.T.plan(action.character,action.key,action.work,nil,nil,action.material) end
    M.bindTreatmentAction(action,true)
    if action.careful then
        action.game=M.ProcedureGame:new(action);action.game:initialise();action.game:addToUIManager()
    end
end
function N.startAction(action,clinic)
    M.bindTreatmentAction(action,false)
    action.netPending=true;action.netClinic=clinic==true
    local medicine=clinic=="medicine"
    local patient=action.patient or action.character
    M.Audio.play(action.character,"handling")
    if action.character~=patient then
        action:setActionAnim("Loot");action.character:SetVariable("LootPosition","Mid")
        action.character:faceThisObject(patient);action.character:reportEvent("EventLootItem")
        action:setOverrideHandModels(nil,nil)
    elseif clinic then
        action:setActionAnim(CharacterActionAnims.Bandage);action.character:reportEvent("EventBandage")
        action:setOverrideHandModels(nil,nil)
    else M.startTreatmentAnim(action) end
    local a={key=action.key,careful=action.careful==true,material=action.material}
    if clinic then a.item=action.target:getID() end
    if not clinic or medicine then a.patient=patient:getOnlineID();a.injury=action.id end
    N.request(action.character,medicine and "medicine" or (clinic and "clinic" or "begin"),a,function(data) receiveAction(action,data) end)
end
function N.checkpoint(action,score)
    if action.netPending or not action.netToken or action.committed then return nil end
    action.netPending=true;local unit=#action.work.units+1
    N.request(action.character,"checkpoint",{token=action.netToken,step=unit,score=score},function(data)
        if action.finished then return end
        if not data.ok then return fail(action,data.reason or "unavailable") end
        action.netPending=nil
        N.replace(action.work,data.work);action.committed=data.committed
        M.Audio.play(action.character,"checkpoint")
        if data.target then action.target=N.findItem(action.character,data.target) or action.target end
        if action.id then action.plan=M.T.plan(action.character,action.key,action.work,nil,nil,action.material) end
        local game=action.game
        if game then
            game:recordQuality(unit)
            game.logic.blocked=false;game.logic.pending=nil;game.logic.feedback=nil;game.logic:reset()
            if action.work.kind=="suture" or action.work.kind=="control" or action.work.kind=="repair" then game:startSutureFinish(unit) end
            if action.work.kind=="reduce" and action.committed then game.reductionFinish={elapsed=0} end
        end
    end)
    return nil
end
function N.fault(action,amount)
    M.Audio.play(action.character,"mistake")
    if action.netToken and not action.committed and not action.netPending then
        N.request(action.character,"fault",{token=action.netToken,step=#action.work.units+1,amount=amount})
    end
end
function N.stopAction(action)
    if action.netToken and not action.committed then N.request(action.character,"cancel",{token=action.netToken}) end
    M.releaseTreatmentAction(action)
end
function N.actionTick(action)
    if action.netFailed or action.finished then return end
    local now=getTimestampMs()
    if action.patient and action.patient~=action.character then action.character:faceThisObject(action.patient) end
    if action.netToken and (not action.netBeat or now-action.netBeat>500) then
        action.netBeat=now;N.request(action.character,"heartbeat",{token=action.netToken})
    end
    if action.netPending or not action.netStarted then return end
    if action.committed then
        if not (action.game and action.game:hasFinishAnimation()) then action:forceComplete() end
    elseif action.careful then action.action:setJobDelta(M.P.progress(action.work))
    elseif action.key~="direct" then
        local elapsed=(now-action.netStarted)/1000
        action.action:setJobDelta(math.min(1,elapsed/action.netDuration))
        if elapsed>=action.netDuration then
            action.netPending=true
            N.request(action.character,"finish",{token=action.netToken},function(data)
                if action.finished then return end
                action.netPending=nil
                if not data.ok then
                    if data.reason~="early" then fail(action,data.reason or "unavailable") end
                else action.committed=data.committed end
            end)
        end
    end
    action.character:setMetabolicTarget(Metabolics.LightDomestic)
end
function N.onServer(module,command,a)
    if module~=N.module or type(a)~="table" then return end
    if command=="reply" then
        local pending=N.pending[a.rid];if not pending then return end
        N.pending[a.rid]=nil
        if pending.command=="hello" then
            local rec=record(pending.player);rec.hello=nil
            if a.ok then rec.epoch=a.epoch;rec.injurySeq=a.injurySeq end
        end
        if pending.callback then pending.callback(a) end
    elseif command=="state" then
        local player=getPlayerByOnlineID(a.patient)
        if not player then return end
        if player:isLocalPlayer() then
            local rec=N.clients[player:getPlayerNum()]
            -- Never bind a respawned/reconnected character to a delayed state
            -- from an old session. Local state is usable only after its hello.
            if not rec or rec.player~=player or not rec.epoch or a.epoch~=rec.epoch then return end
        end
        local previous=N.mirrors[a.patient]
        if previous and previous.epoch==a.epoch and previous.revision>a.revision then return end
        local state=player:getModData().SurvivorMedicine or {}
        N.replace(state,a.state);player:getModData().SurvivorMedicine=state;player:getModData().SM_CharacterIdentity=a.character;M.patientByState[state]=player
        if player:isLocalPlayer() and type(a.injurySeq)=="number" then
            local rec=N.clients[player:getPlayerNum()]
            rec.injurySeq=math.max(rec.injurySeq or 0,a.injurySeq)
            -- State packets can precede a queued reduction. Reapply only the
            -- still-unprocessed local adjustments to the newly replaced mirror.
            local data=player:getModData();local adjustments=data.SM_InfectionAdjustments or {}
            for sequence,change in pairs(adjustments) do
                if sequence<=a.injurySeq then adjustments[sequence]=nil
                else M.Native.adjustInfection(state,change.part,change.delta) end
            end
        end
        N.mirrors[a.patient]={epoch=a.epoch,revision=a.revision,received=getTimestampMs()}
        M.runtimeFor(player).pressure=a.pressure
    elseif command=="cancel" then
        for _,rec in pairs(N.clients) do
            local action=M.runtimeFor(rec.player).treatmentAction
            if action and action.netToken==a.token and not action.finished then fail(action,a.reason) end
        end
    elseif command=="culture" then
        local square=getCell():getGridSquare(a.x,a.y,a.z)
        if not square then return end -- Unloaded items receive current state when streamed in.
        local objects=square:getWorldObjects()
        for index=0,objects:size()-1 do
            local item=objects:get(index):getItem()
            if item:getID()==a.item then
                item:getModData().SM_Batch=N.copy(a.batch);M.Lab.refresh(item)
                break
            end
        end
    elseif command=="medicalWake" then
        local player=getPlayerByOnlineID(a.player)
        if not player or not player:isLocalPlayer() then return end
        local rec=N.clients[player:getPlayerNum()]
        if rec and rec.player==player and rec.epoch and rec.epoch==a.epoch then player:forceAwake() end
    elseif command=="message" then
        local player=getPlayerByOnlineID(a.player);if player and player:isLocalPlayer() then M.tell(player,a.text) end
    end
end
-- Retry/expiry must keep running while hello or the first state is missing.
-- One outstanding hello uses the same bounded retry path as every request.
local function maintainRequests(player,now)
    for rid,pending in pairs(N.pending) do
        if pending.player==player and now-pending.last>1500 then
            if pending.attempts>=8 then
                N.pending[rid]=nil
                if pending.command=="hello" then record(player).hello=nil end
                if pending.callback then pending.callback({ok=false,reason="timeout"}) end
            else
                pending.attempts=pending.attempts+1;pending.last=now
                sendClientCommand(player,N.module,pending.command,pending.args)
            end
        end
    end
end
function N.clientTick(player)
    if not M.enabled or not player:isLocalPlayer() or player:isDead() then return end
    local now=getTimestampMs();maintainRequests(player,now)
    local rec=record(player)
    if not rec.epoch then
        if not rec.lastHello or now-rec.lastHello>=3000 then N.request(player,"hello",{protocol=N.version}) end
        return
    end
    if not N.hasState(player) then return end
    local outbox=player:getModData().SM_NativeOutbox or {}
    for i=#outbox,1,-1 do
        local entry=outbox[i]
        if entry.accepted or entry.sequence<=(rec.injurySeq or 0) then table.remove(outbox,i)
        elseif not entry.sending then sendInjury(player,entry) end
    end
    if not rec.conditions or now-rec.conditions>1000 then
        rec.conditions=now
        local queue=ISTimedActionQueue.getTimedActionQueue(player)
        local square=player:getCurrentSquare()
        N.request(player,"conditions",{bright=(square and square:getLightLevel(player:getPlayerNum())>.5) or false,cold=M.isCold(player),jumping=(queue and queue.queue[1] and queue.queue[1].Type=="ISJumpAction") or false})
    end
    local parts=player:getBodyDamage():getBodyParts()
    for index=0,parts:size()-1 do M.importPart(player,M.state(player),index,M.now()) end
end
Events.OnServerCommand.Add(N.onServer)
return M
