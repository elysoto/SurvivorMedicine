"""Actual Kahlua/Java interoperability: read shadows, healing hooks and import.

All player and body objects are detached fixtures in the validation JVM. There
is no world loading, game process attachment, or save mutation.
"""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,jpype,Manager,run,root,mod,Character):
    field=J('sun.misc.Unsafe').class_.getDeclaredField('theUnsafe');field.setAccessible(True)
    unsafe=field.get(None)
    def put(obj,owner,name,value):
        f=owner.class_.getDeclaredField(name);f.setAccessible(True);f.set(obj,value)
    player=unsafe.allocateInstance(J('zombie.characters.IsoPlayer').class_)
    put(player,Character,'cheats',J('zombie.characters.PlayerCheats')())
    put(player,Character,'characterTraits',J('zombie.characters.traits.CharacterTraits')())
    put(player,Character,'wornItems',J('zombie.characters.WornItems.WornItems')(
        J('zombie.characters.WornItems.BodyLocations').getGroup('Human')))
    put(player,Character,'descriptor',J('zombie.characters.SurvivorDesc')())
    player.setHealth(1.)
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0];players[0]=player
    assert player.isLocalPlayer(),'Detached fixture must enter the local-player scope'
    body=unsafe.allocateInstance(J('zombie.characters.BodyDamage.BodyDamage').class_)
    parts=J('java.util.ArrayList')()
    Part=J('zombie.characters.BodyDamage.BodyPart');Types=J('zombie.characters.BodyDamage.BodyPartType')
    for index in range(17):parts.add(Part(Types.FromIndex(index),player))
    put(body,J('zombie.characters.BodyDamage.BodyDamage'),'parentChar',player)
    put(body,J('zombie.characters.BodyDamage.BodyDamage'),'bodyParts',parts)
    put(player,Character,'bodyDamage',body)
    put(player,J('zombie.characters.IsoPlayer'),'fitness',J('zombie.characters.BodyDamage.Fitness')(player))
    for key,obj in [('SM_N_PLAYER',player),('SM_N_BODY',body),('SM_N_PART',parts.get(13))]:Manager.env.rawset(key,obj)
    zombie=unsafe.allocateInstance(J('zombie.characters.IsoZombie').class_)
    other=Part(Types.LowerLeg_L,zombie)
    Manager.env.rawset('SM_N_NPC',other)
    run('SM_MINI_WINDOW=nil; SurvivorMedicine.enabled=true; SurvivorMedicine.Native.install(SM_N_PLAYER)','install actual native read/heal hooks')
    checks=[]
    def check(name,source):
        run(source,name);checks.append({'name':name,'passed':True})
    check('optional reported health projects blood without writing native health and switches off immediately',"""
        local M=SurvivorMedicine;local state=M.state(SM_N_PLAYER)
        local options=SandboxVars;local blood=state.blood;local native=M.Native.health(SM_N_BODY)
        SandboxVars=nil;assert(M.option('ReportBloodAsHealth')==false)
        SM_N_BODY:setOverallBodyHealth(82);state.blood=30
        assert(SM_N_BODY:getHealth()==82 and SM_N_BODY:getOverallBodyHealth()==82)
        SandboxVars={SurvivorMedicine={ReportBloodAsHealth=true}}
        assert(SM_N_BODY:getHealth()==30 and SM_N_BODY:getOverallBodyHealth()==30)
        assert(M.Native.health(SM_N_BODY)==82 and state.blood==30)
        state.blood=95;assert(SM_N_BODY:getHealth()==82)
        state.blood=5;assert(SM_N_BODY:getOverallBodyHealth()==5)
        M.enabled=false;assert(SM_N_BODY:getHealth()==82);M.enabled=true
        SandboxVars.SurvivorMedicine.ReportBloodAsHealth=false
        assert(SM_N_BODY:getHealth()==82 and M.Native.health(SM_N_BODY)==82)
        SM_N_BODY:setOverallBodyHealth(native);state.blood=blood;SandboxVars=options
    """)
    check('tourniquet strain accumulates once per region, preserves other strain and recovers natively after release',"""
        local M=SurvivorMedicine;local state=M.state(SM_N_PLAYER);local part=SM_N_PART
        local saved={devices=state.tourniquets,injuries=state.injuries,bridge=M.OnlyCure,stiffness=part:getStiffness()}
        state.tourniquets={[13]={applied=0,security=1}};state.injuries={{part=13},{part=13}}
        local rt={stiffness={}}
        part:setStiffness(0);M.applyTourniquetStrain(SM_N_PLAYER,state,rt,10);assert(part:getStiffness()==10)
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,20);assert(part:getStiffness()==20)
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,20);assert(part:getStiffness()==20)
        rt.stiffness[13]=15;M.applyTourniquetStrain(SM_N_PLAYER,state,rt,20);assert(part:getStiffness()==35)
        part:setStiffness(80);M.applyTourniquetStrain(SM_N_PLAYER,state,rt,20);assert(part:getStiffness()==80)
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,1000);assert(part:getStiffness()==100)
        state.tourniquets={};state.injuries={}
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,1001);assert(part:getStiffness()==100)
        part:setStiffness(40);part:DamageUpdate();local recovered=part:getStiffness()
        assert(recovered<40,'native DamageUpdate must recover released strain')
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,1002);assert(part:getStiffness()==recovered)
        local reads=0;rt.stiffness={};state.injuries={{part=13},{part=13}};part:setStiffness(0)
        M.OnlyCure={tourniquet=function() reads=reads+1;return 0 end}
        M.applyTourniquetStrain(SM_N_PLAYER,state,rt,30);assert(part:getStiffness()==30 and reads==1)
        state.tourniquets=saved.devices;state.injuries=saved.injuries;M.OnlyCure=saved.bridge;part:setStiffness(saved.stiffness)
    """)
    check('deep limb injury strain scales with type, severity and healing without erasing exercise strain',"""
        local M=SurvivorMedicine;local state=M.state(SM_N_PLAYER);local parts=SM_N_BODY:getBodyParts()
        local saved={injuries=state.injuries,pain=state.ownedPain,stiffness=state.ownedStiffness,parts={}}
        for i=0,parts:size()-1 do saved.parts[i]={parts:get(i):getAdditionalPain(),parts:get(i):getStiffness()} end
        local function fresh()
            state.injuries={};state.ownedPain={};state.ownedStiffness={}
            for i=0,parts:size()-1 do parts:get(i):setAdditionalPain(0);parts:get(i):setStiffness(0) end
            return {pain={},stiffness={},painLoaded=true}
        end
        for _,case in ipairs({{'deep',1,0,10},{'gunshot',1,0,25},{'avulsion',1,0,30},{'deep',.5,0,5},{'gunshot',1,.5,12.5}}) do
            local rt=fresh();local w=M.add(state,case[1],13,case[2],0);w.progress=case[3]
            M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==case[4])
            M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==case[4])
        end
        local rt=fresh();local w=M.add(state,'deep',13,1,0)
        M.applyBurden(SM_N_PLAYER,state,rt);parts:get(13):setStiffness(9)
        M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==10)
        w.progress=.5;M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==5)
        w.progress=1;M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==0)
        rt=fresh();parts:get(13):setStiffness(22);w=M.add(state,'deep',13,1,0)
        M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==32)
        parts:get(13):DamageUpdate();M.applyBurden(SM_N_PLAYER,state,rt)
        assert(parts:get(13):getStiffness()<32 and parts:get(13):getStiffness()>10)
        w.progress=1;M.applyBurden(SM_N_PLAYER,state,rt)
        assert(parts:get(13):getStiffness()>21 and parts:get(13):getStiffness()<22)
        rt=fresh();M.add(state,'gunshot',13,1,0);M.add(state,'avulsion',13,1,0)
        M.applyBurden(SM_N_PLAYER,state,rt);assert(parts:get(13):getStiffness()==40)
        rt=fresh();M.add(state,'gunshot',0,1,0);M.add(state,'gunshot',6,1,0);M.add(state,'cut',13,1,0)
        M.applyBurden(SM_N_PLAYER,state,rt)
        assert(parts:get(0):getStiffness()==25 and parts:get(6):getStiffness()==0 and parts:get(13):getStiffness()==0)
        state.injuries=saved.injuries;state.ownedPain=saved.pain;state.ownedStiffness=saved.stiffness
        for i,values in pairs(saved.parts) do parts:get(i):setAdditionalPain(values[1]);parts:get(i):setStiffness(values[2]) end
    """)
    check('Lua fracture shadow reports remaining severity while import sees only the native clock','''
        local M=SurvivorMedicine; local s=M.state(SM_N_PLAYER)
        SM_N_PART:SetHealth(60); SM_N_PART:setFractureTime(0)
        local w=M.add(s,'fracture',13,1,0);SM_N_FRACTURE=w
        assert(SM_N_PART:getFractureTime()==40 and SM_N_PART:HasInjury())
        assert(M.Native.read(SM_N_PART,'getFractureTime')==0)
        assert(M.capture(SM_N_PART)==nil)
        local count=#s.injuries
        for i=1,100 do M.importPart(SM_N_PLAYER,s,13,M.now()) end
        assert(#s.injuries==count)
        w.progress=.5; assert(SM_N_PART:getFractureTime()==20)
    ''')
    assert parts.get(13).getFractureTime()==0
    for _ in range(100):parts.get(13).DamageUpdate()
    assert abs(parts.get(13).getHealth()-60)<.0001
    checks.append({'name':'Java DamageUpdate keeps the fracture timer cleared and causes no native fracture health loss','passed':True})
    check('real new native injury still imports once alongside projected wounds','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER);local before=#s.injuries
        SM_N_PART:setScratchTime(30)
        M.importPart(SM_N_PLAYER,s,13,M.now())
        assert(#s.injuries==before+1 and s.injuries[#s.injuries].kind=='scratch')
        assert(M.Native.read(SM_N_PART,'getScratchTime')>0 and SM_N_PART:scratched())
        M.importPart(SM_N_PLAYER,s,13,M.now());assert(#s.injuries==before+1)
    ''')
    check('projected deep wound, retained objects, infection, support and closure getters preserve native flags','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local w=M.add(s,'gunshot',13,1,0,{retained=true})
        w.infection=.6;w.stages.close=true;w.dressing.kind='pressure';w.dressing.clean=.9
        SM_N_FRACTURE.supported=true;SM_N_FRACTURE.supportType='Base.Splint';SM_N_FRACTURE.alignmentQuality=.8
        assert(not SM_N_PART:isDeepWounded() and not SM_N_PART:deepWounded() and SM_N_PART:haveBullet())
        assert(SM_N_PART:isInfectedWound() and SM_N_PART:getWoundInfectionLevel()==60)
        assert(not SM_N_PART:bandaged(),'another open wound remains uncovered')
        assert(SM_N_PART:stitched() and SM_N_PART:getStitchTime()>0)
        assert(SM_N_PART:isSplint() and SM_N_PART:getSplintFactor()==.8 and SM_N_PART:getSplintItem()=='Base.Splint')
        assert(not M.Native.read(SM_N_PART,'haveBullet'))
        assert(M.Native.read(SM_N_PART,'getWoundInfectionLevel')==0)
        w.retained=false;SM_N_FRACTURE.supported=false
        assert(not SM_N_PART:haveBullet() and not SM_N_PART:isSplint())
    ''')
    assert parts.get(13).getDeepWoundTime()==0 and parts.get(13).getWoundInfectionLevel()==0
    before=parts.get(13).getHealth()
    for _ in range(100):parts.get(13).DamageUpdate()
    # Direct Java updates intentionally bypass the production compensation
    # callback; native clocks must cause damage in this unwrapped experiment.
    assert parts.get(13).getHealth()<before
    checks.append({'name':'uncompensated native wound clocks cause Java health loss','passed':True})
    check('NPC body parts stay native and do not acquire Survivor Medicine state','''
        SM_N_NPC:setFractureTime(12)
        assert(SM_N_NPC:getFractureTime()==12)
        SM_N_NPC:RestoreToFullHealth()
        assert(SM_N_NPC:getFractureTime()==0)
        assert(SM_N_NPC:getParentChar():getModData().SurvivorMedicine==nil)
    ''')
    check('disabled medical simulation exposes native values and leaves stored injuries unchanged','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER);local before=#s.injuries
        M.enabled=false
        assert(SM_N_PART:getFractureTime()==0 and not SM_N_PART:haveBullet())
        SM_N_PART:RestoreToFullHealth();assert(#s.injuries==before)
        M.enabled=true
    ''')
    check('body-part full heal clears only that region, preserves blood/sepsis and stops its active procedure','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local other=M.add(s,'cut',0,1,0);s.examined[other.id]=1
        s.examined[SM_N_FRACTURE.id]=1;s.blood=61;s.cells=40;s.sepsis=.6
        s.learnedMedicines.KeepMe=42;s.cultureLocations={home={x=1,y=2,z=0}}
        SM_N_KEEP_ID=other.id
        local rt=M.runtimeFor(SM_N_PLAYER)
        rt.pressure=SM_N_FRACTURE.id;rt.pain[13]=12;rt.stiffness[13]=20
        s.ownedPain={[13]=12,[0]=5};s.ownedStiffness={[13]=20}
        local action={id=SM_N_FRACTURE.id,forceStop=function(self) self.stopped=true;rt.action=nil end}
        rt.action=action
        SM_N_PART:RestoreToFullHealth()
        assert(action.stopped and rt.pressure==nil and #M.onPart(s,13)==0)
        assert(M.find(s,other.id) and s.examined[other.id]==1 and s.examined[SM_N_FRACTURE.id]==nil)
        assert(s.blood==61 and s.cells==40 and s.sepsis==.6)
        assert(s.ownedPain[13]==nil and s.ownedPain[0]==5 and rt.pain[13]==nil)
        assert(SM_N_PART:getHealth()==100 and SM_N_PART:getFractureTime()==0)
    ''')
    check('healing a different body region preserves an unrelated active treatment','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER);local rt=M.runtimeFor(SM_N_PLAYER)
        M.add(s,'bruise',13,1,0)
        local action={id=SM_N_KEEP_ID,forceStop=function(self) self.stopped=true end};rt.action=action
        SM_N_PART:RestoreToFullHealth()
        assert(not action.stopped and rt.action==action and M.find(s,SM_N_KEEP_ID))
        rt.action=nil
    ''')
    check('whole-body full heal delegates to native restoration and resets only medical illness, not knowledge or cultures','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER);local rt=M.runtimeFor(SM_N_PLAYER)
        local id=s.nextId
        s.doses={{start=M.now(),expires=M.now()+720,strength=1}};s.antibioticCourse=90;s.coldExposure=30
        SM_N_PLAYER:getModData().SM_MiniHealthPreferences={size='small',x=123,y=234}
        rt.pressure=SM_N_KEEP_ID
        local action={id=SM_N_KEEP_ID,forceStop=function(self) self.stopped=true;rt.action=nil end};rt.action=action
        SM_N_BODY:RestoreToFullHealth()
        assert(action.stopped and rt.pressure==nil and #s.injuries==0)
        assert(s.blood==100 and s.cells==100 and s.sepsis==0 and #s.doses==0)
        for _,map in ipairs({s.examined,s.ownedPain,s.ownedStiffness}) do
            for key,value in pairs(map) do error('Restoration left medical bookkeeping: '..tostring(key)) end
        end
        assert(s.antibioticCourse==0 and s.coldExposure==0 and s.nextId==id)
        assert(s.learnedMedicines.KeepMe==42 and s.cultureLocations.home.x==1)
        assert(SM_N_PLAYER:getModData().SM_MiniHealthPreferences.x==123)
        for i=0,16 do assert(SM_N_BODY:getBodyParts():get(i):getHealth()==100) end
    ''')
    check('ordinary health restoration does not erase custom wounds or refill blood reserves','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local w=M.add(s,'fracture',13,1,0);s.blood=50;s.sepsis=.4
        SM_N_PART:SetHealth(60);SM_N_PART:AddHealth(40)
        assert(M.find(s,w.id) and s.blood==50 and s.sepsis==.4)
        assert(SM_N_PART:getHealth()==100 and SM_N_PART:getFractureTime()>0)
    ''')
    optional_readers=[workshop_dir(game_dir())/'3389606570/mods/Jump/common/media/lua/client/JumpHealth.lua', workshop_dir(game_dir())/'3391244620/mods/Dodge/common/media/lua/client/DodgeHealth.lua']
    if all(path.is_file() for path in optional_readers):
        # Exercise the installed consumers, rather than duplicating their checks.
        for path in [workshop_dir(game_dir())/'3389606570/mods/Jump/common/media/lua/client/JumpHealth.lua',
                     workshop_dir(game_dir())/'3391244620/mods/Dodge/common/media/lua/client/DodgeHealth.lua']:
            run(path.read_text(encoding='utf-8'),path.stem)
        check('installed Jump and Dodge health gates recognize our fracture through vanilla Lua getters','''
            assert(JumpI.isHealthInhibitingJump(SM_N_PLAYER))
            assert(Dodge.isHealthInhibitingDodge(SM_N_PLAYER))
            SM_N_BODY:RestoreToFullHealth()
            assert(not JumpI.isHealthInhibitingJump(SM_N_PLAYER))
            assert(not Dodge.isHealthInhibitingDodge(SM_N_PLAYER))
        ''')
    else:
        print('SKIP Jump and Dodge: one or both sources not installed')
        run('SM_N_BODY:RestoreToFullHealth()', 'clear reader fixture')
    check('hook installation is idempotent and leaves no projected wounds after full restoration','''
        local N=SurvivorMedicine.Native
        local getter=getmetatable(SM_N_PART).__index.getFractureTime
        N.install(SM_N_PLAYER)
        assert(getter==getmetatable(SM_N_PART).__index.getFractureTime)
        assert(not SM_N_PART:HasInjury() and SM_N_PART:getFractureTime()==0)
    ''')
    check('BodyDamage convenience flags and counts see projected wounds without Java clocks','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local a=M.add(s,'scratch',13,1,0);local b=M.add(s,'bite',14,1,0)
        local neck=M.add(s,'cut',5,1,0)
        assert(SM_N_BODY:HasInjury() and SM_N_BODY:getNumPartsScratched()==1)
        assert(SM_N_BODY:getNumPartsBitten()==1)
        local count=0
        for i=0,16 do if SM_N_BODY:getBodyParts():get(i):bleeding() then count=count+1 end end
        assert(count>0 and SM_N_BODY:getNumPartsBleeding()==count)
        assert(SM_N_BODY:IsScratched(13) and SM_N_BODY:IsBitten(14))
        assert(SM_N_BODY:IsScratched(BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:doesBodyPartHaveInjury(BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:doBodyPartsHaveInjuries(BodyPartType.Hand_L,BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:isBodyPartBleeding(BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:areBodyPartsBleeding(BodyPartType.Hand_L,BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:isNeckBleeding()==SM_N_BODY:getBodyPart(BodyPartType.Neck):bleeding())
        local deep=M.add(s,'deep',13,1,0);deep.stages.close=true
        assert(not SM_N_BODY:IsWounded(13) and not SM_N_BODY:IsDeepWounded(BodyPartType.LowerLeg_L))
        assert(SM_N_BODY:IsStitched(13))
        M.enabled=false
        assert(not SM_N_BODY:HasInjury() and SM_N_BODY:getNumPartsBleeding()==0)
        M.enabled=true
    ''')
    assert body.getNumPartsBleeding()==0 and not body.HasInjury()
    checks.append({'name':'direct Java whole-body reads remain unmodified and native injury-free','passed':True})
    check('inventory bandage urgency and dressing type follow the projected dressing','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local p=SM_N_PART
        assert(p:getBandageNeededDamageLevel()>0)
        local w=M.onPart(s,13)[1]
        for _,injury in ipairs(M.onPart(s,13)) do if M.catalog[injury.kind].open then injury.dressing={kind='ordinary',clean=1,saturation=0,security=1,itemType='Base.AlcoholBandage'} end end
        assert(p:getBandageType()=='Base.AlcoholBandage' and SM_N_BODY:IsBandaged(13))
        assert(p:getBandageNeededDamageLevel()==0)
        for _,injury in ipairs(M.onPart(s,13)) do if M.catalog[injury.kind].open then injury.dressing={kind='none',clean=1,saturation=0,security=1} end end
        assert(p:getBandageNeededDamageLevel()>0)
        SM_N_BODY:RestoreToFullHealth()
        assert(SM_N_BODY:getNumPartsBleeding()==0 and not SM_N_BODY:HasInjury())
        assert(p:getBandageNeededDamageLevel()==0)
    ''')
    check('a second captured bullet worsens its existing regional wound','''
        local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth();local s=M.state(SM_N_PLAYER)
        local first=M.add(s,'gunshot',13,1,0)
        first.dressing={kind='ordinary',clean=1,security=1,saturation=0,itemType='Base.Bandage'}
        SM_N_PART:setBandaged(true,30,false,'Base.Bandage');SM_N_PART:setHaveBullet(true,0)
        M.importPart(SM_N_PLAYER,s,13,M.now())
        local wounds=M.onPart(s,13);local gunshots=0
        for _,w in ipairs(wounds) do if w.kind=='gunshot' then gunshots=gunshots+1 end end
        assert(gunshots==1 and first.severity>1 and first.retained)
        assert(first.dressing.kind=='ordinary' and first.dressing.security<=.5)
        assert(SM_N_PART:bandaged() and M.Native.read(SM_N_PART,'haveBullet'))
        assert(SM_N_PART:haveBullet())
        SM_N_BODY:RestoreToFullHealth()
    ''')
    check('native dressing item ID survives native injury import','''
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        SM_N_PART:setScratchTime(10)
        SM_N_PART:setBandaged(true,20,false,'Base.RippedSheets')
        M.importPart(SM_N_PLAYER,s,13,M.now())
        assert(M.onPart(s,13)[1].dressing.itemType=='Base.RippedSheets')
        assert(SM_N_PART:getBandageType()=='Base.RippedSheets')
        SM_N_BODY:RestoreToFullHealth()
    ''')
    check('aggregate wound infection matches vanilla scale, threshold, cap and sandbox multiplier',"""
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local option=getSandboxOptions():getOptionByName('WoundInfectionFactor')
        SM_N_INFECTION_FACTOR=option:getValue()
        option:setValue(1)
        s.sepsis=1
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==0)
        local a=M.add(s,'cut',13,1,0);a.infection=.29
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==0)
        a.infection=.3
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==100)
        option:setValue(.1)
        assert(math.abs(SM_N_BODY:getGeneralWoundInfectionLevel()-30)<.001)
        local b=M.add(s,'bite',14,1,0);b.infection=.4
        assert(math.abs(SM_N_BODY:getGeneralWoundInfectionLevel()-70)<.001)
        local c=M.add(s,'scratch',13,1,0);c.infection=.35
        assert(math.abs(SM_N_BODY:getGeneralWoundInfectionLevel()-75)<.001)
        option:setValue(0)
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==0)
        option:setValue(1)
        M.enabled=false
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==0)
        M.enabled=true
    """)
    assert body.getGeneralWoundInfectionLevel()==0
    checks.append({'name':'direct Java aggregate infection stays zero despite projected wound infection and sepsis','passed':True})
    check('aggregate wound infection preserves native infection and clears on restoration',"""
        SM_N_BODY:RestoreToFullHealth()
        SM_N_PART:setInfectedWound(true)
        SM_N_PART:setWoundInfectionLevel(2)
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==20)
        SM_N_BODY:RestoreToFullHealth()
        assert(SM_N_BODY:getGeneralWoundInfectionLevel()==0)
        getSandboxOptions():getOptionByName('WoundInfectionFactor'):setValue(SM_N_INFECTION_FACTOR)
    """)
    check('burn wash getters track cleaning, contamination and remaining severity without native clocks',"""
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local w=M.add(s,'burn',13,1,0);SM_N_BURN=w
        assert(SM_N_PART:isNeedBurnWash() and SM_N_PART:getLastTimeBurnWash()==0)
        w.burnWashReference=M.burnSeverity(w)
        assert(not SM_N_PART:isNeedBurnWash() and SM_N_PART:getLastTimeBurnWash()==40)
        w.progress=.25;assert(not SM_N_PART:isNeedBurnWash())
        w.progress=.5;assert(SM_N_PART:isNeedBurnWash())
        w.progress=0;w.contamination=.25;assert(SM_N_PART:isNeedBurnWash())
        w.contamination=0
        SM_N_PART:setNeedBurnWash(true)
        assert(not SM_N_PART:isNeedBurnWash())
        SurvivorMedicine.enabled=false
        assert(SM_N_PART:isNeedBurnWash())
        SurvivorMedicine.enabled=true
        SM_N_BODY:RestoreToFullHealth()
    """)
    assert parts.get(13).getBurnTime()==0 and not parts.get(13).isNeedBurnWash()
    checks.append({'name':'projected burn wash state never enables native burn clocks','passed':True})
    game=game_dir()
    for name in ['ISApplyBandage','ISCleanBurn','ISStitch','ISSplint','ISRemoveBullet','ISRemoveGlass','ISDisinfect',
                 'ISPlantainCataplasm','ISGarlicCataplasm','ISComfreyCataplasm']:
        source=(game/f'media/lua/shared/TimedActions/{name}.lua').read_text(encoding='utf-8-sig')
        run('\n'.join(line for line in source.splitlines() if not line.strip().startswith('require ')),'actual native '+name)
    source=(mod/'42/media/lua/shared/SurvivorMedicine/NativeTreatments.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines()
                     if not line.startswith('for _,name in ipairs(') and not line.startswith('    "ISPlantainCataplasm"'))
    run(source,'shipping consolidated native treatment adapter')
    check('native Clean Burn consumes once, cleans our burn and preserves antiseptic distinction',"""
        local M=SurvivorMedicine
        SM_BURN_OLD_XP=addXp;addXp=function() end
        SM_BURN_OLD_MOVE=ISHealthPanel.DidPatientMove
        ISHealthPanel.DidPatientMove=function() return false end
        local data={};local list={};local container={}
        function container:getContainingItem() return nil end
        function container:getItems() return {size=function() return #list end,get=function(self,i) return list[i+1] end} end
        function container:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
        function container:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i);return end end end
        local bandage={getFullType=function() return 'Base.Bandage' end,getBandagePower=function() return 4 end,
            getModData=function() return {} end,getContainer=function() return container end}
        function bandage:UseAndSync()
            self.uses=(self.uses or 0)+1
            container:Remove(self)
            self.dirtyReplacement=true
        end
        list[1]=bandage
        local body={getPainReduction=function() return 0 end}
        local player={getDescriptor=function() return SM_N_PLAYER:getDescriptor() end,getModData=function() return data end,isLocalPlayer=function() return true end,
            getInventory=function() return container end,getPerkLevel=function() return 0 end,
            getCurrentSquare=function() return nil end,isSitOnGround=function() return false end,
            getBodyDamage=function() return body end,isTimedActionInstant=function() return false end,isDriving=function() return false end}
        local part={getIndex=function() return 13 end,setManipulatingUsername=function() end}
        local s=M.state(player);local w=M.add(s,'burn',13,1,0);w.contamination=.5;w.infection=.4
        local action=setmetatable({character=player,otherPlayer=player,bodyPart=part,bandage=bandage},{__index=ISCleanBurn})
        assert(action:isValid() and action:getDuration()==M.T.duration(player,'clean',false)*48)
        assert(action:complete() and #list==0 and not M.burnNeedsWash(w))
        assert(bandage.uses==1 and bandage.dirtyReplacement)
        assert(w.contamination<.5 and w.infection==.4 and w.sterileUntil==nil)
        assert(w.burnWashReference==40)
        local clean=w.contamination
        assert(action:complete() and w.contamination==clean and #list==0 and bandage.uses==1)
        SM_BURN_FIXTURE={player=player,part=part,bandage=bandage,list=list,state=s,wound=w}
        addXp=SM_BURN_OLD_XP;ISHealthPanel.DidPatientMove=SM_BURN_OLD_MOVE
    """)
    check('queued burn cleaning rejects missing supplies or a removed burn',"""
        local M=SurvivorMedicine;local f=SM_BURN_FIXTURE
        local moved=ISHealthPanel.DidPatientMove;ISHealthPanel.DidPatientMove=function() return false end
        local function action() return setmetatable({character=f.player,otherPlayer=f.player,bodyPart=f.part,bandage=f.bandage},{__index=ISCleanBurn}) end
        local ok,err=pcall(function()
            f.wound.contamination=.5
            local a=action();assert(not a:isValid() and not a:complete())
            f.list[1]=f.bandage
            local b=action();b:getDuration()
            f.state.injuries={}
            assert(not b:isValid() and not b:complete() and #f.list==1)
        end)
        ISHealthPanel.DidPatientMove=moved;assert(ok,err)
    """)
    check('our fluid-based burn cleaning updates the same getter reference',"""
        local M=SurvivorMedicine;local f=SM_BURN_FIXTURE
        local w=M.add(f.state,'burn',13,1,0);w.contamination=.5;w.infection=.4
        local xp=addXp;addXp=function() end
        assert(M.T.apply(f.player,f.state,w,'clean',.8,{clean=1,sterile=true}))
        assert(not M.burnNeedsWash(w) and w.burnWashReference==40)
        assert(w.infection<.4 and w.sterileUntil==nil)
        addXp=xp
    """)
    check('native burn import preserves its clock and cleaning status',"""
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        SM_N_PART:setBurnTime(40);SM_N_PART:setNeedBurnWash(true)
        M.importPart(SM_N_PLAYER,s,13,M.now())
        assert(SM_N_PART:isNeedBurnWash() and SM_N_PART:getLastTimeBurnWash()==0)
        assert(M.Native.read(SM_N_PART,'getBurnTime')>0)
        assert(M.Native.read(SM_N_PART,'isNeedBurnWash'))
        local count=#s.injuries;M.importPart(SM_N_PLAYER,s,13,M.now());assert(#s.injuries==count)
        SM_N_BODY:RestoreToFullHealth()
        SM_N_PART:setBurnTime(40);SM_N_PART:setNeedBurnWash(false)
        M.importPart(SM_N_PLAYER,s,13,M.now())
        assert(not SM_N_PART:isNeedBurnWash() and SM_N_PART:getLastTimeBurnWash()==40)
        SM_N_BODY:RestoreToFullHealth()
    """)
    check('disabled burn bridge keeps native action duration',"""
        local M=SurvivorMedicine;local f=SM_BURN_FIXTURE
        local a=setmetatable({character=f.player,otherPlayer=f.player,bodyPart=f.part,doctorLevel=3},{__index=ISCleanBurn})
        M.enabled=false;assert(a:getDuration()==232);M.enabled=true
    """)
    players[0]=previous
    return checks
