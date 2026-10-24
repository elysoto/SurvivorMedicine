local M=require "SurvivorMedicine/Simulation"

function M.isAntibiotic(item)
    return item:getFullType()=="Base.Antibiotics"
end
function M.onAntibioticPill(item,player)
    if not M.enabled or not M.authority(player) then return end
    -- The action observer owns wrapped consumption; direct engine calls still
    -- need this callback. Never grant the same pill through both routes.
    if not M.runtimeFor(player).medicineObservation then
        local state=M.state(player)
        M.doseAntibiotic(state,M.now(),M.medicineStrength(M.medicinePower(item,state)),1,item:getFullType())
    end
    -- JustTookPill invokes this callback THEN UseAndSync. Only the engine
    -- consumes the pill; inventory, hotbar and medical-panel callers agree.
end
M.medicineDefinitions={}
function M.registerMedicine(fullType,power)
    assert(type(fullType)=="string" and type(power)=="number" and power>=0,"Invalid medicine declaration")
    M.medicineDefinitions[fullType]=power
end
function M.medicinePower(item,state,otherState)
    local id=item:getFullType()
    -- Explicit zero lets a player exclude an item. Full IDs only: localized
    -- names and words such as 'antibiotic' are not a reliable medical API.
    for key,value in string.gmatch(M.option("MedicineOverrides") or "","([%w_%.]+)%s*=%s*([%d%.]+)") do
        if key==id then return tonumber(value) or 0,true end
    end
    if M.medicineDefinitions[id]~=nil then return M.medicineDefinitions[id],true end
    if M.isAntibiotic(item) then return 50 end
    local learned=(state.learnedMedicines or {})[id] or 0
    if otherState and otherState~=state then learned=math.max(learned,(otherState.learnedMedicines or {})[id] or 0) end
    return math.max(item:getReduceInfectionPower(),learned)
end
local oral={['Base.Pills']=true,['Base.PillsBeta']=true,['Base.PillsSleepingTablets']=true,
    ['Base.PillsVitamins']=true,['Base.PillsAntiDep']=true}
-- Menu and authority share the same eligibility and power calculation. Either
-- participant may recognize a callback medicine; explicit overrides still win.
function M.medicineOffer(item,patientState,doctorState)
    if not item then return false,0 end
    local power=M.medicinePower(item,patientState,doctorState)
    return power>0 or oral[item:getFullType()]==true,power
end
function M.medicineStrength(power)
    if power<=0 then return 0 end
    return M.clamp(math.max(power/50,M.option("MinimumRemedyStrength")),0,1)
end
function M.foodMedicineFraction(item,requested)
    -- Native percentage is a fraction of the ORIGINAL food. Clamp it to what
    -- remains, including the engine's tiny-remainder consumption rule.
    local base,remaining=item:getBaseHunger(),item:getHungChange()
    if base~=0 and remaining~=0 then
        local available=math.abs(remaining/base)
        local amount=math.min(available,M.clamp(requested,0,1))
        if remaining<0 and remaining-base*amount>-.01 then amount=available end
        return amount
    end
    return M.clamp(requested,0,1)
end
function M.medicineSnapshot(item)
    return {container=item:getContainer(),uses=item:getCurrentUses(),
        hunger=instanceof(item,"Food") and item:getHungChange() or nil,
        thirst=instanceof(item,"Food") and item:getThirstChange() or nil}
end
function M.medicineConsumed(item,before)
    if item:getContainer()~=before.container or item:getCurrentUses()<before.uses then return true end
    if before.hunger~=nil and (item:getHungChange()~=before.hunger or item:getThirstChange()~=before.thirst) then return true end
    return false
end
function M.observeMedicine(player,item,fraction,invoke,verifyConsumption,doctorState)
    if not M.enabled or not M.authority(player) then return invoke() end
    local rt=M.runtimeFor(player)
    if rt.medicineObservation then return invoke() end
    local state=M.state(player)
    local before=player:getReduceInfectionPower()
    local power,declared=M.medicinePower(item,state,doctorState)
    local id=item:getFullType()
    rt.medicineObservation=true
    local ok,result=pcall(invoke)
    rt.medicineObservation=nil
    if not ok then error(result) end
    local consumed=result~=false and (not verifyConsumption or verifyConsumption())
    local after=player:getReduceInfectionPower()
    if consumed and not declared and power<=0 and after>before and after>0 then
        state.learnedMedicines=state.learnedMedicines or {}
        -- Callback medicines commonly set a maximum, not add a delta. Learn
        -- that endpoint so a second dose is recognized even when saturated.
        state.learnedMedicines[id]=math.max(state.learnedMedicines[id] or 0,after)
        power=math.max(power,after)
    end
    if consumed then M.doseAntibiotic(state,M.now(),M.medicineStrength(power),fraction,id) end
    return result
end
return M
