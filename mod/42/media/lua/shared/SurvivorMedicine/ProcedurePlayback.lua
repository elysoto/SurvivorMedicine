-- Presentation-only timeline for automatic procedure illustrations.
-- It never commits care, consumes supplies or reports scores.
local M=require "SurvivorMedicine/Procedures"
local P = M.P

local phases = {
    suture={"place","pass","tighten"},
    control={"clamp","pass","tighten"},
    repair={"align","pass","tighten"},
    extract={"descend","grip","withdraw"},
    clean={"irrigate"},
    debride={"cut","remove"},
    drain={"incise","drain","wick"},
    reduce={"traction","alignment","seating"},
    fracture={"align","support","secure"},
    isolate={"cut","lift","transfer"},
    test={"compare"},
}

-- The same normalized position always produces the same frame, so a hidden
-- or reopened window cannot influence procedure progress or change results.
function P.playbackFrame(kind, progress, units)
    local names=phases[kind]
    if not names then return nil end
    progress=M.clamp(tonumber(progress) or 0,0,1)
    units=math.max(1,math.floor(tonumber(units) or 1))
    local scaled=progress*units
    local unit=math.min(units,math.floor(scaled)+1)
    local within=progress>=1 and 1 or scaled-math.floor(scaled)
    local phasePosition=within*#names
    local index=math.min(#names,math.floor(phasePosition)+1)
    local fraction=within>=1 and 1 or phasePosition-math.floor(phasePosition)
    return {kind=kind,unit=unit,total=units,phase=names[index],phaseIndex=index,
        phaseProgress=fraction,unitProgress=within,progress=progress}
end

-- Treatment checkpoints and presentation use a common normalized timeline,
-- but only the authority may commit a checkpoint. `completed` is counted at
-- the start of the action, so already-paid work is never scheduled again.
function P.playbackPlan(stages)
    local plan={stages={},total=0,originalTotal=0}
    for _,stage in ipairs(stages or {}) do
        local total=math.max(0,math.floor(tonumber(stage.total) or 0))
        local completed=M.clamp(math.floor(tonumber(stage.completed) or 0),0,total)
        local pending=total-completed
        plan.originalTotal=plan.originalTotal+total
        if pending>0 then
            plan.stages[#plan.stages+1]={kind=stage.kind,total=total,completed=completed,pending=pending}
            plan.total=plan.total+pending
        end
    end
    return plan
end

-- Read only: menu previews must not create or mutate saved procedure work.
function P.automaticTreatmentPlan(w,key)
    local kind=w and P.kind(w,key)
    if not kind then return nil end
    local stages={}
    local function add(workKey,workKind)
        local work=w.procedures and w.procedures[workKey]
        if work and #work.units>=work.total then work=nil end
        local total=work and work.total or P.count(w,workKind)
        -- These legacy procedures are normalized by P.work before use.
        -- Mirror that normalization without changing saved data during previews.
        if work and (workKind=="clean" or workKind=="extract" or workKind=="debride" and w.kind=="burn" and not work.burnCut) then
            work=nil;total=1
        end
        -- New wound and burn debridement, irrigation and extraction each
        -- commit once; preserve a pre-existing saved procedure's real count.
        if not work and (workKind=="debride" or workKind=="clean" or workKind=="extract") then total=1 end
        stages[#stages+1]={kind=workKind,total=total,completed=work and #work.units or 0}
    end
    if key=="repair" and w.stages.control then
        local repair=w.procedures and w.procedures.repair
        local completed=repair and #repair.units<repair.total and repair.combinedControlTotal
        if completed and completed>0 then stages[#stages+1]={kind="control",total=completed,completed=completed} end
    elseif key=="repair" then
        local prior=w.procedures and w.procedures.control
        if M.T.required(w,"control") or prior and #prior.units>0 and #prior.units<prior.total then
            add("control","control")
        end
    end
    add(key,kind)
    return P.playbackPlan(stages)
end

function P.playbackRemaining(plan)
    if not plan or not plan.originalTotal or plan.originalTotal<1 then return 1 end
    return plan.total/plan.originalTotal
end

function P.playbackDue(plan,progress)
    if not plan or plan.total<1 then return 0 end
    local value=M.clamp(tonumber(progress) or 0,0,1)
    return math.min(plan.total,math.floor(value*plan.total+0.0000001))
end

function P.playbackStage(plan,ordinal)
    if not plan or ordinal<1 or ordinal>plan.total then return nil end
    local offset=ordinal
    for _,stage in ipairs(plan.stages) do
        if offset<=stage.pending then return stage.kind,stage.completed+offset end
        offset=offset-stage.pending
    end
end

-- Presentation stays on the authoritative unit until its checkpoint is
-- acknowledged. A delayed multiplayer reply must never depict unpaid work as
-- finished, nor is a slow UI frame allowed to skip a milestone.
function P.playbackPosition(plan,progress,completed)
    if not plan or plan.total<1 then return nil end
    completed=M.clamp(math.floor(tonumber(completed) or 0),0,plan.total)
    if completed>=plan.total then return nil end
    local kind,unit=P.playbackStage(plan,completed+1)
    local fraction=M.clamp((tonumber(progress) or 0)*plan.total-completed,0,1)
    return {kind=kind,unit=unit,unitProgress=fraction}
end

local function interpolate(a,b,t)
    return {x=a.x+(b.x-a.x)*t,y=a.y+(b.y-a.y)*t}
end

-- Update only the transient illustration. Never call a game input handler,
-- scoring callback, supply operation or authoritative checkpoint here.
function P.playbackPose(logic,position)
    if not logic or not position or not logic.work or logic.work.kind~=position.kind
        or logic.unit~=position.unit or logic.done then return false end
    local f=M.clamp(position.unitProgress or 0,0,1)
    local k=logic.work.kind
    local points=logic.points
    logic.time=f*3;logic.held=true
    if k=="extract" then
        local withdrawal=f>=.5
        local t=withdrawal and (1-(f-.5)*2) or f*2
        logic.phase=withdrawal and "withdraw" or "descend"
        logic.routeProgress=t
        logic.toolTip=logic:extractionPoint(1,t)
        logic.gripAngle=logic:extractionAngle(1,t)
        logic.fragment=withdrawal and logic.toolTip or logic:extractionPoint(1,1)
    elseif k=="suture" or k=="control" or k=="repair" then
        if f<1/3 then
            logic.phase="place"
            if k=="control" then logic.toolAngle=0;logic.tip=logic:controlHandle(0)
            elseif k=="repair" then logic.tip=interpolate(points[1],points[2],f*3)
            else logic.tip=points[1] end
        elseif f<2/3 then
            logic.phase=k=="repair" and "secure" or (k=="control" and "ligate" or "trace")
            logic.traceProgress=(f-1/3)*3;logic.tip=logic:route(logic.traceProgress)
        else
            logic.phase="tension";logic.tension=(f-2/3)*1.8;logic.tip=points[2]
        end
    elseif k=="clean" then
        logic.cleanPressure=.55
        for i=1,#points do logic.cleanLoads[i]=1-M.clamp(f*#points-(i-1),0,1) end
        local index=math.min(#points,math.floor(f*#points)+1)
        if points[index] then logic.tip=points[index] end
    elseif k=="debride" and logic.burn then
        local pieces=logic.burn.pieces
        local index=math.min(#pieces,math.floor(f*#pieces)+1)
        for i,piece in ipairs(pieces) do
            piece.removed=i<index;piece.removedAt=piece.removed and logic.time-1 or nil
        end
        local active=pieces[index]
        if active and active.stations and #active.stations>0 then
            local station=math.min(#active.stations,math.floor((f*#pieces-math.floor(f*#pieces))*#active.stations)+1)
            logic.tip=active.stations[station]
        end
    elseif k=="reduce" then
        logic.reductionPoint=P.reductionPoint(logic.work,logic.unit,f)
        logic.tip=logic.reductionPoint
    elseif k=="drain" then
        if logic.unit==2 then logic.phase="drain";logic.drainProgress=f end
        logic.tip=interpolate(points[1],points[2],f)
    elseif k=="isolate" then
        if logic.unit==1 then
            logic.cutSweep=f*math.pi*2;logic.cutDirection=1
            logic.tip=P.colonyCut(logic.work,f)
        else logic.tip=logic:route(f) end
    elseif k=="test" then
        logic.phase="tension"
        local reference=logic:assayReference(logic.unit)
        logic.tension=.1+(reference-.1)*f
    elseif k=="fracture" then
        -- The support sequence is one continuous illustration, not four
        -- independently dragged bone fragments and placement targets.
        logic.fractureAnimation=M.clamp((logic.unit-1+f)/logic.work.total,0,1)
        logic.toolAngle=0
        if points[2] then logic.tip=interpolate(points[1],points[2],f) end
        logic.tension=f*.6
    elseif points[1] and points[2] then
        logic.tip=interpolate(points[1],points[2],f)
    end
    return true
end

-- A narrow server-generated variation keeps preparation/First Aid dominant.
-- No client-supplied score participates in an automatic treatment's outcome.
function P.automaticQuality(preparation,roll)
    local chance=M.clamp(tonumber(roll) or .5,0,1)
    return M.clamp((tonumber(preparation) or .5)+(chance-.5)*.12,.05,1)
end

function P.qualityLabel(value)
    if value>=.85 then return getText("UI_SM_QualityExcellent") end
    if value>=.65 then return getText("UI_SM_QualityGood") end
    if value>=.4 then return getText("UI_SM_QualityFair") end
    return getText("UI_SM_QualityPoor")
end

return M
