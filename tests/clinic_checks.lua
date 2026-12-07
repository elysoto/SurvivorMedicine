local M=SurvivorMedicine
local results={}
local function test(name,fn)
    local ok,err=pcall(fn); results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
test('automatic supply preparation and laboratory work use quarter-duration baselines',function()
    local p={getPerkLevel=function() return 0 end}
    assert(M.Clinic.duration(p,'sterilize')==45*48*M.option('Duration'))
    assert(M.Clinic.duration(p,'study')==30*48*M.option('Duration'))
    assert(M.Clinic.duration(p,'culture')==11.25*48*M.option('Duration'))
end)
local function fixture()
    local p=SM_UI_PLAYER('cut'); local list={}; local c={}
    function c:getContainingItem() return nil end
    function c:getItems() return {size=function() return #list end,get=function(self,i) return list[i+1] end} end
    function c:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
    function c:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i); return end end end
    function c:AddItem(id)
        local data={}; local item={id=id,uses=id=='SurvivorMedicine.AssayKit' and 5 or 1,getFullType=function(self) return self.id end,getModData=function() return data end,
            getID=function(self) return tostring(self) end,getContainer=function() return c end,getWorldItem=function() return nil end,
            getCurrentUses=function(self) return self.uses end,
            UseAndSync=function(self) self.uses=self.uses-1;if self.uses<=0 then c:Remove(self) end end,setCurrentUses=function(self,n) self.uses=n end,
            setName=function(self,n) self.name=n end,setCustomName=function() end,setTexture=function(self,t) self.texture=t end}
        function item:getFluidContainer()
            if self.id~='Base.Disinfectant' then return nil end
            self.fluid=self.fluid or {amount=.5,contains=function(self,fluid) return fluid==Fluid.Alcohol end,
                getAmount=function(self) return self.amount end,adjustAmount=function(self,a) self.amount=a end}
            return self.fluid
        end
        list[#list+1]=item
        if id=='SurvivorMedicine.Sample' then M.Lab.initSample(item) end
        return item
    end
    p.getInventory=function() return c end; p.isLocalPlayer=function() return true end
    local surface=true; local tableObject={isGenericCraftingSurface=function() return surface end}
    local square={getX=function() return 0 end,getY=function() return 0 end,getZ=function() return 0 end,
        isSomethingTo=function() return false end,getLightLevel=function() return .8 end,
        getObjects=function() return {size=function() return 1 end,get=function() return tableObject end} end}
    p.getCurrentSquare=function() return square end
    getCell=function() return {getGridSquare=function() return square end} end
    local recipes={};p.learnRecipe=function(self,name) recipes[name]=true end; p.getKnownRecipes=function() return {contains=function(self,k) return recipes[k] end,add=function(self,k) recipes[k]=true end} end
    M.state(p).clinicKnowledge=true
    local starter=c:AddItem('SurvivorMedicine.Culture')
    for _,id in ipairs({'Base.Yeast','Base.Sugar','Base.Sugar','Base.Disinfectant','SurvivorMedicine.AssayKit','Base.RippedSheets','Base.RippedSheets','Base.RippedSheets','Base.EmptyJar','Base.EmptyJar','Base.EmptyJar'}) do c:AddItem(id) end
    return p,starter,c,function(value) surface=value end
end
local function action(p,target,key)
    local a=M.Clinic.Action:new(p,target,key)
    a.action={setActionAnim=function() end,setOverrideHandModelsObject=function() end,setAnimVariable=function() end,
        setJobDelta=function() end,forceStop=function() a:stop() end,forceComplete=function() a:complete() end}
    a:start(); return a
end
-- Culture and test commit one automatic milestone at a time; these drive the
-- same job the action's playback would, without waiting on the clock.
local function milestone(a,quality)
    local ok=a.job:checkpoint(quality or .8);a:syncJob();return ok
end
local function finish(a)
    while not a.committed do if not milestone(a) then return false end end
    return a:complete()
end
test('automatic laboratory milestones save work and charge supplies once',function()
    local p,starter,c=fixture();local count=c:getItems():size()
    local job=M.Clinic.begin(p,starter,'culture')
    assert(job:checkpoint(.8))
    local vessel=job.target;local after=c:getItems():size();assert(after==count-4)
    job.finished=true
    local resumed=M.Clinic.begin(p,vessel,'culture')
    assert(#resumed.work.units==1 and resumed:checkpoint(.75) and resumed:checkpoint(.75))
    assert(resumed.committed and vessel:getModData().SM_Batch.phase=='growing' and c:getItems():size()==after)
end)
test('automatic culture action resumes paid work even with its illustration hidden',function()
    local oldShow,oldClock=M.Audio.showProcedures,SM_UI_MS
    local ok,err=pcall(function()
        M.Audio.showProcedures=function() return false end
        local p,starter,c=fixture();local count=c:getItems():size()
        local first=action(p,starter,'culture')
        assert(first.automatic and not first.game)
        SM_UI_MS=SM_UI_MS+math.ceil(first.autoDuration*1000*.4);first:update()
        assert(#first.work.units==1 and c:getItems():size()==count-4)
        local vessel=first.target;first:stop()
        local second=action(p,vessel,'culture')
        assert(second.autoPlan.total==2 and second.autoDuration<first.autoDuration)
        SM_UI_MS=SM_UI_MS+math.ceil(second.autoDuration*1000)+100;second:update()
        assert(second.committed and vessel:getModData().SM_Batch.phase=='growing' and c:getItems():size()==count-4)
    end)
    M.Audio.showProcedures=oldShow;SM_UI_MS=oldClock
    assert(ok,tostring(err))
end)
test('production uses ordinary accessible crafting surfaces and learned knowledge, without a station',function()
    local p,s,c,surface=fixture()
    surface(false); assert(not M.Clinic.check(p,s,'culture')); surface(true)
    M.state(p).clinicKnowledge=nil; assert(not M.Clinic.check(p,s,'culture'))
    p:learnRecipe('SM_PrepareCulture'); assert(M.Clinic.check(p,s,'culture'))
    M.state(p).clinicKnowledge=true; assert(M.Clinic.check(p,s,'culture'))
end)
test('Quick production commits once after B42 perform-before-complete ordering',function()
    local p,starter,c=fixture();local vessel=c:AddItem('SurvivorMedicine.ProductionBatch')
    local batch=M.Lab.newBatch(M.now(),.8);vessel:getModData().SM_Batch=batch;M.Lab.advance(batch,M.now()+1440)
    local a=action(p,vessel,'process')
    local log=ISLogSystem;ISLogSystem={logAction=function() end}
    local ok,err=pcall(function()
        a:perform()
        assert(a.finished and not a.job.finished and not a.committed and batch.phase=='grown')
        assert(a:complete() and a.committed and a.job.finished and batch.phase=='untested')
        local after=c:getItems():size()
        assert(a:complete() and c:getItems():size()==after)
    end)
    ISLogSystem=log;assert(ok,err)
end)
test('cancelled production cannot commit through a late completion and paid work remains resumable',function()
    local p,starter,c=fixture();local count=c:getItems():size()
    local cancelled=action(p,starter,'culture');cancelled:stop()
    assert(not cancelled:complete() and c:getItems():size()==count and c:contains(starter))
    local partial=action(p,starter,'culture');assert(milestone(partial,.9))
    local vessel=partial.target;local after=c:getItems():size();partial:stop()
    assert(not partial:complete() and #vessel:getModData().SM_Batch.work.culture.units==1)
    local resumed=action(p,vessel,'culture')
    local log=ISLogSystem;ISLogSystem={logAction=function() end}
    local ok,err=pcall(function()
        assert(finish(resumed) and c:getItems():size()==after)
        assert(vessel:getModData().SM_Batch.phase=='growing')
    end)
    ISLogSystem=log;assert(ok,err)
end)
test('interrupted culture preparation retains its portable batch and pays only once when resumed',function()
    local p,s,c=fixture(); local count=c:getItems():size()
    local a=action(p,s,'culture'); assert(a.maxTime==-1 and milestone(a,.9))
    local batchItem=a.target; local after=c:getItems():size(); assert(after==count-4)
    assert(batchItem~=s and c:contains(s) and batchItem.id=='SurvivorMedicine.ProductionBatch')
    a:stop(); assert(#batchItem:getModData().SM_Batch.work.culture.units==1)
    local b=action(p,batchItem,'culture'); assert(finish(b))
    assert(c:getItems():size()==after and batchItem:getModData().SM_Batch.phase=='growing')
    assert(b:complete() and c:getItems():size()==after)
end)
test('a verified batch can save one starter for two pills and then package its remaining yield',function()
    local p,s,c=fixture();local a=action(p,s,'culture');assert(finish(a))
    local vessel=a.target;local b=vessel:getModData().SM_Batch
    assert(not M.Clinic.check(p,vessel,'backup'));M.Lab.advance(b,M.now()+1440)
    assert(not M.Clinic.check(p,vessel,'backup'))
    assert(action(p,vessel,'process'):complete())
    local assay=action(p,vessel,'test');assert(milestone(assay,1));local after=c:getItems():size()
    assert(milestone(assay,1) and milestone(assay,1) and c:getItems():size()==after)
    local expected=b.yield;assert(b.usable)
    assert(action(p,vessel,'backup'):complete())
    assert(b.backupReserved and b.yield==expected-2 and not M.Clinic.check(p,vessel,'backup'))
    local pack=action(p,vessel,'package');assert(pack:complete() and pack:complete())
    local bottles,starters=0,0
    for _,item in ipairs(M.T.inventory(c)) do
        if item.id=='Base.Antibiotics' then bottles=bottles+1;assert(item.uses==expected-2) end
        if item.id=='SurvivorMedicine.Culture' then starters=starters+1 end
    end
    assert(bottles==1 and starters==2 and not c:contains(vessel))
end)

test('five-use assay kits charge each batch once and cannot test after exhaustion',function()
    local p,starter,c=fixture();local kit
    for _,item in ipairs(M.T.inventory(c)) do if item.id=='SurvivorMedicine.AssayKit' then kit=item end end
    for i=1,5 do
        local vessel=c:AddItem('SurvivorMedicine.ProductionBatch')
        local batch=M.Lab.newBatch(M.now(),.9);batch.phase='untested';vessel:getModData().SM_Batch=batch
        if i==1 then
            local first=action(p,vessel,'test');assert(milestone(first,.9))
            assert(kit:getCurrentUses()==4);first:stop()
            assert(finish(action(p,vessel,'test')) and kit:getCurrentUses()==4)
        else
            assert(finish(action(p,vessel,'test')) and kit:getCurrentUses()==5-i)
        end
        assert(batch.phase=='tested')
    end
    assert(not c:contains(kit))
    local vessel=c:AddItem('SurvivorMedicine.ProductionBatch');local batch=M.Lab.newBatch(M.now(),.9)
    batch.phase='untested';vessel:getModData().SM_Batch=batch
    assert(not M.Clinic.check(p,vessel,'test'))
    local empty=c:AddItem('SurvivorMedicine.AssayKit');empty.uses=0
    assert(not M.Clinic.check(p,vessel,'test'))
    empty.uses=1;local ok,_,plan=M.Clinic.check(p,vessel,'test');assert(ok)
    empty.uses=0;assert(not M.T.consume(plan) and batch.phase=='untested')
end)

test('losing surface access stops unfinished work without erasing its checkpoint',function()
    local p,s,c,surface=fixture(); local a=action(p,s,'culture'); assert(milestone(a,1)); surface(false)
    assert(not a:isValid() and not milestone(a,1) and #a.work.units==1)
end)
test('an unsuitable sample remains unsuitable through preparation, processing and a perfect assay',function()
    local p,s,c=fixture();local sample=c:AddItem('SurvivorMedicine.Sample')
    sample:getModData().SM_Sample.suitable=false
    local a=action(p,sample,'culture')
    assert(milestone(a,1) and milestone(a,1) and milestone(a,1))
    local vessel=a.target;assert(vessel.id=='SurvivorMedicine.ProductionBatch' and not c:contains(sample))
    local b=vessel:getModData().SM_Batch;assert(b.sample.suitable==false)
    M.Lab.advance(b,M.now()+1440);assert(action(p,vessel,'process'):complete())
    assert(finish(action(p,vessel,'test')))
    assert(not b.usable and not M.Clinic.check(p,vessel,'backup') and not M.Clinic.check(p,vessel,'package'))
end)

test('a suitable wild sample produces pills in one growth cycle and can supply a reusable starter',function()
    local p,s,c=fixture();local sample=c:AddItem('SurvivorMedicine.Sample')
    sample:getModData().SM_Sample.suitable=true
    local a=action(p,sample,'culture');assert(finish(a))
    local vessel=a.target;local b=vessel:getModData().SM_Batch
    assert(not c:contains(sample) and b.phase=='growing' and b.sample.suitable)
    M.Lab.advance(b,M.now()+1440)
    assert(action(p,vessel,'process'):complete() and finish(action(p,vessel,'test')))
    assert(b.usable and M.Clinic.check(p,vessel,'backup') and M.Clinic.check(p,vessel,'package'))
    assert(action(p,vessel,'backup'):complete())
    local remaining=b.yield;assert(remaining>=2)
    assert(action(p,vessel,'package'):complete())
    local bottles,starters=0,0
    for _,item in ipairs(M.T.inventory(c)) do
        if item.id=='Base.Antibiotics' then bottles=bottles+1;assert(item.uses==remaining) end
        if item.id=='SurvivorMedicine.Culture' then starters=starters+1 end
    end
    assert(bottles==1 and starters==2)
end)

test('manual study teaches native surface recipes as well as context procedures',function()
    local p,s,c=fixture(); M.state(p).clinicKnowledge=nil
    assert(action(p,c:AddItem('SurvivorMedicine.ClinicManual'),'study'):complete())
    for _,name in ipairs(M.Lab.recipeNames) do assert(p:getKnownRecipes():contains(name)) end
end)
test('antiseptic is drawn from the B42 fluid bottle without deleting the bottle',function()
    local p,s,c=fixture(); local bottle
    for _,item in ipairs(M.T.inventory(c)) do if item.id=='Base.Disinfectant' then bottle=item end end
    assert(finish(action(p,s,'culture')))
    assert(c:contains(bottle) and math.abs(bottle:getFluidContainer():getAmount()-.45)<1e-9)
end)
test('native and context production use matching duration and skill modifiers',function()
    local p,s=fixture(); p.isTimedActionInstant=function() return false end
    local native={character=p,craftRecipe={getName=function() return 'SM_PrepareCulture' end,getTime=function() return 1.4 end}}
    assert(ISHandcraftAction.getDuration(native)==M.Clinic.duration(p,'culture'))
    native.craftRecipe.getName=function() return 'VanillaRecipe' end
    assert(ISHandcraftAction.getDuration(native)==7)
end)
test('shared native crafting timing keeps server skill modifiers and native instant behavior',function()
    local p=fixture();p.isTimedActionInstant=function() return false end;p.getPerkLevel=function() return 8 end
    local native={character=p,craftRecipe={getName=function() return 'SM_PrepareCulture' end,getTime=function() return 90 end}}
    local server=isServer;isServer=function() return true end
    local ok,err=pcall(function()
        assert(ISHandcraftAction.getDuration(native)==M.Clinic.duration(p,'culture'))
        p.isTimedActionInstant=function() return true end
        assert(ISHandcraftAction.getDuration(native)==1)
    end)
    isServer=server;assert(ok,tostring(err))
end)

test('rejected culture transitions propagate failure without refresh or result messages',function()
    local p,starter,c=fixture();local target=c:AddItem('SurvivorMedicine.ProductionBatch')
    local batch=M.Lab.newBatch(M.now(),.8);target:getModData().SM_Batch=batch
    local refresh,tell=M.Lab.refresh,M.tell;local displays,messages=0,0
    M.Lab.refresh=function() displays=displays+1 end;M.tell=function() messages=messages+1 end
    local data={getAllInputItems=function() return {size=function() return 1 end,get=function() return target end} end}
    local ok,err=pcall(function()
        assert(M.Lab.apply(p,target,'process',.8)==false and M.Lab.apply(p,target,'test',.8)==false)
        assert(M.craftProcess(data,p)==false and M.craftTest(data,p)==false)
        assert(batch.phase=='growing' and displays==0 and messages==0)
        M.Lab.advance(batch,M.now()+1440)
        assert(M.Lab.apply(p,target,'process',.8) and batch.phase=='untested' and displays==1)
        assert(M.Lab.apply(p,target,'process',.8)==false and displays==1)
        assert(M.Lab.apply(p,target,'test',.8) and batch.phase=='tested' and displays==2 and messages==1)
        assert(M.Lab.apply(p,target,'test',.8)==false and displays==2 and messages==1)
    end)
    M.Lab.refresh=refresh;M.tell=tell;assert(ok,tostring(err))
end)

test('freshly loaded portable cultures do not receive offline catch-up time',function()
    local p,s,c=fixture(); local vessel=c:AddItem('SurvivorMedicine.ProductionBatch')
    vessel:getModData().SM_Batch=M.Lab.newBatch(M.now()-2000,.8)
    local prior=M.now; local clock=prior()+2; M.now=function() return clock end
    M.Clinic.tick(p); assert(vessel:getModData().SM_Batch.progress==0)
    clock=clock+60; M.Clinic.tick(p); assert(vessel:getModData().SM_Batch.progress==60)
    M.now=prior
end)
test('native recipe tests reject partial prepaid work and allow nil menu probes',function()
    assert(M.canPrepareCulture(nil) and M.canProcess(nil) and M.canPackage(nil) and M.canBackup(nil))
    local p,s,c=fixture();local sample=c:AddItem('SurvivorMedicine.Sample')
    assert(M.canPrepareCulture(sample));local a=action(p,sample,'culture');assert(milestone(a,1))
    assert(not c:contains(sample))
    a.batch.phase='grown';assert(not M.canProcess(a.target));a:stop()
end)

test('native preparation accepts either source and preserves the same suitability and starter reuse rules',function()
    for _,raw in ipairs({true,false}) do
        local p,s,c=fixture();local source=raw and c:AddItem('SurvivorMedicine.Sample') or s
        if raw then source:getModData().SM_Sample.suitable=false end
        local out=c:AddItem('SurvivorMedicine.ProductionBatch')
        local data={getAllInputItems=function() return {size=function() return 1 end,get=function() return source end} end,
            getAllCreatedItems=function() return {get=function() return out end} end}
        assert(M.canPrepareCulture(source));M.craftPrepareCulture(data,p)
        local b=out:getModData().SM_Batch;assert(b.phase=='growing')
        if raw then assert(not c:contains(source) and b.sample.suitable==false)
        else assert(c:contains(source) and not b.sample) end
    end
end)

test('randomized colony layouts stay inside the agar and differ per seed',function()
    local previous
    for seed=1,80 do
        local layout=M.P.newColonyLayout(seed*11713)
        if previous then assert(layout.center.x~=previous.center.x or layout.center.y~=previous.center.y) end
        previous=layout
        assert(#layout.bad==10)
        for _,v in ipairs(layout.bad) do
            local r=math.sqrt((v.x-.29)^2+((v.y-.5)/1.7)^2)
            assert(r+v.rx<.20,'contaminant outside agar')
        end
    end
end)

test('unpaid reopening preserves the layout and a paid vessel keeps it when the starter is reused',function()
    local p,s=fixture();local a=action(p,s,'culture')
    local layout=a.work.colonyLayout
    local x,y,badX=layout.center.x,layout.center.y,layout.bad[1].x
    a:stop()
    local reopened=action(p,s,'culture')
    assert(reopened.work.colonyLayout.center.x==x and reopened.work.colonyLayout.center.y==y
        and reopened.work.colonyLayout.bad[1].x==badX)
    assert(milestone(reopened,1))
    local vessel=reopened.target
    assert(not s:getModData().SM_CultureLayout and vessel:getModData().SM_Batch.colonyLayout.center.x==x)
    reopened:stop()
    local resumed=action(p,vessel,'culture')
    assert(resumed.work.colonyLayout.center.x==x and resumed.game.logic.unit==2)
    resumed:stop()
    assert(M.Lab.sourceLayout(s)~=layout,'starter reused its previous batch layout')
end)

local previousXP=addXp; addXp=function() end
test('drainage and irrigation control the cavity without silently removing dead tissue',function()
    local p,w=SM_UI_PLAYER('deep'); local state=M.state(p)
    w.abscess=.7; w.deadTissue=.5; w.stages.repair=true; w.stages.close=true
    M.T.apply(p,state,w,'drain',.8,{clean=1,sterile=true})
    assert(w.abscess==0 and w.deadTissue==.5 and w.cavityOpen and w.dressing.kind=='packing')
    assert(not M.T.eligible(state,w,'close'))
    assert(not M.T.eligible(state,w,'clean'))
    M.T.apply(p,state,w,'remove',1,{clean=1})
    assert(M.T.eligible(state,w,'clean'))
    M.T.apply(p,state,w,'clean',.8,{clean=1,sterile=true}); assert(w.cavityClean and M.T.eligible(state,w,'close'))
    M.T.apply(p,state,w,'debride',.8,{clean=.2,sterile=false}); assert(w.deadTissue==0 and #M.infectionSources(w)==0)
end)
addXp=previousXP
function SM_CLINIC_SNAPSHOT(kind,font,progress)
    SM_UI_FONT=font;SM_UI_SCREEN_W=1280;SM_UI_SCREEN_H=font==16 and 720 or 800
    local p,s,c=fixture();local target=s
    if kind=='test' then
        target=c:AddItem('SurvivorMedicine.ProductionBatch');local batch=M.Lab.newBatch(M.now(),.8)
        batch.phase='untested';target:getModData().SM_Batch=batch
    end
    local a=action(p,target,kind);a.game:setX(0);a.game:setY(0)
    if progress then
        for i=1,a.work.total-1 do assert(milestone(a)) end
        a.game.logic:reset()
    end
    SM_UI_COMMANDS={};a.game:prerender();a.game.field:prerender();a.game.stats:prerender()
    return {commands=SM_UI_COMMANDS,width=a.game.width,height=a.game.height}
end

test('dressing washing uses the same pure-water rule as wound washing',function()
 local p,starter,c=fixture();local tool=c:AddItem('Base.Bandage');c:AddItem('Base.Soap2')
 local water=c:AddItem('Base.WaterBottle');local f={amount=1,purity=.5}
 function f:contains(kind) return kind==Fluid.Water end
 function f:getAmount() return self.amount end
 function f:getPrimaryFluidAmount() return self.amount*self.purity end
 function water:getFluidContainer() return f end
 assert(not M.Clinic.check(p,tool,'wash'))
 f.purity=1;assert(M.Clinic.check(p,tool,'wash'))
 f.amount=.2;assert(not M.Clinic.check(p,tool,'wash'))
end)

test('clinic menu shares one inventory and surface snapshot but execution stays live',function()
 local p,starter,c,surface=fixture();local inventoryCalls,surfaceCalls=0,0
 local items,near=M.Clinic.items,M.Clinic.surface
 M.Clinic.items=function(player) inventoryCalls=inventoryCalls+1;return items(player) end
 M.Clinic.surface=function(player) surfaceCalls=surfaceCalls+1;return near(player) end
 local ok,err=pcall(function()
  M.Clinic.menu({addOption=function() return {} end},p,starter)
  assert(inventoryCalls==1 and surfaceCalls==1)
 end)
 M.Clinic.items=items;M.Clinic.surface=near;assert(ok,tostring(err))
 surface(false);assert(not M.Clinic.check(p,starter,'culture'))
 surface(true)
 local all=c:getItems();local sugar
 for i=0,all:size()-1 do if all:get(i):getFullType()=='Base.Sugar' then sugar=all:get(i);break end end
 assert(sugar);c:Remove(sugar);assert(not M.Clinic.check(p,starter,'culture'))
end)

test('culture isolation and batch assay use panel-relative drawing at a moved window position',function()
    for _,kind in ipairs({'culture','test'}) do
        local p,s,c=fixture();local target=s
        if kind=='test' then
            target=c:AddItem('SurvivorMedicine.ProductionBatch');local batch=M.Lab.newBatch(M.now(),.8)
            batch.phase='untested';target:getModData().SM_Batch=batch
        end
        local a=action(p,target,kind);local g=a.game;local f=g.field;local count=0
        g:setX(173);g:setY(117)
        local line=f.drawLine
        f.drawLine2=function() error('raw screen lines in '..kind) end
        f.drawLine=function(self,...) count=count+1;return line(self,...) end
        local steps=#a.work.units;f:prerender()
        -- The assay draws rectangles and textures only; colony isolation strokes.
        assert((count>0 or kind=='test') and #a.work.units==steps,kind)
        a:stop()
    end
end)
return results
