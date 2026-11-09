SurvivorMedicine = SurvivorMedicine or {}
local M = SurvivorMedicine
M.version = 2
M.runtime = M.runtime or {}
M.patientByState=setmetatable({},{__mode="k"})
function M.authority(player) return not isClient() and (isServer() or player:isLocalPlayer()) end
function M.playerKey(player)
    if isClient() or isServer() then return player:getOnlineID() end
    return player:getPlayerNum()
end
M.antibiotics = {pillsPerItem=10, doseMinutes=12*60}

function M.clamp(value, low, high) return math.max(low, math.min(high, value)) end
function M.resetGeneration(state,index)
    return state.nativeResets and state.nativeResets[index] or 0
end
function M.now() return getGameTime():getWorldAgeHours() * 60 end
function M.option(key)
    -- Required procedures keep the minigames enabled even if the optional
    -- enable switch is off; the two checkboxes cannot create a bypass.
    if key=="Minigames" and M.option("RequireMinigames") then return true end
    local options = SandboxVars and SandboxVars.SurvivorMedicine or {}
    if options[key] ~= nil then return options[key] end
    return M.defaults[key]
end
M.defaults = { ReportBloodAsHealth=false, RequireFirstAid=false, PackingFirstAid=2, ExtractionFirstAid=2, JointReductionFirstAid=2,
    SuturingFirstAid=2, DrainageFirstAid=3, DebridementFirstAid=3, BleedingControlFirstAid=3, TissueRepairFirstAid=4,
    Bleeding=1, BloodRecovery=1, TissueRecovery=1, Infection=1,
    Duration=1, Complications=1, ExtendedInjuries=true, Minigames=true, RequireMinigames=false, MiniHealth=true, MinimumRemedyStrength=.10, RichInfections=true, MedicineOverrides="" }

function M.requiresMinigame(w,key)
    return M.option("RequireMinigames") and w~=nil and M.P.kind(w,key)~=nil
end
function M.requiresClinicMinigame(key)
    return M.option("RequireMinigames") and (key=="culture" or key=="test")
end

-- Values are game minutes; procedure seconds are NORMAL-SPEED real seconds.
-- Keeping those clocks distinct prevents a short-day sandbox accelerating surgery.
-- Capacity units are additive across the dressing's consumed materials.
M.dressingAbsorbency={['Base.RippedSheets']=1,['Base.AlcoholRippedSheets']=1,['Base.RippedSheetsDirty']=1,
    ['Base.Bandage']=1.5,['Base.AlcoholBandage']=1.5,['Base.BandageDirty']=1.5,
    ['SurvivorMedicine.PressurePad']=2}
M.dressingClothReturns={['Base.RippedSheets']='Base.RippedSheetsDirty',['Base.RippedSheetsDirty']='Base.RippedSheetsDirty',
    ['Base.AlcoholRippedSheets']='Base.RippedSheetsDirty',
    ['Base.Bandage']='Base.BandageDirty',['Base.AlcoholBandage']='Base.BandageDirty',['Base.BandageDirty']='Base.BandageDirty'}
function M.dressingCapacity(dressing)
    local capacity=dressing.capacity
    if capacity and capacity>0 then return capacity end
    return M.dressingAbsorbency[dressing.itemType] or 1
end

M.catalog = {
    scratch={label=getText("UI_SM_410"), days=1, bleed=.025, pain=4, open=true},
    cut={label=getText("UI_SM_221"), days=4, bleed=.15, pain=12, open=true},
    deep={label=getText("UI_SM_105"), days=8, bleed=.4, pain=18, limbStrain=10, open=true, major=true},
    gunshot={label=getText("UI_SM_173"), days=10, bleed=.75, pain=23, limbStrain=25, open=true, major=true},
    bite={label=getText("UI_SM_052"), days=8, bleed=.12, pain=16, open=true},
    burn={label=getText("UI_SM_063"), days=10, bleed=0, pain=25, open=true},
    fracture={label=getText("UI_SM_161"), days=21, bleed=0, pain=28, orthopedic=true},
    avulsion={label=getText("UI_SM_050"), days=14, bleed=.75, pain=30, limbStrain=30, open=true, major=true},
    frostbite={label=getText("UI_SM_164"), days=12, bleed=0, pain=18},
    sprain={label=getText("UI_SM_425"), days=4, bleed=0, pain=16, orthopedic=true},
    dislocation={label=getText("UI_SM_117"), days=7, bleed=0, pain=28, orthopedic=true},
    concussion={label=getText("UI_SM_090"), days=5, bleed=0, pain=20},
    joint={label=getText("UI_SM_217"), days=14, bleed=0, pain=22, orthopedic=true, major=true},
    nerve={label=getText("UI_SM_460"), days=14, bleed=0, pain=14, major=true},
    internal={label=getText("UI_SM_204"), days=12, bleed=.2, pain=25, major=true, internal=true},
    bruise={label=getText("UI_SM_061"), days=2, bleed=0, pain=8},
    necrosis={label=getText("UI_SM_250"), days=18, bleed=0, pain=20, major=true},
    maggots={label=getText("UI_SM_511"), days=3, bleed=0, pain=10},
}
M.partNames = {getText("UI_SM_225"), getText("UI_SM_384"), getText("UI_SM_224"), getText("UI_SM_383"),
    getText("UI_SM_228"), getText("UI_SM_387"), getText("UI_SM_493"), getText("UI_SM_236"), getText("UI_SM_175"), getText("UI_SM_249"),
    getText("UI_SM_169"), getText("UI_SM_227"), getText("UI_SM_386"), getText("UI_SM_226"), getText("UI_SM_385"), getText("UI_SM_223"), getText("UI_SM_382")}
function M.limb(index) return index <= 5 or index >= 11 end
function M.location(index)
    if index == 9 then return 2.0 end
    if index == 8 then return 1.75 end
    if index == 6 or index == 7 then return 1.5 end
    if index == 10 then return 1.25 end
    return 1
end
-- One movement policy serves local actions, native treatment adapters and
-- server sessions. Lower-leg/foot work needs kneeling; Careful work stays still.
local walkingCare={direct=true,adhesive=true,ordinary=true,pressure=true,tourniquet=true,remove=true,release=true}
function M.canWalkTreatment(doctor,patient,w,key,careful)
    return doctor==patient and w~=nil and not careful and walkingCare[key]==true and w.part<13
end
local function emptyDressing() return {kind="none",clean=1,saturation=0,security=1} end
-- Dressing is regional: rebinding also restores shared references after a
-- network copy or save/load, which may duplicate Lua tables by value.
function M.bindDressings(state)
    state.dressings=state.dressings or {}
    for _,w in ipairs(state.injuries) do
        if M.catalog[w.kind] and M.catalog[w.kind].open then
            local dressing=state.dressings[w.part]
            if not dressing then dressing=w.dressing or emptyDressing();state.dressings[w.part]=dressing end
            w.dressing=dressing
        end
    end
end
function M.setDressing(state,index,dressing)
    state.dressings=state.dressings or {};state.dressings[index]=dressing
    for _,w in ipairs(state.injuries) do
        if w.part==index and M.catalog[w.kind].open then w.dressing=dressing end
    end
end
function M.state(player)
    local data = player:getModData()
    if isServer() and M.Net and M.Net.connections then
        local record=M.Net.connections[player:getOnlineID()]
        if record and record.player==player and record.descriptor==player:getDescriptor():getID() then
            -- Other mods transmit the entire player ModData table. Rebind our
            -- namespace to its server-owned store rather than accepting a stale
            -- client mirror as medical authority.
            data.SurvivorMedicine=record.saved.state
            data.SM_CharacterIdentity=record.identity
        end
    end
    if not data.SurvivorMedicine then
        data.SurvivorMedicine = {schema=2, last=M.now(), blood=100, cells=100,
            injuries={}, nextId=1, sepsis=0, doses={}, learnedMedicines={}, lastDose=-100000,
            antibioticCourse=0, examined={}}
    end
    local state=data.SurvivorMedicine
    assert(state.schema == M.version, "Survivor Medicine: unsupported save schema")
    if not state.tourniquets then
        -- Initialize independent regional devices once. Existing development
        -- saves stored a tourniquet as a dressing copied onto every wound.
        state.tourniquets={}
        for _,w in ipairs(state.injuries) do
            local d=w.dressing
            if d.kind=="tourniquet" then
                local device=state.tourniquets[w.part]
                if not device then state.tourniquets[w.part]={applied=d.applied or M.now(),security=d.security}
                else device.applied=math.min(device.applied,d.applied or M.now());device.security=math.min(device.security,d.security) end
                w.dressing={kind="none",clean=1,saturation=0,security=1}
            end
        end
    end
    M.bindDressings(state)
    M.patientByState[state]=player
    return state
end
function M.add(state, kind, part, severity, now, extra)
    assert(M.catalog[kind], "Unknown Survivor Medicine injury " .. tostring(kind))
    local def=M.catalog[kind]
    if def.open then
        M.bindDressings(state)
        for _,old in ipairs(state.injuries) do
            if old.part==part and old.kind==kind then
                local strength=severity or 1
                local oldSeverity=old.severity or 1
                local oldDays=old.recoveryDays or def.days*oldSeverity
                local addedDays=extra and extra.recoveryDays or def.days*strength
                local oldProgress=old.progress or 0
                local oldUnhealed=oldSeverity*(1-(old.progress or 0))
                -- Previous vessel control still helps the old damage, but it
                -- cannot suppress bleeding from an entirely new injury.
                if old.controlProgress and oldUnhealed+strength>0 then
                    old.controlProgress=old.controlProgress*oldUnhealed/(oldUnhealed+strength)
                end
                old.severity=oldSeverity+strength
                if old.nativeScale then old.nativeScale=old.nativeScale+40*strength end
                -- Keep the unhealed share of the previous injury and add the
                -- entire fresh injury; never reduce existing bleeding.
                if old.recoveryDays or (extra and extra.recoveryDays) then
                    old.recoveryDays=oldDays+addedDays
                    old.progress=oldProgress*oldDays/old.recoveryDays
                else
                    old.progress=oldProgress*oldSeverity/old.severity
                end
                old.bleed=(old.bleed or 0)+def.bleed*strength
                old.clot=0;old.created=now
                old.contamination=math.max(old.contamination or 0,kind=="bite" and .65 or 0)
                if state.examined then state.examined[old.id]=nil end
                if old.stages then
                    old.stages.close=nil;old.stages.dress=nil;old.stages.repair=nil;old.stages.control=nil
                end
                old.repaired=nil
                if M.P and M.P.invalidate then
                    for _,key in ipairs({"close","dress","repair","control"}) do M.P.invalidate(old,key) end
                end
                old.reopened=true
                if old.dressing and old.dressing.kind~="none" then old.dressing.security=math.min(old.dressing.security or 1,.5) end
                if extra then
                    if extra.retained then old.retained=true end
                    if extra.debris then old.debris=true end
                end
                return old
            end
        end
    end
    local w = {id=state.nextId, kind=kind, part=part, severity=severity or 1,
        progress=0, created=now, bleed=M.catalog[kind].bleed * (severity or 1),
        contamination=kind=="bite" and .65 or 0, infection=0, clot=0, quality=.5, warned=false,
        dressing={kind="none", clean=1, saturation=0, security=1}, stages={}}
    state.nextId = state.nextId + 1
    if extra then for key,value in pairs(extra) do w[key]=value end end
    table.insert(state.injuries,w)
    if def.open then
        state.dressings=state.dressings or {}
        if not state.dressings[part] then state.dressings[part]=w.dressing end
        w.dressing=state.dressings[part]
    end
    return w
end
function M.removeInjury(state,index)
    local w=state.injuries[index]
    if state.examined then state.examined[w.id]=nil end
    table.remove(state.injuries,index)
    if state.dressings and M.catalog[w.kind].open then
        local keep=false
        for _,other in ipairs(state.injuries) do
            if other.part==w.part and M.catalog[other.kind].open then keep=true;break end
        end
        if not keep then state.dressings[w.part]=nil end
    end
    return w
end
function M.find(state,id)
    for _,w in ipairs(state.injuries) do if w.id == id then return w end end
end
function M.onPart(state,part)
    local result={}
    for _,w in ipairs(state.injuries) do if w.part==part then table.insert(result,w) end end
    return result
end
function M.woundLabel(state,w)
    if M.catalog[w.kind].internal and not state.examined[w.id] then return getText("UI_SM_487") end
    local total,number=0,0
    for _,other in ipairs(state.injuries) do
        if other.part==w.part and other.kind==w.kind
            and (not M.catalog[other.kind].internal or state.examined[other.id]) then
            total=total+1;if other.id<=w.id then number=number+1 end
        end
    end
    local label=M.catalog[w.kind].label
    return total>1 and getText("UI_SM_NumberedWound",label,tostring(number)) or label
end
function M.bandageView(state,index)
    local has,uncovered,dirty,life,item=false,false,false,nil,nil
    for _,w in ipairs(M.onPart(state,index)) do
        local d=w.dressing
        if M.catalog[w.kind].open and w.progress<1 and d.kind=="none" then uncovered=true end
        if d.kind~="none" then
            has=true;dirty=dirty or d.clean<=.5;item=item or d.itemType
            local remaining=math.max(0,(d.clean-.5)*60)
            life=life and math.min(life,remaining) or remaining
        end
    end
    -- A partial regional dressing must not hide another exposed wound from
    -- vanilla actions or medical readers which only have one bandage flag.
    return {bandaged=has and not uncovered,isBandageDirty=dirty,
        getBandageLife=has and not uncovered and (life or 0) or 0,getBandageType=item}
end
function M.runtimeFor(player)
    local id=M.playerKey(player)
    M.runtime[id]=M.runtime[id] or {pain={}, stiffness={}}
    return M.runtime[id]
end
function M.bindTreatmentAction(action,active)
    if action.key=="direct" then action.smPressureBound=true end
    -- Performing care and receiving care are independent roles. Never use the
    -- patient's display action to route the doctor's cancellation or pressure.
    M.runtimeFor(action.character).treatmentAction=action
    if active and action.patient then
        local patient=M.runtimeFor(action.patient)
        patient.action=action
        if action.key=="direct" and not isClient() then
            patient.pressure=action.id;patient.pressureOwner=action
        end
    end
end
function M.releaseTreatmentAction(action)
    local doctor=M.runtimeFor(action.character)
    if doctor.treatmentAction==action then doctor.treatmentAction=nil end
    local patient=M.runtimeFor(action.patient or action.character)
    if patient.action==action then patient.action=nil end
    -- MP pressure is server-owned by its session token. Local cleanup must not
    -- clear that mirror, or any newer/local healer's pressure on this patient.
    if patient.pressureOwner==action then patient.pressure=nil;patient.pressureOwner=nil end
end
function M.tell(player,text)
    if isServer() then sendServerCommand(player,"SurvivorMedicine","message",{text=text,player=player:getOnlineID()})
    else player:Say(getText("UI_SM_518")..text) end
end
function M.urgent(state,examinedOnly)
    -- The mini panel requests symptom-safe warnings; the full treatment view
    -- retains its detailed messages. Stable keys let compact UI use short text.
    if state.blood < 30 then return getText("UI_SM_065"),"critical" end
    if state.blood < 55 then return getText("UI_SM_419"),"severe" end
    if state.sepsis > .35 then return getText("UI_SM_458"),"sepsis" end
    for _,w in ipairs(state.injuries) do
        local known=not examinedOnly or (state.examined and state.examined[w.id])
        if known and w.infection>.65 then return getText("UI_SM_510"),"infection" end
        if known and w.kind=="internal" and not w.stages.repair then return getText("UI_SM_314"),"internal" end
        local device=M.tourniquet(state,w)
        if device and M.now()-device.applied>90 then
            return getText("UI_SM_328"),"tourniquet"
        end
    end
end
-- Kahlua strings use Java character indices, including localized text loaded
-- by Translator. Break long CJK runs using those indices, not UTF-8 byte ranges.
function M.wrapText(text,width,font)
    local lines,current={},""
    local function measure(t) return getTextManager():MeasureStringX(font or UIFont.Small,t) end
    for word in string.gmatch(text,"%S+") do
        local candidate=current=="" and word or current.." "..word
        if measure(candidate)<=width then current=candidate
        else
            if current~="" then lines[#lines+1]=current;current="" end
            for i=1,#word do
                local ch=string.sub(word,i,i)
                if current~="" and measure(current..ch)>width then lines[#lines+1]=current;current="" end
                current=current..ch
            end
        end
    end
    if current~="" then lines[#lines+1]=current end
    return lines
end
function M.fitText(text,width)
    if getTextManager():MeasureStringX(UIFont.Small,text)<=width then return text end
    local result=""
    for i=1,#text do
        local ch=string.sub(text,i,i)
        if getTextManager():MeasureStringX(UIFont.Small,result..ch.."...")>width then break end
        result=result..ch
    end
    return result.."..."
end
local materialKeys={stitchCutter="UI_SM_StitchCutter",clamp="UI_SM_160",dressing="UI_SM_128",fluid="UI_SM_215",antiseptic="UI_SM_029",blade="UI_SM_409",forceps="UI_SM_160",needle="UI_SM_263",thread="UI_SM_468",suture="UI_SM_453",support="UI_SM_392",elastic="UI_SM_133",cast="UI_SM_075",sling="UI_SM_421",iodine="UI_SM_208",cutter="UI_SM_101",plantain="UI_SM_310",garlic="UI_SM_507",comfrey="UI_SM_085"}
local dressingKeys={none="UI_SM_287",ordinary="UI_SM_296",pressure="UI_SM_320",packing="UI_SM_303",tourniquet="UI_SM_474",temporary="UI_SM_459"}
local preparationKeys={used="UI_SM_494",clean="UI_SM_076",disinfected="UI_SM_116",sterile="UI_SM_116"}
local sizeKeys={tiny="UI_SM_SizeTiny",small="UI_SM_422",medium="UI_SM_245",large="UI_SM_222",xl="UI_SM_SizeXL",xxl="UI_SM_SizeXXL",xxxl="UI_SM_SizeXXXL"}
-- Keep PZ's getText lookup at call time so language changes remain visible.
local function translatedLabel(keys,key)
    local translation=keys[key]
    if translation then return getText(translation) end
end
function M.materialName(key)
    if key=="adhesive" then return getItemName("Base.Bandaid") end
    return translatedLabel(materialKeys,key)
end
function M.dressingName(key)
    if key=="adhesive" then return getItemName("Base.Bandaid") end
    return translatedLabel(dressingKeys,key)
end
function M.preparationName(key) return translatedLabel(preparationKeys,key) end
function M.sizeName(key) return translatedLabel(sizeKeys,key) end
function M.initialize()
    M.enabled=false
    for _,id in ipairs({"Medicae","WoundsOverhaul","WoundExpansion","WoundExpansionZB","ExtensiveHealthReworkEvolved"}) do
        if getActivatedMods():contains(id) then M.disabledReason=string.format(getText("UI_SM_110"),id);return end
    end
    M.enabled=true
end

return M
