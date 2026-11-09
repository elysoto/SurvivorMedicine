local M=SurvivorMedicine
local results={}
local function test(name,fn)
    local ok,err=pcall(fn)
    results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local function state() return {blood=100,cells=100,injuries={},nextId=1,sepsis=0,doses={},antibioticCourse=0,lastDose=-100000,examined={}} end
local function near(a,b) assert(math.abs(a-b)<1e-7,tostring(a).." != "..tostring(b)) end
test('native translation labels resolve on demand after language changes',function()
    local original=getText;local language='first';local calls=0
    getText=function(key) calls=calls+1;return language..':'..key end
    local ok,err=pcall(function()
        assert(M.materialName('dressing')=='first:UI_SM_128')
        assert(M.dressingName('ordinary')=='first:UI_SM_296')
        assert(M.preparationName('sterile')=='first:UI_SM_116')
        assert(M.sizeName('small')=='first:UI_SM_422' and calls==4)
        language='second';assert(M.materialName('clamp')=='second:UI_SM_160' and calls==5)
        assert(M.materialName('unknown')==nil and calls==5)
    end)
    getText=original;assert(ok,tostring(err))
end)

test('ten whole marigold-strength remedies reach the cap; fractions do not get a new floor',function()
    local s=state()
    for i=1,10 do M.doseAntibiotic(s,0,M.medicineStrength(1)) end
    near(M.antibioticStrength(s,1),1)
    local t=state(); M.doseAntibiotic(t,0,M.medicineStrength(1),.1)
    near(M.antibioticStrength(t,1),.01)
end)
test('weak doses cannot refresh an earlier full-strength dose',function()
    local s=state(); M.doseAntibiotic(s,0,1); M.doseAntibiotic(s,600,.1)
    near(M.antibioticStrength(s,719),1); near(M.antibioticStrength(s,720),.1)
    near(M.antibioticStrength(s,1320),0)
end)
test('dose integration respects overlapping caps and exact expiration boundaries',function()
    local s=state(); M.doseAntibiotic(s,0,.7); M.doseAntibiotic(s,360,.7)
    near(M.antibioticMinutes(s,0,1080),360*.7+360+360*.7)
    assert(#s.doses==0)
end)
test('half-strength treatment halves sepsis suppression',function()
    local s=state(); s.sepsis=.7; M.doseAntibiotic(s,0,.5)
    M.step(s,720,{now=720,random=function() return 1 end}); near(s.sepsis,.575)
end)
test('reading current state preserves wounds, procedures and remaining doses',function()
    local saved=state();saved.schema=2;saved.blood=63
    local wound=M.add(saved,'gunshot',0,1,0);wound.id=91;saved.nextId=92
    wound.procedures={close={paid={suture=1}}}
    M.doseAntibiotic(saved,M.now()-600,1)
    local data={SurvivorMedicine=saved};local player={getModData=function() return data end}
    assert(M.state(player)==saved and saved.blood==63)
    near(select(2,M.antibioticStrength(saved,M.now())),M.now()+120)
    assert(saved.injuries[1].procedures.close.paid.suture==1)
    assert(#M.state(player).doses==1)
end)
local function medicinePlayer()
    local data={}; local power=0
    local p={getModData=function() return data end,getPlayerNum=function() return 77 end,
        isLocalPlayer=function() return true end,getReduceInfectionPower=function() return power end}
    function p:setReduceInfectionPower(value) power=value end
    M.runtime[77]=nil
    return p
end
test('callback-only medicines learn their power and remain recognized at saturation',function()
    local p=medicinePlayer(); local item={getFullType=function() return 'Example.CallbackMedicine' end,getReduceInfectionPower=function() return 0 end}
    local function take() p:setReduceInfectionPower(40); return true end
    M.observeMedicine(p,item,1,take); M.observeMedicine(p,item,1,take)
    local s=M.state(p); assert(#s.doses==2 and s.learnedMedicines['Example.CallbackMedicine']==40)
    near(s.doses[1].strength,.8); near(s.doses[2].strength,.8)
end)
test('native-power herbs do not learn unrelated accumulated native medicine',function()
    local p=medicinePlayer(); p:setReduceInfectionPower(50)
    local item={getFullType=function() return 'Example.Herb' end,getReduceInfectionPower=function() return 1 end}
    M.observeMedicine(p,item,.25,function() p:setReduceInfectionPower(51); return true end)
    near(M.state(p).doses[1].strength,.025)
end)
test('declared exclusions override callback signals; nested observers cannot duplicate',function()
    local p=medicinePlayer(); local item={getFullType=function() return 'Example.Excluded' end,getReduceInfectionPower=function() return 0 end}
    M.registerMedicine('Example.Excluded',0)
    M.observeMedicine(p,item,1,function() p:setReduceInfectionPower(40); return true end)
    assert(#M.state(p).doses==0)
    M.registerMedicine('Example.Excluded',50)
    M.observeMedicine(p,item,1,function() return M.observeMedicine(p,item,1,function() return true end) end)
    assert(#M.state(p).doses==1)
end)
test('canceled unsuccessful medicine cannot grant a dose and observer unwinds errors',function()
    local p=medicinePlayer(); local item={getFullType=function() return 'Base.Antibiotics' end,getReduceInfectionPower=function() return 0 end}
    M.observeMedicine(p,item,1,function() return false end); assert(#M.state(p).doses==0)
    assert(not pcall(M.observeMedicine,p,item,1,function() error('expected') end))
    assert(not M.runtimeFor(p).medicineObservation)
end)
test('abscesses branch from sustained deep infection, not merely a retained bullet',function()
    local s=state(); local w=M.add(s,'gunshot',0,1,0,{retained=true})
    M.infectionStep(w,720,0,720,1); assert(not w.abscess)
    w.infection=.9; w.contamination=.9
    M.infectionStep(w,1440,0,2160,1); assert(w.abscess>.1 and M.infectionStage(w)=='Abscess')
end)
test('persistent sources impede antibiotics; drainage and debridement remove distinct sources',function()
    local s=state(); local a=M.add(s,'deep',0,1,0); local b=M.add(s,'deep',1,1,0)
    a.infection=.8; b.infection=.8; a.abscess=.6; a.deadTissue=.4
    M.infectionStep(a,60,60,60,1); M.infectionStep(b,60,60,60,1)
    assert(a.infection>b.infection and #M.infectionSources(a)==2)
end)
test('portable culture incubation uses game time without electricity',function()
    local b=M.Lab.newBatch(0,.7)
    M.Lab.advance(b,600,true); near(b.progress,600)
    M.Lab.advance(b,1200); near(b.progress,1200)
    M.Lab.advance(b,1440); assert(b.phase=='grown' and b.progress==1440)
end)
test('production requires processing and testing; failed and successful batches are explicit',function()
    local b=M.Lab.newBatch(0,.8)
    assert(not M.Lab.process(b,.8) and not M.Lab.test(b,.8))
    M.Lab.advance(b,1440,true); assert(M.Lab.process(b,.8) and M.Lab.test(b,.8))
    assert(b.usable and b.yield==8 and not M.Lab.test(b,.1))
    local bad=M.Lab.newBatch(0,.2); M.Lab.advance(bad,1440,true); M.Lab.process(bad,.8); M.Lab.test(bad,.8)
    assert(not bad.usable and bad.yield==0)
end)
local function item(id)
    local data={}
    return {getFullType=function() return id end,getModData=function() return data end,getID=function(self) return tostring(self) end}
end
test('dirty item IDs and prepared cleanliness work independently of translated labels',function()
    local original=getText
    getText=function(key,...) if key=='UI_SM_108' then return 'translated-dirty-label' end return original(key,...) end
    local ok,err=pcall(function()
        for _,id in ipairs({'Base.BandageDirty','Base.RippedSheetsDirty'}) do
            local supply=item(id)
            assert(M.S.condition(supply).state=='used' and M.S.condition(supply).clean==.1)
            local plan={{item=supply,group='dressing',consume=true}}
            assert(M.T.materials(plan).clean==.1)
            assert(not M.S.prepare(supply,'sterilize') and not M.S.prepare(supply,'disinfect'))
            assert(M.S.prepare(supply,'wash'))
            assert(M.T.materials(plan).clean==.85,'washed supply still treated as dirty by its ID')
            assert(M.S.prepare(supply,'sterilize') and M.T.materials(plan).clean==1)
        end
        assert(M.S.condition(item('Base.Bandage')).clean==1)
    end)
    getText=original;assert(ok,err)
end)

test('used instruments must be cleaned before disinfection or sterilization',function()
    local tool=item('Base.Scalpel'); M.S.useTool(tool)
    assert(not M.S.prepare(tool,'sterilize') and not M.S.prepare(tool,'disinfect'))
    assert(M.S.prepare(tool,'wash') and M.S.prepare(tool,'disinfect') and M.S.prepare(tool,'sterilize'))
    assert(M.S.condition(tool).sterile)
    M.S.useTool(tool); assert(not M.S.condition(tool).sterile)
end)

local function work(kind) return {kind=kind,profile="ragged",total=3,seed=83,units={},faults={},paid={},attempts=0,clean=1,sterile=false} end
local function move(l,a,b)
    for i=1,40 do l:move(a.x+(b.x-a.x)*i/40,a.y+(b.y-a.y)*i/40) end
end
test('drainage requires guided input for every saved step',function()
    local w=work('drain')
    local l=M.P.Logic.new(w,{tolerance=.05,wobble=0},function(q) w.units[#w.units+1]={quality=q};return true end,function() end)
    for unit=1,3 do SM_CHALLENGE.drain(l);assert(#w.units==unit,'drainage failed to advance at '..unit) end
    assert(#w.units==3)
end)

test('batch assay requires reference matching, not just clicking or waiting',function()
    local w=work('test'); local faults=0
    local l=M.P.Logic.new(w,{tolerance=.05,wobble=0},function(q) w.units[#w.units+1]={quality=q}; return true end,function() faults=faults+1 end)
    l:press(.5,.5); l:update(20); assert(#w.units==0)
    l:press(.18+.64*.1,.86);l:move(.18+.64*.9,.86);SM_CHALLENGE.wait(l,.65)
    l:release(.18+.64*.9,.86);assert(#w.units==0 and faults>0)
    for unit=1,3 do SM_CHALLENGE.tension(l);assert(#w.units==unit,'assay failed to advance at '..unit) end
    assert(#w.units==3)
end)
test('an observer cannot grant treatment when another handler consumes nothing',function()
    local p=medicinePlayer(); local item={getFullType=function() return 'Base.Antibiotics' end,getReduceInfectionPower=function() return 0 end}
    M.observeMedicine(p,item,1,function() return true end,function() return false end)
    assert(#M.state(p).doses==0)
end)
test('the same wound does not repeatedly contaminate its own instruments',function()
    local tool=item('Base.Scalpel')
    M.S.prepare(tool,'sterilize'); M.S.useTool(tool,42)
    local c=M.S.condition(tool); assert(c.state=='used' and c.source==42 and c.contactClean==1)
    M.S.useTool(tool,42); assert(M.S.condition(tool).contactClean==1)
    M.S.useTool(tool,43); assert(M.S.condition(tool).contactClean==.2)
end)
SM_EXPANSION_SAVE={schema=2,doses={{start=100,expires=820,strength=.1,source='Base.Marigold'}},
    learnedMedicines={['Example.Medicine']=40},batch=M.Lab.newBatch(100,.8),
    preparation={state='used',source=42,contactClean=1}}
SM_EXPANSION_SAVE.batch.work.culture=M.Lab.work(SM_EXPANSION_SAVE.batch,'culture')
SM_EXPANSION_SAVE.batch.work.culture.units={{quality=.8}}
test('colony selection penalizes contaminated colonies and cannot reroll sample suitability',function()
    local w=work('isolate');w.colonyLayout=M.P.newColonyLayout(83); local faults=0
    local l=M.P.Logic.new(w,{tolerance=.05,wobble=0,skill=4,preparation=.8},function() return true end,function() faults=faults+1 end)
    local p=l.objects[1]; l:press(p.x,p.y); assert(faults>0 and #w.units==0)
end)
return results
