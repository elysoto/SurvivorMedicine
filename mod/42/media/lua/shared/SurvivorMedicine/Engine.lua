local M=require "SurvivorMedicine/NativeCompatibility"
require "SurvivorMedicine/ColdCare"
local N=M.Native
local clocks={
    {"deep","getDeepWoundTime","setDeepWoundTime"},
    {"scratch","getScratchTime","setScratchTime"},
    {"cut","getCutTime","setCutTime"},
    {"bite","getBiteTime","setBiteTime"},
    {"burn","getBurnTime","setBurnTime"},
    {"fracture","getFractureTime","setFractureTime"},
    {"bleeding","getBleedingTime","setBleedingTime"},
    {"stitch","getStitchTime","setStitchTime"},
}

function M.capture(part)
    -- HasInjury includes the native cut/bite/scratch/burn/fracture and bullet
    -- checks in Java. Deep/bleeding clocks and glass can be set independently by
    -- mods, so those remain explicit even when the native visual flags are off.
    if not N.read(part,"HasInjury") and N.read(part,"getDeepWoundTime")<=0 and N.read(part,"getBleedingTime")<=0
        and not N.read(part,"haveGlass") and N.read(part,"getStitchTime")<=0 then return end
    local snapshot={health=part:getHealth(),bullet=N.read(part,"haveBullet"),glass=N.read(part,"haveGlass"),
        infection=N.read(part,"getWoundInfectionLevel"),infected=N.read(part,"isInfectedWound"),
        burnWash=N.read(part,"isNeedBurnWash"),covered=N.read(part,"bandaged"),dressingType=N.read(part,"getBandageType"),
        bandageLife=N.read(part,"getBandageLife"),dirty=N.read(part,"isBandageDirty"),splint=N.read(part,"isSplint")}
    local present=snapshot.bullet or snapshot.glass
    for _,c in ipairs(clocks) do
        snapshot[c[1]]=N.read(part,c[2])
        if snapshot[c[1]]>0 then present=true end
    end
    if not present then return end
    -- setHaveBullet(false) generates native deep-wound/bleeding timers. Clear
    -- those AFTER removal. No health, god mode or Knox flags are assigned here.
    if snapshot.bullet then part:setHaveBullet(false,0) end
    if snapshot.glass then part:setHaveGlass(false) end
    for _,c in ipairs(clocks) do part[c[3]](part,0) end
    part:setBleeding(false)
    if snapshot.burn>0 then part:setNeedBurnWash(false); part:setLastTimeBurnWash(0) end
    part:setInfectedWound(false)
    part:setWoundInfectionLevel(0)
    return snapshot
end

function M.importPart(player,state,index,now,daysPerUnit,options)
    local part=player:getBodyDamage():getBodyParts():get(index)
    if M.OnlyCure and M.OnlyCure.installed and M.OnlyCure.isMissing(player,index) then
        M.OnlyCure.clear(player,index);return
    end
    if isClient() and (not M.Net or not M.Net.hasState(player)) then return end
    local s=M.capture(part)
    if not s then return end
    if isClient() then
        M.Net.reportInjury(player,index,s,daysPerUnit,options)
        return
    end
    return M.importSnapshot(player,state,index,s,now,daysPerUnit,options)
end
function M.importSnapshot(player,state,index,s,now,daysPerUnit,options)
    local primary
    local existing=#M.onPart(state,index)>0
    for _,kind in ipairs({"deep","scratch","cut","bite","burn","fracture"}) do
        if s[kind]>0 or (kind=="deep" and (s.bullet or s.glass)) then
            local actual=(kind=="deep" and s.bullet) and "gunshot" or kind
            local severity=M.clamp(s[kind]/40,.6,1.6)
            if actual=="gunshot" then severity=math.max(1,severity) end
            local w=M.add(state,actual,index,severity,now)
            if daysPerUnit and daysPerUnit[kind] and s[kind]>0 then
                w.recoveryDays=s[kind]*daysPerUnit[kind]
            end
            -- Native fragment flags describe the penetrating wound, not every
            -- scratch/cut sharing this body-part snapshot.
            w.retained=kind=="deep" and (s.bullet or s.glass)
            w.debris=kind=="deep" and s.glass
            if actual=="burn" and not s.burnWash then w.burnWashReference=M.burnSeverity(w) end
            w.infection=M.clamp(s.infection/100,0,1)
            if s.infected then w.infection=math.max(.3,w.infection) end
            -- A region's existing native bandage cannot pay for a new wound.
            -- Only an initial native snapshot imports its original dressing.
            if s.covered and not existing then
                w.dressing.kind=s.dressingType=="Base.Bandaid" and "adhesive" or "ordinary"; w.dressing.itemType=s.dressingType
                -- Inverse of our vanilla life projection; never turn a dirty
                -- scenario dressing into a freshly applied sterile bandage.
                w.dressing.clean=s.dirty and .25 or M.clamp(.5+s.bandageLife/60,.5,1)
            end
            if options and options.initial and s.bleeding<=0 then w.clot=1 end
            if s.splint then w.supported=true end
            if s.stitch>0 then w.stages.close=true end
            primary=primary or w
        end
    end
    if not primary and s.bleeding>0 then
        local existing=M.onPart(state,index)
        if #existing>0 then
            local target=existing[1]
            -- TOC's exertion bleed belongs to the surgical stump on this region,
            -- rather than whichever unrelated wound happened to be imported first.
            for _,w in ipairs(existing) do if w.tocStump then target=w;break end end
            target.clot=0
        else primary=M.add(state,"cut",index,1,now) end
    end
    if primary and M.option("ExtendedInjuries") then
        local chance=.12*M.option("Complications")
        if primary.kind=="gunshot" and index>=6 and index<=10 and ZombRand(10000)<chance*10000 then
            M.add(state,"internal",index,.7,now)
        elseif primary.kind=="gunshot" and M.limb(index) and ZombRand(10000)<chance*10000 then
            M.add(state,"joint",index,.7,now)
        elseif primary.kind=="cut" and primary.severity>1.2 and ZombRand(10000)<chance*5000 then
            M.add(state,"avulsion",index,.7,now)
        end
    end
end

function M.straining(player)
    -- Carrying weight at rest is not active exertion. Sleep also excludes
    -- stale movement/animation flags left over from the preceding update.
    if player:isAsleep() then return false end
    local jumping
    if isServer() then jumping=M.runtimeFor(player).jumping
    else
        local queue=ISTimedActionQueue.getTimedActionQueue(player)
        jumping=queue and queue.queue[1] and queue.queue[1].Type=="ISJumpAction"
    end
    local moving=player:isPlayerMoving()
    return (moving and (player:isRunning() or player:isSprinting()
        or player:getInventory():getCapacityWeight()>player:getMaxWeight()))
        or player:isAttacking() or jumping==true or player:getVariableBoolean("ClimbFence")
end

function M.applyBurden(player,state,rt)
    if not rt.painLoaded then
        rt.pain=state.ownedPain or {}; rt.stiffness=state.ownedStiffness or {}
        rt.painLoaded=true
    end
    local pain,stiffness={},{}
    for _,w in ipairs(state.injuries) do
        local def=M.catalog[w.kind]
        local burden=(1-w.progress)*w.severity
        pain[w.part]=(pain[w.part] or 0)+def.pain*burden*M.supportProfile(w).pain+(w.treatmentPain or 0)
        local strain=M.limb(w.part) and def.limbStrain
            or ((def.orthopedic or w.kind=="nerve" or w.kind=="concussion") and 15 or 0)
        if strain>0 then stiffness[w.part]=(stiffness[w.part] or 0)+strain*burden end
    end
    local parts=player:getBodyDamage():getBodyParts()
    for i=0,parts:size()-1 do
        local part=parts:get(i)
        local p=math.min(60,pain[i] or 0)
        local s=math.min(40,stiffness[i] or 0)
        -- Remove only our previous contribution, preserving changes by exercise,
        -- analgesics and other mods instead of resetting native pain each frame.
        part:setAdditionalPain(M.clamp(part:getAdditionalPain()-(rt.pain[i] or 0)+p,0,100))
        -- Injury strain persists until healing reduces it. Native recovery can
        -- consume its previous value, but must not erase an unhealed injury.
        part:setStiffness(M.clamp(part:getStiffness()-(rt.stiffness[i] or 0)+s,s,100))
        rt.pain[i],rt.stiffness[i]=p,s
    end
    state.ownedPain=rt.pain; state.ownedStiffness=rt.stiffness
end

-- Write a native strain floor, rather than an owned temporary contribution.
-- Once released, no floor is applied: Java's ordinary stiffness recovery keeps
-- the accumulated strain, including its normal interaction with exercise.
function M.applyTourniquetStrain(player,state,rt,now)
    local parts=player:getBodyDamage():getBodyParts();local seen={}
    local function apply(index,device)
        if seen[index] or not M.limb(index) then return end
        seen[index]=true
        local part=parts:get(index)
        local strain=math.min(100,math.max(0,now-device.applied))
        local owned=rt.stiffness and rt.stiffness[index] or 0
        local before=part:getStiffness()
        local after=math.min(100,math.max(before,owned+strain))
        part:setStiffness(after)
        M.Cold.record(state,index,before,after,owned)
    end
    for index,device in pairs(state.tourniquets or {}) do apply(index,device) end
    -- The Only Cure's recognized external devices use the same regional clock.
    for _,w in ipairs(state.injuries) do
        if not seen[w.part] then
            local device=M.tourniquet(state,w)
            if device then apply(w.part,device) end
        end
    end
end

function M.isCold(player)
    if isServer() then return M.runtimeFor(player).cold==true end
    return player:getBodyDamage():getThermoregulator():getCoreTemperature()<34
end
function M.wakeForBloodLoss(player,state,rt)
    if not player:isAsleep() or state.blood>=50 then return false end
    local loss=0
    for _,w in ipairs(state.injuries) do
        loss=loss+M.bleedRate(w,rt.pressure==w.id,state)
    end
    -- Saturation alone is not an emergency: compare current flow against actual
    -- refill, including thirst and shock. Controlled wounds permit normal sleep.
    if loss<=M.bloodRecovery(state,{thirst=player:getStats():get(CharacterStat.THIRST)}) then return false end
    player:forceAwake()
    if isServer() then
        local record=M.Net.connections[player:getOnlineID()]
        sendServerCommand(player,"SurvivorMedicine","medicalWake",{player=player:getOnlineID(),epoch=record.epoch})
    end
    M.tell(player,getText("UI_SM_WakeBloodLoss"))
    return true
end
function M.update(player)
    if not M.enabled or not M.authority(player) or player:isDead() then return end
    local state=M.state(player)
    local now=M.now()
    local rt=M.runtimeFor(player)
    local parts=player:getBodyDamage():getBodyParts()
    if M.OnlyCure then M.OnlyCure.sync(player) end
    if not isServer() then for i=0,parts:size()-1 do M.importPart(player,state,i,now) end end
    -- Also check before advancing time: attempting sleep while already losing
    -- blood below the threshold must request a native wake immediately.
    local medicalWake=M.wakeForBloodLoss(player,state,rt)
    local elapsed=math.max(0,now-state.last)
    if elapsed<=0 then return end
    M.extended(player,state,rt,now,elapsed)
    local strain=M.straining(player)
    if strain and state.cells<70 then
        -- Anemia increases expenditure only during exertion. No stamina ceiling,
        -- forced collapse or movement-function replacement competes with HI.
        player:getStats():remove(CharacterStat.ENDURANCE,elapsed/60*(70-state.cells)/70*.04)
        if isServer() then syncPlayerStats(player,SyncPlayerStatsPacket.getBitMaskForStat(CharacterStat.ENDURANCE)) end
    end
    local damage=0
    -- Sleep/fast-forward advances physiology by game time, in bounded one-minute
    -- steps so clotting/antibiotic expiry do not depend on frame rate.
    local cursor=state.last
    while elapsed>0 do
        local dt=math.min(1,elapsed)
        cursor=cursor+dt
        local result=M.step(state,dt,{now=cursor,strain=strain,cold=M.isCold(player),
            thirst=player:getStats():get(CharacterStat.THIRST),
            pressure=rt.pressure,random=function() return ZombRand(1000000)/1000000 end})
        damage=damage+result.damage
        if not medicalWake then medicalWake=M.wakeForBloodLoss(player,state,rt) end
        elapsed=elapsed-dt
    end
    state.last=now
    if damage>0 then player:getBodyDamage():ReduceGeneralHealth(damage) end
    M.applyBurden(player,state,rt)
    M.Cold.tick(player,state,now)
    M.applyTourniquetStrain(player,state,rt,now)
    M.Care.transitions(player,state,rt)
    local warning=M.urgent(state,true)
    if warning and rt.lastWarning~=warning then
        M.tell(player,warning)
    end
    rt.lastWarning=warning
end
return M
