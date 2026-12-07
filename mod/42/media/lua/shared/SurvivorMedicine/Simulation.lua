local M=require "SurvivorMedicine/Infections"
local dressingReduction={none=0,adhesive=.025,ordinary=.05,pressure=.2,packing=.4,temporary=.05}
function M.tourniquet(state,w)
    local device=state and state.tourniquets and state.tourniquets[w.part]
    if device then return device end
    local applied=state and M.OnlyCure and M.OnlyCure.tourniquet(state,w)
    if applied then return {applied=applied,security=1,external=true} end
end
function M.bloodDamage(blood)
    return 10*(math.max(0,25-blood)/25)^3
end

-- Vanilla's last burn wash value is remaining burn severity, not world time.
function M.burnSeverity(w)
    return math.max(0,1-w.progress)*(w.nativeScale or 40*w.severity)
end
function M.burnNeedsWash(w)
    return w.kind=="burn" and w.progress<1 and (w.burnWashReference==nil
        or w.contamination>=.25 or w.burnWashReference-M.burnSeverity(w)>=20)
end

function M.topicalStrength(w,key,now)
    local effect=w.topicals and w.topicals[key]
    if effect and effect.expires>now then return effect.strength end
    return 0
end

function M.poorSurgery(w,key)
    local stage=w.stages[key]
    return type(stage)=="table" and stage.quality~=nil and stage.quality<.4
end
function M.healingQuality(w)
    -- Structural repair and skin closure keep independent, saved grades.
    -- Native-imported stitches are boolean stages with no recorded grade;
    -- ordinary wound quality still applies when no surgical grade is known.
    local quality
    for _,key in ipairs({"repair","close"}) do
        local stage=w.stages[key]
        if type(stage)=="table" and stage.quality~=nil then
            quality=quality and math.min(quality,stage.quality) or stage.quality
        end
    end
    return quality or w.quality
end

function M.unclottedBleed(w)
    if w.stages.repair and w.kind=="internal" then return 0 end
    local rate=w.bleed * M.location(w.part) * (1-w.progress)
    rate=rate*(1+(w.trauma or 0))*(1-.95*(w.controlProgress or 0))
    if w.stages.close then
        if w.emergencyClosed then rate=math.min(rate*(0.14/0.75),w.emergencyCap or rate*(0.14/0.75))
        else rate=rate*.03 end
    end
    return rate
end
function M.clotCapacity(w)
    -- One saved accumulator remains normalized to this wound's nominal flow.
    -- Convert it to a fixed capacity before healing/surgery/dressings, rather
    -- than multiplying whatever flow remains. Existing wound data stays usable.
    return w.bleed*M.location(w.part)*w.clot
end
function M.emergencyClosureCap(w)
    local flow=M.unclottedBleed(w)
    return math.min(flow*(0.14/0.75),math.max(0,flow-M.clotCapacity(w)))
end
function M.bleedRate(w,pressure,state)
    local rate=M.unclottedBleed(w)
    if w.kind=="internal" then return rate*M.option("Bleeding") end
    if w.emergencyClosed and w.stages.close then
        rate=math.max(0,rate-(w.deepClot or 0))
        local device=M.tourniquet(state,w)
        if device then rate=rate*(1-.9*(1-(1-device.security)^2)) end
        return rate*M.option("Bleeding")
    end
    rate=math.max(0,rate-M.clotCapacity(w))
    local d=w.dressing
    -- Dirty affects infection only; loosening and saturation diminish this
    -- wound's dressing capacity, never amplify raw bleeding.
    local integrity=(1-(1-d.security)^2)*(1-M.clamp((d.saturation-.8)/.2,0,1))
    local reduction=dressingReduction[d.kind]*integrity
    if pressure then reduction=reduction+.3 end
    rate=math.max(0,rate-reduction)
    local device=M.tourniquet(state,w)
    if device then rate=rate*(1-.9*(1-(1-device.security)^2)) end
    return rate*M.option("Bleeding")
end
-- Describe the effective external flow, including dressings and held pressure;
-- these display bands never feed back into physiology or treatment eligibility.
function M.bleedingText(player,w)
    local rate=M.bleedRate(w,M.runtimeFor(player).pressure==w.id,M.state(player))
    local band=rate<=0 and "none" or (rate>=.4 and "extreme" or (rate>=.2 and "heavy" or (rate>=.05 and "moderate" or "light")))
    return getText("UI_SM_Bleeding_"..band)
end


-- Pure game-time model. The caller applies ONLY newly incurred physiological
-- damage; no engine health is credited, clamped upward or periodically restored.
-- Blood (volume) the body refills per game minute. Refill is mostly fluid
-- shifting back into the vessels, so it is limited by hydration and falls
-- once circulation is failing (below 50% blood). Pain, exhaustion and hunger
-- are deliberately not inputs: nothing indicates they limit this refill.
-- env.thirst is the 0..1 thirst stat; nil means not thirsty.
function M.bloodRecovery(state,env)
    local hydration=math.max(.1,1-(env.thirst or 0))
    local shock=M.clamp(state.blood/50,.25,1)
    return .25*hydration*shock*M.option("BloodRecovery")
end
function M.step(state,minutes,env)
    local loss,damage=0,0
    local additions={};local tourniquetInjuries={}
    local dressings={}
    -- One device affects a region, even when it covers several separate wounds.
    -- Existing markers also prevent delayed/new wounds duplicating its damage.
    for _,w in ipairs(state.injuries) do if w.tourniquetInjury then tourniquetInjuries[w.part]=true end end
    local now=env.now
    -- Compute flow from one consistent pre-update snapshot. Otherwise healing
    -- an earlier wound changes the dressing share of later wounds in this step.
    local rates={}
    for _,w in ipairs(state.injuries) do rates[w]=M.bleedRate(w,env.pressure==w.id,state) end
    for part,device in pairs(state.tourniquets or {}) do
        if env.strain then device.security=math.max(0,device.security-minutes/1800) end
    end
    local coveredMinutes=M.antibioticMinutes(state,now-minutes,now)
    local antibiotics=coveredMinutes>0
    local infectionMultiplier=M.option("Infection")
    for _,w in ipairs(state.injuries) do
        local def=M.catalog[w.kind]
        local d=w.dressing
        local dressingActive=env.strain and w.progress<.75
        -- Minor superficial wounds tolerate exertion; a stitched laceration
        -- remains vulnerable until its closure has substantially healed.
        local minor=w.kind=="scratch" or (w.kind=="cut" and not w.stages.close)
        local active=dressingActive and not minor
        w.treatmentPain=math.max(0,(w.treatmentPain or 0)-minutes/60)
        w.trauma=math.max(0,(w.trauma or 0)-minutes/14400)
        local rate=rates[w]
        loss=loss+rate*minutes
        if d.kind~="none" then
            local entry=dressings[d]
            if not entry then entry={rate=0,active=false};dressings[d]=entry end
            -- Deep bleeding beneath emergency stitches still costs blood, but
            -- it does not soak the external dressing.
            if not (w.emergencyClosed and w.stages.close) then entry.rate=entry.rate+rate end
            entry.active=entry.active or dressingActive
        end
        local device=M.tourniquet(state,w)
        if device then
            local age=now-device.applied
            if age>90 then w.numbness=M.clamp((w.numbness or 0)+minutes/720,0,1) end
            if age>240 and not w.tourniquetInjury then
                w.tourniquetInjury=true
                if not tourniquetInjuries[w.part] then
                    tourniquetInjuries[w.part]=true
                    table.insert(additions,{kind="nerve",part=w.part,severity=.6})
                end
            end
        else w.numbness=math.max(0,(w.numbness or 0)-minutes/2880) end
        if def.open and not w.stages.close and w.progress<.9 then
            local exposure=d.kind=="none" and .25 or (1-d.clean)*.12
            w.contamination=M.clamp(w.contamination+minutes*exposure/1440*((w.sterileUntil or 0)>now and .35 or 1),0,1)
        end
        M.infectionStep(w,minutes,coveredMinutes,now,infectionMultiplier)
        if w.emergencyClosed and w.stages.close then
            if not device then
                local speed=M.clamp(state.blood/50,.25,1)*(env.strain and .5 or 1)
                local needed=math.max(0,M.unclottedBleed(w)-(w.deepClot or 0))
                w.deepClot=(w.deepClot or 0)+math.min(needed,minutes*.0005*speed)
            end
        elseif def.open and w.bleed>0 and not device and w.kind~="internal" then
            local speed=M.clamp(state.blood/50,.25,1)*(env.strain and not minor and .5 or 1)
            local needed=math.max(0,M.unclottedBleed(w)-M.clotCapacity(w))
            -- Every external wound gains the same absolute bleeding reduction.
            -- Low blood and exertion slow it; flow itself has no cutoff. Stop
            -- adding capacity once sealed, but never discard an existing clot.
            w.clot=w.clot+math.min(needed,minutes*.001*speed)/(w.bleed*M.location(w.part))
        end
        if active then
            -- A hazard is sampled against elapsed GAME time, never per frame.
            local chance=minutes/1440*.12*M.option("Complications")*(1-M.healingQuality(w))
            if env.random()<chance then
                w.clot=math.max(0,w.clot-.2)
                w.progress=math.max(0,w.progress-.01)
                d.security=math.max(0,d.security-.1)
                if w.stages.close then w.stages.close=nil; w.emergencyClosed=nil; w.emergencyCap=nil; w.deepClot=nil; w.reopened=true end
            end
        end
        -- Crash adapters may supply a nominal recovery duration. Do not clamp
        -- this back to severity: doing so would erase small belt reductions.
        local topical=M.topicalStrength(w,"plantain",now)
        if w.kind=="fracture" then topical=topical+M.topicalStrength(w,"comfrey",now) end
        local recovery=M.option("TissueRecovery")/((w.recoveryDays or def.days*w.severity)*1440)
        local care=(w.infection>.5 and .1 or 1)*(active and .35 or 1)
        care=care*(.65+.7*M.healingQuality(w))*(1-.6*(w.trauma or 0))
        -- Deep contamination is a recovery penalty, not a healing or closure
        -- lock. A wound closed without irrigation retains its cleaning need.
        if M.hasInfectionSource(w) then care=care*.1
        elseif def.open and (def.major or w.kind=="bite") and
            ((w.contamination or 0)>.25 or w.irrigationNeeded or (w.cavityOpen and not w.cavityClean)) then
            care=care*.35
        end
        if w.kind=="frostbite" then
            if env.cold then care=0 elseif w.protected then care=care*1.25 end
        end
        if def.major and (w.kind=="internal" or (w.emergencyClosed and w.stages.close)) and not w.stages.repair then care=0 end
        -- Stitches that came apart (strain, rework, or Repair removing
        -- emergency stitches) must be redone before the wound heals.
        if w.reopened and not w.stages.close and M.T.required(w,"close") then care=0 end
        if w.kind=="dislocation" and not w.reduced then care=care*.1 end
        if w.kind=="necrosis" and not w.debrided then care=0 end
        if w.kind=="maggots" and not w.cleaned then care=0 end
        if def.orthopedic and w.supported then care=care*(1+M.supportBenefit(w)*(w.alignmentQuality or 1)) end
        if not w.nativeFracture then
            w.progress=M.clamp(w.progress+minutes*recovery*care*(1+topical),0,1)
        end
        if M.option("ExtendedInjuries") and def.open and w.contamination>.9 and d.kind=="none" and not w.infestationCreated then
            if now-w.created>2880 and env.random()<minutes/1440*.08*M.option("Complications") then
                w.infestationCreated=true
                table.insert(additions,{kind="maggots",part=w.part,severity=1})
            end
        end
        if w.infection>.75 then state.sepsis=M.clamp(state.sepsis+minutes/5760*infectionMultiplier,0,1) end
    end
    -- Each wound's dressing soils, absorbs blood and loosens independently.
    for dressing,entry in pairs(dressings) do
        -- A fresh dressing reaches the dirty threshold (.5) after three days
        -- at rest, or one day of sustained strenuous activity. Saturation is
        -- tracked separately and never adds dirt merely because of bleeding.
        local soilRate=env.strain and 3 or 1
        dressing.clean=M.clamp(dressing.clean-minutes*soilRate/8640,0,1)
        dressing.saturation=M.clamp(dressing.saturation+entry.rate*minutes/(12*M.dressingCapacity(dressing)),0,1)
        if entry.active then dressing.security=M.clamp(dressing.security-minutes/1800,0,1) end
    end
    for _,a in ipairs(additions) do M.add(state,a.kind,a.part,a.severity,now) end
    if antibiotics then
        state.antibioticCourse=state.antibioticCourse+coveredMinutes
        state.sepsis=math.max(0,state.sepsis-coveredMinutes/2880)
        -- Repeated fractional steps can leave residue after 48 covered hours.
        if state.sepsis<1e-9 then state.sepsis=0 end
    elseif now-state.lastDose>M.antibiotics.doseMinutes then
        state.antibioticCourse=math.max(0,state.antibioticCourse-minutes)
    end
    -- Recovery is constant and bleeding fights it: wounds only cost blood once
    -- their combined flow exceeds M.bloodRecovery. Many small wounds and one
    -- deep wound are therefore judged by the same rule, and a stressed body
    -- (thirst, shock) can absorb less. Per-minute rates, so frame rate and
    -- fast-forward cannot change the outcome.
    local oldBlood=state.blood
    local net=loss-M.bloodRecovery(state,env)*minutes
    if net>0 then
        state.blood=math.max(0,oldBlood-net)
        state.cells=math.max(0,state.cells-net*(state.cells/math.max(oldBlood,1)))
    else
        state.blood=math.min(100,oldBlood-net)
    end
    -- RBC reserve regenerates independently. Volume recovery cannot cause new
    -- damage: anemia causes recoverable fatigue, never a dilution death spiral.
    -- Inflammation (hepcidin/cytokines) suppresses red-cell production, so
    -- infection and sepsis slow this, never the volume refill above.
    local worstInfection=0
    for _,w in ipairs(state.injuries) do worstInfection=math.max(worstInfection,w.infection) end
    local production=M.clamp(1-state.sepsis-.5*worstInfection,0,1)
    state.cells=math.min(100,state.cells+minutes/1440*12.5*production*M.option("BloodRecovery"))
    if state.blood<25 then damage=damage+minutes*M.bloodDamage(state.blood) end
    if state.sepsis>.8 then damage=damage+minutes*(state.sepsis-.8)*.3 end
    for i=#state.injuries,1,-1 do
        local w=state.injuries[i]
        if not w.nativeFracture and w.progress>=1 and w.infection<.05 and w.numbness<.01 and not w.retained and not M.hasInfectionSource(w) and not M.tourniquet(state,w) then
            if w.dressing.kind~="none" then
                state.pendingBandageSync=state.pendingBandageSync or {}
                state.pendingBandageSync[w.part]=true
            end
            if w.kind=="fracture" and w.supported then
                state.pendingSplintSync=state.pendingSplintSync or {}
                state.pendingSplintSync[w.part]=true
            end
            M.removeInjury(state,i)
        end
    end
    return {loss=loss,damage=damage}
end

return M
