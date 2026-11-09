"""TOC+ 3.3.1 interoperability using downloaded rules and detached Java parts."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    workshop=workshop_dir(game_dir())/'3818733381/mods/TheOnlyCurePlus/42/media/lua'
    required = [('shared','TOC/CommandsData'),('shared','TOC/StaticData'),
        ('shared','TOC/CommonMethods'),('shared','TOC/Controllers/DataController'),
        ('shared','TOC/Handlers/CachedDataHandler'),('shared','TOC/Plus/CutLimbHeal'),
        ('shared','TOC/Plus/PostOp'),('shared','TOC/Handlers/AmputationHandler'),
        ('client','TOC/TimedActions/CleanWoundAction'),('client','TOC/TimedActions/CauterizeAction')]
    if not all((workshop/f'{area}/{name}.lua').is_file() for area,name in required):
        print('SKIP The Only Cure+: required source files not installed')
        return []
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0];players[0]=Manager.env.rawget('SM_N_PLAYER')
    checks=[]
    def check(name,text):
        run(text,name);checks.append({'name':name,'passed':True})
    run("""
        SM_TOC_OLD_REQUIRE=require;SM_TOC_OLD_DEBUG=TOC_DEBUG;SM_TOC_OLD_UTILS=luautils
        SM_TOC_OLD_SANDBOX=SandboxVars;SandboxVars={TOC={}}
        luautils={stringStarts=function(s,p) return string.sub(s,1,#p)==p end}
        TOC_DEBUG={print=function() end};SM_TOC_MODULES={}
        function require(name)
            if SM_TOC_MODULES[name]~=nil then return SM_TOC_MODULES[name] end
            return SM_TOC_OLD_REQUIRE(name)
        end
        SM_TOC_MODULES['TOC/Events']={}
        Events.OnTOCDataReady={Add=function() end};Events.OnAmputatedLimb={Add=function() end}
        SM_TOC_MODULES['TOC/Controllers/TourniquetController']={CheckTourniquetOnLimb=function() return false end}
        SM_TOC_MODULES['TOC/UI/HealthPanel']={}
        local menu={new=function(self,panel,part) return {addToMenu=function(self,context)
            context:addOption('TOC test entry') end} end}
        SM_TOC_MODULES['TOC/UI/Interactions/CutLimbInteractionHandler']=menu
        SM_TOC_MODULES['TOC/UI/Interactions/WoundCleaningInteractionHandler']=menu
        SM_TOC_MODULES['TOC/UI/Interactions/ExamineWoundInteractionHandler']=menu
        SM_TOC_MODULES['TOC/Controllers/ItemsController']={Player={DeleteOldAmputationItem=function() end,SpawnAmputationItem=function() end}}
        SM_TOC_MODULES['TOC/Plus/Messages']={SurgeryResult=function() end}
        SM_TOC_MODULES['TOC/Controllers/LocalPlayerController']={HandleSetCicatrization=function(dc,p,limb) dc:setIsCicatrized(limb,true) end}
    """,'TOC module loading and menu surface fixtures')
    workshop=(workshop_dir(game_dir())/'3818733381/mods/TheOnlyCurePlus/42/media/lua')
    for area,name in required:
        result=run((workshop/f'{area}/{name}.lua').read_text(encoding='utf-8-sig'),'actual downloaded '+name)
        Manager.env.rawget('SM_TOC_MODULES').rawset(name,result[1])
    source=(mod/'42/media/lua/client/SurvivorMedicine/OnlyCure.lua').read_text(encoding='utf-8')
    result=run(source.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'),'shipping TOC adapter')
    Manager.env.rawset('SM_TOC_PENDING',result[1])
    check('autoloaded optional adapter stays unpublished before dependencies are installed; health bleeding reads remain usable',"""
        local M=SurvivorMedicine
        assert(M.OnlyCure==nil and SM_TOC_PENDING.Static==nil)
        local p,w=SM_HEALTH_PLAYER()
        assert(M.bleedRate(w,false,M.state(p))>=0)
        assert(type(M.bleedingText(p,w))=='string')
        local panel=ISHealthPanel:new(p,0,0,430,350)
        panel:createChildren();panel:updateBodyPartList()
        assert(M.OnlyCure==nil)
    """)
    run("""
        SM_TOC_PENDING.install()
        assert(SurvivorMedicine.OnlyCure==SM_TOC_PENDING and SurvivorMedicine.OnlyCure.installed)
        SM_TOC_PENDING=nil
        function SM_TOC_FIXTURE()
            local M=SurvivorMedicine;SM_N_BODY:RestoreToFullHealth()
            local s=M.state(SM_N_PLAYER);s.tocStumps=nil
            local dc=M.OnlyCure.Data:new('DetachedTOCPatient')
            dc.tocData=M.OnlyCure.Data.Migrate({});dc.isDataReady=true
            local stats={values={}}
            function stats:get(key) return self.values[key] or 0 end
            function stats:set(key,v) self.values[key]=v end
            local p={getModData=function() return SM_N_PLAYER:getModData() end,
                getBodyDamage=function() return SM_N_BODY end,isLocalPlayer=function() return true end,
                getDescriptor=function() return SM_N_PLAYER:getDescriptor() end,getUsername=function() return 'DetachedTOCPatient' end,getPlayerNum=function() return 0 end,
                getStats=function() return stats end,getPerkLevel=function() return 5 end,
                hasTrait=function() return false end,getXp=function() return {AddXP=function() end} end,
                getHumanVisual=function() return {setDirt=function() end,setBlood=function() end} end}
            return p,s,dc
        end
    """,'TOC detached patient and actual data controller')
    check('upper-arm amputation clears all custom child injuries, procedure and pressure; unrelated wounds remain',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        local hand=BodyPartType.ToIndex(BodyPartType.Hand_L)
        local fore=BodyPartType.ToIndex(BodyPartType.ForeArm_L)
        local upper=BodyPartType.ToIndex(BodyPartType.UpperArm_L)
        local a=M.add(s,'bite',hand,1,0);M.add(s,'cut',fore,1,0);M.add(s,'fracture',upper,1,0)
        local keep=M.add(s,'cut',13,1,0);s.blood=65;s.sepsis=.2
        local rt=M.runtimeFor(p);rt.pressure=a.id
        rt.action={id=a.id,forceStop=function(self) self.stopped=true;rt.action=nil end}
        dc:setCutLimb('UpperArm_L',false,false,false,10,1,.2)
        C.amputated(p,'UpperArm_L')
        assert(#s.injuries==1 and M.find(s,keep.id) and rt.pressure==nil and rt.action==nil)
        assert(s.blood==65 and s.sepsis==.2)
        SM_N_BODY:getBodyPart(BodyPartType.Hand_L):setCutTime(30)
        M.importPart(p,s,hand,M.now());assert(#s.injuries==1)
    """)
    check('actual surgical damage imports one stitchable stump and preserves direct damage plus other regional wounds',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.2)
        local index=BodyPartType.ToIndex(BodyPartType.ForeArm_L)
        local keep=M.add(s,'scratch',index,1,0)
        local A=require('TOC/Handlers/AmputationHandler')
        local part=SM_N_BODY:getBodyPart(BodyPartType.ForeArm_L);part:SetHealth(100)
        A:new(p,p,'Hand_L'):damageAfterAmputation(10,{damageMult=1,extraDamage=0,bleedMult=1})
        local w=C.stump(p,'Hand_L')
        assert(w and w.kind=='deep' and w.part==index and #s.injuries==2 and M.find(s,keep.id))
        assert(w.stages.explore and w.stages.repair and M.T.eligible(s,w,'close'))
        assert(w.recoveryDays==dc:getCicatrizationMax('Hand_L')/24 and part:getHealth()<100)
        assert(M.Native.read(part,'getDeepWoundTime')>0)
        for i=1,20 do C.sync(p);M.importPart(p,s,index,M.now()) end
        assert(#s.injuries==2)
        w.clot=1;keep.clot=1;part:setBleedingTime(15);M.importPart(p,s,index,M.now())
        assert(w.clot==0 and keep.clot==1 and #s.injuries==2)
    """)
    check('saw damage ticks update one injury instead of importing a new laceration every tick',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE()
        local A=require('TOC/Handlers/AmputationHandler')
        for i=1,30 do A.ApplyDamageDuringAmputation(p,'Hand_L') end
        assert(#s.injuries==1 and s.injuries[1].kind=='cut' and s.injuries[1].clot==0)
        assert(M.Native.read(SM_N_BODY:getBodyPart(BodyPartType.Hand_L),'getCutTime')>0)
    """)
    check('amputation marks an existing deep wound after the stump merges into it',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.2)
        local index=BodyPartType.ToIndex(BodyPartType.ForeArm_L)
        local w=M.add(s,'deep',index,1,0)
        local part=SM_N_BODY:getBodyPart(BodyPartType.ForeArm_L);part:SetHealth(100)
        local A=require('TOC/Handlers/AmputationHandler')
        A:new(p,p,'Hand_L'):damageAfterAmputation(10,{damageMult=1,extraDamage=0,bleedMult=1})
        assert(#s.injuries==1 and C.stump(p,'Hand_L')==w and w.tocStump=='Hand_L')
    """)
    check('existing open stump is imported once; reload sync preserves its ID and does not resurrect a healed wound',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Foot_R',false,false,false,10,1,.4);dc:setSepsis('Foot_R',30)
        C.sync(p);local w=C.stump(p,'Foot_R');local id=w.id
        assert(w.part==BodyPartType.ToIndex(BodyPartType.LowerLeg_R) and s.sepsis==.3)
        for i=1,20 do C.sync(p) end
        assert(#s.injuries==1 and C.stump(p,'Foot_R').id==id)
        s.injuries={};C.sync(p);assert(#s.injuries==0)
    """)
    check('postoperative sepsis has one owner and uses active Survivor Medicine antibiotic doses',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.8);C.sync(p)
        local w=C.stump(p,'Hand_L');w.infection=.9;s.sepsis=.6
        local value,fx=C.PostOp.HourlySepsis(dc,p,'Hand_L',.8)
        assert(value==60 and fx.healthDelta==nil and fx.woundInfection==nil)
        M.doseAntibiotic(s,M.now(),1,1,'test')
        local before=s.sepsis
        M.step(s,60,{now=M.now()+60,strain=false,random=function() return 1 end})
        assert(s.sepsis<before)
        C.sync(p);assert(math.abs(dc:getSepsis('Hand_L')-s.sepsis*100)<.00001)
        local part=SM_N_BODY:getBodyPart(BodyPartType.ForeArm_L);local health=part:getHealth()
        C.PostOp.ApplyEffects(p,'Hand_L',{woundInfection=100,healthDelta=-8})
        assert(M.Native.read(part,'getWoundInfectionLevel')==0 and part:getHealth()==health)
    """)
    check('stump dirt changes propagate both ways without overwriting unrelated wound care',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.6);C.sync(p)
        local w=C.stump(p,'Hand_L');w.contamination=.2;C.sync(p)
        assert(dc:getWoundDirtyness('Hand_L')==.2)
        dc:setWoundDirtyness('Hand_L',.4);C.sync(p);assert(w.contamination==.4)
    """)
    check('actual stump cleaning consumes once and improves local infection without curing systemic sepsis',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.7);C.sync(p)
        local w=C.stump(p,'Hand_L');w.infection=.5;s.sepsis=.4
        local Clean=require('TOC/TimedActions/CleanWoundAction')
        local oldBase=ISBaseTimedAction.perform;ISBaseTimedAction.perform=function() end
        local oldSet=ISHealthPanel.setBodyPartActionForPlayer;ISHealthPanel.setBodyPartActionForPlayer=function() end
        local used=0
        local item={getFullType=function() return 'Base.AlcoholBandage' end,getBandagePower=function() return 4 end,isAlcoholic=function() return true end}
        local action=setmetatable({character=p,patient=p,bodyPart=SM_N_BODY:getBodyPart(BodyPartType.Hand_L),
            item=item,characterLevel=5,consume=function() used=used+1 end},{__index=Clean})
        action:perform()
        assert(used==1 and math.abs(w.infection-.44)<.00001 and w.contamination<.7 and s.sepsis==.4)
        assert(dc:getSepsis('Hand_L')==40)
        ISBaseTimedAction.perform=oldBase;ISHealthPanel.setBodyPartActionForPlayer=oldSet
    """)
    check('actual cauterization stops stump bleeding and retains systemic infection plus the TOC cicatrization milestone',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.4);C.sync(p);s.sepsis=.5
        local w=C.stump(p,'Hand_L')
        local A=require('TOC/TimedActions/CauterizeAction')
        local base=ISBaseTimedAction.perform;ISBaseTimedAction.perform=function() end
        local update=dc.updateAmputationsFromClient;dc.updateAmputationsFromClient=function() end
        local action=setmetatable({character=p,limbName='Hand_L',stopSound=function() end},{__index=A})
        action:perform()
        assert(w.clot==1 and w.stages.close and dc:getIsCicatrized('Hand_L'))
        assert(s.sepsis==.5 and dc:getSepsis('Hand_L')==50)
        dc.updateAmputationsFromClient=update;ISBaseTimedAction.perform=base
    """)
    check('queued TOC stitches close the merged stump wound on the same part',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local old=M.add(s,'deep',13,1,0);old.stages.repair=true
        local w=M.add(s,'deep',13,1,0);w.stages.repair=true;w.tocStump='Foot_L'
        s.tocStumps={Foot_L=w.id}
        local item=c:AddItem('Base.SutureNeedle')
        local move=ISHealthPanel.DidPatientMove;ISHealthPanel.DidPatientMove=function() return false end
        local xp=addXp;addXp=function() end
        local addAfter=ISTimedActionQueue.addAfter;ISTimedActionQueue.addAfter=function() end
        local A=require('TOC/Handlers/AmputationHandler')
        local action=A.PrepareStitchesAction({},'Foot_L',p,p,item)
        assert(action.smTOCStumpLimb=='Foot_L' and action:complete())
        assert(w==old and w.stages.close and #list==0)
        ISTimedActionQueue.addAfter=addAfter;ISHealthPanel.DidPatientMove=move;addXp=xp
    """)
    check('TOC physical tourniquets use our bleeding protection and prolonged-use consequences',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.1);C.sync(p)
        local w=C.stump(p,'Hand_L');w.clot=0
        local original=C.Tourniquet.CheckTourniquetOnLimb
        C.Tourniquet.CheckTourniquetOnLimb=function() return true end
        assert(M.bleedRate(w,false,s)>0 and M.tourniquet(s,w))
        w.tocTourniquetSince=M.now()-300
        M.step(s,1,{now=M.now(),strain=false,random=function() return 1 end})
        assert(w.tourniquetInjury and #s.injuries==2)
        M.step(s,300,{now=M.now()+300,strain=false,random=function() return 1 end})
        assert(#s.injuries==2)
        C.Tourniquet.CheckTourniquetOnLimb=original
        assert(M.bleedRate(w,false,s)>0 and w.tocTourniquetSince==nil)
    """)
    check('TOC tourniquet reads remain bound to the supplied patient after another patient sync',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        dc:setCutLimb('Hand_L',false,false,false,10,1,.1);C.sync(p)
        local w=C.stump(p,'Hand_L');w.clot=0
        local otherState={injuries={},examined={},nextId=1};local other={}
        function other:isLocalPlayer() return true end
        function other:getUsername() return "OtherTOCPatient" end
        function other:getModData() return {SurvivorMedicine=otherState} end
        local controller=C.controller;C.controller=function(player) if player==other then return nil end return controller(player) end
        local check=C.Tourniquet.CheckTourniquetOnLimb
        C.Tourniquet.CheckTourniquetOnLimb=function(player) return player==p end
        local ok,err=pcall(function()
            C.sync(other)
            assert(M.bleedRate(w,false,s)>0 and M.tourniquet(s,w))
            local foreign=M.add(otherState,'deep',w.part,1,M.now())
            M.patientByState[otherState]=other
            assert(M.bleedRate(foreign,false,otherState)>0)
            assert(M.bleedRate(w,false,s)>0 and M.tourniquet(s,w))
        end)
        C.controller=controller;C.Tourniquet.CheckTourniquetOnLimb=check
        assert(ok,tostring(err))
    """)
    check('actual damage-free amputation keeps the limb absent without inventing a bleeding stump',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        local A=require('TOC/Handlers/AmputationHandler')
        local result=A:new(p,p,'Hand_L'):execute(false)
        assert(result=='none' and dc:getIsCut('Hand_L') and s.tocStumps.Hand_L==false)
        C.sync(p);assert(#s.injuries==0)
    """)
    check('clinical context extension appends to its supplied menu without recreating it; body overlays use TOC groups',"""
        local M=SurvivorMedicine;local p,s,dc=SM_TOC_FIXTURE();local C=M.OnlyCure
        local context={count=0,addOption=function(self) self.count=self.count+1 end}
        local panel={getPatient=function() return p end,checkItems=function() end}
        C.addMenu(panel,SM_N_PART,context);assert(context.count==3)
        local highest={Top_L='Hand_L'};C.Cache.highestAmputatedLimbs[p:getUsername()]=highest
        local count=0;panel.tryDrawAmputation=function(self,h,group) assert(h==highest);count=count+1 end
        panel.tryDrawProsthesis=function(self,h,group) assert(h==highest);count=count+1 end
        C.render(panel);assert(count==#C.Static.AMP_GROUPS_STR*2)
    """)
    check('enhanced Health menu retains clinical choices and appends TOC interactions',"""
        local M=SurvivorMedicine
        local p,w=SM_HEALTH_PLAYER();p.getUsername=function() return 'DetachedTOCPanel' end
        local panel=ISHealthPanel:new(p,0,0,430,350)
        panel:createChildren();panel:updateBodyPartList();panel.checkItems=function() end
        local context=panel:doBodyPartContextMenu(p:getBodyDamage():getBodyParts():get(w.part),0,0)
        local toc=0
        for _,option in ipairs(context.options) do if option.name=='TOC test entry' then toc=toc+1 end end
        assert(toc==3 and #context.options>3)
    """)
    run("""
        SurvivorMedicine.OnlyCure=nil;SM_N_BODY:RestoreToFullHealth()
        require=SM_TOC_OLD_REQUIRE;TOC_DEBUG=SM_TOC_OLD_DEBUG;luautils=SM_TOC_OLD_UTILS;SandboxVars=SM_TOC_OLD_SANDBOX
    """,'restore optional adapter fixture boundaries')
    players[0]=previous
    return checks
