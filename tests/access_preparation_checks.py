"""Automatic exposure uses real native queue continuations, with detached actors."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    run("""
        SM_ACCESS_SAVED={queue=ISTimedActionQueue,action=SMTreatmentAction,continuation=ISQueueActionsAction,xp=addXp,fields={}}
        for k,v in pairs(SurvivorMedicine) do SM_ACCESS_SAVED.fields[k]=v end
    """,'save access preparation boundaries')
    try:
        game=game_dir()
        for rel in ['client/TimedActions/ISTimedActionQueue.lua','client/TimedActions/ISQueueActionsAction.lua']:
            source=(game/'media/lua'/rel).read_text(encoding='utf-8').split('local STATES = {}',1)[0]
            run('\n'.join(l for l in source.splitlines() if not l.startswith('require ')),rel)
        source=(mod/'42/media/lua/client/SurvivorMedicine/Action.lua').read_text(encoding='utf-8')
        source='\n'.join('local M=SurvivorMedicine' if l.startswith('local M=require ') else l for l in source.splitlines() if not l.startswith('require '))
        run(source,'automatic exposure action dispatch')
        run((root/'tests/access_preparation_tests.lua').read_text(encoding='utf-8'),'automatic exposure regressions')
    finally:
        run("""
            ISTimedActionQueue=SM_ACCESS_SAVED.queue;SMTreatmentAction=SM_ACCESS_SAVED.action
            ISQueueActionsAction=SM_ACCESS_SAVED.continuation;addXp=SM_ACCESS_SAVED.xp
            for k in pairs(SurvivorMedicine) do if SM_ACCESS_SAVED.fields[k]==nil then SurvivorMedicine[k]=nil end end
            for k,v in pairs(SM_ACCESS_SAVED.fields) do SurvivorMedicine[k]=v end
            SM_ACCESS_SAVED=nil
        """,'restore access preparation boundaries')
    return [dict(name=name,passed=True) for name in [
        'automatic exposure preflights target supplies, removal tools and skills before removing anything',
        'Quick and Careful surgery remove the regional cast then target dressing without touching other dressings',
        'native queue continuation waits for physical removal after perform-before-complete',
        'cancelled preparation never continues surgery; completed cast removal remains completed',
        'actual surgical commits still reject covered wounds while menu planning permits them']]
