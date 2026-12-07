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
-- Only clear a client fracture after a server reset when its last confirmed
-- timer is unchanged and no local injury is waiting to be reported. Any
-- uncertainty leaves the native fracture in place.
local function pendingPart(player,rec,index,ack)
    for _,entry in ipairs(player:getModData().SM_NativeOutbox or {}) do
        if entry.part==index and entry.sequence>(ack or 0) then return true end
    end
    for _,entry in ipairs(rec.nativePending or {}) do if entry.part==index then return true end end
    return false
end
local function applyFractureResets(player,rec,oldState,newState,ack)
    local guards=rec.fractureGuards or {};local parts=player:getBodyDamage():getBodyParts()
    for index=0,parts:size()-1 do
        local guard=guards[index]
        if M.resetGeneration(newState,index)>M.resetGeneration(oldState,index) then
            local stillFractured=false
            for _,w in ipairs(newState.injuries or {}) do if w.part==index and w.nativeFracture then stillFractured=true;break end end
            if not stillFractured and (guard or rec.nativeParts) then
                local part=parts:get(index)
                local events=M.Compensation and (M.Compensation.events[player] or 0) or 0
                local current=M.Native.read(part,"getFractureTime")
                local writes=(M.Native.fractureWrites and M.Native.fractureWrites[part]) or 0
                if guard and events==guard.events and writes==guard.writes and current==guard.timer
                    and not pendingPart(player,rec,index,ack) then
                    part:setFractureTime(0)
                    if rec.nativeParts and rec.nativeParts[index] then rec.nativeParts[index].fractureObserved=0 end
                elseif current>0 and rec.nativeParts then
                    -- Re-observe preserved uncertainty against the new generation,
                    -- so the authority can represent it instead of hiding it.
                    rec.nativeParts[index]=nil
                end
            end
            guards[index]=nil
        end
    end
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
    N.request(player,"injury",{part=entry.part,snapshot=entry.snapshot,vehicle=entry.vehicle,initial=entry.initial,sequence=entry.sequence,generation=entry.generation},function(data)
        entry.sending=nil
        if data.ok then
            entry.accepted=true
            if data.discarded then M.tell(player,getText("UI_SM_Net_InjuryDiscarded")) end
        end
    end)
end
function N.reportInjury(player,index,s,days,options,generation)
    local rec=record(player);assert(rec.epoch,"Survivor Medicine: injury capture before server handshake")
    local data=player:getModData();data.SM_NativeSequence=math.max(data.SM_NativeSequence or 0,rec.injurySeq or 0)+1
    data.SM_NativeOutbox=data.SM_NativeOutbox or {}
    local entry={part=index,snapshot=s,vehicle=days~=nil,initial=options and options.initial==true,sequence=data.SM_NativeSequence,
        generation=generation or M.resetGeneration(M.state(player),index)}
    data.SM_NativeOutbox[#data.SM_NativeOutbox+1]=entry;sendInjury(player,entry)
    return entry.sequence
end
-- Observe locally generated trauma without clearing the native clocks that
-- the server projects for movement and combat. The existing outbox supplies
-- ordered, retry-safe delivery; the handshake confirms server-side support.
function N.observeNative(player,index,state,days,options)
    local bridge=M.NativeWounds
    if not bridge or not N.hasState(player) then return false end
    local rec=record(player);rec.nativeParts=rec.nativeParts or {}
    local part=player:getBodyDamage():getBodyParts():get(index)
    local current=bridge.read(part);local previous=rec.nativeParts[index]
    local fracture=M.Native.read(part,"getFractureTime")
    local prior=previous and previous.fractureObserved
    local represented=0
    if not previous then
        for _,w in ipairs(M.onPart(state,index)) do
            if w.nativeFracture then represented=math.max(represented,(w.nativeInitial or 0)*(1-(w.progress or 0))) end
        end
    end
    if fracture>0 and ((prior and fracture>prior+.05) or (not prior and fracture>represented+.05)) then
        N.reportNativeFracture(player,index,part,fracture)
    end
    current.fractureObserved=fracture
    local events=M.Compensation and (M.Compensation.events[player] or 0) or 0
    local damaged=(previous and (current.health<previous.health-.1 or events~=(previous.events or 0))) or false
    local expected=bridge.desired(state,index)
    local evidence=bridge.clientEvidence(previous,current,expected,damaged,getGameTime():getMultiplier())
    current.events=events
    rec.nativeParts[index]=current
    if not evidence then return false end
    -- Native server packets and our state packets can arrive in either order.
    -- Briefly retain evidence until a newer state can identify a server echo.
    rec.nativePending=rec.nativePending or {}
    local mirror=N.mirrors[player:getOnlineID()]
    rec.nativePending[#rec.nativePending+1]={part=index,snapshot=evidence,expected=expected,
        days=days,options=options,generation=M.resetGeneration(state,index),at=getTimestampMs(),revision=mirror.revision or 0,receiptMax=rec.nativeReceiptMax or 0}
    return true
end
function N.flushNative(player,state,now)
    local rec=record(player);local pending=rec.nativePending or {}
    local mirror=N.mirrors[player:getOnlineID()]
    if not mirror then return end
    rec.nativeClaimed=rec.nativeClaimed or {}
    rec.nativeProjectionClaims=rec.nativeProjectionClaims or {}
    local i=1
    while i<=#pending do
        local entry=pending[i]
        if now-entry.at>=500 and (mirror.revision or 0)>entry.revision then
            local echo=false
            for _,receipt in ipairs(rec.nativeReceipts or {}) do
                if type(receipt.id)=="number" and receipt.id>entry.receiptMax and not rec.nativeClaimed[receipt.id] and receipt.part==entry.part
                    and M.NativeWounds.sameEvidence(receipt.snapshot,entry.snapshot) then
                    rec.nativeClaimed[receipt.id]=true;echo=true;break
                end
            end
            if not echo then
                local projected=M.NativeWounds.desired(state,entry.part)
                local key=tostring(mirror.revision)..":"..tostring(entry.part)
                if not rec.nativeProjectionClaims[key] then
                    echo=M.NativeWounds.projectionEvidence(entry.snapshot,entry.expected,projected)
                    if echo then rec.nativeProjectionClaims[key]=true end
                end
            end
            if not echo and entry.generation==M.resetGeneration(state,entry.part) then
                N.reportInjury(player,entry.part,entry.snapshot,entry.days,entry.options,entry.generation)
            end
            table.remove(pending,i)
        else i=i+1 end
    end
end
function N.reportInfectionReduction(player,index,part,delta,targets)
    local snapshot={health=part:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
        bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
        burnWash=false,covered=false,dirty=false,splint=false,infectionDelta=delta,infectionTargets=targets}
    local sequence=N.reportInjury(player,index,snapshot)
    -- Survive reconnects and accepted-but-still-buffered updates.
    local data=player:getModData();data.SM_InfectionAdjustments=data.SM_InfectionAdjustments or {}
    data.SM_InfectionAdjustments[sequence]={part=index,delta=delta,targets=targets,generation=M.resetGeneration(M.state(player),index)}
end
function N.reportTimerAdjustment(player,index,part,getter,delta,target,scale)
    local snapshot={health=part:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
        bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
        burnWash=false,covered=false,dirty=false,splint=false,timerGetter=getter,timerDelta=delta,timerWound=target,timerScale=scale}
    local sequence=N.reportInjury(player,index,snapshot)
    local data=player:getModData();data.SM_TimerAdjustments=data.SM_TimerAdjustments or {}
    data.SM_TimerAdjustments[sequence]={part=index,getter=getter,delta=delta,target=target,scale=scale,generation=M.resetGeneration(M.state(player),index)}
end
function N.reportNativeEffect(player,index,part,effect,value,targets)
    local snapshot={health=part:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
        bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
        burnWash=false,covered=false,dirty=false,splint=false,healingEffect=effect,effectValue=value,effectTargets=targets}
    local sequence=N.reportInjury(player,index,snapshot)
    local data=player:getModData();data.SM_NativeEffects=data.SM_NativeEffects or {}
    data.SM_NativeEffects[sequence]={part=index,effect=effect,value=value,targets=targets,generation=M.resetGeneration(M.state(player),index)}
end
function N.reportNativeFracture(player,index,part,value)
    local snapshot={health=part:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
        bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
        burnWash=false,covered=false,dirty=false,splint=false,fractureUpdate=value}
    return N.reportInjury(player,index,snapshot)
end
local function receiveAction(action,data)
    if action.finished then
        if data.token and not data.committed then N.request(action.character,"cancel",{token=data.token}) end
        return
    end
    if not data.ok then return fail(action,data.reason or "unavailable") end
    action.netPending=nil;action.netToken=data.token;action.netStarted=getTimestampMs()
    action.netDuration=data.duration;action.traits=data.traits;action.baseQuality=data.traits and data.traits.preparation
    action.subject=data.subject;action.work=data.work
    action.automatic=data.automatic==true;action.autoPlan=data.autoPlan;action.autoCompleted=data.autoCompleted or 0
    if data.target then action.target=N.findItem(action.character,data.target) or action.target end
    if action.id then action.plan=M.T.plan(action.character,action.key,action.work,nil,nil,action.material,M.find(M.state(action.patient or action.character),action.id)) end
    M.bindTreatmentAction(action,true)
    if action.automatic and M.Audio.showProcedures() then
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
    -- The server decides whether this is an automatic procedure.
    local a={key=action.key,material=action.material}
    if clinic then a.item=action.target:getID() end
    if not clinic or medicine then a.patient=patient:getOnlineID();a.injury=action.id end
    N.request(action.character,medicine and "medicine" or (clinic and "clinic" or "begin"),a,function(data) receiveAction(action,data) end)
end
function N.stopAction(action)
    if action.netToken and not action.committed then N.request(action.character,"cancel",{token=action.netToken}) end
    M.releaseTreatmentAction(action)
end
function N.actionTick(action)
    if action.netFailed or action.finished then return end
    local now=getTimestampMs()
    if action.patient and action.patient~=action.character then action.character:faceThisObject(action.patient) end
    if action.netToken and not action.committed and not action.netBeatPending and (not action.netBeat or now-action.netBeat>500) then
        action.netBeat=now
        if action.automatic then
            action.netBeatPending=true
            N.request(action.character,"heartbeat",{token=action.netToken},function(data)
                action.netBeatPending=nil
                if action.finished then return end
                if not data.ok then return fail(action,data.reason or "unavailable") end
                local previousKind=action.work and action.work.kind
                local previousCount=action.work and #action.work.units or 0
                if data.work then
                    if action.work then N.replace(action.work,data.work) else action.work=data.work end
                end
                action.autoCompleted=data.autoCompleted or action.autoCompleted
                action.committed=data.committed==true
                if data.batch then action.batch=data.batch end
                if data.target then action.target=N.findItem(action.character,data.target) or action.target end
                if action.id then action.plan=M.T.plan(action.character,action.key,action.work,nil,nil,action.material,M.find(M.state(action.patient or action.character),action.id)) end
                if action.game and action.work then
                    if previousKind~=action.work.kind then action.game:switchWork(action.work) end
                    if previousKind~=action.work.kind or previousCount~=#action.work.units then
                        if action.game.sutureClosure then for i=1,#action.work.units do action.game.sutureClosure[i]=1 end end
                        action.game.logic:reset()
                    end
                end
            end)
        else N.request(action.character,"heartbeat",{token=action.netToken}) end
    end
    if action.netPending or not action.netStarted then return end
    if action.committed then
        if action.automatic and not action.autoReported and action.work then
            action.autoReported=true
            local key=action.subject and "UI_SM_WorkQualityResult" or "UI_SM_QualityResult"
            M.tell(action.character,getText(key,M.P.qualityLabel(M.P.mean(action.work))))
        end
        action:forceComplete()
    elseif action.automatic then
        action.autoProgress=math.min(1,(now-action.netStarted)/1000/math.max(.001,action.netDuration))
        action.action:setJobDelta(action.autoProgress)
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
            if a.ok then
                rec.epoch=a.epoch;rec.injurySeq=a.injurySeq;rec.nativeBridge=a.nativeBridge==true
            end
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
        if player:isLocalPlayer() then
            local rec=N.clients[player:getPlayerNum()]
            if rec.nativeBridge then applyFractureResets(player,rec,state,a.state,a.injurySeq) end
        end
        N.replace(state,a.state);player:getModData().SurvivorMedicine=state;player:getModData().SM_CharacterIdentity=a.character;M.patientByState[state]=player
        if player:isLocalPlayer() and type(a.injurySeq)=="number" then
            local rec=N.clients[player:getPlayerNum()]
            rec.injurySeq=math.max(rec.injurySeq or 0,a.injurySeq)
            -- A server-created fracture must also reach the local Java body
            -- part, where movement and combat read it. Never shorten a newer
            -- local fracture while the two sides are still exchanging hits.
            if rec.nativeBridge then
                local parts=player:getBodyDamage():getBodyParts()
                rec.fractureGuards=rec.fractureGuards or {}
                local present={}
                for _,w in ipairs(state.injuries) do
                    if w.nativeFracture and w.nativeInitial and w.nativeInitial>0 then
                        present[w.part]=true
                        if rec.fractureGuards[w.part] and rec.fractureGuards[w.part].id~=w.id then rec.fractureGuards[w.part]=nil end
                        local part=parts:get(w.part)
                        local target=w.nativeInitial*(1-(w.progress or 0))
                        if target>M.Native.read(part,"getFractureTime")+.05 then
                            part:setFractureTime(target)
                            if rec.nativeParts and rec.nativeParts[w.part] then rec.nativeParts[w.part].fractureObserved=target end
                        end
                        if not rec.fractureGuards[w.part] and not pendingPart(player,rec,w.part,a.injurySeq) then
                            local current=M.Native.read(part,"getFractureTime")
                            if math.abs(current-target)<.001 then
                                rec.fractureGuards[w.part]={id=w.id,timer=current,writes=(M.Native.fractureWrites and M.Native.fractureWrites[part]) or 0,
                                    events=M.Compensation and (M.Compensation.events[player] or 0) or 0}
                            end
                        end
                    end
                end
                for index in pairs(rec.fractureGuards) do if not present[index] then rec.fractureGuards[index]=nil end end
            end
            if type(a.nativeReceipts)=="table" then
                rec.nativeReceipts=a.nativeReceipts
                local claimed={}
                for _,receipt in ipairs(a.nativeReceipts) do
                    if type(receipt.id)=="number" then
                        rec.nativeReceiptMax=math.max(rec.nativeReceiptMax or 0,receipt.id)
                        if rec.nativeClaimed and rec.nativeClaimed[receipt.id] then claimed[receipt.id]=true end
                    end
                end
                rec.nativeClaimed=claimed
            end
            if not previous or previous.epoch~=a.epoch or previous.revision<a.revision then rec.nativeProjectionClaims={} end
            -- State packets can precede a queued reduction. Reapply only the
            -- still-unprocessed local adjustments to the newly replaced mirror.
            local data=player:getModData();local pending={}
            for _,kind in ipairs({"SM_InfectionAdjustments","SM_TimerAdjustments","SM_NativeEffects"}) do
                local changes=data[kind] or {}
                for sequence,change in pairs(changes) do
                    if sequence<=a.injurySeq or change.generation~=M.resetGeneration(state,change.part) then changes[sequence]=nil
                    else pending[#pending+1]={sequence=sequence,kind=kind,change=change} end
                end
            end
            table.sort(pending,function(a,b) return a.sequence<b.sequence end)
            for _,entry in ipairs(pending) do
                local change=entry.change
                if entry.kind=="SM_InfectionAdjustments" then M.Native.adjustInfection(state,change.part,change.delta,change.targets)
                elseif entry.kind=="SM_TimerAdjustments" then M.Native.adjustTimer(state,change.part,change.getter,change.delta,change.target,change.scale)
                else M.applyNativeEffect(state,change.part,change.effect,change.value,M.now(),change.targets) end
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
    if rec.nativeBridge then N.flushNative(player,M.state(player),now) end
    local outbox=player:getModData().SM_NativeOutbox or {}
    for i=#outbox,1,-1 do
        local entry=outbox[i]
        if entry.accepted or entry.sequence<=(rec.injurySeq or 0) then table.remove(outbox,i)
        elseif not entry.sending then sendInjury(player,entry) end
    end
    local nativeActions=player:getCharacterActions()
    local active=player:isAttacking() or player:isAiming() or (nativeActions and not nativeActions:isEmpty()) or false
    local timedQueue=ISTimedActionQueue.getTimedActionQueue(player)
    if timedQueue and timedQueue.queue and #timedQueue.queue>0 then active=true end
    if not rec.conditions or now-rec.conditions>1000 or rec.actionActive~=active then
        rec.conditions=now
        rec.actionActive=active
        -- The request counter survives a local UI/session reset, unlike rec.
        -- Reusing it keeps reports ordered if the server retains this connection.
        local sequence=N.counter+1
        local queue=timedQueue
        local square=player:getCurrentSquare()
        N.request(player,"conditions",{bright=(square and square:getLightLevel(player:getPlayerNum())>.5) or false,cold=M.isCold(player),jumping=(queue and queue.queue[1] and queue.queue[1].Type=="ISJumpAction") or false,active=active,sequence=sequence})
    end
    local parts=player:getBodyDamage():getBodyParts()
    for index=0,parts:size()-1 do M.importPart(player,M.state(player),index,M.now()) end
end
Events.OnServerCommand.Add(N.onServer)
return M
