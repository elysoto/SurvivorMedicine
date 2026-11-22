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

-- Add a less-common field pack wherever an ordinary first-aid kit can spawn.
-- Walk existing tables without replacing them, including direct distributions.
require "Items/Distributions"
local function addPacks(root,seen)
    if type(root)~="table" or seen[root] then return end
    seen[root]=true
    local items=root.items
    if type(items)=="table" then
        local total,already=0,false
        for i=1,#items,2 do
            local id,weight=items[i],items[i+1]
            if id=="SurvivorMedicine.MedicalPack" then already=true end
            if type(id)=="string" and type(weight)=="number" then
                local short=id:gsub("^Base%.","")
                if short:match("^FirstAidKit") then total=total+weight end
            end
        end
        if total>0 and not already then
            table.insert(items,"SurvivorMedicine.MedicalPack")
            table.insert(items,total*.10)
        end
    end
    for key,value in pairs(root) do
        if key~="items" and type(value)=="table" then addPacks(value,seen) end
    end
end
local visited={}
addPacks(ProceduralDistributions.list,visited)
addPacks(SuburbsDistributions,visited)

-- ItemPicker matches container distributions by the item's short type.
-- Crafted packs stay empty; loot-filled packs use the normal container rolls.
SuburbsDistributions.MedicalPack={
    rolls=3,
    items={
        "Base.Bandage", 25,
        "Base.Bandaid", 25,
        "Base.AlcoholWipes", 25,
        "Base.Tweezers", 8,
        "SurvivorMedicine.PressurePad", 8,
    },
}
