from config import CACHE, game_dir, workshop_dir, atlas_metadata
def verify(J,jpype,Manager,run,root,mod):
    import re
    from pathlib import Path
    checks=[]
    native_names=set()
    for path in (game_dir()/'media/scripts').rglob('*.txt'):
        native_names.update(re.findall(r'\bitem\s+(\w+)\s*\{',path.read_text(encoding='utf-8-sig',errors='ignore')))
    references=set(re.findall(r'Base\.(\w+)',(mod/'42/media/scripts/SurvivorMedicine_Supplies.txt').read_text(encoding='utf-8')+(mod/'42/media/lua/client/SurvivorMedicine/Clinic.lua').read_text(encoding='utf-8')))
    assert not references-native_names, references-native_names
    checks.append({'name':'all new recipes and clinic actions reference existing installed vanilla item IDs','passed':True})

    import sys
    from PIL import Image
    scripts=(mod/'42/media/scripts/SurvivorMedicine_Supplies.txt').read_text(encoding='utf-8')
    for icon in re.findall(r'Icon\s*=\s*(SM_\w+)',scripts):
        path=mod/'42/media/textures'/('Item_'+icon+'.png')
        im=Image.open(path)
        assert im.size==(64,64) and im.mode=='RGBA' and im.getchannel('A').getextrema()[0]==0,icon
    assert (mod/'common/poster.png').is_file()
    assert 'ClinicStation' not in scripts and 'modversion=1.0.0' in (mod/'common/mod.info').read_text(encoding='utf-8')
    checks.append({'name':'every new item has a dedicated transparent icon; poster exists; version fixed at 1.0.0; no station definition','passed':True})
    native_models=set()
    for path in (game_dir()/'media/scripts').rglob('*.txt'):
        native_models.update(re.findall(r'\bmodel\s+(\w+)\s*\{',path.read_text(encoding='utf-8-sig',errors='ignore')))
    model_refs=set(re.findall(r'(?:WorldStaticModel|StaticModel)\s*=\s*(\w+)',scripts+(mod/'42/media/scripts/SurvivorMedicine_Antibiotics.txt').read_text(encoding='utf-8')))
    model_source=(mod/'42/media/scripts/SurvivorMedicine_Models.txt').read_text(encoding='utf-8')
    own_models=set(re.findall(r'\bmodel\s+(\w+)\s*\{',model_source))
    assert not model_refs-(native_models|own_models), model_refs-(native_models|own_models)
    assert own_models <= model_refs, own_models-model_refs
    for match in re.finditer(r'model\s+(\w+)\s*\{([^{}]*)\}',model_source):
        name,body=match.groups()
        model=J('zombie.scripting.objects.ModelScript')()
        model.setModule(J('zombie.scripting.ScriptManager').instance.getModule('Base'))
        model.Load(name,match[0])
        mesh=str(model.getMeshName());texture=str(model.getTextureName())
        assert texture.startswith('WorldItems/SurvivorMedicine/'),name
        mesh_root=mod/'42/media/models_X' if mesh.startswith('SurvivorMedicine/') else (game_dir() / 'media/models_X')
        assert any((mesh_root/Path(mesh+ext)).is_file() for ext in ('.x','.fbx')),mesh
        image=Image.open(mod/'42/media/textures'/Path(texture+'.png'));image.verify()
        checks.append({'name':'native B42 model parser resolves mesh and private texture for '+name,'passed':True})
    checks.append({'name':'all held and world models resolve to native or self-contained Survivor Medicine assets; no unused models','passed':True})
    text=(mod/"42/media/scripts/SurvivorMedicine_Supplies.txt").read_text(encoding='utf-8')
    item_text={m.group(1):m.group(0) for m in re.finditer(r"item\s+(\w+)\s*\{[^{}]*\}",text)}
    sm=J('zombie.scripting.ScriptManager').instance
    base_module=sm.getModule('Base')
    # Load the actual vanilla definitions used by the new tag-union recipe.
    # This tests native matching of all three tool alternatives, not our own
    # reconstruction of what a hammer/file/whetstone is.
    needle_inputs={'Paperclip','Needle','Hammer','BallPeenHammer','ClubHammer','File','Whetstone','CrudeWhetstone'}
    loaded_needle_inputs={}
    for filename in ['normal.txt','weapon.txt']:
        raw=(game_dir()/'media/scripts/generated/items'/filename).read_text(encoding='utf-8-sig')
        for match in re.finditer(r'\bitem\s+(\w+)\s*\{[^{}]*\}',raw):
            name=match.group(1)
            if name not in needle_inputs: continue
            item=J('zombie.scripting.objects.Item')();item.setModule(base_module);item.Load(name,match[0])
            item.setRegistry_id(jpype.JShort(500+len(loaded_needle_inputs)))
            base_module.items.getScriptMap().put(name,item)
            base_module.items.getScriptList().add(item)
            if not sm.getAllItems().contains(item): sm.getAllItems().add(item)
            loaded_needle_inputs[name]=item
    assert loaded_needle_inputs.keys()==needle_inputs
    sm.ParseScript(J('zombie.scripting.ScriptLoadMode').Init,(mod/'42/media/scripts/SurvivorMedicine_Supplies.txt').read_text(encoding='utf-8'))
    module=sm.getModule('SurvivorMedicine')
    filter_source=(mod/'42/media/lua/shared/SurvivorMedicine/PackFilter.lua').read_text(encoding='utf-8')
    run(filter_source.replace('local M=require "SurvivorMedicine/Treatments"','local M=SurvivorMedicine'), 'medical pack filter')
    rootblock=J('zombie.scripting.ScriptParser').parse((mod/'42/media/scripts/SurvivorMedicine_Supplies.txt').read_text(encoding='utf-8'))
    for block in rootblock.children.get(0).children:
        kind=str(block.type)
        if kind not in ['craftRecipe','item']: continue
        name=str(block.id)
        if kind=='craftRecipe':
            script=J('zombie.scripting.entity.components.crafting.CraftRecipe')()
            script.setModule(module)
            for cls,field,value in [(script.getClass(),'name',name),(script.getClass(),'modId','pz-vanilla'),(script.getClass().getSuperclass(),'scriptObjectName',name)]:
                f=cls.getDeclaredField(field); f.setAccessible(True); f.set(script,value)
            script.Load(name,block)
            module.craftRecipes.getScriptMap().put(name,script)
            module.craftRecipes.getScriptList().add(script)
            if name=='SM_MakePaperclipNeedle':
                # Native recipe resolution uses ItemTags' post-load index.
                J('zombie.inventory.ItemTags').Init(sm.getAllItems())
                # Resolve native ingredient/result caches without requiring the
                # detached fixture to load unrelated animation scripts.
                for resource in list(script.getInputs())+list(script.getOutputs()):
                    resource.OnScriptsLoaded(J('zombie.scripting.ScriptLoadMode').Init)
                script.OnPostWorldDictionaryInit()
                paperclip,tool=script.getInputs().get(0),script.getInputs().get(1)
                assert script.getInputCount()==2 and script.getOutputCount()==1
                assert paperclip.getIntAmount()==1 and paperclip.isItemCount() and not paperclip.isKeep()
                assert tool.getIntAmount()==1 and tool.isKeep()
                assert paperclip.canUseItem('Base.Paperclip') and not paperclip.canUseItem('Base.Needle'), \
                    f"declared={paperclip.getItems()} resolved={paperclip.getPossibleInputItems()} native={loaded_needle_inputs['Paperclip'].getFullName()}"
                for item in ['Hammer','BallPeenHammer','ClubHammer','File','Whetstone','CrudeWhetstone']:
                    assert tool.canUseItem('Base.'+item),item
                assert not tool.canUseItem('Base.Paperclip')
                assert script.canOutputItem(loaded_needle_inputs['Needle'])
                assert script.hasTag(J('zombie.scripting.objects.CraftRecipeTag').ANY_SURFACE_CRAFT)
                checks.append({'name':'native paperclip needle recipe consumes one clip, retains alternative tools, requires surface and outputs vanilla Needle','passed':True})
            if name=='SM_SterilizeMedicalSupplies':
                tool=script.getInputs().get(0)
                # Verify the native parser's explicit tool alternatives without
                # initializing unrelated fluid/world-dictionary recipe resources.
                assert tool.isKeep() and 'Base.Tweezers_Forged' in {str(item) for item in tool.getItems()}, \
                    'forged tweezers excluded from native sterilization'
                checks.append({'name':'native sterilization recipe accepts and retains forged tweezers','passed':True})
            if name=='SM_MakeMedicalPack':
                assert script.getInputs().get(0).getIntAmount()==1
                assert script.getInputs().get(1).getIntAmount()==4
                assert script.getInputs().get(2).getIntAmount()==3 and not script.getInputs().get(2).isItemCount()
                assert script.getInputs().get(3).isKeep() and script.getInputs().get(4).isKeep()
                assert script.getRequiredSkillCount()==1 and script.getRequiredSkill(0).getLevel()==1
                assert str(script.getRequiredSkill(0).getPerk().getId()).lower()=='tailoring'
                checks.append({'name':'medical pack recipe requires fabric, leather and thread and retains needle and scissors','passed':True})
            if name=='SM_TestCulture':
                assay=script.getInputs().get(1)
                assert not assay.isItemCount() and assay.getIntAmount()==1
                assert assay.isUsesPartialItem(module.items.getScriptMap().get('AssayKit'))
                checks.append({'name':'native culture test recipe consumes one kit use rather than one whole kit','passed':True})
        else:
            script=J('zombie.scripting.objects.Item')()
            script.setModule(module); script.Load(name,item_text[name])
            module.items.getScriptMap().put(name,script)
            module.items.getScriptList().add(script)
            script.setRegistry_id(jpype.JShort(80+len(checks)))
            instance=J("zombie.inventory.InventoryItemFactory").CreateItem("SurvivorMedicine."+name)
            assert instance is not None,name
            if name in ('MedicalPack','MedicalPackBack'):
                assert instance.getClass().getSimpleName()=='InventoryContainer'
                assert str(script.primaryAnimMask)=='HoldingBagRight' and str(script.secondaryAnimMask)=='HoldingBagLeft'
                assert instance.getCapacity()==4 and instance.getWeightReduction()==90
                assert len(list(script.getClothingItemExtra()))==1
                expected='SurvivorMedicine.MedicalPackBack' if name=='MedicalPack' else 'SurvivorMedicine.MedicalPack'
                assert str(script.getClothingItemExtra().get(0))==expected
                assert abs(instance.getActualWeight()-.1)<1e-6
                inner=instance.getInventory()
                assert str(inner.getAcceptItemFunction())=='SurvivorMedicine.PackFilter.accept'
                needle=loaded_needle_inputs['Needle'].InstanceItem(None,True)
                paperclip=loaded_needle_inputs['Paperclip'].InstanceItem(None,True)
                assert inner.isItemAllowed(needle) and not inner.isItemAllowed(paperclip)
                iodine=J('zombie.inventory.InventoryItemFactory').CreateItem('SurvivorMedicine.Iodine')
                assert iodine is not None and inner.isItemAllowed(iodine)
                modded=J('zombie.scripting.objects.Item')();modded.setModule(module)
                modded.Load('ExternalMedicalProbe','item ExternalMedicalProbe { ItemType = base:normal, Medical = true, }')
                assert inner.isItemAllowed(modded.InstanceItem(None,True))
                assert not inner.isItemAllowed(instance)
                checks.append({'name':'native pack accepts medical supplies and treatment tools but rejects unrelated items and nested packs','passed':True})
            if name=='Sample':
                Manager.env.rawset('SM_NATIVE_SAMPLE',instance)
                run("local items=ArrayList.new(); items:add(SM_NATIVE_SAMPLE); SurvivorMedicine.initForageSamples(nil,nil,nil,items)",'native foraging spawn initialization')
                assert instance.getModData().rawget('SM_Sample').rawget('chance')==.2
            if name=='Irrigation': assert instance.getClass().getSimpleName()=='DrainableComboItem' and instance.getCurrentUses()==5
            if name=='AssayKit':
                assert instance.getClass().getSimpleName()=='DrainableComboItem' and instance.getCurrentUses()==5
                container=J('zombie.inventory.ItemContainer')();container.AddItem(instance)
                for remaining in range(4,-1,-1):
                    instance.UseAndSync()
                    assert instance.getCurrentUses()==remaining
                    assert container.contains(instance)==(remaining>0)
                checks.append({'name':'native assay kit provides exactly five tests and disappears only when exhausted','passed':True})
        checks.append({'name':'native B42 parser loads '+kind+' '+name,'passed':True})
    foodscript=J('zombie.scripting.objects.Item')(); foodscript.setModule(module)
    foodscript.Load('FoodProbe','item FoodProbe { ItemType = base:food, ReduceInfectionPower = 25, HungerChange = -10, }')
    food=foodscript.InstanceItem(None,True); before=food.getReduceInfectionPower()
    food.multiplyFoodValues(jpype.JFloat(.5))
    assert food.getReduceInfectionPower()==before
    checks.append({'name':'native Food keeps remedy power stable as remaining food is reduced','passed':True})
    food.multiplyFoodValues(jpype.JFloat(2))
    container=J('zombie.inventory.ItemContainer')(); container.AddItem(food)
    Manager.env.rawset('SM_NATIVE_REMEDY',food)
    run("""local M=SurvivorMedicine; local data={}
    local p={getModData=function() return data end,getPlayerNum=function() return 78 end,
        isLocalPlayer=function() return true end,getReduceInfectionPower=function() return 0 end}
    function p:Eat(item,fraction)
        local remaining=item:getHungChange()/item:getBaseHunger()
        item:multiplyFoodValues((remaining-fraction)/remaining)
    end
    local a=setmetatable({character=p,item=SM_NATIVE_REMEDY,percentage=.25},{__index=ISEatFoodAction})
    assert(a:complete()); assert(a:complete())
    local s=M.state(p); assert(#s.doses==1 and math.abs(s.doses[1].strength-.125)<1e-7)
    local b=setmetatable({character=p,item=SM_NATIVE_REMEDY,percentage=.25},{__index=ISEatFoodAction})
    b:eat(SM_NATIVE_REMEDY,.5); b:eat(SM_NATIVE_REMEDY,.5)
    assert(#s.doses==2 and math.abs(s.doses[2].strength-.0625)<1e-7)
    assert(math.abs(SM_NATIVE_REMEDY:getHungChange()/SM_NATIVE_REMEDY:getBaseHunger()-.625)<1e-6)
    """,'native eating action wrappers with native remedy and detached consumption driver')
    checks.append({'name':'shipping eating/cancellation hooks conserve fractions and reject duplicate completion','passed':True})

    run("SM_FORAGE_EVENTS=Events; Events={onAddForageDefs={Add=function(fn) fn({addItemDef=function(def) SM_FORAGE_DEF=def end}) end}}",'detach forage registration')
    source=(mod/'42/media/lua/shared/SurvivorMedicineForaging.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require '))
    run(source,'shipping forage registration')
    run("assert(SM_FORAGE_DEF.type=='SurvivorMedicine.Sample' and SM_FORAGE_DEF.skill==2 and SM_FORAGE_DEF.zones.Forest>0 and SM_FORAGE_DEF.spawnFuncs[1]==SurvivorMedicine.initForageSamples); Events=SM_FORAGE_EVENTS",'forage availability and callback validation')
    checks.append({'name':'foraging registers woodland medical samples with the saved-suitability spawn callback','passed':True})
    citrus=J('zombie.scripting.objects.Item')(); citrus.setModule(sm.getModule('Base'))
    citrus.Load('Orange','item Orange { ItemType = base:food, FoodType = Fruits, DaysFresh = 0, DaysTotallyRotten = 1, HungerChange = -12, }')
    fruit=citrus.InstanceItem(None,True); fruit.setAge(jpype.JFloat(2)); Manager.env.rawset('SM_NATIVE_FRUIT',fruit)
    run("local M=SurvivorMedicine; assert(M.Lab.produce(SM_NATIVE_FRUIT)); M.Lab.assignSample(SM_NATIVE_SAMPLE,SM_NATIVE_FRUIT); local s=SM_NATIVE_SAMPLE:getModData().SM_Sample; assert(s.chance==.6); local outcome=s.suitable; local items=ArrayList.new(); items:add(SM_NATIVE_SAMPLE); M.initForageSamples(nil,nil,nil,items); assert(SM_NATIVE_SAMPLE:getModData().SM_Sample==s and s.suitable==outcome)",'native spoiled citrus collection and no-reroll specimen')
    checks.append({'name':'native spoiled citrus yields a 60-percent candidate and repeat spawn initialization cannot reroll it','passed':True})
    rows=run((root/'tests/expansion_checks.lua').read_text(encoding='utf-8'),'expansion regressions')[1]
    for i in range(1,rows.len()+1):
        row=rows.rawget(float(i))
        checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
            'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
    run("ISInventoryTransferAction={complete=function() return true end}; ISDropWorldItemAction={complete=function() return true end}; SM_OLD_EVENTS=Events; Events={OnPlayerUpdate={Add=function() end},OnFillWorldObjectContextMenu={Add=function() end}}",'detach clinic events')
    core=(mod/'42/media/lua/shared/SurvivorMedicine/ClinicCore.lua').read_text(encoding='utf-8')
    run(core.replace('local M=require "SurvivorMedicine/ColdCare"','local M=SurvivorMedicine'),'shipping shared clinic rules')
    native=(game_dir()/'media/lua/shared/Entity/TimedActions/ISHandcraftAction.lua').read_text(encoding='utf-8-sig')
    run('\n'.join(line for line in native.splitlines() if not line.startswith('require ')),'actual native shared handcraft action')
    timing=(mod/'42/media/lua/shared/SurvivorMedicine/CraftingDuration.lua').read_text(encoding='utf-8')
    timing='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in timing.splitlines() if not line.startswith('require '))
    run(timing,'shipping shared handcraft timing integration')
    source=(mod/'42/media/lua/client/SurvivorMedicine/Clinic.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require '))
    run(source,'shipping clinic actions')
    rows=run((root/'tests/clinic_checks.lua').read_text(encoding='utf-8'),'clinic transaction regressions')[1]
    for i in range(1,rows.len()+1):
        row=rows.rawget(float(i))
        checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
            'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
    run('Events=SM_OLD_EVENTS','restore events')
    def plain(table):
        iterator=table.iterator(); data={}
        while iterator.advance():
            key=iterator.getKey(); value=iterator.getValue()
            if hasattr(value,'iterator'): value=plain(value)
            elif not isinstance(value,(str,int,float,bool)): value=str(value)
            data[str(key)]=value
        return data
    import json
    path=CACHE/'procedure-ui-drawcalls.json'
    snapshots=json.loads(path.read_text(encoding='utf-8'))

    for font in [16,22]:
        for kind in ['culture','test']:
            output=plain(run(f"return SM_CLINIC_SNAPSHOT('{kind}',{font})",'render clinic '+kind)[1])
            output.update(procedure="isolate" if kind=="culture" else kind,font_size=font)
            snapshots.append(output)
            if font==22:
                output=plain(run(f"return SM_CLINIC_SNAPSHOT('{kind}',{font},true)",'render clinic progress '+kind)[1])
                output.update(procedure=('isolate' if kind=='culture' else kind)+'-last',font_size=font);snapshots.append(output)
    path.write_text(json.dumps(snapshots,indent=2))
    saved=Manager.env.rawget('SM_EXPANSION_SAVE')
    buffer=J('java.nio.ByteBuffer').allocate(1024*1024); saved.save(buffer); buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
    restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    Manager.env.rawset('SM_EXPANSION_RESTORED',restored)
    run("local s=SM_EXPANSION_RESTORED; assert(s.doses[1].strength==.1 and s.learnedMedicines['Example.Medicine']==40 and s.batch.phase=='growing' and #s.batch.work.culture.units==1 and s.preparation.source==42); local a,b=SM_EXPANSION_SAVE.batch.colonyLayout,s.batch.colonyLayout; assert(a.center.x==b.center.x and a.center.y==b.center.y and #b.bad==10 and a.bad[10].y==b.bad[10].y and s.batch.work.culture.colonyLayout.center.x==b.center.x)",'native expansion state save/reload')
    checks.append({'name':'native serialization preserves doses, learned medicines, clinic batch, partial minigames and supply preparation','passed':True})
    return checks
