local M=require "SurvivorMedicine/NativeCompatibility"
require "SurvivorMedicine/ColdCare"
local N=M.Native
local clocks={
    {"deep","getDeepWoundTime","setDeepWoundTime"},
    {"scratch","getScratchTime","setScratchTime"},
    {"cut","getCutTime","setCutTime"},
    {"bite","getBiteTime","setBiteTime"},
    {"burn","getBurnTime","setBurnTime"},
    {"bleeding","getBleedingTime","setBleedingTime"},
    {"stitch","getStitchTime","setStitchTime"},
}

function M.capture(part,includeInfection)
    local nativeInfection=includeInfection and (N.read(part,"getWoundInfectionLevel")>0 or N.read(part,"isInfectedWound"))
    -- HasInjury includes the native cut/bite/scratch/burn/fracture and bullet
    -- checks in Java. Deep/bleeding clocks and glass can be set independently by
    -- mods, so those remain explicit even when the native visual flags are off.
    if not N.read(part,"HasInjury") and N.read(part,"getDeepWoundTime")<=0 and N.read(part,"getBleedingTime")<=0
        and not N.read(part,"haveGlass") and N.read(part,"getStitchTime")<=0 and not nativeInfection then return end
    local snapshot={health=part:getHealth(),fracture=0,bullet=N.read(part,"haveBullet"),glass=N.read(part,"haveGlass"),
        infection=N.read(part,"getWoundInfectionLevel"),infected=N.read(part,"isInfectedWound"),
        burnWash=N.read(part,"isNeedBurnWash"),covered=N.read(part,"bandaged"),dressingType=N.read(part,"getBandageType"),
        bandageLife=N.read(part,"getBandageLife"),dirty=N.read(part,"isBandageDirty"),splint=N.read(part,"isSplint"),
        splintItem=N.read(part,"getSplintItem")}
    local present=snapshot.bullet or snapshot.glass or nativeInfection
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
    -- This is internal clock cleanup, not an external healing setter.
    if N.rawInfectionSetter then N.rawInfectionSetter(part,0) else part:setWoundInfectionLevel(0) end
    return snapshot
end

-- Native fractures remain in Java so the game's own movement, combat and
-- healing calculations see them. The single record per region is only the
-- treatment/UI mirror; the native timer remains the source of truth.
function M.syncNativeFractures(player,state,now)
    local parts=player:getBodyDamage():getBodyParts()
    for index=0,parts:size()-1 do
        local part=parts:get(index)
        local remaining=N.read(part,"getFractureTime")
        local mirror
        for _,w in ipairs(M.onPart(state,index)) do
            if w.kind=="fracture" and w.nativeFracture then mirror=w;break end
        end
        if remaining>0 then
            if not mirror then
                mirror=M.add(state,"fracture",index,math.max(.1,remaining/40),now)
                mirror.nativeFracture=true
                mirror.nativeInitial=remaining
            end
            mirror.nativeInitial=math.max(mirror.nativeInitial or remaining,remaining)
            mirror.progress=M.clamp(1-remaining/mirror.nativeInitial,0,.999999)
            local splinted=N.read(part,"isSplint")
            local factor=N.read(part,"getSplintFactor")
            local item=N.read(part,"getSplintItem")
            if not splinted then
                mirror.supported=false;mirror.supportType=nil;mirror.supportMaterial=nil;mirror.supportMaterials=nil;mirror.supportReturns=nil;mirror.alignmentQuality=nil
                mirror.nativeSupportFactor=nil;mirror.nativeSupportItem=nil
            elseif not mirror.supported then
                mirror.supported=true;mirror.supportType=item;mirror.supportReturns=nil
                mirror.alignmentQuality=.5
                mirror.nativeSupportFactor=factor;mirror.nativeSupportItem=item
            elseif (mirror.nativeSupportFactor and math.abs(factor-mirror.nativeSupportFactor)>.001)
                -- BodyDamage.save writes a nil splint item as an empty string;
                -- loading it must not turn a cloth-only wrap into a splint.
                or (item or "")~=(mirror.nativeSupportItem or "") then
                -- A native action or another mod replaced the support.
                mirror.supportType=item;mirror.supportMaterial=nil;mirror.supportMaterials=nil;mirror.supportReturns=nil
                mirror.alignmentQuality=.5;mirror.nativeSupportFactor=factor;mirror.nativeSupportItem=item
            end
        elseif mirror then
            for i=#state.injuries,1,-1 do
                if state.injuries[i]==mirror then M.removeInjury(state,i);break end
            end
        end
    end
end

function M.importPart(player,state,index,now,daysPerUnit,options)
    local part=player:getBodyDamage():getBodyParts():get(index)
    if M.OnlyCure and M.OnlyCure.installed and M.OnlyCure.isMissing(player,index) then
        M.OnlyCure.clear(player,index);return
    end
    if isClient() and M.Net and M.Net.hasState(player) then
        local record=M.Net.clients[player:getPlayerNum()]
        if record and record.nativeBridge then return M.Net.observeNative(player,index,state,daysPerUnit,options) end
    end
    -- The native bridge owns the clocks in single-player. On multiplayer
    -- clients, the negotiated transport observes rather than clears them.
    if M.NativeWounds and not isClient() and not isServer() then
        local opts=options or {}
        if daysPerUnit then
            opts={initial=opts.initial,forceDamage=opts.forceDamage,daysPerUnit=daysPerUnit}
        end
        return M.NativeWounds.observeOne(player,state,index,now,getGameTime():getMultiplier(),opts)
    end
    if isClient() and (not M.Net or not M.Net.hasState(player)) then return end
    local existingOpen=false
    for _,w in ipairs(M.onPart(state,index)) do if M.catalog[w.kind].open then existingOpen=true;break end end
    local s=M.capture(part,existingOpen)
    if not s then return end
    if isClient() then
        M.Net.reportInjury(player,index,s,daysPerUnit,options)
        return
    end
    return M.importSnapshot(player,state,index,s,now,daysPerUnit,options)
end
local nativeSplints={['Base.Splint']=true,['Base.Plank']=true,['Base.TreeBranch2']=true,
    ['Base.WoodenStick2']=true,['Base.TreeBranch']=true,['Base.WoodenStick']=true}
local function nativeSplintMetadata(w,item)
    -- Native splint factors use a different scale; .5 matches the existing
    -- neutral recovery benefit for imported supports.
    w.alignmentQuality=.5
    -- Never turn an arbitrary client-provided item ID into loot.
    if nativeSplints[item] then
        w.supportType=item
        w.supportReturns={item}
        if item~="Base.Splint" then w.supportReturns[#w.supportReturns+1]="Base.RippedSheets" end
    end
end
function M.upgradeImportedSplints(player,state)
    local claimed={}
    for _,w in ipairs(state.injuries) do
        if w.kind=="fracture" and w.supported and (w.supportType or w.supportReturns) then claimed[w.part]=true end
    end
    for _,w in ipairs(state.injuries) do
        if w.kind=="fracture" and w.supported and w.alignmentQuality==nil and w.supportType==nil then
            local part=player:getBodyDamage():getBodyParts():get(w.part)
            if N.read(part,"isSplint") then
                nativeSplintMetadata(w,not claimed[w.part] and N.read(part,"getSplintItem") or nil)
                claimed[w.part]=true
            end
        end
    end
end
-- Apply the narrow set of native treatment effects used by registered healing
-- callbacks. The same operation runs locally and on multiplayer authority.
function M.nativeEffectTargets(state,index,effect)
    local targets={}
    local herbal=effect=="plantain" or effect=="comfrey" or effect=="garlic"
    for _,w in ipairs(M.onPart(state,index)) do
        if herbal or w.kind=="burn" then
            targets[#targets+1]={id=w.id,scale=(w.nativeFracture and w.nativeInitial) or w.nativeScale or 40*w.severity,
                contamination=w.contamination or 0}
        end
    end
    return targets
end
function M.applyNativeEffect(state,index,effect,value,now,targets)
    local applied=false
    local expected
    if targets then expected={};for _,target in ipairs(targets) do expected[target.id]=target end end
    for _,w in ipairs(M.onPart(state,index)) do
        local target=expected and expected[w.id]
        local matches=not expected or (target
            and math.abs(((w.nativeFracture and w.nativeInitial) or w.nativeScale or 40*w.severity)-target.scale)<=.001
            and ((effect~="burnClean" and effect~="burnReference")
                or (w.contamination or 0)<=target.contamination+.001))
        if matches and (effect=="plantain" or effect=="comfrey" or effect=="garlic") then
            w.topicals=w.topicals or {}
            w.topicals[effect]={strength=M.clamp(value/100,0,1),expires=now+720}
            applied=true
        elseif matches and w.kind=="burn" then
            if effect=="burnClean" then
                w.burnWashReference=M.burnSeverity(w);w.contamination=math.min(w.contamination,.24);applied=true
            elseif effect=="burnDirty" then w.burnWashReference=nil;applied=true
            elseif effect=="burnReference" and value>0 then w.burnWashReference=value;applied=true end
        end
    end
    return applied
end
function M.importSnapshot(player,state,index,s,now,daysPerUnit,options)
    if s.infectionDelta~=nil then N.adjustInfection(state,index,s.infectionDelta,s.infectionTargets);return end
    if s.timerDelta~=nil then N.adjustTimer(state,index,s.timerGetter,s.timerDelta,s.timerWound,s.timerScale);return end
    if s.healingEffect~=nil then M.applyNativeEffect(state,index,s.healingEffect,s.effectValue,now,s.effectTargets);return end
    if s.fractureUpdate~=nil then
        local part=player:getBodyDamage():getBodyParts():get(index)
        local current=N.read(part,"getFractureTime")
        -- A delayed client report must never shorten a newer server fracture.
        if s.fractureUpdate>current then
            part:setFractureTime(s.fractureUpdate)
            -- The authoritative state update reaches the owner through the
            -- mod's max-only projection. A native fracture packet could arrive
            -- after another local hit and overwrite that newer fracture.
        end
        return
    end
    local primary,dressingTarget
    local prior=M.onPart(state,index)
    local existingOpen=false
    for _,w in ipairs(prior) do if M.catalog[w.kind].open then existingOpen=true;break end end
    local stitchImported=false
    for _,kind in ipairs({"deep","scratch","cut","bite","burn"}) do
        if s[kind]>0 or (kind=="deep" and (s.bullet or s.glass)) then
            local actual=(kind=="deep" and s.bullet) and "gunshot" or kind
            local severity=M.clamp(s[kind]/40,.6,1.6)
            if actual=="gunshot" then severity=math.max(1,severity) end
            local recoveryDays=daysPerUnit and daysPerUnit[kind] and s[kind]>0 and s[kind]*daysPerUnit[kind] or nil
            local w=M.add(state,actual,index,severity,now,recoveryDays and {recoveryDays=recoveryDays} or nil)
            -- Native fragment flags describe the penetrating wound, not every
            -- scratch/cut sharing this body-part snapshot.
            w.retained=w.retained or (kind=="deep" and (s.bullet or s.glass))
            if kind=="deep" and s.bullet then w.debris=false
            elseif kind=="deep" and s.glass then w.debris=true end
            if actual=="burn" and not s.burnWash then w.burnWashReference=M.burnSeverity(w) end
            w.infection=math.max(w.infection or 0,M.clamp(s.infection/100,0,1))
            if s.infected then w.infection=math.max(.3,w.infection) end
            -- Vanilla stores one regional dressing; assign it to the strongest
            -- imported open wound instead of duplicating its materials.
            if M.catalog[actual].open and (not dressingTarget or w.bleed>dressingTarget.bleed) then dressingTarget=w end
            if options and options.initial and s.bleeding<=0 then w.clot=1 end
            if (kind=="deep" or kind=="cut") and s.stitch>0 and not stitchImported then
                if M.catalog[w.kind].major and not w.stages.repair then w.emergencyCap=M.emergencyClosureCap(w);w.deepClot=0;w.emergencyClosed=true end
                w.stages.close=true;stitchImported=true
            end
            -- Native has independent bullet and glass flags but only one
            -- deep-wound timer. Preserve both fragments as distinct detailed
            -- wound types instead of silently converting the bullet to glass.
            if kind=="deep" and s.bullet and s.glass then
                local shard=M.add(state,"deep",index,severity,now,{retained=true,debris=true,recoveryDays=recoveryDays})
                shard.retained=true;shard.debris=true
                shard.infection=math.max(shard.infection or 0,M.clamp(s.infection/100,0,1),s.infected and .3 or 0)
                if options and options.initial and s.bleeding<=0 then shard.clot=1 end
                if not dressingTarget or shard.bleed>dressingTarget.bleed then dressingTarget=shard end
            end
            primary=primary or w
        end
    end
    if not primary and s.bleeding>0 then
        local existing=M.onPart(state,index)
        local target
        for _,w in ipairs(existing) do
            if M.catalog[w.kind].open and (w.bleed or 0)>0 then target=w;break end
        end
        if target then
            -- TOC's exertion bleed belongs to the surgical stump on this region,
            -- rather than whichever unrelated wound happened to be imported first.
            for _,w in ipairs(existing) do
                if w.tocStump and M.catalog[w.kind].open and (w.bleed or 0)>0 then target=w;break end
            end
            target.clot=0
            target.infection=math.max(target.infection,M.clamp(s.infection/100,0,1),s.infected and .3 or 0)
        else
            primary=M.add(state,"cut",index,1,now);dressingTarget=primary
            primary.infection=math.max(M.clamp(s.infection/100,0,1),s.infected and .3 or 0)
        end
    end
    -- Native state may change without a new injury timer. Attribute one
    -- regional infection/stitch update to the most serious eligible existing
    -- wound; never create a second injury or copy treatment to every wound.
    if not primary and #prior>0 then
        local infectious
        for _,w in ipairs(prior) do
            if M.catalog[w.kind].open and (not infectious or w.bleed>infectious.bleed) then infectious=w end
        end
        if infectious and s.bleeding<=0 then infectious.infection=math.max(infectious.infection,M.clamp(s.infection/100,0,1),s.infected and .3 or 0) end
    end
    -- A newly imported deep wound/cut already owns the regional stitch. If
    -- this snapshot only brought another kind of injury, apply it to one
    -- eligible pre-existing wound instead, including avulsions.
    if s.stitch>0 and not stitchImported then
        local stitchable
        for _,w in ipairs(prior) do
            if (w.kind=="deep" or w.kind=="gunshot" or w.kind=="cut" or w.kind=="avulsion") and not w.stages.close
                and (not stitchable or w.bleed>stitchable.bleed) then stitchable=w end
        end
        if stitchable then
            -- Native closure replaces unfinished procedure work; consumed supplies
            -- remain spent, but the obsolete partial procedure cannot resume.
            if stitchable.procedures then stitchable.procedures.close=nil end
            if M.catalog[stitchable.kind].major and not stitchable.stages.repair then stitchable.emergencyCap=M.emergencyClosureCap(stitchable);stitchable.deepClot=0;stitchable.emergencyClosed=true end
            stitchable.stages.close=true
            stitchable.reopened=false;stitchable.cavityOpen=nil;stitchable.cavityClean=nil
        end
    end
    -- Do not copy an existing region's native dressing onto a new wound.
    if dressingTarget and s.covered and not existingOpen and not (state.pendingBandageSync and state.pendingBandageSync[index]) then
        local d=dressingTarget.dressing
        local itemType=s.dressingType
        if itemType and not M.dressingClothReturns[itemType] and M.dressingClothReturns["Base."..itemType] then itemType="Base."..itemType end
        d.kind=(itemType=="Base.Bandaid" or itemType=="Bandaid") and "adhesive" or "ordinary"
        d.itemType=itemType
        d.clean=s.dirty and .25 or M.clamp(.5+s.bandageLife/60,.5,1)
        -- Only known reusable cloth has a safe return identity; unknown mod
        -- dressings and adhesive strips are never guessed or duplicated.
        if itemType and M.dressingClothReturns[itemType] then d.materials={[itemType]=1} end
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
        if not w.nativeFracture then
            -- Native wound clocks now supply their own pain in single-player.
            -- Keep explicit procedure pain, but do not add a second copy of
            -- the same injury's baseline pain on top of vanilla's calculation.
            local nativePain=M.NativeWounds and not isClient()
                and (not isServer() or (M.Net and M.Net.nativeBridge)) and def.open
            local baseline=nativePain and 0 or def.pain*burden*M.supportProfile(w).pain
            pain[w.part]=(pain[w.part] or 0)+baseline+(w.treatmentPain or 0)
        end
        local strain=not w.nativeFracture and (M.limb(w.part) and def.limbStrain
            or ((def.orthopedic or w.kind=="nerve" or w.kind=="concussion") and 15 or 0)) or 0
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
-- Only reconcile regions whose own dressed injury just healed. Never overwrite
-- native trauma that has not yet been imported, including on multiplayer clients.
function M.reconcileHealedBandages(player,state)
    for index in pairs(state.pendingBandageSync or {}) do
        local part=player:getBodyDamage():getBodyParts():get(index)
        local native=N.read(part,"haveBullet") or N.read(part,"haveGlass")
        for _,clock in ipairs(clocks) do if N.read(part,clock[2])>0 then native=true;break end end
        if not native then
            M.T.syncBandage(player,state,index)
            state.pendingBandageSync[index]=nil
        end
    end
    for index in pairs(state.pendingSplintSync or {}) do
        local part=player:getBodyDamage():getBodyParts():get(index)
        -- A new, not-yet-imported fracture may have its own native splint.
        if N.read(part,"getFractureTime")<=0 then
            local supported=false
            for _,w in ipairs(M.onPart(state,index)) do
                if w.supported and M.catalog[w.kind].orthopedic then supported=true;break end
            end
            if not supported then part:setSplint(false,0);part:setSplintItem(nil) end
            state.pendingSplintSync[index]=nil
        end
    end
end
function M.update(player)
    if not M.enabled or not M.authority(player) or player:isDead() then return end
    local state=M.state(player)
    local now=M.now()
    local rt=M.runtimeFor(player)
    local parts=player:getBodyDamage():getBodyParts()
    if M.OnlyCure then M.OnlyCure.sync(player) end
    M.syncNativeFractures(player,state,now)
    if not isServer() then for i=0,parts:size()-1 do M.importPart(player,state,i,now) end end
    M.upgradeImportedSplints(player,state)
    M.reconcileHealedBandages(player,state)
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
    M.reconcileHealedBandages(player,state)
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
