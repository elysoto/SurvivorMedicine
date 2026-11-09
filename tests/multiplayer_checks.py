"""Detached real-Lua server transactions with two independent player fixtures."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
import json

def verify(J,Manager,run,root,mod):
    for name in ['Trauma','ClinicCore','Network','Compensation']:
        source=(mod/f'42/media/lua/shared/SurvivorMedicine/{name}.lua').read_text(encoding='utf-8')
        source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines())
        run(source,'multiplayer '+name)
    # Real Food instance: classification and fraction getters use PZ, not a fake type probe.
    script=J('zombie.scripting.objects.Item')();script.setModule(J('zombie.scripting.ScriptManager').instance.getModule('Base'))
    script.Load('SM_TestEdible',"item SM_TestEdible { ItemType = base:food, HungerChange = -20, ReduceInfectionPower = 50, }")
    script.setRegistry_id(__import__('jpype').JShort(33))
    food=script.InstanceItem(None,True);food.setID(9801);food.setHungChange(food.getBaseHunger()*.5)
    container=J('zombie.inventory.ItemContainer')();container.AddItem(food)
    Manager.env.rawset('SM_MP_EDIBLE',food)
    run((root/'tests/multiplayer_fixture.lua').read_text(encoding='utf-8'),'multiplayer server fixture')
    source=(mod/'42/media/lua/server/SurvivorMedicine/NetworkAuthority.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require '))
    run(source,'shipping multiplayer authority')
    # The legacy transport regressions below exercise its retained fallback.
    # Dedicated bridge-specific cases explicitly enable the production path.
    run('SurvivorMedicine.Net.nativeBridge=false','legacy multiplayer fixture mode')
    game=game_dir()
    for rel in ['shared/TimedActions/ISTransferAction.lua','shared/TimedActions/ISDropWorldItemAction.lua']:
        source=(game/'media/lua'/rel).read_text(encoding='utf-8-sig')
        run('\n'.join(line for line in source.splitlines() if not line.startswith('require ')),'actual '+rel)
    source=(mod/'42/media/lua/shared/SurvivorMedicine/InventoryActions.lua').read_text(encoding='utf-8')
    run('\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require ')),'shared inventory integration')
    # Current vanilla rejects recursive container insertion using a Java static
    # method. Transfer fixtures use Lua containers, so supply the equivalent
    # traversal only for these detached tests and restore the Java class after.
    run("""SM_MP_REAL_ITEM_CONTAINER=ItemContainer
        ItemContainer={chainContainsContainingItem=function(container,id)
            local seen={}
            while container and not seen[container] do
                seen[container]=true
                local parent=container:getContainingItem()
                if not parent then return false end
                if parent:getID()==id then return true end
                container=parent:getContainer()
            end
            return false
        end}""",'detached transfer cycle guard')
    try:
        run((root/'tests/multiplayer_tests.lua').read_text(encoding='utf-8'),'multiplayer transactions')
    finally:
        run('ItemContainer=SM_MP_REAL_ITEM_CONTAINER; SM_MP_REAL_ITEM_CONTAINER=nil','restore native container class')
    source=(mod/'42/media/lua/client/SurvivorMedicine/NetworkClient.lua').read_text(encoding='utf-8')
    run(source.replace(source.splitlines()[0],'local M=SurvivorMedicine'),'shipping multiplayer client transport')
    run((root/'tests/multiplayer_client_tests.lua').read_text(encoding='utf-8'),'multiplayer client acknowledgement tests')
    table=Manager.env.rawget('SM_MP_RESULTS')
    result=[]
    for i in range(1,int(table.len())+1):
        row=table.rawget(J('java.lang.Double')(float(i)))
        result.append({'name':'multiplayer '+str(row.rawget('name')),'passed':bool(row.rawget('passed')),'error':str(row.rawget('error')) if row.rawget('error') else None})
    return result
