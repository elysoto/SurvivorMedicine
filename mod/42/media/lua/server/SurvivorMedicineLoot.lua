require "Items/ProceduralDistributions"
-- Starter loot is deliberately rare; established cultures are retained by production.
-- These are relative loot weights, not percentages; sandbox loot settings still apply.
for _,name in ipairs({"MedicalClinicDrugs","MedicalStorageDrugs","MedicalStorageTools"}) do
    local distribution=ProceduralDistributions.list[name]
    if distribution then
        for id,weight in pairs({ElasticBandage=2,CastKit=.6,Iodine=1.5,AssayKit=.2,
            PressurePad=.6,BurnDressing=.6,Sling=.6,Irrigation=.6}) do
            table.insert(distribution.items,"SurvivorMedicine."..id);table.insert(distribution.items,weight)
        end
        table.insert(distribution.items,"SurvivorMedicine.Culture"); table.insert(distribution.items,.1)
        table.insert(distribution.items,"SurvivorMedicine.ClinicManual"); table.insert(distribution.items,.2)
    end
end
