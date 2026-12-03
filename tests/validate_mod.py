"""Compile shipping Lua in PZ's VM; exercise native wound ownership and physiology.

Uses detached Java fixtures in a separate JVM. Never loads or writes a world.
UI rendering and live mod interactions still require the isolated test world.
"""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path
import json
import os
import sys

ROOT=Path(__file__).resolve().parent.parent
MOD=ROOT/'mod'
GAME=game_dir()
# Native Lua bootstrap resolves stdlib.lua against the game working directory.
os.chdir(GAME)
import jpype
handles=[os.add_dll_directory(str(GAME/'jre64/bin')),os.add_dll_directory(str(GAME))]
jpype.startJVM(str(GAME/'jre64/bin/server/jvm.dll'),'-Djava.awt.headless=true',
    '--enable-native-access=ALL-UNNAMED',classpath=[str(GAME)]+[str(p) for p in GAME.glob('*.jar')])
J=jpype.JClass
J('zombie.core.random.RandStandard').INSTANCE.init()
J('zombie.core.random.RandLua').INSTANCE.init()
fs=J('zombie.ZomboidFileSystem').instance
fs.setCacheDir(str(CACHE/'java-cache')); fs.init()
Manager=J('zombie.Lua.LuaManager'); Manager.init()
compiler=J('se.krka.kahlua.luaj.compiler.LuaCompiler')
args=jpype.JArray(J('java.lang.Object'))
checks=[]

def run(source,name):
    closure=compiler.loadstring(source,name,Manager.env)
    result=Manager.thread.pcall(closure,args([]))
    if not bool(result[0]):
        raise AssertionError(name+': '+str(list(result)))
    return result

for path in sorted(MOD.rglob('*.lua')):
    compiler.loadstring(path.read_text(encoding='utf-8'),str(path.relative_to(MOD)),Manager.env)
    checks.append({'name':'compile '+str(path.relative_to(MOD)),'passed':True})

# Detached VM has no activated development mod. Supply its actual JSON strings
# through the native getText boundary; language-switch fixtures reload UI modules.
translations=json.loads((MOD/'42/media/lua/shared/Translate/EN/UI.json').read_text(encoding='utf-8'))
translations.update(json.loads((GAME/'media/lua/shared/Translate/EN/IG_UI.json').read_text(encoding='utf-8-sig')))
run('SM_TEST_TRANSLATIONS='+ '{'+','.join('['+json.dumps(k)+']='+json.dumps(v,ensure_ascii=False) for k,v in translations.items())+'}', 'English translation fixture')
run('SM_TEST_TRANSLATIONS["ContextMenu_Fitness"]="Fitness"','native Fitness caption fixture')
run('SM_TEST_NATIVE_GETTEXT=getText; function getText(key,...) if SM_TEST_TRANSLATIONS[key] then local text=SM_TEST_TRANSLATIONS[key];local params={...};if #params==0 then return text end;for i,value in ipairs(params) do if string.find(text,"%%s") then text=string.gsub(text,"%%s",function() return tostring(value) end,1) else text=string.gsub(text,"%%"..i,function() return tostring(value) end) end end;return (string.gsub(text,"%%%%",function() return "%" end)) end return SM_TEST_NATIVE_GETTEXT(key,...) end', 'translation boundary')

for name in ['Core','Therapeutics','Infections','Simulation','Procedures','BurnCutting','ProcedureLogic','WoundCare','Treatments','Medicines','Supplies','Laboratory','Crafting','ColdCare']:
    source=(MOD/f'42/media/lua/shared/SurvivorMedicine/{name}.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines())
    run(source,name)

nativeWounds=(MOD/'42/media/lua/shared/SurvivorMedicine/NativeWounds.lua').read_text(encoding='utf-8')
run(nativeWounds.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'),'native wound projection')
run((ROOT/'tests/regional_dressing_tests.lua').read_text(encoding='utf-8'),'independent dressing and wound merge')
checks.append({'name':'one wound per type and independent dressings','passed':bool(Manager.env.rawget('SM_REGIONAL_DRESSING_TESTS_PASSED'))})

tests=r'''
local M=SurvivorMedicine
local results={}
local function test(name,fn)
    local ok,err=pcall(fn)
    results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local function state()
    return {blood=100,cells=100,injuries={},nextId=1,sepsis=0,lastDose=-100000,
        doses={},antibioticCourse=0,examined={}}
end
local function tick(s,minutes,strain)
    local damage=0
    for n=1,minutes do
        damage=damage+M.step(s,1,{now=n,strain=strain,random=function() return .999 end}).damage
    end
    return damage
end
test('clean dressings soil after three days at rest or one day of strenuous activity',function()
    for _,case in ipairs({{false,4320},{true,1440}}) do
        local s=state();local w=M.add(s,'gunshot',0,1,0)
        w.bleed=0;w.stages.close=true
        w.dressing={kind='ordinary',clean=1,saturation=.9,security=1}
        local function advance(minutes,now)
            M.step(s,minutes,{now=now,strain=case[1],random=function() return 1 end})
        end
        advance(case[2]-1,case[2]-1)
        assert(w.dressing.clean>.5,'dressing became dirty too soon')
        advance(1,case[2]);assert(math.abs(w.dressing.clean-.5)<.000001)
        advance(1,case[2]+1);assert(w.dressing.clean<.5)
    end
end)
test('simulation checks infection sources without allocating localized descriptions',function()
    local s=state();local w=M.add(s,'cut',0,1,0)
    w.abscess=.5;w.deadTissue=.5;w.stages.close=true;w.contamination=.8
    assert(M.hasInfectionSource(w) and #M.infectionSources(w)==3)
    local text=getText;getText=function() error('simulation must not build localized descriptions') end
    local ok,err=pcall(function() M.step(s,1,{now=1,strain=false,random=function() return 1 end}) end)
    getText=text;assert(ok,tostring(err))
    w.abscess=0;w.deadTissue=0;w.contamination=0
    assert(not M.hasInfectionSource(w) and #M.infectionSources(w)==0)
end)

test('one prolonged tourniquet creates one nerve complication per body part',function()
    local s=state()
    for _,index in ipairs({0,0,0,1}) do
        local w=M.add(s,'cut',index,1,0);s.tourniquets=s.tourniquets or {};s.tourniquets[index]={applied=0,security=1}
    end
    local function nerves(index)
        local count=0;for _,w in ipairs(s.injuries) do if w.kind=='nerve' and w.part==index then count=count+1 end end
        return count
    end
    M.step(s,1,{now=300,strain=false,random=function() return 1 end})
    assert(nerves(0)==1 and nerves(1)==1)
    local later=M.add(s,'cut',0,1,300)
    M.step(s,1,{now=301,strain=false,random=function() return 1 end})
    assert(nerves(0)==1 and nerves(1)==1 and later.tourniquetInjury)
end)

test('four gunshots overwhelm pressure dressings without additional control',function()
    local s=state()
    for _,part in ipairs({0,2,11,13}) do
        local w=M.add(s,'gunshot',part,1,0)
        w.dressing.kind='pressure'
    end
    local damage=tick(s,240)
    assert(s.blood==0 and damage>100, 'blood '..s.blood..' damage '..damage)
end)
test('ordinary dressing buys time without guaranteeing hemostasis',function()
    local s=state(); local w=M.add(s,'gunshot',0,1,0)
    local open=M.bleedRate(w,false)
    w.dressing.kind='ordinary'
    assert(M.bleedRate(w,false)>0 and M.bleedRate(w,false)<open)
end)
test('dirty dressings retain bleeding control',function()
    local s=state(); local w=M.add(s,'gunshot',0,1,0)
    w.dressing.kind='pressure'; local before=M.bleedRate(w,false)
    w.dressing.clean=0
    assert(M.bleedRate(w,false)==before)
end)
test('untreated serious hemorrhage can kill without a health floor',function()
    local s=state(); for n=1,4 do M.add(s,'gunshot',0,1,0) end
    assert(tick(s,160)>100 and s.blood==0)
end)
test('blood recovery gates use bleeding per minute at every simulation step size',function()
    local function simulate(steps,kind)
        local s=state();s.blood=80;s.cells=80
        local w=M.add(s,'gunshot',0,1,0);w.dressing.kind=kind
        for n=1,steps do
            w.clot=0;w.progress=0;w.dressing.saturation=0;w.dressing.security=1
            M.step(s,1/steps,{now=n/steps,random=function() return 1 end})
        end
        return s.blood
    end
    for _,kind in ipairs({'ordinary','packing'}) do
        local one,many=simulate(1,kind),simulate(60,kind)
        assert(math.abs(one-many)<.0001,'step size changed recovery: '..one..' '..many)
    end
end)

test('blood volume recovery cannot produce anemia damage',function()
    local s=state(); s.blood=40; s.cells=20
    assert(tick(s,1440)==0 and s.blood>40 and s.cells>20)
end)
test('antibiotic dose expires and sepsis requires sustained treatment',function()
    local s=state(); s.sepsis=.7
    M.doseAntibiotic(s,0)
    tick(s,1440)
    assert(M.antibioticStrength(s,1440)==0 and s.sepsis>.4 and s.sepsis<.5)
end)
test('early doses cannot bank future treatment days',function()
    local s=state()
    M.doseAntibiotic(s,0); M.doseAntibiotic(s,0); M.doseAntibiotic(s,60)
    assert(select(2,M.antibioticStrength(s,60))==780 and s.lastDose==60)
end)
test('twelve hour dose covers full interval and ends at boundary',function()
    local s=state(); s.sepsis=.7
    M.doseAntibiotic(s,0); tick(s,720)
    assert(math.abs(s.sepsis-.45)<1e-8)
    local before=s.sepsis
    M.step(s,1,{now=721,random=function() return .999 end})
    assert(s.sepsis==before)
end)
test('coverage expiring within a long step counts only covered minutes',function()
    local s=state(); s.sepsis=.7
    M.doseAntibiotic(s,0)
    M.step(s,60,{now=750,random=function() return .999 end})
    assert(math.abs(s.sepsis-(.7-30/2880))<1e-8)
end)
test('four correctly spaced doses clear full sepsis with no ongoing source',function()
    local s=state(); s.sepsis=1
    for dose=0,3 do
        M.doseAntibiotic(s,dose*720)
        for minute=1,720 do M.step(s,1,{now=dose*720+minute,random=function() return .999 end}) end
    end
    assert(s.sepsis==0)
end)
test('external dressings do not stop internal bleeding',function()
    local s=state(); local w=M.add(s,'internal',6,1,0)
    local before=M.bleedRate(w,false); w.dressing.kind='tourniquet'
    assert(M.bleedRate(w,true)==before)
    w.stages.repair={quality=.7}; assert(M.bleedRate(w,false)==0)
end)
test('tourniquet eligibility restricted to limbs',function()
    local s=state(); local w=M.add(s,'gunshot',6,1,0)
    assert(not M.T.eligible(s,w,'tourniquet'))
    w.part=11; assert(M.T.eligible(s,w,'tourniquet'))
end)
test('automatic major surgery baseline uses the configured stage timings',function()
    local p={getPerkLevel=function() return 0 end}
    local quick=0
    local w=M.add(state(),'gunshot',0,1,0)
    for _,k in ipairs(M.T.stages) do
        quick=quick+M.T.duration(p,k,false,w,{})
        assert(M.T.duration(p,k,true,w)==nil)
    end
    assert(math.abs(quick-32.5)<.0001)
end)
test('staged surgery enforces prerequisites and preserves completed stages',function()
    local s=state(); local w=M.add(s,'gunshot',0,1,0)
    assert(M.T.eligible(s,w,'repair'))
    w.stages.control={quality=.7}; w.stages.explore={quality=.6}
    assert(M.T.eligible(s,w,'repair'))
    assert(not M.T.eligible(s,w,'control'))
end)
test('full catalog has a finite recovery path',function()
    for kind,def in pairs(M.catalog) do
        local s=state(); local w=M.add(s,kind,0,1,0)
        -- This checks an adequately cleaned, treated recovery path. New bites
        -- now begin contaminated rather than receiving sterile initial conditions.
        w.contamination=0;w.clot=1; w.stages.repair=true; w.stages.close=true
        w.reduced=true; w.debrided=true; w.cleaned=true; w.protected=true
        tick(s,math.ceil(def.days*1440+1500))
        assert(#s.injuries==0,'no recovery for '..kind)
    end
end)
test('rest heals faster than strain',function()
    local a,b=state(),state()
    local wa=M.add(a,'sprain',11,1,0); local wb=M.add(b,'sprain',11,1,0)
    tick(a,1440,false); tick(b,1440,true)
    assert(wa.progress>wb.progress)
end)
test('reserved supplies validate all before spending any',function()
    local spent=0
    local container={getContainingItem=function() return nil end,contains=function(self,item) return item.valid end,
        Remove=function() spent=spent+1 end}
    local good={valid=true,getContainer=function() return container end}
    local gone={valid=false,getContainer=function() return container end}
    assert(not M.T.consume({{item=good,consume=true},{item=gone,consume=true}}))
    assert(spent==0)
end)
local function clinicalFixture(types)
    local list={}
    local container={}
    local items={size=function() return #list end,get=function(self,i) return list[i+1] end}
    function container:getContainingItem() return nil end
    function container:getItems() return items end
    function container:contains(item)
        for _,v in ipairs(list) do if v==item then return true end end
        return false
    end
    function container:Remove(item)
        for i,v in ipairs(list) do if v==item then table.remove(list,i); return end end
    end
    for _,id in ipairs(types) do
        local item={id=id,getModData=function(self) self.data=self.data or {}; return self.data end,getFullType=function(self) return self.id end,
            getType=function(self) return string.sub(self.id,6) end,
            getContainer=function() return container end,isEquipped=function() return false end,
            UseAndSync=function(self) container:Remove(self) end}
        table.insert(list,item)
    end
    local part={setBandaged=function(self,flag) self.covered=flag end}
    local player={getDescriptor=function() return {getID=function() return 100 end} end,getInventory=function() return container end,getPerkLevel=function() return 0 end,
        getBodyDamage=function() return {getBodyParts=function() return {get=function() return part end} end} end}
    return player,container,part
end
local nativeXP=addXp
addXp=function() end -- isolate XP awarding; retain real enum and native Lua VM
test('adhesive bandages cover any external wound with weaker bleeding control',function()
    for _,kind in ipairs({'scratch','cut','bite','deep','gunshot','avulsion','burn'}) do
        local p,c=clinicalFixture({'Base.Bandaid'})
        local s=state();local w=M.add(s,kind,0,1,0)
        assert(M.T.eligible(s,w,'adhesive'))
        local plan=M.T.plan(p,'adhesive');assert(plan and #plan==1)
        assert(M.T.finish(p,s,w,'adhesive',1,plan))
        assert(w.dressing.kind=='adhesive' and w.dressing.itemType=='Base.Bandaid')
        assert(c:getItems():size()==0)
        w.dressing.security=1
        local adhesive=M.bleedRate(w,false,s)
        w.dressing.kind='ordinary'
        assert(M.bleedRate(w,false,s)<=adhesive)
        if kind=='gunshot' then assert(math.abs(adhesive-.725)<.000001) end
    end
end)

test('adhesive patches cannot substitute for bulk dressings',function()
    local p=clinicalFixture({'Base.Bandaid','Base.Bandaid','Base.Tweezers'})
    for _,key in ipairs({'ordinary','pressure','packing','tourniquet','clean','extract'}) do
        assert(not M.T.plan(p,key),key..' must not spend an adhesive patch')
    end
    local q=clinicalFixture({'Base.Bandaid','Base.Bandage','Base.RippedSheets'})
    local plan=M.T.plan(q,'pressure');assert(plan and #plan==2)
    for _,entry in ipairs(plan) do assert(entry.item:getFullType()~='Base.Bandaid') end
end)

test('optional skill levels use the treating actor and apply to Quick and Careful work',function()
    local old=SandboxVars
    SandboxVars={SurvivorMedicine={RequireFirstAid=true}}
    local p,c=clinicalFixture({'Base.Bandage','Base.RippedSheets','Base.Bandage','Base.Tweezers'})
    local s=state();local w=M.add(s,'gunshot',0,1,0)
    for _,key in ipairs({'adhesive','ordinary','pressure','direct','tourniquet','remove','release'}) do assert(M.T.skillAllowed(p,key)) end
    for key in pairs(M.T.skillOptions) do assert(not M.T.skillAllowed(p,key)) end
    local ok,reason=M.T.check(p,s,w,'packing',false);assert(not ok and reason==getText('UI_SM_RequiresFirstAid',2))
    assert(not M.T.check(p,s,w,'packing',true))
    local plan=M.T.plan(p,'packing');assert(plan and not M.T.finish(p,s,w,'packing',1,plan))
    assert(c:getItems():size()==4)
    p.getPerkLevel=function() return 2 end
    assert(M.T.check(p,s,w,'packing',false) and M.T.check(p,s,w,'packing',true))
    assert(not M.T.skillAllowed(p,'debride'))
    SandboxVars.SurvivorMedicine.DebridementFirstAid=2;assert(M.T.skillAllowed(p,'debride'))
    SandboxVars.SurvivorMedicine.RequireFirstAid=false;p.getPerkLevel=function() return 0 end
    for key in pairs(M.T.skillOptions) do assert(M.T.skillAllowed(p,key)) end
    SandboxVars=old
end)

test('walking policy distinguishes quick self-care, kneeling, packing and other patients',function()
    local p,q={},{}
    for _,key in ipairs({'direct','adhesive','ordinary','pressure','tourniquet','remove','release'}) do
        for part=0,16 do
            local w={part=part}
            assert(M.canWalkTreatment(p,p,w,key,false)==(part<13),key..' part '..part)
            assert(not M.canWalkTreatment(p,q,w,key,false))
            assert(not M.canWalkTreatment(p,p,w,key,true))
        end
    end
    assert(not M.canWalkTreatment(p,p,{part=0},'packing',false))
end)

test('pressure dressing consumes two mixed supplies exactly once',function()
    local player,container,part=clinicalFixture({'Base.Bandage','Base.RippedSheets'})
    local s=state(); local w=M.add(s,'gunshot',0,1,0); local second=M.add(s,'cut',0,1,0)
    local plan=M.T.plan(player,'pressure'); assert(plan and #plan==2)
    assert(M.T.finish(player,s,w,'pressure',.7,plan))
    assert(container:getItems():size()==0 and not part.covered)
    assert(w.dressing.kind=='pressure' and second.dressing.kind=='none')
    assert(w.dressing.itemType=='Base.Bandage')
    assert(not M.T.finish(player,s,w,'pressure',.7,plan))
end)
test('one dressing cannot pay for a pressure dressing',function()
    local p=clinicalFixture({'Base.RippedSheets'})
    local plan=M.T.plan(p,'pressure'); assert(not plan)
end)
test('completed surgery stage is not consumed again after interruption',function()
    local p,c=clinicalFixture({'Base.Scalpel','Base.SutureNeedle','Base.SutureNeedleHolder'})
    local s=state(); local w=M.add(s,'gunshot',0,1,0)
    w.stages.control=true; w.stages.explore=true
    local plan=M.T.plan(p,'repair')
    assert(plan and M.T.finish(p,s,w,'repair',.8,plan))
    assert(w.stages.repair and not w.stages.close and c:getItems():size()==2)
    assert(not M.T.finish(p,s,w,'repair',.8,{}))
    assert(c:getItems():size()==2)
end)
test('stable retained bullet can remain after tissue recovery',function()
    local s=state(); local w=M.add(s,'gunshot',0,1,0)
    w.retained=true; w.stages.close=true; w.clot=1
    tick(s,16000)
    assert(#s.injuries==1 and w.progress==1 and M.bleedRate(w,false)==0)
end)
addXp=nativeXP
return results
'''
result=run(tests,'medical regression checks')[1]
for i in range(1,result.len()+1):
    row=result.rawget(float(i))
    checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
        'error':str(row.rawget('error')) if row.rawget('error') is not None else None})

run((ROOT/'tests/challenge_solver.lua').read_text(encoding='utf-8'),'procedure operator helpers')
procedure_result=run((ROOT/'tests/procedure_checks.lua').read_text(encoding='utf-8'),'careful procedure regressions')[1]
for i in range(1,procedure_result.len()+1):
    row=procedure_result.rawget(float(i))
    checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
        'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
challenge_result=run((ROOT/'tests/challenge_checks.lua').read_text(encoding='utf-8'),'challenge control regressions')[1]
for i in range(1,challenge_result.len()+1):
    row=challenge_result.rawget(float(i))
    checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
        'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
procedure_saved=Manager.env.rawget('SM_PROCEDURE_SAVE')
procedure_buffer=J('java.nio.ByteBuffer').allocate(1024*1024)
procedure_saved.save(procedure_buffer); procedure_buffer.flip()
procedure_restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
procedure_restored.load(procedure_buffer,J('zombie.iso.IsoWorld').getWorldVersion())
Manager.env.rawset('SM_PROCEDURE_RESTORED',procedure_restored)
run('''local w=SM_PROCEDURE_RESTORED.injuries[1]; local p=w.procedures.close
assert(#p.units==1 and p.paid.suture==1 and p.sutureMethod=='suture')
assert(p.faults[1]==1 and w.treatmentPain>0 and w.trauma>0)
assert(SurvivorMedicine.P.next(p)==2 and p.kind=='suture')
assert(not w.stages.close)
''','native interrupted procedure reload')
checks.append({'name':'native save/reload preserves unfinished work, material payments and mistakes','passed':True})

saved=run('''local s={schema=2,blood=63,cells=52,last=900,nextId=2,sepsis=.2,
    injuries={},ownedPain={[0]=22},ownedStiffness={[11]=9},examined={[1]=900}}
local w=SurvivorMedicine.add(s,'gunshot',0,1,900,{retained=true})
w.stages.control={time=910,quality=.7}; w.stages.explore={time=920,quality=.8}
w.dressing.kind='packing';w.recoveryDays=.125;w.supportReturns={'Base.Plank','Base.RippedSheets'};w.topicals={plantain={strength=.2,expires=1000}}
return s''','save fixture')[1]
buffer=J('java.nio.ByteBuffer').allocate(1024*1024)
saved.save(buffer); saved_bytes=buffer.position(); buffer.flip()
restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
Manager.env.rawset('SM_TEST_RESTORED',restored)
run('''local s=SM_TEST_RESTORED; local w=s.injuries[1]
assert(s.schema==2 and s.blood==63 and s.cells==52 and s.last==900)
assert(w.retained and w.stages.explore.quality==.8 and not w.stages.repair and w.recoveryDays==.125)
assert(w.dressing.kind=='packing' and s.ownedPain[0]==22 and s.ownedStiffness[11]==9)
assert(w.supportReturns[2]=='Base.RippedSheets' and w.topicals.plantain.expires==1000)
''','native save/reload verification')
checks.append({'name':'native Kahlua save/load preserves blood, stages, retained bullets and owned penalties',
    'passed':True,'bytes':saved_bytes})

balance=run('''local M=SurvivorMedicine
local scenarios={{.25,0},{.5,0},{.75,0},{1,0},{.75,1},{1,1},{.75,4},{1,4}}
local rows={}
for _,scenario in ipairs(scenarios) do
    local s={blood=100,cells=100,injuries={},nextId=1,sepsis=scenario[1],
        doses={},lastDose=-100000,antibioticCourse=0}
    for n=1,scenario[2] do
        local w=M.add(s,'gunshot',n-1,1,0)
        w.infection=1; w.contamination=1; w.clot=1; w.stages.close=true
    end
    local row={initial=scenario[1],infectedWounds=scenario[2]}
    for dose=1,10 do
        local start=(dose-1)*720
        M.doseAntibiotic(s,start)
        for minute=1,720 do M.step(s,1,{now=start+minute,random=function() return .999 end}) end
        if s.sepsis==0 and not row.dosesToClear then row.dosesToClear=dose end
        if dose==4 then row.afterFour=s.sepsis end
    end
    rows[#rows+1]=row
end
return rows''','twelve-hour antibiotic balance')[1]
balance_rows=[]
for i in range(1,balance.len()+1):
    row=balance.rawget(float(i))
    balance_rows.append({key:(float(row.rawget(key)) if row.rawget(key) is not None else None) for key in ['initial','infectedWounds','dosesToClear','afterFour']})
(CACHE/'antibiotic-balance.json').write_text(json.dumps(balance_rows,indent=2),encoding='utf-8')
print('Antibiotic balance:',json.dumps(balance_rows))

# Validate the Java call surfaces used by shipping code, against installed jar.
surfaces={
    'zombie.characters.CharacterTimedActions.LuaTimedActionNew':['forceComplete','forceStop','setJobDelta','setActionAnim','setAnimVariable'],
    'zombie.characters.BodyDamage.BodyPart': ['haveBullet','haveGlass','getWoundInfectionLevel',
        'isInfectedWound','bandaged','isSplint','getDeepWoundTime','setDeepWoundTime',
        'getScratchTime','setScratchTime','getCutTime','setCutTime','getBiteTime','setBiteTime',
        'getBurnTime','setBurnTime','getFractureTime','setFractureTime','getBleedingTime',
        'setBleedingTime','getStitchTime','setStitchTime','setHaveBullet','setHaveGlass',
        'setBleeding','setInfectedWound','setWoundInfectionLevel','getHealth','getIndex',
        'setAdditionalPain','getAdditionalPain','setStiffness','getStiffness','setBandaged'],
    'zombie.characters.BodyDamage.BodyDamage':['getBodyParts','ReduceGeneralHealth','getThermoregulator','getPainReduction'],
    'zombie.characters.BodyDamage.Thermoregulator':['getCoreTemperature'],
    'zombie.characters.IsoPlayer':['isRunning','isSprinting','isAttacking','getVariableBoolean',
        'getMaxWeight','isLocalPlayer','isDead','getModData','isEquippedClothing','isSitOnGround'],
    'zombie.inventory.InventoryItem':['UseAndSync','getFullType','getContainer','getModData','getName','setName',
        'isCustomName','setCustomName','isFavorite','setFavorite','setCondition','getCondition','getConditionMax'],
}
for cls,methods in surfaces.items():
    names={str(m.getName()) for m in J(cls).class_.getMethods()}
    for method in methods:
        checks.append({'name':'API '+cls+'.'+method,'passed':method in names})

# Test the SHIPPING capture(), not just the earlier feasibility prototype.
engine=(MOD/'42/media/lua/shared/SurvivorMedicine/Engine.lua').read_text(encoding='utf-8')
native=(MOD/'42/media/lua/shared/SurvivorMedicine/NativeCompatibility.lua').read_text(encoding='utf-8')
run(native.replace('local M=require "SurvivorMedicine/Simulation"','local M=SurvivorMedicine'),'native compatibility module')
run(engine.replace('local M=require "SurvivorMedicine/NativeCompatibility"','local M=SurvivorMedicine').replace('require "SurvivorMedicine/ColdCare"',''),'shipping engine')
from sleep_safety_checks import verify as verify_sleep
checks.extend(verify_sleep(J,Manager,run,ROOT,MOD))

capture=Manager.env.rawget('SurvivorMedicine').rawget('capture')
u=J('sun.misc.Unsafe').class_.getDeclaredField('theUnsafe'); u.setAccessible(True); unsafe=u.get(None)
Character=J('zombie.characters.IsoGameCharacter')
def field(obj,owner,name,value):
    f=owner.class_.getDeclaredField(name); f.setAccessible(True); f.set(obj,value)
def fixture():
    c=unsafe.allocateInstance(J('zombie.characters.IsoPlayer').class_)
    field(c,Character,'cheats',J('zombie.characters.PlayerCheats')())
    field(c,Character,'characterTraits',J('zombie.characters.traits.CharacterTraits')())
    field(c,Character,'wornItems',J('zombie.characters.WornItems.WornItems')(
        J('zombie.characters.WornItems.BodyLocations').getGroup('Human')))
    c.setHealth(1.)
    p=J('zombie.characters.BodyDamage.BodyPart')(J('zombie.characters.BodyDamage.BodyPartType').Hand_L,c)
    return p
for setter in ['setDeepWoundTime','setScratchTime','setCutTime','setBiteTime','setBurnTime',
        'setHaveBullet','setHaveGlass','setBleedingTime']:
    p=fixture()
    if setter=='setHaveBullet': p.setHaveBullet(True,0)
    elif setter=='setHaveGlass': p.setHaveGlass(True); p.setDeepWoundTime(40.)
    else: getattr(p,setter)(40.)
    p.setAlcoholLevel(100.); p.SetHealth(60.); p.SetInfected(True)
    result=Manager.thread.pcall(capture,args([p])); assert bool(result[0]),str(list(result))
    for _ in range(100): p.DamageUpdate()
    unchanged=abs(p.getHealth()-60.)<.00001
    p.AddDamage(20.)
    checks.append({'name':'native ownership '+setter,'passed':unchanged and p.IsInfected() and abs(p.getHealth()-40.)<.00001})

p=fixture(); p.setFractureTime(40.); p.SetHealth(60.)
result=Manager.thread.pcall(capture,args([p])); assert bool(result[0]),str(list(result))
for _ in range(100): p.DamageUpdate()
unsplinted_damage=p.getHealth()<60.
p.setSplint(True,.1); p.SetHealth(60.)
for _ in range(100): p.DamageUpdate()
checks.append({'name':'native fracture remains active and cloth stabilization prevents native damage',
    'passed':unsplinted_damage and p.getFractureTime()>0 and abs(p.getHealth()-60.)<.00001})

adapters=(MOD/'42/media/lua/client/SurvivorMedicine/Adapters.lua').read_text(encoding='utf-8')
run(adapters.replace('local M=require "SurvivorMedicine/Core"','local M=SurvivorMedicine'),'shipping adapters')
enum_path=workshop_dir(GAME)/'2392676812/mods/lgd_antibodies/42.13/media/lua/shared/antibodies_enum.lua'
if enum_path.is_file():
    enum=run(enum_path.read_text(encoding='utf-8'),'installed Antibodies enum')[1]
    Manager.env.rawset('SM_TEST_AB_ENUM',enum)
    p=fixture(); p.SetInfected(True)
    Manager.env.rawset('SM_TEST_PART',p)
    run('''local M=SurvivorMedicine; local E=SM_TEST_AB_ENUM; local p=SM_TEST_PART
    local s={injuries={},nextId=1}; local w=M.add(s,'bite',0,1,0)
    w.infection=.8; w.dressing.kind='pressure'; w.doctorSkill=4
    local function record() return {wound={},infection={},treatment={},treatmentSkill={},
        setTreatmentSkill=function(self,key,value) self.treatmentSkill[key]=value end} end
    local r=record(); M.projectAntibodies(r,p,E,s)
    assert(r.infection[E.BodyPart.Infection.KNOX_BITE] and p:IsInfected())
    assert(r.infection[E.BodyPart.Infection.REGULAR] and r.wound[E.BodyPart.Wound.BITTEN])
    assert(r.treatment[E.BodyPart.Treatment.BANDAGED] and r.treatmentSkill[E.BodyPart.Treatment.BANDAGED]==4)
    p:SetInfected(false)
    r=record(); M.projectAntibodies(r,p,E,s)
    assert(not r.infection[E.BodyPart.Infection.KNOX_BITE] and r.infection[E.BodyPart.Infection.REGULAR])
    assert(w.infection==.8)
    ''','Antibodies native exposure / They Knew separation')
    checks.append({'name':'Antibodies sees owned bite, infection and treatment; viral cure leaves ordinary infection', 'passed':True})

else:
    print('SKIP Antibodies: source not installed')

from native_medicine_checks import verify
checks.extend(verify(J,jpype,Manager,run,MOD,GAME,fixture,field,Character))

from procedure_ui_checks import verify as verify_ui
checks.extend(verify_ui(run,ROOT,MOD))

from expansion_checks import verify as verify_expansion
checks.extend(verify_expansion(J,jpype,Manager,run,ROOT,MOD))

from mini_health_checks import verify as verify_mini
checks.extend(verify_mini(J,Manager,run,ROOT,MOD))

from native_compatibility_checks import verify as verify_compatibility
checks.extend(verify_compatibility(J,jpype,Manager,run,ROOT,MOD,Character))

from vehicle_compatibility_checks import verify as verify_vehicles
checks.extend(verify_vehicles(J,Manager,run,ROOT,MOD))

from native_treatment_checks import verify as verify_native_treatments
checks.extend(verify_native_treatments(J,Manager,run,ROOT,MOD))

from health_ui_checks import verify as verify_health_ui
checks.extend(verify_health_ui(J,Manager,run,ROOT,MOD))

from care_refinement_checks import verify as verify_care
checks.extend(verify_care(J,Manager,run,ROOT,MOD))

from native_edit_checks import verify as verify_edits
checks.extend(verify_edits(J,Manager,run,ROOT,MOD))

from only_cure_checks import verify as verify_only_cure
checks.extend(verify_only_cure(J,Manager,run,ROOT,MOD))

from localization_checks import verify as verify_localization
checks.extend(verify_localization(J,Manager,run,ROOT,MOD))

assert str(J('zombie.entity.components.fluids.Fluid').Alcohol.getFluidTypeString()) == 'RubbingAlcohol'
alcohol_result=run((ROOT/'tests/alcohol_supply_checks.lua').read_text(encoding='utf-8'),'alcohol and unified supply disinfection')[1]
for i in range(1,alcohol_result.len()+1):
    row=alcohol_result.rawget(float(i))
    checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
        'error':str(row.rawget('error')) if row.rawget('error') is not None else None})

from multiplayer_checks import verify as verify_multiplayer
checks.extend(verify_multiplayer(J,Manager,run,ROOT,MOD))

from pressure_handoff_checks import verify as verify_pressure_handoff
checks.extend(verify_pressure_handoff(J,Manager,run,ROOT,MOD))

from access_preparation_checks import verify as verify_access_preparation
checks.extend(verify_access_preparation(J,Manager,run,ROOT,MOD))

run((ROOT/'tests/challenge_solver.lua').read_text(encoding='utf-8'),'procedure operator helpers')
run((ROOT/'tests/irrigation_checks.lua').read_text(encoding='utf-8'),'irrigation control regressions')
checks.append({'name':'irrigation permits free targeting and stationary rinsing with skill-scaled pressure','passed':True})

from dressing_material_checks import verify as verify_dressing_materials
checks.extend(verify_dressing_materials(J,Manager,run,ROOT,MOD))

report={'engine':'42.21.0 installed Java + actual Kahlua VM','checks':checks,
    'passed':all(c['passed'] for c in checks),'live_ui_tested':False,
    'original_world_modified':False}
(CACHE/'validation-results.json').write_text(json.dumps(report,indent=2),encoding='utf-8')
for c in checks:
    if not c['passed']: print('FAIL',c)
print(json.dumps({'passed':report['passed'],'checks':len(checks),'failures':sum(not c['passed'] for c in checks)}))
jpype.shutdownJVM()
sys.exit(0 if report['passed'] else 1)
