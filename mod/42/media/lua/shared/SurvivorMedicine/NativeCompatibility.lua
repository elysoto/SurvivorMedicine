local M=require "SurvivorMedicine/Simulation"
local N={installed=false}
M.Native=N

-- The Lua-facing view can describe our wounds without writing Java's injury
-- clocks. Java DamageUpdate must continue to see cleared clocks, otherwise
-- vanilla health loss and healing run in parallel with our physiology.
local getters={"HasInjury","getDeepWoundTime","getScratchTime","getCutTime","getBiteTime",
    "getBurnTime","getFractureTime","getBleedingTime","getStitchTime","haveBullet","haveGlass",
    "isDeepWounded","deepWounded","scratched","isCut","bitten","isBurnt","bleeding","stitched",
    "bandaged","isBandageDirty","getBandageLife","isSplint","getSplintFactor","getSplintItem",
    "isInfectedWound","getWoundInfectionLevel","getBandageType","getBandageNeededDamageLevel","isNeedBurnWash","getLastTimeBurnWash","getPlantainFactor","getGarlicFactor","getComfreyFactor"}
local injuryClocks={scratch="getScratchTime",cut="getCutTime",bite="getBiteTime",burn="getBurnTime",
    fracture="getFractureTime",deep="getDeepWoundTime",gunshot="getDeepWoundTime",avulsion="getCutTime"}

function N.read(part,name,...)
    -- Before hooks are installed these are ordinary native calls. Afterwards
    -- injury import MUST use the saved functions, never the projected getters:
    -- otherwise the importer would turn its own read model into new wounds.
    local fn=N.part and N.part[name] or part[name]
    return fn(part,...)
end

-- Our own health display keeps native health separate from the blood bars.
function N.health(damage)
    if not M.option("ReportBloodAsHealth") then return damage:getHealth() end
    local read=N.body and N.body.getHealth or damage.getHealth
    return read(damage)
end

local function owned(object)
    if not M.enabled then return end
    local player=object:getParentChar()
    if not player or not instanceof(player,"IsoPlayer") or not (isServer() or player:isLocalPlayer() or (M.Net and M.Net.hasState(player))) then return end
    local state=player:getModData().SurvivorMedicine
    if state then return player,M.state(player) end
end

local function timer(w)
    -- A vanilla-style remaining-severity value, not our game-minute healing
    -- duration. Consumers commonly test >0 or derive a relative injury burden.
    return math.max(0,1-w.progress)*40*w.severity
end

function N.project(state,index)
    local view={HasInjury=false,getDeepWoundTime=0,getScratchTime=0,getCutTime=0,getBiteTime=0,
        getBurnTime=0,getFractureTime=0,getBleedingTime=0,getStitchTime=0,haveBullet=false,haveGlass=false,
        isDeepWounded=false,deepWounded=false,scratched=false,isCut=false,bitten=false,isBurnt=false,
        bleeding=false,stitched=false,bandaged=false,isBandageDirty=false,getBandageLife=0,
        isSplint=false,getSplintFactor=0,isInfectedWound=false,getWoundInfectionLevel=0,
        isNeedBurnWash=false,getLastTimeBurnWash=0,getPlantainFactor=0,getGarlicFactor=0,getComfreyFactor=0}
    for _,w in ipairs(state.injuries) do
        if w.part==index then
            view.HasInjury=true
            if w.topicals then
                local now=M.now()
                for key,getter in pairs({plantain="getPlantainFactor",garlic="getGarlicFactor",comfrey="getComfreyFactor"}) do
                    view[getter]=math.max(view[getter],M.topicalStrength(w,key,now)*100)
                end
            end
            local remaining=timer(w)
            local field=injuryClocks[w.kind]
            if w.kind=="burn" and remaining>=view.getBurnTime then
                view.getLastTimeBurnWash=w.burnWashReference or 0
            end
            if w.kind=="burn" then view.isNeedBurnWash=view.isNeedBurnWash or M.burnNeedsWash(w) end
            if field then view[field]=math.max(view[field],remaining) end
            if w.retained then
                if w.debris then view.haveGlass=true else view.haveBullet=true end
            end
            if w.stages.close and remaining>0 then view.getStitchTime=math.max(view.getStitchTime,remaining) end
            local bleed=M.bleedRate(w,false,state)
            -- External readers cannot bandage internal bleeding. Keep that
            -- distinction rather than projecting it as a fresh surface wound.
            if not M.catalog[w.kind].internal and bleed>.001 then
                view.getBleedingTime=math.max(view.getBleedingTime,bleed*40)
            end
            view.getWoundInfectionLevel=math.max(view.getWoundInfectionLevel,w.infection*100)
            if w.supported and M.supportProfile(w).rigid and M.catalog[w.kind].orthopedic and remaining>0 then
                view.isSplint=true
                view.getSplintFactor=math.max(view.getSplintFactor,w.alignmentQuality or 1)
                view.getSplintItem=w.supportType or view.getSplintItem
            end
        end
    end
    view.isDeepWounded=view.getDeepWoundTime>0; view.deepWounded=view.isDeepWounded
    view.scratched=view.getScratchTime>0; view.isCut=view.getCutTime>0
    view.bitten=view.getBiteTime>0; view.isBurnt=view.getBurnTime>0
    view.bleeding=view.getBleedingTime>0; view.stitched=view.getStitchTime>0
    view.isInfectedWound=view.getWoundInfectionLevel>=30
    for key,value in pairs(M.bandageView(state,index)) do view[key]=value end
    return view
end

local function combine(name,native,view)
    local projected=view[name]
    if name=="bandaged" then return projected end
    if (name=="isNeedBurnWash" or name=="getLastTimeBurnWash") and view.isBurnt then return projected end
    if name=="isBandageDirty" and view.bandaged then return projected end
    if name=="isSplint" then return projected end
    if name=="getSplintFactor" then return projected end
    if type(projected)=="boolean" then return native or projected end
    if type(projected)=="number" then
        if name=="getBandageLife" and view.bandaged then return projected end
        return math.max(native,projected)
    end
    if name=="getBandageType" and view.bandaged then return projected or native end
    if name=="getSplintItem" then
        if view.isSplint then return projected or native end
        return nil
    end
    return native
end

-- Native infection is a region-wide value. A reduction applies the same
-- absolute change to each open wound, preserving their relative infection.
function N.adjustInfection(state,index,delta)
    for _,w in ipairs(M.onPart(state,index)) do
        if M.catalog[w.kind].open then w.infection=M.clamp(w.infection+delta/100,0,1) end
    end
end
local function reset(player,index)
    local state=player:getModData().SurvivorMedicine
    if not state then return end
    local rt=M.runtimeFor(player)
    local action=rt.action
    local target=action and M.find(state,action.id)
    if action and (index==nil or (target and target.part==index)) then action:forceStop() end
    local pressure=rt.pressure and M.find(state,rt.pressure)
    if index==nil or (pressure and pressure.part==index) then rt.pressure=nil;rt.pressureOwner=nil end
    if index==nil then
        for i=#state.injuries,1,-1 do M.removeInjury(state,i) end
        state.tourniquets={};state.examined={}; state.blood=100; state.cells=100; state.sepsis=0
        state.doses={}; state.lastDose=-100000; state.antibioticCourse=0; state.coldExposure=0
        state.cooling={};state.tourniquetStrain={}
        state.ownedPain={}; state.ownedStiffness={}; state.last=M.now()
        rt.pain={}; rt.stiffness={}; rt.health={}; rt.impact=nil
    else
        if state.cooling then state.cooling[index]=nil end
        if state.tourniquetStrain then state.tourniquetStrain[index]=nil end
        if state.tourniquets then state.tourniquets[index]=nil end
        for i=#state.injuries,1,-1 do
            local w=state.injuries[i]
            if w.part==index then M.removeInjury(state,i) end
        end
        if state.ownedPain then state.ownedPain[index]=nil end
        if state.ownedStiffness then state.ownedStiffness[index]=nil end
        rt.pain[index]=nil; rt.stiffness[index]=nil
        if rt.health then rt.health[index]=100 end
    end
    rt.lastWarning=nil; rt.warningTime=nil
    -- Native RestoreToFullHealth already clears pain/stiffness. Retire our
    -- bookkeeping too, so the next update cannot subtract a stale contribution.
    -- Keep IDs monotonic, medical knowledge, culture locations and UI settings.
    local info=not isServer() and getPlayerInfoPanel(player:getPlayerNum())
    -- Healing can run before our UI hooks install; this method is native.
    if info and info.healthView and info.healthView.listbox then info.healthView:updateBodyPartList() end
end

function N.install(player)
    if N.installed or not M.enabled or not (isServer() or player:isLocalPlayer() or (M.Net and M.Net.hasState(player))) then return end
    local body=player:getBodyDamage()
    local parts=body:getBodyParts()
    local methods=getmetatable(parts:get(0)).__index
    local bodyMethods=getmetatable(body).__index
    N.part={}
    for _,name in ipairs(getters) do
        assert(type(methods[name])=="function","Survivor Medicine: missing BodyPart getter "..name)
        N.part[name]=methods[name]
    end
    -- Java convenience methods call Java directly, bypassing Lua BodyPart
    -- shadows. Rebuild their read results from the same Lua-facing parts so
    -- flags, counts and direct BodyPart reads cannot disagree.
    local bodyFlags={IsBandaged="bandaged",IsDeepWounded="deepWounded",IsBitten="bitten",
        IsBleeding="bleeding",IsScratched="scratched",IsCut="isCut",IsStitched="stitched",
        IsWounded="deepWounded",doesBodyPartHaveInjury="HasInjury"}
    local function bodyPart(damage,index)
        if type(index)=="number" then return damage:getBodyParts():get(index) end
        return damage:getBodyPart(index)
    end
    N.body={}
    local function hook(name,read)
        local original=bodyMethods[name]
        assert(type(original)=="function","Survivor Medicine: missing BodyDamage getter "..name)
        N.body[name]=original
        bodyMethods[name]=function(damage,...)
            if not owned(damage) then return original(damage,...) end
            return read(damage,...)
        end
    end
    for _,name in ipairs({"getHealth","getOverallBodyHealth"}) do
        hook(name,function(damage)
            local health=N.body[name](damage)
            if not M.option("ReportBloodAsHealth") then return health end
            local _,state=owned(damage)
            return math.min(health,state.blood)
        end)
    end
    for name,getter in pairs(bodyFlags) do
        hook(name,function(damage,index) return bodyPart(damage,index)[getter](bodyPart(damage,index)) end)
    end
    local function anyOrCount(damage,getter,count)
        local result=0; local parts=damage:getBodyParts()
        for i=0,parts:size()-1 do
            local part=parts:get(i)
            if part[getter](part) then
                if not count then return true end
                result=result+1
            end
        end
        if count then return result end
        return false
    end
    hook("HasInjury",function(damage) return anyOrCount(damage,"HasInjury",false) end)
    for name,getter in pairs({getNumPartsBleeding="bleeding",getNumPartsScratched="scratched",getNumPartsBitten="bitten"}) do
        hook(name,function(damage) return anyOrCount(damage,getter,true) end)
    end
    hook("getGeneralWoundInfectionLevel",function(damage)
        -- Match Java's aggregate wound-infection score, not systemic sepsis.
        -- Java calls its own getters internally; use our Lua-facing parts here
        -- without writing infection fields or enabling native infection damage.
        local factor=getSandboxOptions():getOptionByName("WoundInfectionFactor"):getValue()
        if factor<=0 then return 0 end
        local total=0; local parts=damage:getBodyParts()
        for i=0,parts:size()-1 do
            local part=parts:get(i)
            if part:isInfectedWound() then total=total+part:getWoundInfectionLevel() end
        end
        return math.min(100,total*10*factor)
    end)
    hook("isNeckBleeding",function(damage) return damage:getBodyPart(BodyPartType.Neck):bleeding() end)
    hook("isBodyPartBleeding",function(damage,index) return bodyPart(damage,index):getBleedingTime()>0 end)
    hook("doBodyPartsHaveInjuries",function(damage,a,b)
        return bodyPart(damage,a):HasInjury() or bodyPart(damage,b):HasInjury()
    end)
    hook("areBodyPartsBleeding",function(damage,a,b)
        return bodyPart(damage,a):getBleedingTime()>0 or bodyPart(damage,b):getBleedingTime()>0
    end)
    N.rawInfectionSetter=methods.setWoundInfectionLevel
    methods.setWoundInfectionLevel=function(part,value,...)
        local owner,state=owned(part)
        if owner and type(value)=="number" and value==value then
            local index=part:getIndex()
            local projected=N.project(state,index).getWoundInfectionLevel
            local delta=M.clamp(value,0,100)-projected
            if delta<0 then
                local handled=false
                if not isClient() then N.adjustInfection(state,index,delta);handled=true
                elseif owner:isLocalPlayer() and M.Net and M.Net.hasState(owner) and M.Net.reportInfectionReduction then
                    -- Update the local mirror immediately so repeated native
                    -- setters see the last applied value while the server replies.
                    N.adjustInfection(state,index,delta)
                    M.Net.reportInfectionReduction(owner,index,part,delta);handled=true
                end
                if handled then
                    -- The input was based on our projected region value, not
                    -- Java's normally-zero clock. Never manufacture a fresh
                    -- native infection that the importer would apply again.
                    value=math.max(0,N.read(part,"getWoundInfectionLevel")+delta)
                end
            end
        end
        return N.rawInfectionSetter(part,value,...)
    end
    N.partRestore=methods.RestoreToFullHealth; N.bodyRestore=bodyMethods.RestoreToFullHealth
    for _,name in ipairs(getters) do
        local original=N.part[name]
        methods[name]=function(part,...)
            -- This Java helper derives urgency from native clocks, so it too
            -- must use the Lua-facing view. Keep vanilla's priority formula
            -- and anatomical scaler, without setting any damage clocks.
            if name=="getBandageNeededDamageLevel" and owned(part) then
                if part:bandaged() then return 0 end
                local urgency=math.max(part:bitten() and 2.1875 or 0,
                    part:isBurnt() and 3.75 or 0,part:isCut() and 1.875 or 0,
                    part:getDeepWoundTime()>0 and not part:stitched() and 3.125 or 0,
                    part:scratched() and .9375 or 0)
                return (urgency+math.max(0,part:getBleedingTime())/35)*part:getDamageScaler()
            end
            local native=original(part,...)
            local owner,state=owned(part)
            if not owner then return native end
            local index=part:getIndex()
            for _,w in ipairs(state.injuries) do
                if w.part==index then return combine(name,native,N.project(state,index)) end
            end
            return native
        end
    end
    methods.RestoreToFullHealth=function(part,...)
        local result=N.partRestore(part,...)
        local owner=owned(part)
        if owner then reset(owner,part:getIndex()) end
        return result
    end
    bodyMethods.RestoreToFullHealth=function(damage,...)
        local result=N.bodyRestore(damage,...)
        local owner=owned(damage)
        if owner then reset(owner) end
        return result
    end
    N.installed=true
end
return M
