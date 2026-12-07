if not isServer() then return end
local M=require "SurvivorMedicine/Network"
require "SurvivorMedicine/Trauma"
require "SurvivorMedicine/Compensation"
require "SurvivorMedicine/NativeWounds"
require "SurvivorMedicine/ProcedurePlayback"
local N=M.Net
N.connections={};N.sessions={};N.locks={};N.serial=0
N.nativeBridge=true
local function clock() return getTimestampMs()/1000 end
local function online(id) return getPlayerByOnlineID(id) end
local function connection(player) return N.connections[player:getOnlineID()] end
local function reply(player,rid,data)
    data.rid=rid;data.protocol=N.version
    sendServerCommand(player,N.module,"reply",data)
end
local function emit(player,patient)
    local record=connection(patient);if not record then return end
    if record.nativeReceipts then
        local now=clock()
        for i=#record.nativeReceipts,1,-1 do
            if now-(record.nativeReceipts[i].created or now)>10 then table.remove(record.nativeReceipts,i) end
        end
    end
    sendServerCommand(player,N.module,"state",{patient=patient:getOnlineID(),revision=record.revision,
        epoch=record.epoch,character=record.identity,injurySeq=record.saved.injurySeq,
        state=N.copy(M.state(patient)),pressure=M.runtimeFor(patient).pressure,
        nativeReceipts=N.nativeBridge and N.copy(record.nativeReceipts or {}) or nil})
end
local function publish(patient)
    local record=connection(patient);if not record then return end
    record.revision=record.revision+1;emit(patient,patient)
    for id,untilTime in pairs(record.watchers) do
        local doctor=online(id)
        if not doctor or untilTime<clock() or not N.inReach(doctor,patient) then record.watchers[id]=nil
        elseif doctor~=patient then emit(doctor,patient) end
    end
end
N.publish=publish
local function disconnectSession(session)
    N.locks[session.lock]=nil;N.sessions[session.token]=nil
    local owner=connection(session.doctor)
    if owner and owner.active==session.token then owner.active=nil end
    if session.patient then
        local rt=M.runtimeFor(session.patient)
        if rt.pressureOwner==session.token then rt.pressure=nil;rt.pressureOwner=nil end
    end
end
local function cancel(session,reason)
    disconnectSession(session)
    sendServerCommand(session.doctor,N.module,"cancel",{token=session.token,reason=reason})
    if session.patient then publish(session.patient) end
end
function N.stopFor(player)
    local owner=connection(player)
    if owner and owner.active and N.sessions[owner.active] then cancel(N.sessions[owner.active],"interrupted") end
end
local function createConnection(player)
    local id=player:getOnlineID();local existing=N.connections[id]
    if existing and existing.player==player and existing.descriptor==player:getDescriptor():getID() then return existing end
    if existing and existing.active and N.sessions[existing.active] then cancel(N.sessions[existing.active],"interrupted") end
    local saved=ModData.getOrCreate("SurvivorMedicine.Players")
    local name=player:getUsername();local character=player:getModData().SM_CharacterIdentity
    if not character then
        N.serial=N.serial+1;character=tostring(getTimestampMs())..":"..N.serial
        player:getModData().SM_CharacterIdentity=character
    end
    local entry=saved[name]
    if entry and entry.character~=character then player:getModData().SurvivorMedicine=nil;entry=nil end
    local state=entry and entry.state or M.state(player)
    player:getModData().SurvivorMedicine=state;M.patientByState[state]=player
    saved[name]={character=character,state=state,injurySeq=entry and entry.injurySeq or 0,
        injurySeen=entry and entry.injurySeen or {},injuryPending=entry and entry.injuryPending or {},
        injuryDiscarded=entry and entry.injuryDiscarded or {},injuryHealthSeq=entry and entry.injuryHealthSeq or {}}
    state.last=M.now();M.runtime[id]=nil
    M.Compensation.forget(player);M.NativeWounds.forget(player)
    M.Native.install(player)
    N.serial=N.serial+1
    local record={player=player,descriptor=player:getDescriptor():getID(),identity=character,epoch=tostring(getTimestampMs())..":"..N.serial,revision=0,watchers={},cache={},order={},saved=saved[name],nativeInitial=entry==nil}
    N.connections[id]=record;return record
end
local function sessionValid(s)
    if online(s.doctor:getOnlineID())~=s.doctor or s.doctor:isDead() then return false end
    -- Use the same wound/actor/mode policy as the client, including kneeling.
    local wound=s.patient and s.injury and M.find(M.state(s.patient),s.injury)
    local walkingPressure=M.canWalkTreatment(s.doctor,s.patient,wound,s.key)
    if clock()-s.heartbeat>5 or (not walkingPressure and not N.still(s.doctor,s.doctorPosition))
        or s.doctor:isAiming() or s.doctor:isAttacking()
        or (walkingPressure and (s.doctor:isRunning() or s.doctor:isSprinting())) then return false end
    if s.patient then
        local record=connection(s.patient)
        -- A disconnected/respawned character can remain alive as a referenced
        -- Lua object. Validate its online identity before spending supplies.
        if online(s.patient:getOnlineID())~=s.patient or not record or record.player~=s.patient
            or record.descriptor~=s.patient:getDescriptor():getID() then return false end
        if not N.inReach(s.doctor,s.patient) or (not walkingPressure and not N.still(s.patient,s.patientPosition)) then return false end
    end
    if s.patient and s.injury and not M.find(M.state(s.patient),s.injury) then return false end
    return true
end
function N.canNativeTreat(doctor,patient,index)
    if not N.inReach(doctor,patient) or N.locks["w:"..patient:getOnlineID()..":"..index] then return false end
    -- Native serverStart owns a username lock, separate from our RPC sessions.
    -- Respect both before spending supplies or clearing manipulation state.
    local owner=patient:getBodyDamage():getBodyParts():get(index):manipulatingUsername()
    return not owner or owner=="" or owner==doctor:getUsername()
end
local function reserve(player,patient,injury,item,key,lockOverride)
    local owner=connection(player)
    if owner.active then return nil,"busy" end
    local lock=lockOverride or (patient and ("w:"..patient:getOnlineID()..":"..M.find(M.state(patient),injury).part) or ("i:"..item:getID()))
    if N.locks[lock] then return nil,"busy" end
    if patient and injury then
        if not N.canNativeTreat(player,patient,M.find(M.state(patient),injury).part) then return nil,"busy" end
    end
    N.serial=N.serial+1
    local s={token=owner.epoch..":"..N.serial,doctor=player,patient=patient,injury=injury,item=item,
        key=key,lock=lock,started=clock(),heartbeat=clock(),doctorPosition=N.position(player),
        patientPosition=patient and N.position(patient)}
    N.sessions[s.token]=s;N.locks[lock]=s.token;owner.active=s.token
    return s
end
local function payload(s)
    local state=s.patient and M.state(s.patient)
    local wound=state and M.find(state,s.injury)
    return {ok=true,token=s.token,duration=s.duration,automatic=s.automatic==true,
        autoPlan=N.copy(s.autoPlan),autoCompleted=s.autoCompleted,work=N.copy(s.work),traits=N.copy(s.traits),
        subject=N.copy(s.job and s.job.subject),batch=N.copy(s.job and s.job.batch),
        target=s.job and s.job.target:getID() or (s.item and s.item:getID()),wound=N.copy(wound),committed=s.committed==true}
end
local function followClinicTarget(s)
    local target=s.job and s.job.target
    if not target or target==s.item then return true end
    local nextLock="i:"..target:getID()
    if N.locks[nextLock] and N.locks[nextLock]~=s.token then return false end
    if N.locks[s.lock]==s.token then N.locks[s.lock]=nil end
    N.locks[nextLock]=s.token;s.lock=nextLock;s.item=target
    return true
end
local handlers={}
function handlers.conditions(player,a)
    if type(a.cold)~="boolean" or type(a.jumping)~="boolean" or type(a.bright)~="boolean" then return {ok=false,reason="invalid"} end
    if a.active~=nil and type(a.active)~="boolean" then return {ok=false,reason="invalid"} end
    if a.sequence~=nil and not N.number(a.sequence,1,2147483647) then return {ok=false,reason="invalid"} end
    local rt=M.runtimeFor(player);local record=connection(player)
    if a.sequence and record.conditionsSequence and a.sequence<=record.conditionsSequence then return {ok=true} end
    record.conditionsSequence=a.sequence;rt.cold=a.cold;rt.jumping=a.jumping;rt.bright=a.bright
    rt.actionActive=a.active~=false;rt.actionReportedAt=getTimestampMs()
    return {ok=true}
end
function handlers.impact(player,a)
    if (a.source~="WEAPONHIT" and a.source~="FALLDOWN") or not N.number(a.amount,0,100) then return {ok=false,reason="invalid"} end
    M.runtimeFor(player).impact={source=a.source,amount=a.amount};return {ok=true}
end
function handlers.watch(player,a)
    local patient=online(a.patient)
    if not patient or not N.inReach(player,patient) or not connection(patient) then return {ok=false,reason="unavailable"} end
    connection(patient).watchers[player:getOnlineID()]=clock()+4;emit(player,patient)
    return {ok=true}
end
-- Snapshot the existing Lua table graph by reference so an interrupted import
-- can roll back without invalidating active actions' wound/work references.
local function checkpointTables(root)
    local records={}
    local function visit(t)
        if records[t] then return end
        local fields={};records[t]=fields
        for k,v in pairs(t) do fields[k]=v;if type(v)=="table" then visit(v) end end
    end
    visit(root);return records
end
local function restoreTables(records)
    for target,fields in pairs(records) do
        for k in pairs(target) do target[k]=nil end
        for k,v in pairs(fields) do target[k]=v end
    end
end
local function appendNativeReceipt(record,part,snapshot,claimed)
    record.nativeReceipts=record.nativeReceipts or {}
    record.nativeSerial=(record.nativeSerial or 0)+1
    record.nativeReceipts[#record.nativeReceipts+1]={id=record.nativeSerial,part=part,snapshot=snapshot,claimed=claimed or nil,created=clock()}
    if #record.nativeReceipts>64 then table.remove(record.nativeReceipts,1) end
end
local function applyPendingHealth(player,saved,sequence,pending)
    -- A queued packet can be retried after a full heal, before its sequence
    -- reaches drainInjuries. Do not apply its old health snapshot first.
    if N.nativeBridge and not pending.discarded then
        local generation=M.resetGeneration(M.state(player),pending.part)
        -- A later sequence can arrive before the reset which advances its
        -- generation. Buffer it without applying health until ordered drain.
        if pending.generation>generation then return end
        if pending.generation<generation then pending.discarded=true;saved.injuryDiscarded[sequence]=true end
    end
    if pending.discarded or pending.serverEcho or pending.snapshot.infectionDelta~=nil or pending.snapshot.timerDelta~=nil or pending.snapshot.healingEffect~=nil or pending.snapshot.fractureUpdate~=nil or pending.healthApplied then return end
    -- The same body-part health update is idempotent; an older packet must
    -- never override a newer snapshot already applied to that part.
    local last=saved.injuryHealthSeq[pending.part] or 0
    if sequence>last then
        local part=player:getBodyDamage():getBodyParts():get(pending.part)
        part:SetHealth(math.min(part:getHealth(),pending.snapshot.health))
        saved.injuryHealthSeq[pending.part]=sequence
    end
    pending.healthApplied=true
end
local function drainInjuries(player,saved)
    while true do
        local nextSequence=saved.injurySeq+1
        if saved.injurySeen[nextSequence] then
            -- Earlier versions may already have applied an out-of-order hit.
            saved.injurySeen[nextSequence]=nil;saved.injurySeq=nextSequence
        else
            local pending=saved.injuryPending[nextSequence]
            if not pending then break end
            if N.nativeBridge and not pending.discarded and pending.generation~=M.resetGeneration(M.state(player),pending.part) then
                pending.discarded=true;saved.injuryDiscarded[nextSequence]=true
            end
            if not pending.discarded and not pending.serverEcho then
                -- A receipt may have failed before applying health. Never
                -- advance the sequence until that step succeeds or is stale.
                applyPendingHealth(player,saved,nextSequence,pending)
                local state=M.state(player)
                if not pending.imported then
                    local days=pending.vehicle and {scratch=1/(.934*24),cut=1/(.34*24),fracture=1/(1.943*24)} or nil
                    local before=checkpointTables(state)
                    local import=N.nativeBridge and M.NativeWounds.importEvidence or M.importSnapshot
                    local observedEvidence,matched
                    local ok,err=pcall(function()
                        if N.nativeBridge and pending.snapshot.infectionDelta==nil then
                            -- The native hit can already be on the server even
                            -- when its regular OnTick observation has not run.
                            local observed,event=M.NativeWounds.observeOne(player,state,pending.part,M.now(),getGameTime():getMultiplier())
                            if observed then
                                observedEvidence=event
                                matched=M.NativeWounds.sameEvidence(event,pending.snapshot)
                            end
                        end
                        if not matched then
                            import(player,state,pending.part,pending.snapshot,M.now(),days,pending.initial and {initial=true} or nil)
                        end
                        if N.nativeBridge and pending.snapshot.infectionDelta==nil then
                            M.NativeWounds.projectOne(player,state,pending.part)
                        end
                    end)
                    if not ok then
                        restoreTables(before)
                        if N.nativeBridge then
                            M.NativeWounds.forgetPart(player,pending.part)
                            pcall(M.NativeWounds.projectOne,player,state,pending.part)
                        end
                        error(err,0)
                    end
                    if observedEvidence then appendNativeReceipt(connection(player),pending.part,observedEvidence,matched) end
                    pending.imported=true
                end
                if not N.nativeBridge and pending.snapshot.infectionDelta==nil and not pending.captured then
                    local part=player:getBodyDamage():getBodyParts():get(pending.part)
                    M.capture(part);pending.captured=true
                end
            end
            saved.injuryPending[nextSequence]=nil;saved.injurySeq=nextSequence
        end
    end
end
function handlers.injury(player,a)
    local record=connection(player);local saved=record.saved
    if not N.number(a.sequence,1,1000000000) or a.sequence~=math.floor(a.sequence) then return {ok=false,reason="invalid"} end
    local previous=a.sequence<=saved.injurySeq or saved.injurySeen[a.sequence]
    if not previous and not saved.injuryPending[a.sequence] then
        local valid=N.number(a.part,0,16) and a.part==math.floor(a.part) and N.snapshotValid(a.snapshot)
        if valid and N.nativeBridge then
            valid=N.number(a.generation,0,1000000000) and a.generation==math.floor(a.generation)
        end
        if not valid then saved.injuryPending[a.sequence]={discarded=true};saved.injuryDiscarded[a.sequence]=true
        else
            saved.injuryPending[a.sequence]={part=a.part,snapshot=N.copy(a.snapshot),vehicle=a.vehicle==true,initial=a.initial==true,generation=a.generation}
            -- A native injury generated by the server can reach its client
            -- before our detailed state does. Match that exact event once so
            -- the client's report acknowledges it rather than importing it twice.
            if N.nativeBridge and a.generation==M.resetGeneration(M.state(player),a.part) then
                for i=#(record.nativeReceipts or {}),1,-1 do
                    local receipt=record.nativeReceipts[i]
                    if not receipt.claimed and receipt.part==a.part and receipt.created and clock()-receipt.created<=10
                        and M.NativeWounds.sameEvidence(receipt.snapshot,a.snapshot) then
                        receipt.claimed=true;saved.injuryPending[a.sequence].serverEcho=true;break
                    end
                end
            end
        end
    end
    local pending=saved.injuryPending[a.sequence]
    -- Prefer receipt-time health updates, but leave the snapshot retryable
    -- if applying health throws before it can be marked complete.
    if pending then applyPendingHealth(player,saved,a.sequence,pending) end
    -- Even a retry of an already-applied sequence must retry any acknowledged
    -- later packet that failed while the preceding request was draining it.
    drainInjuries(player,saved)
    publish(player);return {ok=true,discarded=saved.injuryDiscarded[a.sequence]==true}
end
function handlers.begin(player,a)
    local patient=online(a.patient)
    if not patient or not connection(patient) or not N.inReach(player,patient) or not M.T.defs[a.key] then return {ok=false,reason="unavailable"} end
    local state=M.state(patient);local w=M.find(state,a.injury)
    local ok,reason,plan=M.T.check(player,state,w,a.key,nil,nil,a.material)
    if not ok then return {ok=false,reason=reason} end
    local s,why=reserve(player,patient,a.injury,nil,a.key)
    if not s then return {ok=false,reason=why} end
    s.material=a.material
    s.quality=M.T.preparation(player,w);s.traits=M.T.traits(player,w)
    s.duration=M.T.duration(player,a.key,w,plan)
    -- Procedures run as server-scheduled automatic milestones; the client only
    -- illustrates them and never reports an outcome.
    if M.P.kind(w,a.key) then
        s.automatic=true
        s.autoPlan=M.P.automaticTreatmentPlan(w,a.key)
        s.autoCompleted=0
        s.work=M.T.beginWork(w,a.key)
        if not s.autoPlan or s.autoPlan.total<1 or not s.work then
            cancel(s,"unavailable");return {ok=false,reason="unavailable"}
        end
        s.duration=M.T.duration(player,a.key,w,plan,s.autoPlan)
    end
    if a.key=="direct" then local rt=M.runtimeFor(patient);rt.pressure=w.id;rt.pressureOwner=s.token end
    publish(patient);return payload(s)
end
local function medicineAllowed(item,patient,doctor)
    return M.medicineOffer(item,M.state(patient),M.state(doctor))
end
function handlers.medicine(player,a)
    local patient=online(a.patient);local item=N.findItem(player,a.item)
    if not patient or not connection(patient) or not N.inReach(player,patient) or not medicineAllowed(item,patient,player) then return {ok=false,reason="unavailable"} end
    local s,why=reserve(player,patient,nil,item,"medicine","m:"..patient:getOnlineID())
    if not s then return {ok=false,reason=why} end
    -- Use the native timed-action duration for the actual medicine/food.
    local action=instanceof(item,"Food") and ISEatFoodAction:new(player,item,1) or ISTakePillAction:new(player,item)
    s.duration=action:getDuration()/48
    return payload(s)
end
function handlers.clinic(player,a)
    local item=N.findItem(player,a.item)
    if not item or not M.Clinic.labels[a.key] then return {ok=false,reason="unavailable"} end
    local ok,reason=M.Clinic.check(player,item,a.key)
    if not ok then return {ok=false,reason=reason} end
    local s,why=reserve(player,nil,nil,item,a.key)
    if not s then return {ok=false,reason=why} end
    s.job=M.Clinic.begin(player,item,a.key);s.work=s.job.work;s.traits=s.job.traits
    syncItemModData(player,item)
    s.duration=M.Clinic.duration(player,a.key)/48
    if M.Clinic.procedures[a.key] then
        s.automatic=true;s.autoCompleted=0
        s.autoPlan=M.P.playbackPlan({{kind=s.work.kind,total=s.work.total,completed=#s.work.units}})
        if s.autoPlan.total<1 then cancel(s,"unavailable");return {ok=false,reason="unavailable"} end
        s.duration=s.duration*M.P.playbackRemaining(s.autoPlan)
    end
    return payload(s)
end
local function advanceAutomatic(s,now)
    local due=M.P.playbackDue(s.autoPlan,math.min(1,math.max(0,(now-s.started)/math.max(.001,s.duration))))
    while s.autoCompleted<due do
        local ok=N.transaction(s.doctor,function()
            if s.job then
                N.markInventoryItem(s.job.target)
                local quality=M.P.automaticQuality(s.traits.preparation,ZombRand(1001)/1000)
                local accepted=s.job:checkpoint(quality)
                if accepted then accepted=followClinicTarget(s) end
                N.markInventoryItem(s.job.target)
                if accepted then s.work=s.job.work;s.committed=s.job.committed;s.autoCompleted=s.autoCompleted+1 end
                return accepted
            end
            local wound=M.find(M.state(s.patient),s.injury)
            if not wound then return false end
            local accepted,nextWork,done=M.T.commitAutomatic(s.doctor,M.state(s.patient),wound,s.key,s.work,
                s.traits.preparation,ZombRand(1001)/1000,s.material)
            if accepted then s.work=nextWork;s.committed=done;s.autoCompleted=s.autoCompleted+1 end
            return accepted
        end)
        if not ok then return false end
        publish(s.patient or s.doctor)
        if s.committed then break end
    end
    return true
end
function handlers.heartbeat(player,a)
    local s=N.sessions[a.token]
    if not s or s.doctor~=player then return {ok=false,reason="expired"} end
    if not sessionValid(s) then cancel(s,"interrupted");return {ok=false,reason="interrupted"} end
    local now=clock();s.heartbeat=now
    if s.automatic then
        if not advanceAutomatic(s,now) then cancel(s,"unavailable");return {ok=false,reason="unavailable"} end
        local result=payload(s)
        if s.committed then disconnectSession(s) end
        return result
    end
    return {ok=true}
end
function handlers.cancel(player,a)
    local s=N.sessions[a.token]
    if s and s.doctor==player then cancel(s,"interrupted") end
    return {ok=true}
end
local function active(player,a)
    local s=N.sessions[a.token]
    if not s or s.doctor~=player then return end
    if not sessionValid(s) then cancel(s,"interrupted");return end
    return s
end
function handlers.finish(player,a)
    local s=active(player,a)
    if not s or s.automatic or s.key=="direct" then return {ok=false,reason="invalid"} end
    if clock()-s.started+.1<s.duration then return {ok=false,reason="early"} end
    local ok=N.transaction(player,function()
        local ok
    if s.key=="medicine" then
        local item=N.findItem(player,s.item:getID())
        if medicineAllowed(item,s.patient,player) then
            local before=M.medicineSnapshot(item)
            local food=instanceof(item,"Food")
            local fraction=food and M.foodMedicineFraction(item,1) or 1
            -- Eligibility and dosing use the same participants' knowledge, even
            -- when an already-saturated native effect produces no new signal.
            ok=M.observeMedicine(s.patient,item,fraction,function()
                if food then s.patient:Eat(item,1)
                else s.patient:getBodyDamage():JustTookPill(item) end
                sendPlayerEffects(s.patient)
                return true
            end,function() return M.medicineConsumed(item,before) end,M.state(player))
            ok=ok and M.medicineConsumed(item,before)
        end
    elseif s.job then N.markInventoryItem(s.job.target);ok=s.job:finish();N.markInventoryItem(s.job.target)
    else
        local state=M.state(s.patient);local w=M.find(state,s.injury)
        local valid,reason,plan=M.T.check(player,state,w,s.key,nil,nil,s.material)
        ok=valid and M.T.finish(player,state,w,s.key,s.quality,plan)
    end
        return ok
    end,s.key=="medicine")
    s.committed=ok==true
    -- A terminal failure must stop the client, not invite another finish request
    -- for a session that has already released its locks and inventory reservation.
    local result=s.committed and payload(s) or {ok=false,reason="unavailable"}
    disconnectSession(s)
    publish(s.patient or player);return result
end
N.handlers=handlers
function N.onCommand(module,command,player,a)
    if module~=N.module or not M.enabled or type(a)~="table" or type(a.rid)~="string" or #a.rid>100 then return end
    if command=="hello" then
        if a.protocol~=N.version then reply(player,a.rid,{ok=false,reason="invalid"});return end
        local record=createConnection(player)
        reply(player,a.rid,{ok=true,epoch=record.epoch,patient=player:getOnlineID(),injurySeq=record.saved.injurySeq,
            nativeBridge=N.nativeBridge});emit(player,player);return
    end
    local record=connection(player)
    if not record or a.epoch~=record.epoch or not handlers[command] then return end
    if record.player~=player or record.descriptor~=player:getDescriptor():getID() or player:isDead() then
        reply(player,a.rid,{ok=false,reason="interrupted"});return
    end
    -- Idempotent replies survive duplicate/retried commands. A checkpoint is
    -- validated by its unit number as well as this request ID.
    if record.cache[a.rid] then reply(player,a.rid,N.copy(record.cache[a.rid]));return end
    local ok,result=pcall(handlers[command],player,a)
    if not ok then
        N.stopFor(player)
        print("[SurvivorMedicine] command failed: "..tostring(result))
        result={ok=false,reason="unavailable"}
    end
    record.cache[a.rid]=N.copy(result);record.order[#record.order+1]=a.rid
    if #record.order>64 then record.cache[table.remove(record.order,1)]=nil end
    reply(player,a.rid,result)
end
function N.serverTick()
    if not M.enabled then return end
    local players=getOnlinePlayers();local present={};local now=clock()
    for i=0,players:size()-1 do
        local player=players:get(i);local id=player:getOnlineID();present[id]=true
        local record=connection(player)
        if record and record.player==player and record.descriptor==player:getDescriptor():getID() then
            if player:isDead() then
                M.Clinic.forgetPlayer(player)
                M.Compensation.forget(player);M.NativeWounds.forget(player)
                ModData.getOrCreate("SurvivorMedicine.Players")[player:getUsername()]=nil
                if record.active and N.sessions[record.active] then cancel(N.sessions[record.active],"interrupted") end
            else
                local nativeReady=true
                if N.nativeBridge and record.saved.injuryPending[record.saved.injurySeq+1] then
                    local ok,err=pcall(drainInjuries,player,record.saved)
                    if not ok then
                        nativeReady=false;M.Compensation.forget(player)
                        if not record.lastInjuryError or now-record.lastInjuryError>=10 then
                            record.lastInjuryError=now;print("[SurvivorMedicine] buffered injury retry failed: "..tostring(err))
                        end
                    end
                end
                if N.nativeBridge and nativeReady then
                    local multiplier=getGameTime():getMultiplier()
                    M.Compensation.tick(player,multiplier)
                    local changed,events=M.NativeWounds.observePlayer(player,M.state(player),M.now(),multiplier,
                        record.nativeInitial and {initial=true} or nil)
                    record.nativeInitial=false
                    if changed then
                        for _,event in ipairs(events or {}) do
                            appendNativeReceipt(record,event.part,event.snapshot)
                        end
                        publish(player)
                    end
                end
            if nativeReady and (not record.lastTick or now-record.lastTick>=.5) then
                record.lastTick=now
                -- Full health clocks remain native-owned until the first hello.
                -- No offline interval is advanced when a player reconnects.
                M.update(player);M.Clinic.tick(player)
                if not N.nativeBridge and record.saved.injuryPending[record.saved.injurySeq+1] then
                    local ok,err=pcall(drainInjuries,player,record.saved)
                    if not ok and (not record.lastInjuryError or now-record.lastInjuryError>=10) then
                        record.lastInjuryError=now;print("[SurvivorMedicine] buffered injury retry failed: "..tostring(err))
                    end
                end
                if not record.lastSend or now-record.lastSend>=1 then
                    record.lastSend=now
                    local parts=player:getBodyDamage():getBodyParts()
                    -- Native 42.21 packet bits include the projected wound
                    -- clocks, health and pain; Knox infection stays native-owned.
                    for index=0,parts:size()-1 do
                        local mask
                        if N.nativeBridge then mask=index==0 and 0x3c3c0dff9cf or 0x1c3c0dff9cf
                        else mask=index==0 and 0x30000400001 or 0x10000400001 end
                        syncBodyPart(parts:get(index),mask)
                    end
                    publish(player)
                end
            end
                if N.nativeBridge and nativeReady then M.Compensation.tick(player,getGameTime():getMultiplier(),true) end
            end
        end
    end
    for _,s in pairs(N.sessions) do if not sessionValid(s) then cancel(s,"interrupted") end end
    for id,record in pairs(N.connections) do
        if not present[id] then
            if record.active and N.sessions[record.active] then disconnectSession(N.sessions[record.active]) end
            M.Clinic.forgetPlayer(record.player)
            M.Compensation.forget(record.player);M.NativeWounds.forget(record.player)
            N.connections[id]=nil;M.runtime[id]=nil
        end
    end
end
Events.OnClientCommand.Add(N.onCommand)
Events.OnTick.Add(N.serverTick)
return M
