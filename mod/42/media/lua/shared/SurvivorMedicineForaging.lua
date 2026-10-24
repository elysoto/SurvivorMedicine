require "Foraging/forageDefinitions"
local M=require "SurvivorMedicine/Crafting"
Events.onAddForageDefs.Add(function(system)
    system.addItemDef({type="SurvivorMedicine.Sample",minCount=1,maxCount=1,skill=2,xp=5,
        spawnFuncs={M.initForageSamples},categories={"Junk"},zones={Forest=5,DeepForest=6,Vegitation=3,FarmLand=2},
        months={1,2,3,4,5,6,7,8,9,10,11,12},bonusMonths={4,5,6,7,8,9},forceOutside=true})
end)
