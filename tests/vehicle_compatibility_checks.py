"""Detached tests of installed vehicle consumers and optional health displays."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    # PZ serializes a null Java string as an empty string in BodyDamage.
    buffer=J('java.nio.ByteBuffer').allocate(32)
    J('zombie.GameWindow').WriteString(buffer,None)
    buffer.flip()
    loaded_empty=J('zombie.GameWindow').ReadString(buffer)
    assert loaded_empty is not None and str(loaded_empty)==''
    Manager.env.rawset('SM_V_RELOADED_EMPTY_SPLINT',loaded_empty)
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0];players[0]=Manager.env.rawget('SM_N_PLAYER')
    checks=[]
    def check(name,source):
        run(source,name);checks.append({'name':name,'passed':True})
    source=(mod/'42/media/lua/client/SurvivorMedicine/VehicleCare.lua').read_text(encoding='utf-8')
    run(source.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'),'shipping vehicle adapters')
    workshop=workshop_dir(game_dir())
    run('SM_V_OLD_SANDBOX=SandboxVars','save vehicle sandbox options')
    seatbelt=workshop/'3055029361/mods/Working Seatbelt/42.0/media/lua/server/WorkingSeatbelt_ServerUtils.lua'
    if seatbelt.is_file():
        source=seatbelt.read_text(encoding='utf-8')
        source=source.replace('local SharedUtils = require("WorkingSeatbelt_SharedUtils")','local SharedUtils = {}').replace('return ServerUtils','SM_WS_UTILS=ServerUtils; return ServerUtils')
        run(source,'actual installed seatbelt reduction code')
        check('seatbelt snapshots and reductions use raw native fractures without duplicate imported wounds',"""
            local M=SurvivorMedicine;M.enabled=true
            SM_N_BODY:RestoreToFullHealth();SM_N_BODY:setOverallBodyHealth(100)
            local s=M.state(SM_N_PLAYER);SM_N_PART:setFractureTime(40)
            M.syncNativeFractures(SM_N_PLAYER,s,M.now());assert(#s.injuries==1)
            M.VehicleCare.installSeatbelt(SM_WS_UTILS)
            SM_V_OLD_SANDBOX=SandboxVars
            SandboxVars={workingSeatbelt={seatbeltFractureReduction=100}}
            local snapshot=SM_WS_UTILS.getBodyPartsFractures(SM_N_PLAYER)
            assert(snapshot[SM_N_PART:getType()]==40 and SM_N_PART:getFractureTime()==40)
            SM_N_PART:setFractureTime(80)
            SM_WS_UTILS.applyFractureReduction(SM_N_PLAYER,snapshot,'seatbelt')
            assert(M.Native.read(SM_N_PART,'getFractureTime')==40)
            M.importPart(SM_N_PLAYER,s,13,M.now());M.syncNativeFractures(SM_N_PLAYER,s,M.now());assert(#s.injuries==1)
            SandboxVars.workingSeatbelt.seatbeltFractureReduction=50
            SM_N_PART:setFractureTime(80)
            SM_WS_UTILS.applyFractureReduction(SM_N_PLAYER,snapshot,'seatbelt')
            assert(M.Native.read(SM_N_PART,'getFractureTime')==60)
            M.importPart(SM_N_PLAYER,s,13,M.now());M.syncNativeFractures(SM_N_PLAYER,s,M.now());assert(#s.injuries==1)
            M.enabled=false
            assert(SM_WS_UTILS.getBodyPartsFractures(SM_N_PLAYER)[SM_N_PART:getType()]==60)
            M.enabled=true;SM_N_BODY:RestoreToFullHealth()
        """)
    else:
        print('SKIP Working Seatbelt: source not installed')
    check('native fracture stays native and stabilization uses an actual low-factor splint',"""
        local M=SurvivorMedicine;M.enabled=true
        SM_N_BODY:RestoreToFullHealth()
        local state=M.state(SM_N_PLAYER)
        SM_N_PART:setFractureTime(40)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        local w=M.onPart(state,13)[1]
        assert(w and w.nativeFracture and M.Native.read(SM_N_PART,'getFractureTime')==40)
        M.importPart(SM_N_PLAYER,state,13,M.now())
        assert(#M.onPart(state,13)==1 and M.Native.read(SM_N_PART,'getFractureTime')==40)
        assert(M.T.stabilizationCount({part=0})==1 and M.T.stabilizationCount(w)==2)
        local priorXP=addXp;addXp=function() end
        assert(M.T.apply(SM_N_PLAYER,state,w,'stabilize',1,{clean=1,dressingType='Base.RippedSheets'}))
        addXp=priorXP
        assert(M.Native.read(SM_N_PART,'isSplint'))
        assert(math.abs(M.Native.read(SM_N_PART,'getSplintFactor')-.1)<.0001)
        assert(w.supportType=='SurvivorMedicine.StabilizationWrap')
        assert(SM_N_PART:getSplintItem()=='Base.RippedSheets')
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(w.supportType=='SurvivorMedicine.StabilizationWrap')
        -- Actual PZ string serialization changes a nil splint item to "".
        assert(M.Native.read(SM_N_PART,'getSplintItem')==nil)
        SM_N_PART:setSplintItem(SM_V_RELOADED_EMPTY_SPLINT)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(w.supportType=='SurvivorMedicine.StabilizationWrap' and w.supportMaterial=='Base.RippedSheets')
        -- Both representations also remain equivalent in the reverse direction.
        w.nativeSupportItem='';SM_N_PART:setSplintItem(nil)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(w.supportType=='SurvivorMedicine.StabilizationWrap')
        SM_N_PART:setFractureTime(20);M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(math.abs(w.progress-.5)<.0001)
        priorXP=addXp;addXp=function() end
        assert(M.T.apply(SM_N_PLAYER,state,w,'unsupport',1,{clean=1}))
        addXp=priorXP
        assert(not M.Native.read(SM_N_PART,'isSplint') and M.Native.read(SM_N_PART,'getFractureTime')==20)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(not w.supported and w.supportType==nil and w.supportMaterial==nil and M.onPart(state,13)[1]==w)
        SM_N_BODY:RestoreToFullHealth()
    """)
    check('torso, head, neck and pelvic fractures retain native stabilization support',"""
        local M=SurvivorMedicine;M.enabled=true
        for _,index in ipairs({6,7,8,9,10}) do
            SM_N_BODY:RestoreToFullHealth()
            local state=M.state(SM_N_PLAYER)
            local part=SM_N_BODY:getBodyParts():get(index)
            part:setFractureTime(40);M.syncNativeFractures(SM_N_PLAYER,state,M.now())
            local w=M.onPart(state,index)[1]
            assert(w and w.nativeFracture and M.T.eligible(state,w,'stabilize'))
            assert(M.T.stabilizationCount(w)==((index==8 or index==9) and 1 or 2))
            local priorXP=addXp;addXp=function() end
            M.patientByState[state]=SM_N_PLAYER
            local medic={getPerkLevel=function() return 2 end}
            assert(M.T.apply(medic,state,w,'stabilize',1,{clean=1,dressingType='Base.RippedSheets'}))
            addXp=priorXP
            assert(M.Native.read(part,'isSplint') and math.abs(M.Native.read(part,'getSplintFactor')-.75)<.0001)
            M.syncNativeFractures(SM_N_PLAYER,state,M.now())
            assert(w.supported and w.supportType=='SurvivorMedicine.StabilizationWrap')
        end
        SM_N_BODY:RestoreToFullHealth()
    """)
    check('external splint replacement and removal discard stale returnable supplies',"""
        local M=SurvivorMedicine;M.enabled=true;SM_N_BODY:RestoreToFullHealth()
        local state=M.state(SM_N_PLAYER);SM_N_PART:setFractureTime(40);SM_N_PART:setSplint(true,.1)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        local w=M.onPart(state,13)[1];w.supportType='SurvivorMedicine.StabilizationWrap'
        w.supportReturns={'Base.RippedSheets'}
        SM_N_PART:setSplintItem('Base.Splint');M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(w.supported and w.supportType=='Base.Splint' and w.supportReturns==nil)
        w.supportReturns={'Base.Plank'};SM_N_PART:setSplint(false,0)
        M.syncNativeFractures(SM_N_PLAYER,state,M.now())
        assert(not w.supported and w.supportType==nil and w.supportReturns==nil and w.nativeSupportItem==nil)
        assert(M.Native.read(SM_N_PART,'getFractureTime')==40)
        SM_N_BODY:RestoreToFullHealth()
    """)
    check('PVI registration adapter preserves callback identity, removal and unrelated callbacks',"""
        SM_V_OLD_EVENTS=Events;SM_V_TICKS={}
        local function event(name)
            return {Add=function(fn)
                if name=='tick' then SM_V_TICKS[#SM_V_TICKS+1]=fn else _G['SM_V_'..name]=fn end
            end,Remove=function(fn) for i=#SM_V_TICKS,1,-1 do if SM_V_TICKS[i]==fn then table.remove(SM_V_TICKS,i) end end end}
        end
        Events={OnTick=event('tick'),OnClientCommand=event('Command'),OnCreateLivingCharacter=event('Create'),EveryOneMinute=event('Minute')}
        SurvivorMedicine.VehicleCare.installPVI()
        local unrelated=function() end
        Events.OnTick.Add(unrelated);assert(SM_V_TICKS[1]==unrelated)
        Events.OnTick.Remove(unrelated);assert(#SM_V_TICKS==0)
    """)
    run("""
        SM_V_OLD_PLAYER=getSpecificPlayer;getSpecificPlayer=function() return SM_N_PLAYER end
        SM_V_OLD_RANDOM=ZombRand;ZombRand=function(a,b) if b then return a end return 0 end
        SM_V_OLD_SYNC=syncBodyPart;syncBodyPart=function() end
        SM_V_OLD_PACKET=BodyPartSyncPacket;BodyPartSyncPacket={}
        SM_V_OLD_CHECK=checkCollision
        SM_V_OLD_ISTYPE=istype
        function istype(value,kind)
            if value==SM_V_PVI_PLAYER and kind=="IsoPlayer" then return true end
            return SM_V_OLD_ISTYPE(value,kind)
        end
        SM_V_PVI={options={scalingFactor=1,forceAlignVehicleDir=false,threshold=20,minSpeedForInjury=10,
            workingSeatbeltInstalled=true,airbagsEnabled=false,airbagsAffectedByCondition=false,
            seatbeltDamageReduction=.5,seatbeltFractureReduction=.5,maxDamageReduction=.9,
            flatDamagePercent=0,ejectionsEnabled=false,traitsAffectInjuries=false,
            helmetsGiveProtection=false,deathFromCrash=false,knockoutsEnabled=false},
            lowSpd={upperBound=60,scratchTimeMin=10,scratchTimeMax=11,cutTimeMin=10,cutTimeMax=11,
                fractureTimeMin=10,fractureTimeMax=11,injuryChance=100,maxInjuries=1,
                scratchChance=100,cutChance=0,deepWoundChance=0,deepGlassChance=0,
                fractureChance=0,fullLimbFractureChance=0,deathChance=0,knockoutChance=0}}
        SM_V_PVI_UTILS={log=function() end,sumLongs=function() return 0 end}
        SM_V_WS_SHARED={isWearingSeatbelt=function() return SM_V_BUCKLED end}
    """,'detach PVI options, player lookup and networking')
    pvi_source=workshop/'3007922923/mods/ProperVehicleInjuries/42.21/media/lua/server/ProperVehicleInjuries_Server.lua'
    if pvi_source.exists() and seatbelt.is_file():
        source=(workshop/'3007922923/mods/ProperVehicleInjuries/42.21/media/lua/server/ProperVehicleInjuries_Server.lua').read_text(encoding='utf-8')
        replacements={'PVI = require("ProperVehicleInjuries_Init")':'PVI = SM_V_PVI',
            'PVIUtils = require("ProperVehicleInjuries_Utils")':'PVIUtils = SM_V_PVI_UTILS',
            'local WS_ServerUtils = require("WorkingSeatbelt_ServerUtils")':'local WS_ServerUtils = SM_WS_UTILS',
            'local WS_SharedUtils = require("WorkingSeatbelt_SharedUtils")':'local WS_SharedUtils = SM_V_WS_SHARED',
            'local WS_EjectUtils = require("WorkingSeatbelt_EjectUtils")':'local WS_EjectUtils = {}'}
        for a,b in replacements.items():source=source.replace(a,b)
        run(source,'actual installed PVI crash handler and injury selection')
        check('actual PVI crashes preserve belt reductions below our severity floor',"""
            local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
            local v={speed=100,getCurrentSpeedKmHour=function(self) return self.speed end}
            local p={getClass=function() return {getName=function() return 'zombie.characters.IsoPlayer' end} end,
                getBodyDamage=function() return SM_N_BODY end,getFullName=function() return 'Detached fixture' end,
                getVehicle=function() return v end,isAlive=function() return true end,
                getCharacterTraits=function() return {} end,getWornItems=function() return {size=function() return 0 end} end}
            SM_V_PVI_PLAYER=p;SM_V_Create(p);SM_V_Command('ProperVehicleInjuries','vehicleEntered',p,{})
            assert(#SM_V_TICKS==1 and SM_V_TICKS[1]~=checkCollision)
            local tick=SM_V_TICKS[1]
            SM_V_BUCKLED=false;tick();v.speed=50;tick()
            local s=M.state(SM_N_PLAYER);assert(#s.injuries==1)
            local first=s.injuries[1];assert(math.abs(first.recoveryDays-10/(.934*24))<.00001)
            assert(first.severity==.6)
            local firstDays=first.recoveryDays
            -- Separate incidents so the one-wound-per-type model can compare their baselines.
            SM_N_BODY:RestoreToFullHealth();assert(#s.injuries==0)
            -- Force a distinct second collision after PVI's injury lockout.
            for i=1,41 do tick() end
            v.speed=100;SM_V_BUCKLED=true;tick()
            assert(#s.injuries==1)
            local second=s.injuries[1]
            assert(second.severity==.6 and math.abs(second.recoveryDays/firstDays-.5)<.00001)
            assert(M.Native.read(SM_N_BODY:getBodyParts():get(second.part),'getScratchTime')>0)
            SM_V_Command('ProperVehicleInjuries','vehicleExited',p,{})
            assert(#SM_V_TICKS==0)
            SM_N_BODY:RestoreToFullHealth()
        """)
        check('PVI baselines affect real recovery and leave unrelated imports alone',"""
            local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
            SM_N_PART:setScratchTime(10)
            local wrapped=M.VehicleCare.wrapCollision(function() SM_N_PART:setCutTime(5) end)
            wrapped()
            assert(#s.injuries==2 and s.injuries[1].recoveryDays==nil)
            assert(math.abs(s.injuries[2].recoveryDays-5/(.34*24))<.00001)
            local a=M.add(s,'fracture',11,.6,0);local b=M.add(s,'fracture',12,.6,0)
            a.recoveryDays=2;b.recoveryDays=1
            M.step(s,1,{now=M.now(),strain=false,cold=false,random=function() return .999 end})
            assert(math.abs(b.progress/a.progress-2)<.001)
            local fn=M.VehicleCare.wrapCollision(function() error('visible upstream failure') end)
            local ok,err=pcall(fn);assert(not ok and string.find(err,'visible upstream failure'))
            SM_N_BODY:RestoreToFullHealth()
        """)
    if not pvi_source.exists() or not seatbelt.is_file():
        print('SKIP Proper Vehicle Injuries live-source compatibility: PVI 42.21 or Working Seatbelt source not found')
    run("""
        Events=SM_V_OLD_EVENTS;getSpecificPlayer=SM_V_OLD_PLAYER;ZombRand=SM_V_OLD_RANDOM
        syncBodyPart=SM_V_OLD_SYNC;BodyPartSyncPacket=SM_V_OLD_PACKET
        checkCollision=SM_V_OLD_CHECK;SandboxVars=SM_V_OLD_SANDBOX
        istype=SM_V_OLD_ISTYPE;SM_V_PVI_PLAYER=nil
    """,'restore detached PVI globals')
    # Real installed health readers, not copies of their conditions.
    if (workshop/'3778856579/mods/MedicineMoodlesB42/common/media/lua/client/MedicineMoodles.lua').is_file():
        source=(workshop/'3778856579/mods/MedicineMoodlesB42/common/media/lua/client/MedicineMoodles.lua').read_text(encoding='utf-8')
        run('\n'.join(line for line in source.splitlines() if not line.startswith('require ')),'installed Medicine Moodles')
        check('Medicine Moodles antibiotic indicator uses our coverage duration and stacked strength',"""
            local M=SurvivorMedicine;local mm=ModMedicineMoodles
            M.installMedicineMoodles(mm)
            local s=M.state(SM_N_PLAYER);s.doses={};local now=M.now()
            M.doseAntibiotic(s,now-360,.1,1,'test')
            local value,kind,strength=mm.Medicines.Antibiotics.getValue(mm,SM_N_PLAYER)
            assert(math.abs(value-.5)<.00001 and strength==.1 and kind==mm.MoodleType.Good)
            M.doseAntibiotic(s,now,.2,1,'test')
            value,kind,strength=mm.Medicines.Antibiotics.getValue(mm,SM_N_PLAYER)
            assert(value==1 and math.abs(strength-.3)<.00001)
            s.doses={};value=mm.Medicines.Antibiotics.getValue(mm,SM_N_PLAYER);assert(value==0)
            M.enabled=false
            value=mm.Medicines.Antibiotics.getValue(mm,SM_N_PLAYER)
            assert(value==SM_N_PLAYER:getReduceInfectionPower()/50)
            M.enabled=true
        """)
    else:
        print('SKIP Medicine Moodles: source not installed')
    if (workshop/'3753700423/mods/PZ_Pulse/42/media/lua/client/PZ_Pulse_Collectors.lua').is_file():
        source=(workshop/'3753700423/mods/PZ_Pulse/42/media/lua/client/PZ_Pulse_Collectors.lua').read_text(encoding='utf-8')
        run(source,'installed PZ Pulse collectors')
        check('PZ Pulse actual health collector recognizes our projected wounds and dressings',"""
            local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
            local w=M.add(s,'scratch',13,1,0);w.dressing.kind='ordinary'
            M.add(s,'fracture',13,1,0)
            local player={getBodyDamage=function() return SM_N_BODY end,getPerkLevel=function() return 10 end,isFemale=function() return true end}
            local result=PZ_Pulse.collectHealth(player);assert(#result.parts==17)
            local seen={};for _,flag in ipairs(result.parts[14].flags) do seen[flag]=true end
            assert(seen.Scratched and seen.Fracture and seen.Bandaged)
            assert(#result.parts[14].lines>0)
            SM_N_BODY:RestoreToFullHealth()
        """)
    else:
        print('SKIP PZ Pulse: source not installed')
    if (workshop/'3779405481/mods/NestedHealthInfo/42/media/lua/client/XpSystem/ISUI/NestedHealthInfo_ISHealthPanel.lua').is_file():
        run("""
            SM_V_OLD_LISTBOX=ISHealthBodyPartListBox;ISHealthBodyPartListBox={}
        """,'isolate native health list drawing')
        source=(workshop/'3779405481/mods/NestedHealthInfo/42/media/lua/client/XpSystem/ISUI/NestedHealthInfo_ISHealthPanel.lua').read_text(encoding='utf-8')
        run('\n'.join(line for line in source.splitlines() if not line.startswith('require ')),'actual Nested Health Info draw method')
        check('Nested Health Info draws projected injuries underneath our bandages',"""
            local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
            local w=M.add(s,'scratch',13,1,0);w.dressing.kind='ordinary'
            M.add(s,'fracture',13,1,0)
            local oldQueue=ISTimedActionQueue.getTimedActionQueue
            ISTimedActionQueue.getTimedActionQueue=function() return nil end
            local oldCheat=ISHealthPanel.cheat;ISHealthPanel.cheat=false
            local labels={}
            local oldSandbox=SandboxVars;SandboxVars={NestedHealthInfo={DoctorLevelForInfo=0}}
            local drawer={parent={doctorLevel=10,character=SM_N_PLAYER,getDoctor=function() return {getPerkLevel=function() return 10 end} end},selected=-1,mouseoverselected=-2,width=250,
                drawText=function(self,text) labels[#labels+1]=text end}
            local height=ISHealthBodyPartListBox.doDrawItem(drawer,0,{itemindex=0,item={bodyPart=SM_N_PART},height=20},false)
            local text=table.concat(labels,' | ')
            assert(height>20 and string.find(text,getText('IGUI_health_Scratched'),1,true))
            assert(string.find(text,getText('IGUI_health_Fracture'),1,true))
            assert(string.find(text,getText('IGUI_health_Bandaged'),1,true))
            ISTimedActionQueue.getTimedActionQueue=oldQueue;ISHealthPanel.cheat=oldCheat
            ISHealthBodyPartListBox=SM_V_OLD_LISTBOX;SandboxVars=oldSandbox
            SM_N_BODY:RestoreToFullHealth()
        """)
    else:
        print('SKIP Nested Health Info: source not installed')
    players[0]=previous
    return checks
