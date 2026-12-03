local M=require "SurvivorMedicine/WoundCare"
M.T={}
local T=M.T
-- Query the active list on both client and server; a downloaded mod is not active.
function T.usesTOCTourniquets()
    return getActivatedMods():contains("TheOnlyCurePlus")
end
T.tourniquetMaterials={"Base.Belt2"}
function T.tourniquetCount(material) return 1 end
function T.improvisedTourniquet(material)
    for _,id in ipairs(T.tourniquetMaterials) do if id==material then return true end end
    return false
end
T.items={
    plantain={"Base.PlantainCataplasm"},garlic={"Base.WildGarlicCataplasm"},comfrey={"Base.ComfreyCataplasm"},
    adhesive={"Base.Bandaid"},
    dressing={"Base.Bandage","Base.AlcoholBandage","Base.RippedSheets","Base.AlcoholRippedSheets","Base.BandageDirty","Base.RippedSheetsDirty","SurvivorMedicine.PressurePad","SurvivorMedicine.BurnDressing"},
    windlass={"Base.SmallHandle","Base.SteelRodQuarter","Base.Screwdriver","Base.Screwdriver_Old","Base.Screwdriver_Improvised","Base.Wrench","Base.WoodenSpoon","Base.Pen","Base.BluePen","Base.GreenPen","Base.RedPen","Base.PenMultiColor","Base.PenSpiffo"},
    antiseptic={"Base.Disinfectant","Base.AlcoholWipes","Base.AlcoholRippedSheets"},
    fluid={"Base.Disinfectant","Base.AlcoholWipes","Base.AlcoholRippedSheets","SurvivorMedicine.Irrigation"},
    blade={"Base.Scalpel"},
    forceps={"Base.Tweezers","Base.Tweezers_Forged","Base.Forceps_Forged","Base.SutureNeedleHolder"},
    -- Vanilla names SutureNeedleHolder "Forceps" in the inventory. Clamping
    -- accepts both actual forceps items, while extraction also permits tweezers.
    clamp={"Base.SutureNeedleHolder","Base.Forceps_Forged"},
    needle={"Base.Needle","Base.Needle_Forged","Base.Needle_Bone","Base.Needle_Brass"},
    thread={"Base.Thread","Base.Thread_Aramid","Base.Thread_Sinew"},
    suture={"Base.SutureNeedle"},
    elastic={"SurvivorMedicine.ElasticBandage"},cast={"SurvivorMedicine.CastKit"},sling={"SurvivorMedicine.Sling"},iodine={"SurvivorMedicine.Iodine"},
    stitchCutter={"Base.Scalpel","Base.ScissorsBluntMedical","Base.Scissors","Base.ScissorsBlunt","Base.ScissorsForged","Base.SmallKnife","Base.KnifeParing","Base.KnifePocket"},
    cutter={"Base.Scissors","Base.Scalpel"},
    support={"Base.Splint","Base.Plank","Base.TreeBranch2","Base.WoodenStick2","Base.TreeBranch","Base.WoodenStick"},
}
-- Internal item identifiers never depend on the selected language.
T.dirtyItems={['Base.BandageDirty']=true,['Base.RippedSheetsDirty']=true}
function T.isDirtyItem(item) return T.dirtyItems[item:getFullType()]==true end
local stabilizationCloth={['Base.Bandage']=true,['Base.AlcoholBandage']=true,['Base.BandageDirty']=true,
    ['Base.RippedSheets']=true,['Base.AlcoholRippedSheets']=true,['Base.RippedSheetsDirty']=true}
function T.stabilizationCount(wound)
    return (wound.part>=4 and wound.part<=7 or (wound.part>=10 and wound.part<=14)) and 2 or 1
end
T.defs={
    wash={label=getText("UI_SM_505"),seconds=20},
    washSoap={label=getText("UI_SM_506"),seconds=25},
    iodine={label=getText("UI_SM_115"),seconds=25,materials={{"iodine",1}}},
    elastic={label=getText("UI_SM_041"),seconds=20,materials={{"elastic",1}}},
    sling={label=getText("UI_SM_047"),seconds=20,materials={{"sling",1}}},
    cast={label=getText("UI_SM_039"),seconds=65,materials={{"cast",1}}},
    uncast={label=getText("UI_SM_100"),seconds=45,tool="cutter"},
    disinfect={label=getText("UI_SM_114"),seconds=20,materials={{"antiseptic",1}}},
    plantain={label=getText("UI_SM_045"),seconds=25,materials={{"plantain",1}}},
    garlic={label=getText("UI_SM_042"),seconds=25,materials={{"garlic",1}}},
    comfrey={label=getText("UI_SM_040"),seconds=25,materials={{"comfrey",1}}},
    examine={label=getText("UI_SM_135"),seconds=8},
    direct={label=getText("UI_SM_ApplyPressure"),seconds=3600},
    adhesive={label=getItemName("Base.Bandaid"),seconds=5,materials={{"adhesive",1}}},
    ordinary={label=getText("UI_SM_044"),seconds=5,materials={{"dressing",1}}},
    pressure={label=getText("UI_SM_046"),seconds=12,materials={{"dressing",2}}},
    packing={label=getText("UI_SM_301"),seconds=25,materials={{"dressing",3}},tool="forceps"},
    tourniquet={label=getText("UI_SM_043"),seconds=10,materials={{"dressing",1}}},
    remove={label=getText("UI_SM_349"),seconds=5},
    release={label=getText("UI_SM_345"),seconds=5},
    clean={label=getText("UI_SM_213"),seconds=25,materials={{"fluid",1}}},
    support={label=getText("UI_SM_441"),seconds=65,materials={{"dressing",2},{"support",1}}},
    stabilize={label=getText("UI_SM_Stabilize"),seconds=15,materials={{"dressing",1}}},
    unsupport={label=getText("UI_SM_355"),seconds=8},
    warm={label=getText("UI_SM_330"),seconds=30,materials={{"dressing",1}}},
    reduce={label=getText("UI_SM_339"),seconds=40,materials={{"dressing",1}}},
    extract={label=getText("UI_SM_150"),seconds=65,tool="forceps",materials={{"dressing",1}}},
    drain={label=getText("UI_SM_120"),seconds=40,tool="blade",secondTool="forceps",materials={{"fluid",1},{"dressing",2}}},
    debride={label=getText("UI_SM_102"),seconds=65,tool="blade",materials={{"fluid",1},{"dressing",1}}},
    rework={label=getText("UI_SM_353"),seconds=20,tool="stitchCutter"},
    -- One reusable forceps holds each vessel until a ligature secures it.
    -- Use the normal suturing supply plan for both automatic and careful care.
    control={label=getText("UI_SM_446"),fraction=.08,tool="clamp",suture=true,materials={{"dressing",2}}},
    explore={label=getText("UI_SM_447"),fraction=.2,tool="blade",secondTool="forceps",materials={{"fluid",1}}},
    -- Fractions divide the unmodified major-surgery baseline across stages.
    repair={label=getText("UI_SM_449"),fraction=65/600,tool="blade",secondTool="clamp",suture=true},
    close={label=getText("UI_SM_445"),fraction=65/600,suture=true},
}
T.order={"examine","direct","adhesive","ordinary","pressure","packing","tourniquet","release","remove",
    "disinfect","iodine","wash","washSoap","clean","plantain","garlic","comfrey","stabilize","support","elastic","sling","cast","uncast","unsupport","warm","reduce","extract","drain","debride","rework","explore","repair","close"}
T.stages={"repair","close"}

function T.inventory(container,result)
    result=result or {}
    local items=container:getItems()
    for i=0,items:size()-1 do
        local item=items:get(i)
        table.insert(result,item)
        if instanceof(item,"InventoryContainer") then T.inventory(item:getInventory(),result) end
    end
    return result
end
local function inGroup(item,group)
    if group=="antiseptic" and item.getFluidContainer and item:getFluidContainer() then return M.Care.alcoholEntry(item,.15,true)~=nil end
    if (group=="fluid" or group=="antiseptic") and item:getFullType()=="Base.Disinfectant" then
        return M.Care.entryValid({item=item,group=group})
    end
    for _,id in ipairs(T.items[group]) do if item:getFullType()==id then return true end end
    return false
end
function T.activeWork(w,key)
    local work=w and w.procedures and w.procedures[key]
    if key=="repair" and w and not w.stages.control and w.procedures and w.procedures.control then
        work=w.procedures.control
    end
    return work and #work.units<work.total and work or nil
end
local packExcluded={examine=true,direct=true,remove=true,release=true,unsupport=true,uncast=true,rework=true}
local function packContents(pack)
    local items=T.inventory(pack:getInventory());local present={}
    for _,item in ipairs(items) do present[item]=true end
    return items,present
end
function T.packForPlan(player,plan)
    if not plan or #plan==0 then return nil end
    for _,pack in ipairs(T.inventory(player:getInventory())) do
        if M.isMedicalPack(pack) then
            local _,present=packContents(pack);local complete=true
            for _,entry in ipairs(plan) do
                if not present[entry.item] then complete=false;break end
            end
            if complete then return pack end
        end
    end
end
function T.packForTreatment(player,key,w,plan)
    if packExcluded[key] then return nil end
    return T.packForPlan(player,plan or T.plan(player,key,T.activeWork(w,key),nil,nil,nil,w))
end
-- A menu selection is a full item type, restricted to this treatment's supplies.
-- Nil preserves automatic selection for native actions and other callers.
function T.validDressingMaterial(key,material)
    if material==nil then return true end
    if type(material)~="string" then return false end
    if key=="tourniquet" then return T.improvisedTourniquet(material) or stabilizationCloth[material]==true end
    if key=="tourniquet" and T.improvisedTourniquet(material) then return true end
    local def=T.defs[key];local accepts=false
    for _,need in ipairs(def and def.materials or {}) do if need[1]=="dressing" then accepts=true end end
    if not accepts then return false end
    for _,id in ipairs(T.items.dressing) do if id==material then return true end end
    return false
end
function T.plan(player,key,work,preferred,items,material,wound)
    if key=="tourniquet" and T.usesTOCTourniquets() then return nil,getText("UI_SM_362") end
    if not T.validDressingMaterial(key,material) then return nil,getText("UI_SM_Net_invalid") end
    local def=T.defs[key]
    if not items and not packExcluded[key] then
        -- Use the same supplies that earn the timing bonus. An explicit native
        -- selection must stay in this pack; separate packs never pool a bonus.
        for _,pack in ipairs(T.inventory(player:getInventory())) do
            if M.isMedicalPack(pack) then
                local contents,present=packContents(pack)
                if not preferred or present[preferred] then
                    -- Explicit items prevent recursively searching for packs.
                    local plan=T.plan(player,key,work,preferred,contents,material,wound)
                    if plan and #plan>0 then return plan end
                end
            end
        end
    end
    items=items or T.inventory(player:getInventory())
    if preferred then
        local ordered={};for i,item in ipairs(items) do ordered[i]=item end;items=ordered
        for i,item in ipairs(items) do
            if item==preferred then table.remove(items,i); table.insert(items,1,item); break end
        end
    end
    if key=="tourniquet" then
        local strap,windlass
        for _,item in ipairs(items) do
            local id=item:getFullType()
            if not strap and (not material or material==id) and (stabilizationCloth[id] or T.improvisedTourniquet(id)) and not item:isEquipped() then strap=item end
            if not windlass and inGroup(item,"windlass") and M.Care.entryValid({item=item,group="tourniquetWindlass"}) then windlass=item end
        end
        if not strap then return nil,getText("UI_SM_TourniquetNeedStrap") end
        if not windlass then return nil,getText("UI_SM_TourniquetNeedWindlass") end
        return {{item=strap,consume=true,group="tourniquetStrap"},{item=windlass,consume=true,group="tourniquetWindlass"}}
    end
    local extra,reason=M.Care.extraPlan(player,key,items)
    if not extra then return nil,reason end
    local used,plan={},extra
    for _,entry in ipairs(plan) do used[entry.item]=true end
    local paid=work and work.paid or {}
    -- A finished vanilla splint already contains its bindings. Once a Careful
    -- checkpoint has consumed one, resume that same supply plan without cloth.
    if key=="support" and (not work or not work.supportType or work.supportType=="Base.Splint")
        and (not preferred or preferred:getFullType()=="Base.Splint") then
        if work and work.supportType=="Base.Splint" and (paid.support or 0)>0 then return plan end
        for _,item in ipairs(items) do
            if not used[item] and item:getFullType()=="Base.Splint"
                and M.Care.entryValid({item=item,group="support"}) then
                plan[#plan+1]={item=item,consume=true,group="support",fullCount=1}
                return plan
            end
        end
    end
    local function take(group,count,consume)
        local remaining=consume and math.max(0,count-(paid[group] or 0)) or count
        for _=1,remaining do
            local found
            for _,item in ipairs(items) do
                if not used[item] and (group~="dressing" or not material or item:getFullType()==material)
                    and (key~="stabilize" or group~="dressing" or stabilizationCloth[item:getFullType()])
                    and inGroup(item,group) and M.Care.entryValid({item=item,group=group}) then found=item; break end
            end
            if not found then return false,getText("UI_SM_251",count,M.materialName(group)) end
            used[found]=true
            local entry=group=="antiseptic" and M.Care.alcoholEntry(found,.15,true) or nil
            entry=entry or {item=found,consume=consume,group=group}
            if entry.fluidAmount then entry.strictFluid=true end
            entry.fullCount=count;table.insert(plan,entry)
        end
        return true
    end
    for _,need in ipairs(def.materials or {}) do
        local count=need[2]
        if key=="stabilize" then
            if not wound then return nil,getText("UI_SM_264") end
            count=T.stabilizationCount(wound)
        end
        local ok,reason=take(need[1],count,true)
        if not ok then
            -- A wash of clean water and soap is an alternative when no
            -- prepared irrigation or other fluid is available. Keep the
            -- fluid group so Careful checkpoints share the existing receipt.
            if key=="clean" and need[1]=="fluid" then
                local water,soap
                for _,item in ipairs(items) do
                    if not used[item] and not water and M.Care.water(item,.25) then water=item end
                    if not used[item] and item:getFullType()=="Base.Soap2" and item:getCurrentUses()>0 then soap=item end
                end
                if water and soap and water~=soap then
                    plan[#plan+1]={item=water,consume=true,group="fluid",fluidAmount=.25,waterAmount=.25,fullCount=1}
                    plan[#plan+1]={item=soap,consume=true,group="soap",fullCount=1}
                    used[water]=true;used[soap]=true;ok=true
                end
            end
            if not ok then return nil,reason end
        end
    end
    for _,group in ipairs({def.tool or false,def.secondTool or false}) do
        if group then
            local ok,reason=take(group,1,false)
            if not ok then return nil,reason end
        end
    end
    if def.suture then
        local method=work and work.sutureMethod
        if not method and preferred then
            if inGroup(preferred,"suture") then method="suture"
            elseif inGroup(preferred,"needle") or inGroup(preferred,"thread") then method="needle" end
        end
        if not method then
            for _,item in ipairs(items) do
                if not used[item] and inGroup(item,"suture") then method="suture"; break end
            end
            method=method or "needle"
        end
        if method=="suture" then
            local ok,reason=take("suture",1,true)
            if not ok then return nil,reason end
        else
            local ok,reason=take("needle",1,false)
            if not ok then return nil,reason end
            ok,reason=take("thread",1,true)
            if not ok then return nil,reason end
        end
        plan.sutureMethod=method
    end
    return plan
end
function T.consume(plan,source)
    -- Validate the whole reservation before spending anything. Careful work
    -- pays at completed checkpoints; Quick work pays at action completion.
    for _,entry in ipairs(plan) do
        local item=entry.item
        if not M.Care.entryValid(entry) then return false end
        if not item:getContainer() or not item:getContainer():contains(item) then return false end
        if (entry.group=="fluid" or entry.group=="antiseptic") and item:getFluidContainer() and item:getFluidContainer():getAmount()<.05 then return false end
    end
    for _,entry in ipairs(plan) do
        if M.Net and M.Net.markInventoryItem then M.Net.markInventoryItem(entry.item) end
        if entry.consume then
            local item=entry.item
            if entry.group=="washWater" then
                local f=item:getFluidContainer();f:adjustAmount(math.max(0,f:getAmount()-entry.amount))
            elseif entry.group=="soap" or entry.group=="iodine" or entry.group=="assay" then item:UseAndSync()
            elseif (entry.group=="fluid" or entry.group=="antiseptic") and item:getFluidContainer() then
                local f=item:getFluidContainer(); f:adjustAmount(math.max(0,f:getAmount()-(entry.fluidAmount or .05)))
            elseif entry.group=="thread" or entry.group=="fluid" or entry.group=="antiseptic" then item:UseAndSync()
            else
                local container=item:getContainer();container:Remove(item)
                if isServer() and not (M.Net and M.Net.operator) then sendRemoveItemFromContainer(container,item) end
            end
            if isServer() and item:getContainer() and not (M.Net and M.Net.inventoryChanges) then
                item:syncItemFields()
                if M.Net and M.Net.operator then syncItemModData(M.Net.operator,item) end
            end
        elseif M.S and M.S.tools[entry.item:getFullType()] then M.S.useTool(entry.item,source) end
    end
    return true
end
function T.required(w,key)
    local def=M.catalog[w.kind]
    if key=="control" then
        if not def.major then return false end
        local flow=M.unclottedBleed(w)
        if not def.internal then flow=flow-M.clotCapacity(w) end
        -- Temporary dressings and tourniquets are removed for surgery, but a
        -- wound that has clotted does not need surgical bleeding control.
        return flow>0.000001
    end
    if key=="explore" then return false end
    if key=="repair" then return def.major==true end
    if key=="close" then return (def.major or def.open) and w.kind~="burn" and w.kind~="scratch" and w.kind~="bite" end
    return false
end
function T.biteClosure(state,w)
    -- Human bites heal through cleaning/dressing by default. Elective closure
    -- is restricted to an examined, fresh, minor facial tear without infection
    -- or an unresolved source. Punctures and hand/limb bites are never sutured.
    return state.examined[w.id]~=nil and w.part==8 and w.severity>=.85 and w.severity<=1
        and M.now()-w.created<=360 and w.contamination<=.15 and w.infection<=.05
        and (w.abscess or 0)<=.1 and (w.deadTissue or 0)<=.1 and not w.retained
        and w.dressing.kind=="none"
end
local function indicated(state,w,key)
    if not w then return false,getText("UI_SM_264") end
    if not T.defs[key] then return false,getText("UI_SM_429") end
    local def=M.catalog[w.kind]
    if key=="examine" then return true end
    -- Covering an open external wound remains useful after bleeding stops;
    -- this belongs to the basic dressing, not a separate closure treatment.
    if key=="ordinary" or key=="adhesive" then return def.open==true and not def.internal,getText("UI_SM_286") end
    -- Packing fills a deep wound or an open cavity (drained abscess). A
    -- shallow wound has nothing to pack; it is bandaged instead.
    if key=="packing" then
        if w.stages.close then return false,getText("UI_SM_145") end
        return def.open and not def.internal and (def.major or w.cavityOpen==true) and w.bleed>0,getText("UI_SM_PackNotIndicated")
    end
    -- A scratch barely bleeds; compression beyond a plain bandage is not needed.
    if key=="pressure" then
        return def.open and w.kind~="scratch" and w.bleed>0,getText(w.kind=="scratch" and "UI_SM_PressureNotIndicated" or "UI_SM_271")
    end
    if key=="direct" then return def.open and M.bleedRate(w,false,state)>0,getText("UI_SM_271") end
    if key=="release" then return state.tourniquets and state.tourniquets[w.part]~=nil,getText("UI_SM_281") end
    if key=="remove" then return w.dressing.kind~="none",getText("UI_SM_270") end
    if key=="tourniquet" then return not T.usesTOCTourniquets() and M.limb(w.part) and w.bleed>0 and not M.tourniquet(state,w),getText("UI_SM_362") end
    if key=="wash" or key=="washSoap" then
        if w.stages.close then return false,getText("UI_SM_145") end
        if M.Care.cleaningKind(w)~="wash" then return false,getText("UI_SM_WashShallowOnly") end
        return M.Care.needsCleaning(w),getText("UI_SM_AlreadyClean")
    end
    if key=="iodine" or key=="disinfect" then
        if not def.open then return false,getText("UI_SM_146") end
        return (w.sterileUntil or 0)<=M.now(),getText("UI_SM_AntisepticActive")
    end
    if key=="elastic" then return w.kind=="sprain" and not w.supported,getText("UI_SM_372") end
    if key=="sling" then return def.orthopedic and w.part<=5 and not w.supported,getText("UI_SM_370") end
    if key=="cast" then
        return w.kind=="fracture" and M.limb(w.part) and w.supported and M.supportProfile(w).rigid
            and w.supportType~="SurvivorMedicine.CastKit" and (w.alignmentQuality or 0)>=.45
            and not M.Care.openRegion(state,w.part),getText("UI_SM_031")
    end
    if key=="uncast" then return w.supported and w.supportType=="SurvivorMedicine.CastKit",getText("UI_SM_266") end
    if key=="stabilize" then return w.kind=="fracture" and not w.supported,getText("UI_SM_371") end
    if key=="support" then return def.orthopedic and (w.kind~="fracture" or M.limb(w.part)) and (not w.supported or w.supportType=="SurvivorMedicine.StabilizationWrap"),getText("UI_SM_371") end
    if key=="unsupport" then return w.supported==true and w.supportType~="SurvivorMedicine.CastKit",getText("UI_SM_280") end
    if key=="warm" then return w.kind=="frostbite" and not w.protected,getText("UI_SM_283") end
    if key=="reduce" then return w.kind=="dislocation" and M.P.jointForPart[w.part]~=nil and not w.reduced,getText("UI_SM_284") end
    if key=="extract" then
        if w.stages.close then return false,getText("UI_SM_145") end
        return w.retained==true,getText("UI_SM_275")
    end
    if key=="drain" then return (w.abscess or 0)>.1,getText("UI_SM_269") end
    if key=="debride" then return (w.kind=="necrosis" and not w.debrided) or (w.deadTissue or 0)>.1,getText("UI_SM_273") end
    if key=="plantain" or key=="garlic" then return def.open==true,getText("UI_SM_367") end
    if key=="comfrey" then return w.kind=="fracture",getText("UI_SM_363") end
    if key=="clean" then
        if w.stages.close then return false,getText("UI_SM_145") end
        local kind=M.Care.cleaningKind(w)
        if kind~="irrigate" and kind~="burn" then return false,getText("UI_SM_IrrigateDeepOnly") end
        return M.Care.needsCleaning(w),getText("UI_SM_AlreadyClean")
    end
    if key=="rework" then return M.poorSurgery(w,"repair") or w.stages.close~=nil,getText("UI_SM_278") end
    if T.defs[key].fraction then
        local electiveBite=key=="close" and w.kind=="bite"
        if electiveBite and not T.biteClosure(state,w) then return false,getText("UI_SM_BiteClosure") end
        if not T.required(w,key) and not electiveBite then return false,getText("UI_SM_429") end
        if w.stages[key] then return false,getText("UI_SM_428") end
        if key=="explore" and T.required(w,"control") and not w.stages.control then return false,getText("UI_SM_094") end
        if key=="repair" and w.stages.close then return false,getText("UI_SM_145") end
        if key=="close" and state.examined[w.id]~=nil
            and ((w.abscess or 0)>.1 or (w.deadTissue or 0)>.1 or w.infection>.25) then return false,getText("UI_SM_357") end
        if key=="close" and def.major and not w.stages.repair then return false,getText("UI_SM_358") end
        return true
    end
    if w.kind=="internal" then return false,getText("UI_SM_149") end
    return def.open and w.bleed>0,getText("UI_SM_271")
end
-- Clinical indication and physical access are separate: menus may plan a
-- procedure under a dressing/cast, while execution still requires bare access.
local uncovered={extract=true,drain=true,debride=true,control=true,explore=true,repair=true,close=true,rework=true,
    wash=true,washSoap=true,clean=true,iodine=true,disinfect=true}
function T.accessSteps(state,w,key)
    local steps={}
    if not w or not uncovered[key] then return steps end
    -- Casts cover the region and can belong to a different tracked injury.
    for _,other in ipairs(M.onPart(state,w.part)) do
        if other.supported and other.supportType=="SurvivorMedicine.CastKit" then steps[#steps+1]={id=other.id,key="uncast"} end
    end
    if w.dressing.kind~="none" then steps[#steps+1]={id=w.id,key="remove"} end
    return steps
end
function T.eligible(state,w,key,planning)
    local ok,reason=indicated(state,w,key)
    if not ok then return false,reason end
    if uncovered[key] and not planning then
        if M.Care.castOn(state,w.part) then return false,getText("UI_SM_RemoveCastFirst"),"uncast" end
        if w.dressing.kind~="none" then return false,getText("UI_SM_RemoveBandageFirst"),"remove" end
    end
    return true
end
T.skillOptions={packing="PackingFirstAid",extract="ExtractionFirstAid",reduce="JointReductionFirstAid",
    close="SuturingFirstAid",drain="DrainageFirstAid",debride="DebridementFirstAid",
    repair="TissueRepairFirstAid"}
function T.skillAllowed(player,key)
    local option=T.skillOptions[key]
    local needed=(M.option("RequireFirstAid") and option) and M.option(option) or 0
    if needed>0 and player:getPerkLevel(Perks.Doctor)<needed then return false,getText("UI_SM_RequiresFirstAid",needed) end
    return true
end
function T.check(player,state,w,key,careful,items,planning,material)
    local ok,reason=T.eligible(state,w,key,planning)
    if not ok then return false,reason end
    local skilled,skillReason=T.skillAllowed(player,key)
    if not skilled then return false,skillReason end
    if not careful and M.requiresMinigame(w,key) then return false,getText("UI_SM_MinigameRequired") end
    if careful and M.P.kind(w,key) and not M.option("Minigames") then return false,getText("UI_SM_069") end
    local plan,missing=T.plan(player,key,T.activeWork(w,key),nil,items,material,w)
    if not plan then return false,missing end
    return true,nil,plan
end
-- This is a read-only preflight, not permission to execute through coverings.
-- Validate the requested care and every removal before spending any supplies.
function T.preview(player,state,w,key,careful,items,material)
    local steps=T.accessSteps(state,w,key)
    local ok,reason,plan=T.check(player,state,w,key,careful,items,true,material)
    if not ok then return false,reason,nil,steps end
    for _,step in ipairs(steps) do
        local allowed,why,removalPlan=T.check(player,state,M.find(state,step.id),step.key,false,items)
        if not allowed then return false,why,nil,steps end
        step.plan=removalPlan
    end
    return true,nil,plan,steps
end
function T.duration(player,key,careful,w,plan)
    if careful and w and M.P.kind(w,key) then return nil end
    local d=T.defs[key]
    local baseline=(d.fraction and 600*d.fraction or d.seconds)*(not careful and key~="direct" and .25 or 1)
    local multiplier=1
    if not careful and not packExcluded[key] then
        if T.packForTreatment(player,key,w,plan) then multiplier=.75 end
    end
    local skill=player:getPerkLevel(Perks.Doctor)
    -- Match ISApplyBandage's 120 - 4 * First Aid timed-action ticks.
    -- Other quick procedures retain our independent skill scaling.
    if not careful and (key=="ordinary" or key=="adhesive") then
        return (120-4*skill)/48*multiplier*M.option("Duration")*(w and M.P.remaining(w,key) or 1)
    end
    return baseline*multiplier*M.option("Duration")/(1+.3*skill)*(w and M.P.remaining(w,key) or 1)
end
T.medicalClothing={
    ['Base.Gloves_Surgical']={group="gloves",bonus=.05},
    ['Base.Hat_SurgicalMask']={group="mask",bonus=.025},
    ['Base.Hat_SurgicalCap']={group="cap",bonus=.025},
    ['Base.Shirt_Scrubs']={group="top",bonus=.025},
    ['Base.Tshirt_Scrubs']={group="top",bonus=.025},
    ['Base.Trousers_Scrubs']={group="trousers",bonus=.025},
}
function T.medicalClothingStatus(item)
    if item:getCondition()<=0 or item:getHolesNumber()>0 then return "torn" end
    if item:getBloodlevel()>0 or item:getDirtiness()>10 then return "dirty" end
end
function T.cleanMedicalClothing(item) return T.medicalClothingStatus(item)==nil end
function T.clothingPreparation(player,items)
    local groups={}
    for _,item in ipairs(items or T.inventory(player:getInventory())) do
        local garment=T.medicalClothing[item:getFullType()]
        if garment and player:isEquippedClothing(item) then
            local status=T.medicalClothingStatus(item)
            if not groups[garment.group] or (groups[garment.group].status and not status) then
                groups[garment.group]={item=item,status=status,bonus=status and 0 or garment.bonus}
            end
        end
    end
    local bonus,rows=0,{}
    for _,group in ipairs({"gloves","mask","cap","top","trousers"}) do
        local row=groups[group]
        if row then bonus=bonus+row.bonus;rows[#rows+1]=row end
    end
    return bonus,rows
end
function T.preparation(player,w)
    local skill=player:getPerkLevel(Perks.Doctor)
    local bonus=0
    local hasHolder=false
    local items=T.inventory(player:getInventory())
    bonus=bonus+T.clothingPreparation(player,items)
    for _,item in ipairs(items) do
        -- Equipment availability grants one bonus; spare instruments do not
        -- substitute for First Aid skill.
        if not hasHolder and item:getFullType()=="Base.SutureNeedleHolder" then bonus=bonus+.05;hasHolder=true end
    end
    local square=player:getCurrentSquare()
    -- Lighting is sampled by the owning client; dedicated servers have no
    -- per-local-player light index for remote doctors.
    local bright=isServer() and M.runtimeFor(player).bright
    if not isServer() then bright=square and square:getLightLevel(player:getPlayerNum())>.5 end
    if bright then bonus=bonus+.05 end
    if player:isSitOnGround() then bonus=bonus+.05 end
    if player:getBodyDamage():getPainReduction()>0 then bonus=bonus+.05 end
    return M.clamp(.35+skill*.045+bonus+(1-w.contamination)*.1,.2,.95)
end
function T.source(player,state,w)
    local patient=M.patientByState[state] or player
    -- Survivor descriptor IDs persist with the character and distinguish two
    -- patients whose first wounds were imported during the same world tick.
    return tostring(patient:getDescriptor():getID())..":"..tostring(w.created)..":"..w.id
end
function T.materials(plan,source)
    local meta={clean=1,sterile=false,prepared=false,materials={},capacity=0}
    for _,entry in ipairs(plan) do
        local id=entry.item:getFullType()
        if entry.group=="antiseptic" then meta.antisepticStrength=entry.power or 1 end
        if id=="SurvivorMedicine.PressurePad" or id=="SurvivorMedicine.BurnDressing" then meta.prepared=true end
        if M.S and M.S.preparable(entry.item) then
            local preparation=M.S.condition(entry.item)
            local clean=(source and preparation.source==source) and preparation.contactClean or preparation.clean
            meta.clean=math.min(meta.clean,clean)
        end
        if entry.group=="support" then meta.supportType=id end
        if entry.group=="tourniquetWindlass" then
            local item=entry.item
            meta.windlass={type=id,condition=item.getCondition and item:getCondition() or nil,
                customName=item.isCustomName and item:isCustomName() and item:getName() or nil,
                favorite=item.isFavorite and item:isFavorite() or nil,
                modData=item.hasModData and item:hasModData() and item:getModData() or nil}
        end
        -- Preserve the actual consumed dressing ID for native readers. A
        -- multi-material dressing reports the first dressing in its plan.
        if entry.group=="dressing" or entry.group=="adhesive" then
            local sterile=M.S.condition(entry.item).sterile==true
            -- Sterile instruments cannot sterilize gauze. Every dressing in a
            -- combined application must be sterile, using its current condition.
            if meta.dressingType then meta.sterile=meta.sterile and sterile
            else meta.sterile=sterile end
            meta.dressingType=meta.dressingType or id
            if entry.consume then
                meta.materials[id]=(meta.materials[id] or 0)+1
                meta.capacity=meta.capacity+(M.dressingAbsorbency[id] or 1)
            end
        end
    end
    return meta
end
local function mergeMaterials(target,source)
    target.clean=math.min(target.clean,source.clean)
    target.prepared=target.prepared or source.prepared
    target.supportType=target.supportType or source.supportType
    target.capacity=(target.capacity or 0)+(source.capacity or 0)
    target.materials=target.materials or {}
    for id,count in pairs(source.materials or {}) do target.materials[id]=(target.materials[id] or 0)+count end
    -- No dressing in this checkpoint is neutral; a nonsterile dressing is not.
    -- Use the material identity to distinguish those cases without a new ledger.
    if source.dressingType then
        if target.dressingType then target.sterile=target.sterile and source.sterile
        else target.sterile=source.sterile end
        target.dressingType=target.dressingType or source.dressingType
    end
end
function T.syncBandage(patient,state,index)
    local view=M.bandageView(state,index)
    patient:getBodyDamage():getBodyParts():get(index):setBandaged(view.bandaged,view.getBandageLife,false,view.getBandageType)
    if M.NativeWounds and M.NativeWounds.noteBandageSync then M.NativeWounds.noteBandageSync(patient,index) end
end
local function returnDressingCloth(player,w)
    local dressing=w.dressing
    if dressing.kind~="ordinary" and dressing.kind~="pressure" then return end
    local materials=dressing.materials
    -- Retire the receipt first, so retries cannot return the same cloth twice.
    dressing.materials=nil
    M.Care.returnCloth(player,materials)
end
local function applyDressing(player,state,w,kind,quality,meta)
    returnDressingCloth(player,w)
    local materials={};for id,count in pairs(meta.materials or {}) do materials[id]=count end
    local dressing={kind=kind,clean=meta.clean,saturation=0,
        security=math.min(1,.55+.45*quality+(meta.prepared and .1 or 0)),applied=M.now(),
        sterile=meta.sterile,itemType=meta.dressingType,materials=materials,
        capacity=M.dressingCapacity({capacity=meta.capacity,itemType=meta.dressingType})}
    w.dressing=dressing
end
function T.apply(player,state,w,key,quality,meta)
    M.Care.noteCleaningNeed(w)
    local now=M.now()
    local patient=M.patientByState[state] or player
    -- Capture the original native factor before returnSupport clears it.
    -- A cast doubles that splint's healing rate, independent of the cast
    -- applicator's skill. Do not multiply an existing cast again.
    local priorSplintFactor
    if key=="cast" and w.nativeFracture and w.supportType~="SurvivorMedicine.CastKit" then
        local part=patient:getBodyDamage():getBodyParts():get(w.part)
        local factor=M.Native.read(part,"getSplintFactor")
        if type(factor)=="number" and factor>0 and factor<math.huge then priorSplintFactor=factor end
    end
    if key=="drain" or key=="extract" or key=="debride" or key=="explore" or key=="repair" or key=="close" then
        w.contamination=M.clamp(w.contamination+(1-meta.clean)*.15,0,1)
    end
    if key=="wash" or key=="washSoap" then M.Care.wash(w,key=="washSoap")
    elseif key=="elastic" or key=="sling" or key=="cast" then
        local alignment=w.alignmentQuality
        if key=="cast" then M.Care.returnSupport(player,w,patient) end
        w.supported=true;w.supportType=({elastic="SurvivorMedicine.ElasticBandage",sling="SurvivorMedicine.Sling",cast="SurvivorMedicine.CastKit"})[key]
        w.alignmentQuality=key=="cast" and alignment or quality
    elseif key=="uncast" then M.Care.returnSupport(player,w,patient)
    elseif key=="examine" then state.examined[w.id]=now
    elseif key=="direct" then return true
    elseif key=="release" then
        local device=state.tourniquets and state.tourniquets[w.part]
        if device and device.windlass and device.windlass.type then
            local windlass=device.windlass
            local item=player:getInventory():AddItem(windlass.type)
            if not item then return false end
            -- Retire the receipt immediately after adding, so a later error
            -- cannot duplicate the returned item when release is retried.
            device.windlass=nil
            if windlass.condition and item.setCondition then item:setCondition(windlass.condition) end
            if windlass.customName and item.setName then item:setName(windlass.customName);item:setCustomName(true) end
            if windlass.favorite and item.setFavorite then item:setFavorite(true) end
            if windlass.modData and item.getModData then
                local data=item:getModData()
                for k,v in pairs(windlass.modData) do data[k]=v end
            end
            if isServer() and not (M.Net and M.Net.operator) then sendAddItemToContainer(item:getContainer(),item) end
        end
        state.tourniquets[w.part]=nil
    elseif key=="tourniquet" then
        state.tourniquets=state.tourniquets or {}
        state.tourniquets[w.part]={applied=now,security=math.min(1,.55+.45*quality),windlass=meta.windlass}
    elseif key=="remove" then
        returnDressingCloth(player,w)
        w.dressing={kind="none",clean=1,saturation=0,security=1}
        w.stages.dress=nil;M.P.invalidate(w,"dress")
        T.syncBandage(patient,state,w.part)
    elseif key=="adhesive" or key=="ordinary" or key=="pressure" or key=="packing" then
        if w.stages.dress then
            w.stages.dress=nil;M.P.invalidate(w,"dress")
        end
        applyDressing(player,state,w,key,quality,meta)
        w.doctorSkill=player:getPerkLevel(Perks.Doctor)
        T.syncBandage(patient,state,w.part)
    elseif key=="disinfect" or key=="iodine" then
        local power=meta.antisepticStrength or 1
        w.sterileUntil=math.max(w.sterileUntil or 0,now+(key=="iodine" and 360 or 180)*power)
        w.contamination=math.max(0,w.contamination-(.2+.3*quality)*power)
        if w.infection<.5 then w.infection=math.max(0,w.infection-.1*power) end
        w.treatmentPain=math.min(25,(w.treatmentPain or 0)+(key=="iodine" and 1 or 4)*power)
    elseif key=="plantain" or key=="garlic" or key=="comfrey" then
        -- Local adjuncts refresh one application; repeated poultices do not
        -- stack, refill health, stabilize fractures or treat systemic sepsis.
        w.topicals=w.topicals or {}
        w.topicals[key]={strength=.1+.15*quality,expires=now+720}
        if key=="comfrey" and w.nativeFracture then
            local part=patient:getBodyDamage():getBodyParts():get(w.part)
            part:setComfreyFactor((.1+.15*quality)*100)
            if isServer() then syncBodyPart(part,0x0000001000000000) end
        end
    elseif key=="clean" then
        -- Physical cleaning does not grant or shorten chemical antisepsis.
        w.contamination=math.max(0,w.contamination-(.3+.5*quality)*(meta.cleaningFraction or 1))
        w.contamination=math.min(.24,w.contamination)
        w.irrigationNeeded=nil
        if not meta.mechanicalOnly and w.infection<.5 then w.infection=math.max(0,w.infection-.2) end
        if w.kind=="burn" then w.burnWashReference=M.burnSeverity(w) end
        if w.kind=="maggots" then w.cleaned=true end
        if w.cavityOpen then w.cavityClean=true end
    elseif key=="stabilize" then
        w.supported=true;w.supportType="SurvivorMedicine.StabilizationWrap";w.supportMaterial=meta.dressingType;w.alignmentQuality=0
        w.supportMaterials={};for id,count in pairs(meta.materials or {}) do w.supportMaterials[id]=count end
    elseif key=="support" then
        if w.supportType=="SurvivorMedicine.StabilizationWrap" then M.Care.returnSupport(player,w,patient) end
        w.supported=true
        w.supportType=meta.supportType
        w.alignmentQuality=quality
    elseif key=="unsupport" then M.Care.returnSupport(player,w,patient)
    elseif key=="warm" then w.protected=true
    elseif key=="reduce" then w.reduced=true; w.alignmentQuality=quality
    elseif key=="drain" then
        w.abscess=0; w.cavityOpen=true; w.stages.close=nil; M.P.invalidate(w,"close")
        w.stages.dress=nil; M.P.invalidate(w,"dress")
        w.contamination=math.max(.2,w.contamination); w.clot=math.max(0,w.clot-.1)
        applyDressing(player,state,w,"packing",quality,meta)
        T.syncBandage(patient,state,w.part)
    elseif key=="debride" then
        w.debrided=true; w.deadTissue=0; w.contamination=.05+.25*(1-quality)+(1-meta.clean)*.15
        w.stages.close=nil; w.stages.dress=nil; M.P.invalidate(w,"close"); M.P.invalidate(w,"dress")
    elseif key=="extract" then w.retained=false; w.debris=false; w.clot=math.max(0,w.clot-.1)
    elseif key=="rework" then
        -- Reopening poor deep work must permit repair again; otherwise its
        -- saved low grade would remain permanently locked behind eligibility.
        local repair=w.stages.repair
        if type(repair)=="table" and repair.quality and repair.quality<.4 then
            w.stages.repair=nil;w.repaired=nil;M.P.invalidate(w,"repair")
        end
        w.stages.close=nil; w.stages.dress=nil; w.poorStitches=false
        w.reopened=true;w.clot=math.max(0,w.clot-.1)
        M.P.invalidate(w,"close"); M.P.invalidate(w,"dress")
    end
    if w.nativeFracture and (key=="stabilize" or key=="support" or key=="cast" or key=="sling") then
        local part=patient:getBodyDamage():getBodyParts():get(w.part)
        -- At .1 vanilla heals at its untreated rate: lower positive factors
        -- perversely make a supported fracture heal more slowly than untreated.
        local factor=(key=="sling" or (key=="stabilize" and M.limb(w.part))) and .1 or (.25+player:getPerkLevel(Perks.Doctor)/4)
        if key=="cast" and priorSplintFactor then factor=priorSplintFactor*2 end
        part:setSplint(true,factor)
        -- Vanilla and other mods inspect the native item identity. The
        -- cloth-only stabilization has no splint item or splint graphic.
        if key=="support" then part:setSplintItem(w.supportType) end
        w.nativeSupportFactor=factor;w.nativeSupportItem=M.Native.read(part,"getSplintItem")
        if isServer() then syncBodyPart(part,0x430000000) end
    end
    if T.defs[key].fraction then
        w.stages[key]={time=now,quality=quality}
        if key=="repair" then w.repaired=true end
        if key=="explore" then state.examined[w.id]=now end
        if key=="control" then w.controlProgress=quality end
        if key=="close" then w.reopened=false; w.cavityOpen=nil; w.cavityClean=nil end
    end
    -- General care quality is separate from saved structural repair/closure
    -- grades. Physiology reads healingQuality(), so dressings cannot rewrite surgery.
    if key~="examine" and key~="remove" and key~="release" then w.quality=quality end
    w.doctorSkill=player:getPerkLevel(Perks.Doctor)
    if quality<.4 and (key=="repair" or key=="close") then
        w.contamination=M.clamp(w.contamination+.04,0,1)
        M.tell(player,getText("UI_SM_191"))
    end
    -- Retain the compatibility flag, derived from the surviving surgical grades.
    w.poorStitches=M.poorSurgery(w,"repair") or M.poorSurgery(w,"close")
    addXp(player,Perks.Doctor,key=="examine" and 1 or 3)
    return true
end
function T.finish(player,state,w,key,quality,plan)
    if M.requiresMinigame(w,key) or not T.skillAllowed(player,key) then return false end
    if not T.eligible(state,w,key) then return false end
    local carried={}
    for _,item in ipairs(T.inventory(player:getInventory())) do carried[item]=true end
    for _,entry in ipairs(plan) do if not carried[entry.item] then return false end end
    local meta=T.materials(plan,T.source(player,state,w))
    if not T.consume(plan,T.source(player,state,w)) then return false end
    local work=T.activeWork(w,key)
    if work then
        mergeMaterials(meta,work)
        meta.cleaningFraction=1-M.P.progress(work)
        for _,entry in ipairs(plan) do
            if entry.consume then work.paid[entry.group]=(work.paid[entry.group] or 0)+1 end
        end
        -- Switching an interrupted stage to Quick completes only the unpaid,
        -- unfinished work. Earlier quality and spent supplies stay accounted.
        while #work.units<work.total do work.units[#work.units+1]={quality=quality,mode="quick"} end
        quality=M.P.mean(work)
    end
    -- Quick deep repair includes securing any active surgical bleeding source.
    -- Both effects are committed together, after all supplies are validated.
    if key=="repair" and T.required(w,"control") and not w.stages.control then
        w.stages.control={time=M.now(),quality=quality}
        w.controlProgress=quality
    end
    return T.apply(player,state,w,key,quality,meta)
end
function T.traits(player,w,key,plan)
    local skill=player:getPerkLevel(Perks.Doctor)
    local prep=T.preparation(player,w)
    local stats=player:getStats()
    local fatigue=stats:get(CharacterStat.FATIGUE)
    local stress=stats:get(CharacterStat.STRESS)
    local pain=(w.treatmentPain or 0)/30+M.catalog[w.kind].pain*(1-w.progress)/100
    local precision,needle=0,0
    for _,item in ipairs(T.inventory(player:getInventory())) do
        local id=item:getFullType()
        if id=="Base.SutureNeedleHolder" or id=="Base.Tweezers" then precision=.004 end
        if id=="Base.SutureNeedle" then needle=.003 end
    end
    local work=T.activeWork(w,key)
    if work and work.sutureMethod=="suture" and (work.paid.suture or 0)>0 then needle=.003 end
    if key=="extract" and plan then
        -- Handling reflects the instrument actually selected, not another tool
        -- merely present in the inventory or in a different medical pack.
        precision=0
        for _,entry in ipairs(plan) do
            if entry.group=="forceps" and entry.item then
                local id=entry.item:getFullType()
                if id=="Base.SutureNeedleHolder" or id=="Base.Tweezers" then precision=.004
                elseif id=="Base.Tweezers_Forged" or id=="Base.Forceps_Forged" then precision=.001 end
                break
            end
        end
    end
    if key=="close" or key=="repair" then precision=precision+needle end
    return {preparation=prep,skill=skill,tolerance=.035+skill*.002+prep*.012+precision,
        wobble=math.max(.001,.012-skill*.0008+fatigue*.004+stress*.003+pain*.003-precision)}
end
function T.beginCareful(w,key)
    if key=="repair" and not w.stages.control and (T.required(w,"control")
        or w.procedures and w.procedures.control and #w.procedures.control.units>0) then
        return M.P.work(w,"control")
    end
    local previous=w.procedures and w.procedures[key]
    if previous and #previous.units>=previous.total then M.P.invalidate(w,key) end
    return M.P.work(w,key)
end
function T.fault(w,work,amount)
    local n=M.P.next(work)
    work.faults[n]=(work.faults[n] or 0)+amount
    work.attempts=work.attempts+1
    -- Consequences are local pain/tissue trauma, never arbitrary HP charges.
    w.treatmentPain=math.min(25,(w.treatmentPain or 0)+amount*1.5)
    w.trauma=math.min(.35,(w.trauma or 0)+amount*.006)
    if (work.burnCut or work.tissueCut) and amount>0 then
        -- An imprecise cut into healthy skin leaves a small bleeding injury.
        w.bleed=math.max(w.bleed,.015);w.clot=0
    end
end
function T.commitWork(player,state,w,key,work,score,preparation,material)
    local controlStage=key=="repair" and work.kind=="control"
    local workKey=controlStage and "control" or key
    if not T.skillAllowed(player,key) or not T.eligible(state,w,key) or w.procedures[workKey]~=work or #work.units>=work.total then return false end
    local plan=T.plan(player,key,work,nil,nil,material)
    if not plan then return false end
    local n=#work.units+1
    local target,selected={},{}
    for _,entry in ipairs(plan) do
        if not entry.consume then selected[#selected+1]=entry
        else
            local group=entry.group
            target[group]=math.ceil(entry.fullCount*n/work.total)
            if work.kind=="fracture" then
                local milestone=group=="support" and 3 or 4
                target[group]=n>=milestone and entry.fullCount or 0
            elseif work.kind=="reduce" then
                target[group]=n==work.total and entry.fullCount or 0
            end
            local due=target[group]-(work.paid[group] or 0)
            local already=0
            for _,v in ipairs(selected) do if v.consume and v.group==group then already=already+1 end end
            if already<due then selected[#selected+1]=entry end
        end
    end
    local meta=T.materials(selected,T.source(player,state,w))
    if not T.consume(selected,T.source(player,state,w)) then return false end
    work.sutureMethod=work.sutureMethod or plan.sutureMethod
    mergeMaterials(work,meta)
    for _,entry in ipairs(selected) do
        if entry.consume then work.paid[entry.group]=(work.paid[entry.group] or 0)+1 end
    end
    local quality=M.P.quality(preparation,score,work.faults[n])
    work.units[n]={quality=quality,mode="careful",time=M.now()}
    if quality<.4 then
        w.treatmentPain=math.min(25,(w.treatmentPain or 0)+2)
        w.trauma=math.min(.35,(w.trauma or 0)+.01)
    end
    if key=="control" or controlStage then w.controlProgress=M.P.progress(work)*M.P.mean(work)
    elseif key=="clean" then
        M.Care.noteCleaningNeed(w)
        w.contamination=math.max(0,w.contamination-(.3+.5*quality)/work.total)
    elseif key=="explore" then
        work.findings=work.findings or {}
        local findings={w.retained and getText("UI_SM_378") or getText("UI_SM_276"),
            w.contamination>.25 and getText("UI_SM_092") or getText("UI_SM_512"),
            w.infection>.4 and getText("UI_SM_199") or getText("UI_SM_359")}
        work.findings[n]=findings[n]
        state.examined[w.id]=M.now()
    end
    if #work.units==work.total then
        local resultMeta={clean=work.clean,sterile=work.sterile,supportType=work.supportType,dressingType=work.dressingType,prepared=work.prepared,materials=work.materials,capacity=work.capacity,cleaningFraction=0}
        local ok=T.apply(player,state,w,workKey,M.P.mean(work),resultMeta)
        if ok and controlStage then
            local repair=M.P.work(w,"repair")
            repair.sutureMethod=work.sutureMethod
            for group,count in pairs(work.paid) do repair.paid[group]=count end
            mergeMaterials(repair,work)
        end
        return ok
    end
    return true
end
return M
