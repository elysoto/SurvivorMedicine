require "Items/ProceduralDistributions"
-- Relative weights, not percentages. Keep vanilla and other mods' entries.
local supplies={ElasticBandage=4,CastKit=2,Iodine=3,PressurePad=3,BurnDressing=3,Sling=2,Irrigation=3}
local function add(name,items)
    local distribution=ProceduralDistributions.list[name]
    if not distribution then return end
    for id,weight in pairs(items) do
        table.insert(distribution.items,"SurvivorMedicine."..id)
        table.insert(distribution.items,weight)
    end
end
-- Clinics use both lists; medicalstorage also draws from ClinicTools.
for _,name in ipairs({"MedicalClinicDrugs","MedicalClinicTools","MedicalStorageDrugs","MedicalStorageTools"}) do
    add(name,supplies)
    -- Production equipment and verified starters remain rare.
    add(name,{AssayKit=.2,Culture=.1,ClinicManual=.2})
end
for _,name in ipairs({"MedicalOfficeCounter","DoctorTools","NurseTools","ArmyStorageMedical"}) do add(name,supplies) end
for _,name in ipairs({"MedicalClinicOutfit","MedicalStorageOutfit"}) do
    add(name,{ElasticBandage=3,CastKit=1,Sling=2})
end
add("MedicalCabinet",{ElasticBandage=1.5,Iodine=1,PressurePad=1.5,BurnDressing=1,Sling=.5})
add("StoreShelfMedical",{ElasticBandage=3,Iodine=2,PressurePad=2,BurnDressing=2,Sling=1})
add("MedicalOfficeBooks",{ClinicManual=.2})
