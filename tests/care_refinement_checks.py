"""Care transactions and real native wash/slider boundaries; no world is loaded."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path
import json,wave,re

def verify(J,Manager,run,root,mod):
    game=game_dir()
    checks=[]
    def check(name,source):
        run(source,name);checks.append({'name':name,'passed':True})
    run("""
        SM_CARE_XP=addXp;addXp=function() end
        function SM_CARE_fixture()
            local p,c,list,s=SM_NT_fixture()
            function p:getPlayerNum() return 0 end
            function p:Say(text) SM_CARE_MESSAGES[#SM_CARE_MESSAGES+1]=text end
            function p:getEmitter() return {playSound=function(self,name) SM_CARE_SOUNDS[#SM_CARE_SOUNDS+1]={name=name};return #SM_CARE_SOUNDS end,
                setVolume=function(self,id,volume) SM_CARE_SOUNDS[id].volume=volume end} end
            SM_CARE_MESSAGES={};SM_CARE_SOUNDS={};SurvivorMedicine.runtime[0]=nil
            return p,c,list,s
        end
        function SM_CARE_fluid(c,kind,amount,purity)
            local item=c:AddItem('Base.WaterBottle');local f={amount=amount,purity=purity or 1}
            function f:contains(typ) return typ==kind end
            function f:getAmount() return self.amount end
            function f:getPrimaryFluidAmount() return self.amount*self.purity end
            function f:adjustAmount(value) self.amount=value end
            item.fluid=f;return item,f
        end
        function SM_CARE_drainable(c,id,uses)
            local item=c:AddItem(id);item.left=uses
            function item:getCurrentUses() return self.left end
            function item:UseAndSync() self.left=self.left-1;if self.left==0 then c:Remove(self) end end
            return item
        end
    """,'care transaction actors')
    check('washing spends measured clean water and a soap use while retaining wound mechanics',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture()
        local item,f=SM_CARE_fluid(c,Fluid.Water,1)
        local soap=SM_CARE_drainable(c,'Base.Soap2',3)
        local w=M.add(s,'cut',0,1,0);w.contamination=.8;w.clot=.4;w.retained=true
        local ok,_,plan=M.T.check(p,s,w,'washSoap',false);assert(ok)
        assert(M.T.finish(p,s,w,'washSoap',.8,plan))
        assert(math.abs(f.amount-.75)<.001 and soap.left==2 and c:contains(item))
        assert(w.contamination<.4 and not w.cavityClean and w.clot==.4 and w.retained)
        assert(not w.sterileUntil and not M.P.kind(w,'washSoap'))
        M.Care.wash(w,true);assert(w.contamination==0)
        w.contamination=.1;M.Care.wash(w,true);assert(w.contamination==0)
        w.dressing.kind='pressure';assert(not M.T.eligible(s,w,'wash'))
        w.dressing.kind='none';w.stages.close=true;assert(not M.T.eligible(s,w,'wash'))
    """)
    check('washing rejects mixed/tainted water and revalidates all supplies before consuming',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'cut',0,1,0)
        w.contamination=.6;local bad,f=SM_CARE_fluid(c,Fluid.Water,1,.5);assert(not M.T.check(p,s,w,'wash',false))
        f.purity=1;local soap=SM_CARE_drainable(c,'Base.Soap2',1)
        local ok,_,plan=M.T.check(p,s,w,'washSoap',false);assert(ok)
        soap.left=0;assert(not M.T.finish(p,s,w,'washSoap',.8,plan) and f.amount==1)
        f.amount=.2;assert(not M.T.check(p,s,w,'wash',false))
        c:Remove(bad);SM_CARE_fluid(c,Fluid.TaintedWater,1);assert(not M.T.check(p,s,w,'wash',false))
    """)
    check('irrigation rejects disinfectant whose contents change after planning without spending supplies',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'deep',0,1,0)
        w.contamination=.6;local item,f=SM_CARE_fluid(c,Fluid.Alcohol,1);item.id='Base.Disinfectant'
        c:AddItem('Base.Bandage')
        local ok,_,plan=M.T.check(p,s,w,'clean',false);assert(ok)
        function f:contains(kind) return kind==Fluid.Water end
        local before=#list;assert(not M.T.finish(p,s,w,'clean',.8,plan))
        assert(#list==before and f.amount==1 and not M.T.plan(p,'clean'))
    """)
    check('deep irrigation can use clean water and soap, with atomic supply validation',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'deep',0,1,0)
        w.contamination=.8;w.irrigationNeeded=true
        local bottle,f=SM_CARE_fluid(c,Fluid.Water,1);local soap=SM_CARE_drainable(c,'Base.Soap2',3)
        local bandage=c:AddItem('Base.Bandage')
        local ok,_,plan=M.T.check(p,s,w,'clean',false);assert(ok and #plan==2)
        f.purity=.5;assert(not M.T.finish(p,s,w,'clean',.8,plan) and f.amount==1 and soap.left==3)
        f.purity=1;assert(M.T.finish(p,s,w,'clean',.8,plan))
        assert(math.abs(f.amount-.75)<.001 and soap.left==2 and c:contains(bottle) and c:contains(bandage))
        assert(not M.Care.needsCleaning(w) and (w.sterileUntil or 0)<=M.now())
        w.contamination=.8;w.irrigationNeeded=true;c:AddItem('Base.Bandage');soap.left=0
        assert(not M.T.check(p,s,w,'clean',false))
    """)
    check('dirty deep wounds can close and recover at a reduced rate',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture()
        local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
        w.contamination=.6;w.infection=0;w.bleed=0;w.stages.repair={quality=1}
        assert(M.T.eligible(s,w,'close',true))
        assert(M.T.apply(p,s,w,'close',1,{clean=1}))
        assert(w.stages.close and w.irrigationNeeded)
        local function simulate(dirty)
            local state={blood=100,cells=100,injuries={},nextId=1,sepsis=0,doses={},lastDose=-1e5,antibioticCourse=0}
            local wound=M.add(state,'deep',0,1,0)
            wound.contamination=dirty and .6 or 0;wound.infection=0;wound.bleed=0
            wound.irrigationNeeded=dirty;wound.stages.close={quality=1};wound.stages.repair={quality=1}
            M.step(state,60,{now=60,random=function() return 1 end})
            return wound.progress
        end
        local dirty,clean=simulate(true),simulate(false)
        assert(dirty>0 and clean>dirty and dirty/clean<=.36)
    """)
    check('iodine bottle loses one dose and lasts longer with less treatment soreness than alcohol',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'cut',0,1,0)
        w.contamination=.6;local bottle=SM_CARE_drainable(c,'SurvivorMedicine.Iodine',10)
        local ok,_,plan=M.T.check(p,s,w,'iodine',false);assert(ok and M.T.finish(p,s,w,'iodine',.8,plan))
        assert(bottle.left==9 and c:contains(bottle) and w.sterileUntil==M.now()+360 and w.treatmentPain==1)
        local alcohol=M.add(s,'cut',1,1,0);M.T.apply(p,s,alcohol,'disinfect',.8,{clean=1})
        assert(alcohol.sterileUntil==M.now()+180 and alcohol.treatmentPain==4)
        local irrigation=c:AddItem('SurvivorMedicine.Irrigation');assert(not M.T.plan(p,'disinfect'))
    """)
    check('antiseptic protection slows contamination and positive infection growth but is not source control',"""
        local M=SurvivorMedicine
        local a={injuries={},nextId=1,blood=100,cells=100,sepsis=0,doses={},lastDose=-1e5,antibioticCourse=0}
        local b={injuries={},nextId=1,blood=100,cells=100,sepsis=0,doses={},lastDose=-1e5,antibioticCourse=0}
        local wa=M.add(a,'cut',0,1,0);local wb=M.add(b,'cut',0,1,0)
        wa.contamination=.8;wb.contamination=.8;wa.infection=.3;wb.infection=.3;wb.sterileUntil=360
        for n=1,60 do local env={now=n,random=function() return 1 end};M.step(a,1,env);M.step(b,1,env) end
        assert(wb.contamination<wa.contamination and wb.infection<wa.infection)
        wb.abscess=.5;wb.deadTissue=.5;wb.cavityOpen=true
        M.infectionStep(wb,1,0,61,1);assert(wb.abscess>=.5 and wb.deadTissue>=.5 and not wb.cavityClean)
    """)
    check('casts require alignment and a region free of open wounds; removal spends no second kit',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'fracture',13,1,0)
        local kit=c:AddItem('SurvivorMedicine.CastKit');assert(not M.T.eligible(s,w,'cast'))
        w.supported=true;w.supportType='Base.Splint';w.alignmentQuality=.8
        local cut=M.add(s,'cut',13,1,0);cut.stages.close=true
        assert(not M.T.eligible(s,w,'cast'));cut.progress=1
        local ok,_,plan=M.T.check(p,s,w,'cast',false);assert(ok and M.T.finish(p,s,w,'cast',.8,plan))
        assert(not c:contains(kit) and w.supportType=='SurvivorMedicine.CastKit' and w.alignmentQuality==.8)
        assert(c:contains('Base.Splint') and not M.T.eligible(s,w,'unsupport'))
        assert(not M.T.check(p,s,w,'uncast',false));local scissors=c:AddItem('Base.Scissors')
        ok,_,plan=M.T.check(p,s,w,'uncast',false);assert(ok and M.T.finish(p,s,w,'uncast',.8,plan))
        assert(not w.supported and c:contains(scissors) and not c:contains('SurvivorMedicine.CastKit'))
        assert(not M.T.eligible(s,w,'uncast'))
    """)
    check('elastic and sling support cannot project a fracture splint or provide rigid recovery benefits',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'fracture',0,1,0)
        assert(string.find(table.concat(M.recoveryAdvice(s,w),' '),'Avoid moving fracture',1,true))
        c:AddItem('SurvivorMedicine.Sling');local ok,_,plan=M.T.check(p,s,w,'sling',false)
        assert(ok and M.T.finish(p,s,w,'sling',.8,plan));assert(not M.supportProfile(w).rigid)
        assert(not M.Native.project(s,0).isSplint)
        assert(M.supportBenefit({})==0 and M.supportProfile({}).pain==1)
        assert(M.supportProfile({})==M.supportProfile({}))
        local improvised={supported=true,alignmentQuality=.2}
        assert(math.abs(M.supportBenefit(improvised)-.104)<.000001)
        improvised.alignmentQuality=.9
        assert(math.abs(M.supportBenefit(improvised)-.188)<.000001)
        assert(M.supportName(improvised)==getText('UI_SM_192'))
        s.examined[w.id]=0;assert(string.find(table.concat(M.recoveryAdvice(s,w),' '),'Rigid support needed'))
        assert(not string.find(table.concat(M.recoveryAdvice(s,w),' '),'Avoid moving fracture',1,true))
        local leg=M.add(s,'fracture',13,1,0);assert(not M.T.eligible(s,leg,'sling'))
        assert(not M.T.eligible(s,w,'elastic'))
        local sprain=M.add(s,'sprain',15,1,0);assert(M.T.eligible(s,sprain,'elastic'))
        local native=M.add(s,'fracture',11,1,0);native.supported=true;native.supportType='Base.Splint';native.alignmentQuality=.8
        assert(M.Native.project(s,11).isSplint and M.supportBenefit(native)>M.supportBenefit(w))
    """)
    check('infection transitions notify once and do not reveal unexamined diagnoses',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local rt=M.runtimeFor(p)
        local w=M.add(s,'cut',0,1,0);w.infection=.1;M.Care.transitions(p,s,rt)
        w.infection=.8;M.Care.transitions(p,s,rt);assert(#SM_CARE_MESSAGES==0)
        s.examined[w.id]=0;M.Care.transitions(p,s,rt);assert(#SM_CARE_MESSAGES==0)
        w.infection=.4;M.Care.transitions(p,s,rt);assert(#SM_CARE_MESSAGES==1)
        M.Care.transitions(p,s,rt);assert(#SM_CARE_MESSAGES==1)
        w.infection=.1;assert(M.infectionStage(w)=='Inflamed')
        assert(string.find(table.concat(M.recoveryAdvice(s,w),' '),'not automatically needed'))
    """)
    for filename in ['TimedActions/ISWashYourself.lua','RadioCom/ISUIRadio/ISSliderPanel.lua']:
        source=(game/'media/lua'/('shared' if filename.startswith('TimedActions') else 'client')/filename).read_text(encoding='utf-8-sig')
        run('\n'.join(line for line in source.splitlines() if not line.startswith('require ')),'actual vanilla '+filename)
    run('SM_CARE_NATIVE_WASH=ISWashYourself.washPart','save native wash entry point')
    source=(mod/'42/media/lua/shared/SurvivorMedicine/Washing.lua').read_text(encoding='utf-8')
    run('\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require ')),'shipping washing integration')
    check('native character washing cleans only actually washed uncovered regions once',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local item,f=SM_CARE_fluid(c,Fluid.Water,1)
        local exposed=M.add(s,'cut',0,1,0);exposed.contamination=.8
        local dressed=M.add(s,'cut',1,1,0);dressed.contamination=.8;dressed.dressing.kind='ordinary'
        function p:getWornItems() return {size=function() return 0 end} end
        local action=setmetatable({character=p,sink=item},{__index=ISWashYourself})
        local v={getBlood=function() return 0 end,getDirt=function() return 1 end,setBlood=function() end,setDirt=function() end}
        assert(action:washPart(v,BloodBodyPartType.Hand_L));assert(exposed.contamination<.6)
        local after=exposed.contamination;action:washPart(v,BloodBodyPartType.Hand_L);assert(exposed.contamination==after)
        action:washPart(v,BloodBodyPartType.Hand_R);assert(dressed.contamination==.8)
        local shirt={getBloodClothingType=function() return nil end}
        local covered=BloodClothingType.getCoveredParts
        BloodClothingType={getCoveredParts=function() return {contains=function() return true end} end}
        function p:getWornItems() return {size=function() return 1 end,get=function() return {getItem=function() return shirt end} end} end
        local another=setmetatable({character=p,sink=item},{__index=ISWashYourself})
        another:washPart(v,BloodBodyPartType.Hand_L);assert(exposed.contamination==after)
        BloodClothingType=SM_CARE_BLOOD_CLOTHING
    """.replace('        local covered=BloodClothingType.getCoveredParts','        SM_CARE_BLOOD_CLOTHING=BloodClothingType'))
    players=J('zombie.characters.IsoPlayer').players
    previous_player=players[0];players[0]=None
    try:
        check('shared native washing applies wound care for an authoritative remote player',"""
            local M=SurvivorMedicine;local player=SM_N_PLAYER
            local server,client=isServer,isClient
            isServer=function() return true end;isClient=function() return false end
            local ok,err=pcall(function()
                assert(instanceof(player,'IsoPlayer') and not player:isLocalPlayer())
                local state=M.state(player);local w=M.add(state,'cut',0,1,M.now());w.contamination=.8
                local f={contains=function(_,kind) return kind==Fluid.Water end,getAmount=function() return 1 end,
                    getPrimaryFluidAmount=function() return 1 end}
                local sink={getFluidContainer=function() return f end}
                local visual={getBlood=function() return 0 end,getDirt=function() return 1 end,setBlood=function() end,setDirt=function() end}
                local action=setmetatable({character=player,sink=sink},{__index=ISWashYourself})
                assert(action:washPart(visual,BloodBodyPartType.Hand_L) and w.contamination<.6)
                local after=w.contamination;action:washPart(visual,BloodBodyPartType.Hand_L);assert(w.contamination==after)
            end)
            isServer=server;isClient=client;assert(ok,tostring(err))
        """)
    finally:
        players[0]=previous_player
    check('client washing cannot mutate its mirrored wound state',"""
        local M=SurvivorMedicine;local p,c,list,state=SM_CARE_fixture();local item=SM_CARE_fluid(c,Fluid.Water,1)
        local w=M.add(state,'cut',0,1,0);w.contamination=.8
        local server,client=isServer,isClient
        isServer=function() return false end;isClient=function() return true end
        local ok,err=pcall(function()
            local action=setmetatable({character=p,sink=item},{__index=ISWashYourself})
            local visual={getBlood=function() return 0 end,getDirt=function() return 1 end,setBlood=function() end,setDirt=function() end}
            assert(action:washPart(visual,BloodBodyPartType.Hand_L) and w.contamination==.8)
        end)
        isServer=server;isClient=client;assert(ok,tostring(err))
    """)
    run("ISWashYourself.washPart=SM_CARE_NATIVE_WASH;SM_WASH_GETTEXT=getText;getText=function(key,...) if key=='UI_SM_175' or key=='UI_SM_249' or key=='UI_SM_169' then return 'translated-region' end return SM_WASH_GETTEXT(key,...) end",'localized body labels')
    run('\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require ')),'washing loaded under translated labels')
    run("getText=SM_WASH_GETTEXT",'restore translation boundary')
    check('translated washing still cleans head neck and groin using native enum identifiers',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local item=SM_CARE_fluid(c,Fluid.Water,1)
        function p:getWornItems() return {size=function() return 0 end} end
        local action=setmetatable({character=p,sink=item},{__index=ISWashYourself})
        local v={getBlood=function() return 0 end,getDirt=function() return 1 end,setBlood=function() end,setDirt=function() end}
        for _,entry in ipairs({{8,'Head'},{9,'Neck'},{10,'Groin'}}) do
            local w=M.add(s,'cut',entry[1],1,0);w.contamination=.8
            assert(action:washPart(v,BloodBodyPartType[entry[2]]));assert(w.contamination<.6)
        end
    """)
    check('sound volume channels multiply, mute, and rate-limit feedback without touching other sounds',"""
        local M=SurvivorMedicine;local p=SM_CARE_fixture();local options=M.Audio.options
        options:getOption('master'):setValue(80);options:getOption('feedback'):setValue(50);options:getOption('interaction'):setValue(25)
        SM_UI_MS=10000;M.Audio.play(p,'checkpoint');assert(#SM_CARE_SOUNDS==1 and SM_CARE_SOUNDS[1].volume==.4)
        M.Audio.play(p,'checkpoint');assert(#SM_CARE_SOUNDS==1)
        M.Audio.play(p,'handling');assert(#SM_CARE_SOUNDS==2 and SM_CARE_SOUNDS[2].volume==.2)
        SM_UI_MS=11000;options:getOption('feedback'):setValue(0);M.Audio.play(p,'mistake');assert(#SM_CARE_SOUNDS==2)
        options:getOption('master'):setValue(0);M.Audio.play(p,'handling');assert(#SM_CARE_SOUNDS==2)
    """)
    check('bundled B42 mod options persist client volume without writing character state',"""
        local M=SurvivorMedicine;local p=SM_CARE_fixture();local options=M.Audio.options
        assert(PZAPI.ModOptions:getOptions('SurvivorMedicine')==options)
        options:getOption('master'):setValue(23);options:getOption('feedback'):setValue(0)
        assert(M.Audio.settings().master==.23 and M.Audio.settings().feedback==0)
        assert(p:getModData().SM_Audio==nil and M.Audio.open==nil)
        local writer=getFileWriter;local text=''
        getFileWriter=function() return {write=function(self,line) text=text..line end,close=function() end} end
        PZAPI.ModOptions:save();getFileWriter=writer
        assert(string.find(text,'slider|SurvivorMedicine|master|23',1,true))
        assert(string.find(text,'slider|SurvivorMedicine|feedback|0',1,true))
        options:getOption('master'):setValue(65);options:getOption('interaction'):setValue(40);options:getOption('feedback'):setValue(45)
        local reader=getFileReader;local utils=luautils;local lines={};local index=0
        for line in string.gmatch(text,'[^\\r\\n]+') do lines[#lines+1]=line end
        getFileReader=function() return {readLine=function() index=index+1;return lines[index] end,close=function() end} end
        luautils={split=function(value,separator)
            local out={};for token in string.gmatch(value,'[^'..separator..']+') do out[#out+1]=token end;return out
        end}
        PZAPI.ModOptions:load();getFileReader=reader;luautils=utils
        assert(M.Audio.settings().master==.23 and M.Audio.settings().feedback==0)
        options:getOption('master'):setValue(65);options:getOption('interaction'):setValue(40);options:getOption('feedback'):setValue(45)
    """)
    check('long expanded findings remain in the single native scrolling region list',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.retained=true;w.abscess=.6;w.deadTissue=.5;w.infection=.8;w.contamination=.9
        w.procedures={explore={kind='explore',total=3,units={},paid={},findings={}}}
        for i=1,15 do w.procedures.explore.findings[i]='Additional examination finding '..i..': wound edges and underlying tissue inspected' end
        panel:focusRegion(0);M.HealthUI.measure(panel)
        local list=panel.listbox;assert(list:getScrollHeight()>list.height)
        list:setYScroll(-40);M.HealthUI.layout(panel);assert(list:getYScroll()==-40)
        local text=table.concat(M.HealthUI.lines(panel,0),' ')
        assert(string.find(text,'Additional examination finding 15',1,true))
    """)
    check('queued alcohol cannot grant antisepsis after its container contents change to water',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture();local w=M.add(s,'cut',0,1,0)
        local before=w.sterileUntil
        local bottle,f=SM_CARE_fluid(c,Fluid.Water,1);bottle.id='Base.Disinfectant'
        if M.T.finish(p,s,w,'disinfect',.8,{{item=bottle,group='antiseptic',consume=true}}) then error('invalid fluid was accepted') end
        if f.amount~=1 or w.sterileUntil~=before then error('invalid fluid changed amount or existing protection: '..tostring(f.amount)..','..tostring(w.sterileUntil)) end
    """)
    # Capture the new native slider view and new support/status presentations.
    def plain(table):
        out={};it=table.iterator()
        while it.advance():
            value=it.getValue()
            if hasattr(value,'iterator'):value=plain(value)
            elif not isinstance(value,(str,int,float,bool)):value=str(value)
            out[str(it.getKey())]=value
        return out
    snapshots=json.loads((CACHE/'procedure-ui-drawcalls.json').read_text(encoding='utf-8'))
    run("""
        function ISPanel:drawRectBorder(x,y,w,h,a,r,g,b)
            self:drawRect(x,y,w,1,a,r,g,b);self:drawRect(x,y+h-1,w,1,a,r,g,b)
            self:drawRect(x,y,1,h,a,r,g,b);self:drawRect(x+w-1,y,1,h,a,r,g,b)
        end
    """,'detached slider border surface')
    for size in [16,22]:
        run(f'SM_UI_FONT={size}', 'new care preview font')
        scene=run("""
            local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
            s.injuries={};local cast=M.add(s,'fracture',13,1,0);cast.supported=true;cast.supportType='SurvivorMedicine.CastKit';cast.alignmentQuality=.8;s.examined[cast.id]=0
            local sprain=M.add(s,'sprain',0,1,0);sprain.supported=true;sprain.supportType='SurvivorMedicine.ElasticBandage';s.examined[sprain.id]=0
            local cut=M.add(s,'cut',3,1,0);cut.infection=.1;s.examined[cut.id]=0
            cut.sterileUntil=M.now()+360;panel:updateBodyPartList()
            M.HealthUI.select(panel,3);panel.smSettings.expanded[13]=true;panel.smSettings.expanded[0]=true;panel.smSettings.expanded[3]=true
            M.HealthUI.layout(panel);return SM_HEALTH_RENDER(panel)
        """,'care support preview')[1]
        data=plain(scene);data.update(procedure='native-health-new-care',font_size=size);snapshots.append(data)
    (CACHE/'procedure-ui-drawcalls.json').write_text(json.dumps(snapshots,indent=2))
    # Real native drainable creation, API surface and optional state serialization.
    iodine=J('zombie.inventory.InventoryItemFactory').CreateItem('SurvivorMedicine.Iodine')
    assert iodine.getCurrentUses()==10
    fluid=J('zombie.entity.components.fluids.FluidContainer')
    assert 'getPrimaryFluidAmount' in {str(x.getName()) for x in fluid.class_.getMethods()}
    emitter=J('zombie.characters.IsoPlayer').class_.getMethod('getEmitter').getReturnType()
    assert {'playSound','setVolume'}<={str(x.getName()) for x in emitter.getMethods()}
    checks.append({'name':'native iodine has ten uses; fluid and emitter APIs exist','passed':True})
    sound_source=(mod/'42/media/scripts/SurvivorMedicine_Sounds.txt').read_text(encoding='utf-8')
    for name,body in re.findall(r'sound\s+(\w+)\s*(\{.*?\n    \})',sound_source,re.S):
        script=J('zombie.scripting.objects.GameSoundScript')()
        script.Load(name,'sound '+name+' '+body)
    for path in re.findall(r'file\s*=\s*([^,]+)',sound_source):
        with wave.open(str(mod/'42'/path.strip())) as sound:
            assert sound.getnchannels()==1 and sound.getsampwidth()==2 and sound.getnframes()/sound.getframerate()<.5
    checks.append({'name':'all three procedure sounds resolve to short valid PCM assets','passed':True})
    check('overloaded rest permits clotting while moving, attacks and jumps still strain wounds',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_CARE_fixture()
        local moving,sleeping,running,attacking,climbing=false,false,false,false,false
        local weight=30;local queue={queue={}}
        p.isPlayerMoving=function() return moving end;p.isAsleep=function() return sleeping end
        p.isRunning=function() return running end;p.isSprinting=function() return false end
        p.isAttacking=function() return attacking end;p.getVariableBoolean=function() return climbing end
        p.getMaxWeight=function() return 10 end;c.getCapacityWeight=function() return weight end
        local previous=ISTimedActionQueue.getTimedActionQueue
        ISTimedActionQueue.getTimedActionQueue=function(character) if character==p then return queue end return previous(character) end
        local ok,err=pcall(function()
            assert(not M.straining(p),'overloaded stationary character counted as exertion')
            local w=M.add(s,'cut',0,1,0);w.bleed=.15;w.dressing.kind='pressure'
            M.step(s,10,{now=10,strain=M.straining(p),random=function() return .999 end})
            assert(w.clot>0 and w.dressing.security==1)
            moving=true;assert(M.straining(p))
            weight=0;assert(not M.straining(p))
            running=true;assert(M.straining(p))
            running=false;moving=false;attacking=true;assert(M.straining(p));attacking=false
            queue.queue[1]={Type='ISJumpAction'};assert(M.straining(p));queue.queue={}
            climbing=true;assert(M.straining(p))
            sleeping=true;moving=true;running=true;assert(not M.straining(p))
        end)
        ISTimedActionQueue.getTimedActionQueue=previous;assert(ok,err)
    """)
    run('addXp=SM_CARE_XP','restore native XP')
    return checks
