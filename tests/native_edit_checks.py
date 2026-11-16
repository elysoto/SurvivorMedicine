"""Scoped treatment conversion against actual Bath and Challenge Traits source."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0];players[0]=Manager.env.rawget('SM_N_PLAYER')
    source=(mod/'42/media/lua/client/SurvivorMedicine/NativeEdits.lua').read_text(encoding='utf-8')
    run(source.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'),'shipping scoped native edit bridge')
    checks=[]
    def check(name,source):
        run(source,name);checks.append({'name':name,'passed':True})
    check('scoped healing supports zero writes, multiple returns and preserves native wound clocks',"""
        local M=SurvivorMedicine;M.enabled=true;SM_N_BODY:RestoreToFullHealth()
        local s=M.state(SM_N_PLAYER);local w=M.add(s,'cut',13,1,0);w.infection=.4
        local a,b,c=M.NativeEdits.withHealing(SM_N_PLAYER,nil,function()
            SM_N_PART:setCutTime(SM_N_PART:getCutTime()-10)
            SM_N_PART:setWoundInfectionLevel(0)
            return 'first',nil,42
        end)
        assert(a=='first' and b==nil and c==42 and w.progress==.25 and w.infection==0)
        assert(M.Native.read(SM_N_PART,'getCutTime')>0)
        M.importPart(SM_N_PLAYER,s,13,M.now());assert(#s.injuries==1)
    """)
    check('healing callback failures restore scope; real damage outside it remains importable',"""
        local M=SurvivorMedicine;local s=M.state(SM_N_PLAYER)
        local ok,err=pcall(function() M.NativeEdits.withHealing(SM_N_PLAYER,nil,function()
            SM_N_PART:setCutTime(20);error('upstream failure')
        end) end)
        assert(not ok and string.find(err,'upstream failure') and M.NativeEdits.scope==nil)
        local before=s.injuries[1].severity
        SM_N_PART:AddDamage(1)
        SM_N_PART:setCutTime(15)
        assert(M.Native.read(SM_N_PART,'getCutTime')==15)
        M.importPart(SM_N_PLAYER,s,13,M.now());assert(s.injuries[1].kind=='cut' and s.injuries[1].severity>before,
          'count='..#s.injuries..', severity='..tostring(s.injuries[1].severity)..', before='..tostring(before)..', health='..tostring(SM_N_PART:getHealth()))
        M.NativeEdits.withHealing(SM_N_PLAYER,nil,function() SM_N_NPC:setCutTime(12) end)
        assert(SM_N_NPC:getCutTime()==12);SM_N_NPC:RestoreToFullHealth()
    """)
    check('scoped healing of a shared native timer does not heal a different smaller wound',"""
        local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth();local s=M.state(SM_N_PLAYER)
        local small=M.add(s,'deep',13,1,0);small.progress=.5
        local large=M.add(s,'gunshot',13,1,0)
        M.NativeEdits.withHealing(SM_N_PLAYER,nil,function()
            SM_N_PART:setDeepWoundTime(SM_N_PART:getDeepWoundTime()-30)
        end)
        assert(small.progress==.5 and math.abs(large.progress-.75)<.001)
        SM_N_BODY:RestoreToFullHealth()
    """)
    check('multiplayer scoped infection healing is reported to the authority',"""
        local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
        local state=M.state(SM_N_PLAYER);local wound=M.add(state,'cut',13,1,0);wound.infection=.4
        local oldClient,oldServer,oldNet,oldImport=isClient,isServer,M.Net,M.importPart
        local sent
        isClient=function() return true end;isServer=function() return false end
        M.importPart=function() end
        M.Net={hasState=function() return true end,reportInfectionReduction=function(player,index,part,delta)
            sent={player=player,index=index,part=part,delta=delta}
        end}
        local ok,err=pcall(function()
            M.NativeEdits.withHealing(SM_N_PLAYER,nil,function() SM_N_PART:setWoundInfectionLevel(0) end)
            assert(wound.infection==0 and sent and sent.player==SM_N_PLAYER and sent.index==13 and sent.part==SM_N_PART)
            assert(math.abs(sent.delta+40)<.001)
        end)
        isClient,isServer,M.Net,M.importPart=oldClient,oldServer,oldNet,oldImport
        SM_N_BODY:RestoreToFullHealth();assert(ok,tostring(err))
    """)
    check('multiplayer bathing reports burn washing and topical benefits',"""
        local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
        local state=M.state(SM_N_PLAYER);local burn=M.add(state,'burn',13,1,0);burn.contamination=.8
        local oldClient,oldServer,oldNet,oldImport=isClient,isServer,M.Net,M.importPart
        local sent={}
        isClient=function() return true end;isServer=function() return false end;M.importPart=function() end
        M.Net={hasState=function() return true end,reportNativeEffect=function(player,index,part,effect,value)
            sent[#sent+1]={player=player,index=index,part=part,effect=effect,value=value}
        end}
        local ok,err=pcall(function()
            M.NativeEdits.withHealing(SM_N_PLAYER,nil,function()
                SM_N_PART:setPlantainFactor(25);SM_N_PART:setNeedBurnWash(false);SM_N_PART:setLastTimeBurnWash(12)
            end)
            assert(#sent==3 and sent[1].effect=='plantain' and sent[1].value==25)
            assert(sent[2].effect=='burnClean' and sent[3].effect=='burnReference' and sent[3].value==12)
            assert(burn.topicals.plantain.strength==.25 and burn.contamination==.24 and burn.burnWashReference==12)
        end)
        isClient,isServer,M.Net,M.importPart=oldClient,oldServer,oldNet,oldImport
        SM_N_BODY:RestoreToFullHealth();assert(ok,tostring(err))
    """)
    workshop=workshop_dir(game_dir())
    if (workshop/'3592172476/mods/Take A Bath And Shower New/42.20/media/lua/shared/Bathing/TABAS_BathingBenefits.lua').is_file():
        bath=(workshop/'3592172476/mods/Take A Bath And Shower New/42.20/media/lua/shared/Bathing/TABAS_BathingBenefits.lua').read_text(encoding='utf-8-sig')
        bath=bath.replace('local TABAS_Utils = require("TABAS_Utils")','local TABAS_Utils = {}')
        bath=bath.replace('local TABAS_GameTimes = require("TABAS_GameTimes")','local TABAS_GameTimes = {getMinutesPerDay=function() return 30 end}')
        bath=bath.replace('require "Compat/TABAS_Compat"','').replace('local BathSaltDefs = require("TABAS_BathSaltDefs")','local BathSaltDefs = {}')
        bath=bath.replace('return TABAS_BathingBenefits','SM_BATH_BENEFITS=TABAS_BathingBenefits; return TABAS_BathingBenefits')
        run(bath,'actual installed Bath benefit calculations')
        # Supply detached Stats, rather than constructing a world-backed player.
        f=J('zombie.characters.IsoGameCharacter').class_.getDeclaredField('stats');f.setAccessible(True)
        stats=J('zombie.characters.Stats')();f.set(players[0],stats)
        check('actual Bath salt callback heals existing wounds, treats infection and compresses once without duplicates',"""
            local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
            local s=M.state(SM_N_PLAYER);local w=M.add(s,'burn',13,1,0);w.infection=.5;w.contamination=.5
            local cut=M.add(s,'cut',13,1,0);cut.stages.close=true
            SM_N_PLAYER:getStats():set(CharacterStat.ENDURANCE,1)
            local oldCompat=TABAS_Compat;TABAS_Compat={RealisticTemperature=true}
            M.NativeEdits.installBath(SM_BATH_BENEFITS)
            local salts=0;local bath=setmetatable({character=SM_N_PLAYER,baseBenefitCount=0,
                dirtMultiplier=1,wornMultiplier=1,temperatureMultiplier=1,wornItemCount=0,
                benefits={'BURN','CUT','STITCH','WOUND_INFECTION','INJURIES_SUSTAIN','WOUND_INFECTION_SUSTAIN'},
                consumeBathSaltBenefitMinute=function() salts=salts+1;return salts==1 end},
                {__index=SM_BATH_BENEFITS})
            bath:apply()
            assert(salts==1 and w.progress>0 and cut.progress>.01 and w.infection<.5)
            assert(not M.burnNeedsWash(w) and M.topicalStrength(w,'plantain',M.now())==.02)
            assert(M.topicalStrength(w,'garlic',M.now())==.02)
            local progress=cut.progress;bath:apply()
            assert(salts==2 and cut.progress==progress)
            M.importPart(SM_N_PLAYER,s,13,M.now());assert(#s.injuries==2)
            assert(M.Native.read(SM_N_PART,'getBurnTime')>0 and M.Native.read(SM_N_PART,'getStitchTime')>0)
            assert(M.Native.read(SM_N_PART,'getWoundInfectionLevel')==0)
            TABAS_Compat=oldCompat
        """)
    else:
        print('SKIP Take A Bath and Shower: source not installed')
    if (workshop/'3634630898/mods/OCsChallengeTraits/42.20/media/lua/server/StartingInjuriesMain.lua').is_file():
        challenge=(workshop/'3634630898/mods/OCsChallengeTraits/42.20/media/lua/server/StartingInjuriesMain.lua').read_text(encoding='utf-8-sig')
        challenge=challenge.replace('Events.OnNewGame.Add(onNewGame)','SM_CT_INIT=initWounds')
        challenge=challenge.replace('Events.OnNewGame.Add(initWounds)','SM_CT_INIT=initWounds')
        run(challenge,'actual Challenge Traits starting injury initializer')
        check('actual Challenge Traits burn start preserves dirty dressings and supplied native bandage life',"""
            local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
            local oldRegistry,oldSandbox=WoundTraitRegistry,SandboxVars
            WoundTraitRegistry=setmetatable({},{__index=function(t,k) return k end})
            SandboxVars={StartingInjuriesMod={EnableBandageAssistance=false}}
            local p={hasTrait=function(self,t) return t=='BURN_PATIENT' end,
                getBodyDamage=function() return SM_N_BODY end}
            SM_CT_INIT(p)
            local parts=SM_N_BODY:getBodyParts();local expected={}
            for i=0,parts:size()-1 do
                local part=parts:get(i)
                expected[i]={dirty=M.Native.read(part,'isBandageDirty'),life=M.Native.read(part,'getBandageLife')}
            end
            M.NativeEdits.importStarting(SM_N_PLAYER)
            local s=M.state(SM_N_PLAYER);assert(#s.injuries==parts:size())
            for _,w in ipairs(s.injuries) do
                local e=expected[w.part];assert(w.kind=='burn' and w.dressing.kind=='ordinary')
                assert(w.dressing.clean==(e.dirty and .25 or M.clamp(.5+e.life/60,.5,1)))
            end
            WoundTraitRegistry=oldRegistry;SandboxVars=oldSandbox
        """)
    else:
        print('SKIP Challenge Traits: source not installed')
    check('new-game transfer preserves stopped bleeding without suppressing bleeding in later injuries',"""
        local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
        SM_N_PART:setCutTime(40);SM_N_PART:setBleedingTime(0)
        SM_N_PART:setBandaged(true,0,false,'Base.Bandage')
        M.NativeEdits.importStarting(SM_N_PLAYER)
        local s=M.state(SM_N_PLAYER);local w=s.injuries[1]
        assert(w.clot==1 and M.bleedRate(w,false)==0 and w.dressing.clean<=.5)
        SM_N_PART:AddDamage(1);SM_N_PART:setCutTime(20);M.importPart(SM_N_PLAYER,s,13,M.now())
        local cuts=0
        for _,injury in ipairs(s.injuries) do
            if injury.kind=='cut' and injury.part==13 then cuts=cuts+1;assert(injury==w)
            else assert(injury.kind=='avulsion' and injury.part==13) end
        end
        assert(cuts==1 and w.clot==0 and M.bleedRate(w,false,s)>0)
        SM_N_BODY:RestoreToFullHealth()
    """)
    players[0]=previous
    return checks
