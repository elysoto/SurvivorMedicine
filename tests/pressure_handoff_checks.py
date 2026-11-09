"""Pressure handoff exercised through actual native queue insertion functions."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    run("""
        SM_QUEUE_SAVED={queue=ISTimedActionQueue,action=SMTreatmentAction,fields={}}
        SM_QUEUE_SAVED.sinkGlobals={luautils=luautils,menu=ISWorldObjectContextMenu,
            inventoryMenu=ISInventoryPaneContextMenu,waterAction=ISTakeWaterAction,wearAction=ISWearClothing,specificPlayer=getSpecificPlayer}
        for k,v in pairs(SurvivorMedicine) do SM_QUEUE_SAVED.fields[k]=v end
    """,'save queue test boundaries')
    players=J('zombie.characters.IsoPlayer').players
    old_player=players[0]
    try:
        game=game_dir()
        source=(game/'media/lua/client/TimedActions/ISTimedActionQueue.lua').read_text(encoding='utf-8')
        source=source.split('local STATES = {}',1)[0]
        run('\n'.join(l for l in source.splitlines() if not l.startswith('require ')),'actual native queue insertion methods')
        source=(mod/'42/media/lua/client/SurvivorMedicine/Action.lua').read_text(encoding='utf-8')
        source='\n'.join('local M=SurvivorMedicine' if l.startswith('local M=require ') else l for l in source.splitlines() if not l.startswith('require '))
        run(source,'pressure hooks on actual native queue')
        run((root/'tests/pressure_handoff_tests.lua').read_text(encoding='utf-8'),'pressure cancellation via actual queue routes')
        # An empty native stack deliberately reproduces the case where clear()
        # cannot deliver Lua stop(). No running game or save is involved.
        field=J('sun.misc.Unsafe').class_.getDeclaredField('theUnsafe');field.setAccessible(True)
        player=field.get(None).allocateInstance(J('zombie.characters.IsoPlayer').class_)
        owner=J('zombie.characters.IsoGameCharacter')
        for name,value in [('stats',J('zombie.characters.Stats')()),
                ('characterActions',J('java.util.Stack')()),
                ('gameVariables',J('zombie.core.skinnedmodel.advancedanimation.AnimationVariableSource')())]:
            field=owner.class_.getDeclaredField(name);field.setAccessible(True);field.set(player,value)
        players[0]=player;Manager.env.rawset('SM_SINK_PLAYER',player)
        source=(game/'media/lua/shared/TimedActions/ISTakeWaterAction.lua').read_text(encoding='utf-8')
        run('\n'.join(l for l in source.splitlines() if not l.startswith('require ')),'actual sink drink action')
        source=(game/'media/lua/client/ISUI/ISWorldObjectContextMenu.lua').read_text(encoding='utf-8')
        source=source[source.index('ISWorldObjectContextMenu.onDrink = function'):source.index('ISWorldObjectContextMenu.onTakeWater = function')]
        run('ISWorldObjectContextMenu={};'+source,'actual sink context callback')
        run("""
            local M=SurvivorMedicine;local p=SM_SINK_PLAYER
            local previousRuntime,enabled=M.runtime,M.enabled;M.runtime={};M.enabled=true
            local active=setmetatable({character=p,patient=p,key='direct',id=1},{__index=M.Action})
            M.bindTreatmentAction(active,true)
            assert(M.runtimeFor(p).pressure==1)
            local queue=ISTimedActionQueue.getTimedActionQueue(p);queue.queue={active};queue.current=active
            luautils={walkAdjObject=function() return true end}
            ISInventoryPaneContextMenu={getEatingMask=function() return nil end}
            getSpecificPlayer=function() return p end
            ISTakeWaterAction.begin=function(action) action.started=true end
            local sink={getSquare=function() return {} end,getFluidAmount=function() return 10 end,isTaintedWater=function() return false end}
            assert(p:getCharacterActions():isEmpty())
            ISWorldObjectContextMenu.onDrink({},sink,0)
            assert(not M.runtimeFor(p).pressure and active.finished and active.cancelled)
            assert(queue.queue[1].Type=='ISTakeWaterAction' and queue.queue[1].started)
            local next=queue.queue[1];active:cleanup()
            assert(queue.queue[1]==next and not M.runtimeFor(p).pressure)
            M.runtime=previousRuntime;M.enabled=enabled
        """,'real Java player releases orphaned pressure before sink drinking; cleanup is idempotent')
        source=(game/'media/lua/shared/TimedActions/ISWearClothing.lua').read_text(encoding='utf-8')
        run('\n'.join(l for l in source.splitlines() if not l.startswith('require ')),'actual wear clothing action')
        source=(game/'media/lua/client/ISUI/ISInventoryPaneContextMenu.lua').read_text(encoding='utf-8')
        source=source[source.index('ISInventoryPaneContextMenu.wearItem = function'):source.index('ISInventoryPaneContextMenu.onPutItems = function')]
        run(source,'actual wear clothing context callback')
        run("""
            local M=SurvivorMedicine;local p=SM_SINK_PLAYER
            local previousRuntime,enabled=M.runtime,M.enabled;M.runtime={};M.enabled=true
            local active=setmetatable({character=p,patient=p,key='direct',id=1},{__index=M.Action})
            M.bindTreatmentAction(active,true)
            local queue=ISTimedActionQueue.getTimedActionQueue(p);queue.queue={active};queue.current=active
            ISInventoryPaneContextMenu.transferIfNeeded=function() end
            ISWearClothing.begin=function(action) action.started=true end
            local shirt={getClothingItem=function() return nil end}
            ISInventoryPaneContextMenu.wearItem(shirt,0)
            assert(not M.runtimeFor(p).pressure and active.finished and active.cancelled)
            assert(queue.queue[1].Type=='ISWearClothing' and queue.queue[1].started)
            assert(M.runtimeFor(p).pressureReturn.id==1 and M.runtimeFor(p).pressureReturn.patient==p)
            M.runtime=previousRuntime;M.enabled=enabled
        """,'real Java player and clothing callback suspend pressure and remember its return')
        run("""
            local M=SurvivorMedicine;local p=SM_SINK_PLAYER
            M.runtime={};M.enabled=true
            local ghost={Type='SMTreatmentAction',character=p,patient=p,key='direct',id=1,maxTime=-1,
                stopOnWalk=false,stopOnRun=true,stopOnAim=true,caloriesModifier=1,
                cleanup=M.Action.cleanup,stop=M.Action.stop,perform=M.Action.perform,isValid=M.Action.isValid}
            setmetatable(ghost,M.Action)
            local engine=LuaTimedActionNew.new(ghost,p);ghost.action=engine
            ghost.finished=true;ghost.cancelled=true
            local wear={Type='ISWearClothing',character=p,starts=0,
                isStarted=function(self) return self.starts>0 end,begin=function(self) self.starts=self.starts+1 end,
                isValidStart=function() return true end,forceCancel=function(self) self.cancelled=true end}
            local queue=ISTimedActionQueue.getTimedActionQueue(p);queue.queue={ghost,wear};queue.current=ghost
            p:getCharacterActions():add(engine)
            p:setVariable("IsPerformingAnAction",true)
            SM_GHOST_ENGINE=engine;SM_GHOST_ACTION=ghost;SM_GHOST_WEAR=wear
            assert(not M.pressureState(p,1,p) and p:getCharacterActions():contains(engine))
        """,'reproduce toggled-off pressure with a real LuaTimedActionNew still blocking clothing')
        engine=Manager.env.rawget('SM_GHOST_ENGINE')
        started=J('zombie.characters.CharacterTimedActions.BaseAction').class_.getDeclaredField('started')
        started.setAccessible(True);started.setBoolean(engine,True)
        lua_started=J("zombie.characters.CharacterTimedActions.LuaTimedActionNew").class_.getDeclaredField("started")
        lua_started.setAccessible(True);lua_started.setBoolean(engine,True)
        run("""
            local M=SurvivorMedicine;local p=SM_SINK_PLAYER;local ghost=SM_GHOST_ACTION;local wear=SM_GHOST_WEAR
            assert(SM_GHOST_ENGINE:isStarted() and not ghost:isValid() and p:getVariableBoolean('IsPerformingAnAction'))
            M.reconcilePressure(p)
            local queue=ISTimedActionQueue.getTimedActionQueue(p)
            assert(p:getCharacterActions():isEmpty() and not p:getVariableBoolean('IsPerformingAnAction'))
            assert(#queue.queue==1 and queue.queue[1]==wear and wear.starts==1 and not wear.cancelled)
            -- Delayed Java callbacks must never reset or advance the new queue.
            ghost:stop();ghost:perform()
            assert(queue.queue[1]==wear and wear.starts==1 and not wear.cancelled)
            M.reconcilePressure(p);assert(wear.starts==1)
        """,'recover a native ghost hold and reject delayed callbacks without cancelling or duplicating clothing')

    finally:
        players[0]=old_player
        run("""
            ISTimedActionQueue=SM_QUEUE_SAVED.queue;SMTreatmentAction=SM_QUEUE_SAVED.action
            local globals=SM_QUEUE_SAVED.sinkGlobals
            luautils=globals.luautils;ISWorldObjectContextMenu=globals.menu
            ISInventoryPaneContextMenu=globals.inventoryMenu;ISTakeWaterAction=globals.waterAction;ISWearClothing=globals.wearAction
            getSpecificPlayer=globals.specificPlayer;SM_SINK_PLAYER=nil
            for k in pairs(SurvivorMedicine) do if SM_QUEUE_SAVED.fields[k]==nil then SurvivorMedicine[k]=nil end end
            for k,v in pairs(SM_QUEUE_SAVED.fields) do SurvivorMedicine[k]=v end
            SM_QUEUE_SAVED=nil
        """,'restore queue test boundaries')
    return [{'name':'actual native queue add, direct insertion and addAfter release pressure without losing batches; rejected transfers retain it','passed':True},
            {'name':'pressure resumes only after the whole queue; cancellation, unsafe movement and resolved bleeding prevent return','passed':True},
            {'name':'pressure toggle stops holding or cancels pending return without cancelling the busy action','passed':True},
            {'name':'real Java player and native sink callback retire pressure even without a native stop callback','passed':True},
            {'name':'real Java player and native clothing callback suspend pressure and remember the target','passed':True},
        {'name':'a toggled-off real native ghost hold is retired and late callbacks cannot disturb pending clothing','passed':True}]
