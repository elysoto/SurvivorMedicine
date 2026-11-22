-- Native container acceptance, used on both client and server. Other mods may
-- register additional full item types or a predicate without replacing ours.
local M=require "SurvivorMedicine/Treatments"
local F={types={},predicates={}}
M.PackFilter=F
function F.registerType(id) if type(id)=="string" then F.types[id]=true end end
function F.registerPredicate(fn) if type(fn)=="function" then F.predicates[#F.predicates+1]=fn end end

function F.accept(container,item)
    if not item then return false end
    local id=item:getFullType()
    if M.isMedicalPack(item) then return false end
    if F.types[id] then return true end
    -- Vanilla's FirstAid category and medical-loot flag are language-neutral
    -- and allow compatible supplies from other mods without a curated list.
    local category=item:getDisplayCategory()
    if category=="FirstAid" or category=="FirstAidWeapon" or category=="Medical" then return true end
    if item.getStringItemType and item:getStringItemType()=="Medical" then return true end
    local script=item:getScriptItem()
    if script and script.isMedicalLoot and script:isMedicalLoot() then return true end
    if item.getReduceInfectionPower and item:getReduceInfectionPower()>0 then return true end
    if M.medicineDefinitions and (M.medicineDefinitions[id] or 0)>0 then return true end
    -- Tools and improvised supplies actually used by our treatment planner,
    -- including normal needles, thread, dressings and splint materials.
    for _,group in pairs(M.T.items) do
        for _,allowed in ipairs(group) do if id==allowed then return true end end
    end
    if M.T.improvisedTourniquet(id) then return true end
    if id=="Base.Soap2" or id=="SurvivorMedicine.ClinicManual" then return true end
    -- Water and strong spirits can be used to clean or disinfect wounds.
    if M.Care.water(item,.25) or M.Care.alcoholEntry(item,.15,true) then return true end
    for _,fn in ipairs(F.predicates) do
        local ok,result=pcall(fn,container,item)
        if ok and result==true then return true end
    end
    return false
end
return F
