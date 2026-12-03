local M=require "SurvivorMedicine/Procedures"
local C={};M.Care=C
function C.cleaningKind(w)
    if w.kind=="burn" then return "burn" end
    if w.cavityOpen then return "irrigate" end
    if w.kind=="scratch" or w.kind=="cut" then return "wash" end
    if M.catalog[w.kind].open or w.kind=="necrosis" or w.kind=="maggots" then return "irrigate" end
end
function C.needsCleaning(w)
    local kind=C.cleaningKind(w)
    if not kind or w.stages.close then return false end
    return w.contamination>.25 or (w.cavityOpen and not w.cavityClean)
        or (kind=="irrigate" and w.irrigationNeeded==true)
        or (kind=="burn" and M.burnNeedsWash(w))
        or (w.kind=="maggots" and not w.cleaned)
end
function C.noteCleaningNeed(w)
    if C.cleaningKind(w)=="irrigate" and C.needsCleaning(w) then w.irrigationNeeded=true end
end
C.supports={
    ["SurvivorMedicine.StabilizationWrap"]={labelKey="UI_SM_Stabilized",rigid=false,benefit=0,pain=1},
    ["Base.Splint"]={labelKey="UI_SM_242",rigid=true,benefit=.22,pain=.65},
    ["SurvivorMedicine.Sling"]={labelKey="UI_SM_421",rigid=false,benefit=.08,pain=.82},
    ["SurvivorMedicine.ElasticBandage"]={labelKey="UI_SM_134",rigid=false,benefit=.12,pain=.78},
    ["SurvivorMedicine.CastKit"]={labelKey="UI_SM_074",rigid=true,benefit=.30,pain=.60},
}
local unsupported={labelKey="UI_SM_492",rigid=false,benefit=0,pain=1}
local improvised={labelKey="UI_SM_192",rigid=true,pain=.75}
-- Physiology reads shared numeric profiles; translation belongs to presentation.
function M.supportProfile(w)
    if not w.supported then return unsupported end
    return C.supports[w.supportType] or improvised
end
function M.supportBenefit(w)
    local profile=M.supportProfile(w)
    -- Imported native splints and improvised supports retain alignment-based benefit.
    if profile==improvised then return .08+.12*(w.alignmentQuality or .5) end
    return profile.benefit
end
function M.supportName(w)
    return getText(M.supportProfile(w).labelKey)
end
function C.castOn(state,index)
    for _,w in ipairs(M.onPart(state,index)) do if w.supported and w.supportType=="SurvivorMedicine.CastKit" then return true end end
    return false
end
function C.openRegion(state,index)
    for _,w in ipairs(M.onPart(state,index)) do
        if (M.catalog[w.kind].open and (w.progress<1 or w.infection>.05)) or w.cavityOpen or w.kind=="necrosis" or w.kind=="maggots" then return true end
    end
    return false
end
function C.water(item,amount)
    if not item or not item.getFluidContainer then return false end
    local f=item:getFluidContainer()
    -- A trace of water in alcohol/poison is not clean washing water.
    return f and f:contains(Fluid.Water) and not f:contains(Fluid.TaintedWater)
        and f:getPrimaryFluidAmount()>=f:getAmount()-.0001 and f:getAmount()>=amount
end
-- Match vanilla alcohol concentration, using actual contents rather than a
-- bottle ID. Medical rubbing alcohol retains its existing smaller dose.
function C.alcoholEntry(item,dose,strict)
    if not item.getFluidContainer then return nil end
    local f=item:getFluidContainer();if not f then return nil end
    local amount=f:getAmount()
    if amount<=0 then return nil end
    local strength=f.getProperties and f:getProperties():getAlcohol()/amount or nil
    if f.contains and f:contains(Fluid.Alcohol) and amount>=.05 and (not strength or strength+.001>=.4) then
        return {item=item,consume=true,group="antiseptic",fluidAmount=.05,power=strength and M.clamp(strength,0,1) or 1}
    end
    if not strength then return nil end
    dose=dose or .15
    if strength+.001<.4 or amount<dose or (strict and amount<=dose) then return nil end
    return {item=item,consume=true,group="antiseptic",fluidAmount=dose,power=M.clamp(strength,0,1)}
end
function C.entryValid(entry)
    local item=entry.item
    if entry.waterAmount then return C.water(item,entry.waterAmount) end
    if entry.group=="tourniquetStrap" or entry.group=="tourniquetWindlass" then
        return not item:isEquipped()
            and (entry.group~="tourniquetWindlass" or not item.getCondition or item:getCondition()>0)
    end
    if entry.group=="antiseptic" and entry.fluidAmount then
        local live=C.alcoholEntry(item,entry.fluidAmount,entry.strictFluid)
        return live and live.fluidAmount==entry.fluidAmount and live.power+.001>=(entry.power or 0)
    end
    if entry.group=="antiseptic" and item.getFluidContainer and item:getFluidContainer() then
        return C.alcoholEntry(item,.15,true)~=nil
    end
    if entry.group=="fluid" and item:getFullType()=="Base.Disinfectant" then
        local f=item:getFluidContainer();return f and f:contains(Fluid.Alcohol) and f:getAmount()>=.05
    end
    if entry.group=="washWater" then return C.water(item,entry.amount) end
    if entry.group=="soap" or entry.group=="iodine" or entry.group=="assay" then return item:getCurrentUses()>0 end
    return true
end
function C.extraPlan(player,key,items)
    if key~="wash" and key~="washSoap" then return {} end
    local plan={};local soap
    for _,item in ipairs(items or M.T.inventory(player:getInventory())) do
        if not plan[1] and C.water(item,.25) then plan[1]={item=item,consume=true,group="washWater",amount=.25} end
        if item:getFullType()=="Base.Soap2" and item:getCurrentUses()>0 then soap=item end
    end
    if not plan[1] then return nil,getText("UI_SM_253") end
    if key=="washSoap" then
        if not soap then return nil,getText("UI_SM_261") end
        plan[#plan+1]={item=soap,consume=true,group="soap"}
    end
    return plan
end
function C.wash(w,soap)
    C.noteCleaningNeed(w)
    -- Surface washing cannot satisfy exploration, cavity irrigation, source
    -- control or antisepsis; it never changes closure, bleeding or dressings.
    local deep=w.cavityOpen or M.catalog[w.kind].major or w.kind=="bite"
    local floor=deep and .25 or 0
    w.contamination=math.min(w.contamination,math.max(floor,w.contamination-(soap and .45 or .25)))
    if w.kind=="burn" then w.burnWashReference=M.burnSeverity(w) end
end
function C.returnCloth(player,materials)
    for id,count in pairs(materials or {}) do
        local dirty=M.dressingClothReturns[id]
        if dirty then
            for _=1,count do
                local chance=dirty=="Base.BandageDirty" and 75 or 50
                if ZombRand(100)<chance then
                    local item=player:getInventory():AddItem(dirty)
                    if isServer() and not (M.Net and M.Net.operator) then sendAddItemToContainer(item:getContainer(),item) end
                end
            end
        end
    end
end
function C.returnSupport(player,w,patient)
    local cloth=w.supportMaterials
    w.supportMaterials=nil -- retire the receipt before any return
    if w.supportType~="SurvivorMedicine.CastKit" then
        if w.supportType=="SurvivorMedicine.StabilizationWrap" then C.returnCloth(player,cloth)
        elseif w.supportReturns then for _,id in ipairs(w.supportReturns) do player:getInventory():AddItem(id) end
        elseif w.supportType and w.supportType~="SurvivorMedicine.StabilizationWrap" then player:getInventory():AddItem(w.supportType) end
    end
    -- A cut cast is spent. Never refund a fresh cast kit or stale native splint.
    w.supportReturns=nil;w.supportType=nil;w.supportMaterial=nil;w.supported=false;w.alignmentQuality=nil
    local part=(patient or player):getBodyDamage():getBodyParts():get(w.part)
    -- A separate sprain/dislocation can share this region with a native
    -- fracture. Removing its support must not remove the fracture's splint.
    local fractureTime=0
    if not w.nativeFracture and part.getFractureTime then
        fractureTime=(M.Native and type(part)~="table") and M.Native.read(part,"getFractureTime") or part:getFractureTime()
    end
    local otherFracture=not w.nativeFracture and fractureTime>0
    if not otherFracture then
        part:setSplint(false,0);part:setSplintItem(nil)
        if isServer() then syncBodyPart(part,0x430000000) end
    end
end
function M.recoveryAdvice(state,w)
    local known=not M.catalog[w.kind].internal or state.examined[w.id]~=nil
    if not known then return {getText("UI_SM_140")} end
    local advice={};local function add(s) advice[#advice+1]=s end
    if not M.catalog[w.kind].internal and M.bleedRate(w,false,state)>.02 then add(getText("UI_SM_093")) end
    if w.kind=="fracture" and not w.supported then add(getText("UI_SM_AvoidMovingFracture")) end
    if not state.examined[w.id] then add(getText("UI_SM_136"));return advice end
    if w.retained then add(getText("UI_SM_352")) end
    if (w.abscess or 0)>.1 then add(getText("UI_SM_121")) end
    if (w.deadTissue or 0)>.1 or (w.kind=="necrosis" and not w.debrided) then add(getText("UI_SM_347")) end
    if w.stages.close and w.contamination>.45 then add(getText("UI_SM_357"))
    elseif w.cavityOpen and not w.cavityClean then add(getText("UI_SM_211"))
    elseif w.contamination>.25 then add(w.dressing.kind~="none" and getText("UI_SM_350") or getText("UI_SM_502")) end
    if w.infection>.65 then add(getText("UI_SM_427"))
    elseif w.infection>.25 then add(getText("UI_SM_231"))
    elseif w.infection>.05 then add(getText("UI_SM_200")) end
    if w.dressing.kind~="none" and w.dressing.clean<=.5 then add(getText("UI_SM_361")) end
    if M.catalog[w.kind].orthopedic then
        if w.supported and w.kind=="fracture" and M.limb(w.part) and not M.supportProfile(w).rigid then add(getText("UI_SM_162")) end
        if w.kind=="dislocation" and not w.reduced then add(getText("UI_SM_341")) end
    end
    for _,key in ipairs({"repair","close"}) do
        if M.T.required(w,key) and not w.stages[key] then add(M.T.defs[key].label) end
    end
    return advice
end
function C.transitions(player,state,rt)
    local previous=rt.careWarnings or {};local current={};local pending={}
    for _,w in ipairs(state.injuries) do
        if state.examined[w.id] then
            local stage=M.infectionStage(w);current[w.id]=stage
            if previous[w.id] and previous[w.id]~=stage then pending[#pending+1]=M.partNames[w.part+1]..": "..stage end
        end
    end
    rt.careWarnings=current
    if #pending>0 then M.tell(player,table.concat(pending,"; ")) end
end
return M
