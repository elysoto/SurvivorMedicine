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
local function action(p,target,key,careful)
    local a=M.Clinic.Action:new(p,target,key,careful)
    a.action={setActionAnim=function() end,setOverrideHandModelsObject=function() end,setAnimVariable=function() end,
        setJobDelta=function() end,forceStop=function() a:stop() end,forceComplete=function() a:complete() end}
    a:start(); return a
end
test('production uses ordinary accessible crafting surfaces and learned knowledge, without a station',function()
    local p,s,c,surface=fixture()
    surface(false); assert(not M.Clinic.check(p,s,'culture')); surface(true)
    M.state(p).clinicKnowledge=nil; assert(not M.Clinic.check(p,s,'culture'))
    p:learnRecipe('SM_PrepareCulture'); assert(M.Clinic.check(p,s,'culture'))
    M.state(p).clinicKnowledge=true; assert(M.Clinic.check(p,s,'culture'))
end)
test('Quick production commits once after B42 perform-before-complete ordering',function()
    local p,starter,c=fixture();local count=c:getItems():size()
    local a=action(p,starter,'culture',false)
    local log=ISLogSystem;ISLogSystem={logAction=function() end}
    local ok,err=pcall(function()
        a:perform()
        assert(a.finished and not a.job.finished and not a.committed and c:getItems():size()==count)
        assert(a:complete() and a.committed and a.job.finished)
        local after=c:getItems():size()
        assert(after==count-4 and a.target:getModData().SM_Batch.phase=='growing')
        assert(a:complete() and c:getItems():size()==after)
    end)
    ISLogSystem=log;assert(ok,err)
end)
test('cancelled production cannot commit through a late completion and paid Careful work remains resumable',function()
    local p,starter,c=fixture();local count=c:getItems():size()
    local quick=action(p,starter,'culture',false);quick:stop()
    assert(not quick:complete() and c:getItems():size()==count and c:contains(starter))
    local careful=action(p,starter,'culture',true);assert(careful:checkpoint(.9))
    local vessel=careful.target;local after=c:getItems():size();careful:stop()
    assert(not careful:complete() and #vessel:getModData().SM_Batch.work.culture.units==1)
    local resumed=action(p,vessel,'culture',false)
    local log=ISLogSystem;ISLogSystem={logAction=function() end}
    local ok,err=pcall(function()
        resumed:perform();assert(resumed:complete() and c:getItems():size()==after)
        assert(vessel:getModData().SM_Batch.phase=='growing')
    end)
    ISLogSystem=log;assert(ok,err)
end)
test('interrupted Careful preparation retains its portable batch and pays only once; Quick resumes it',function()
    local p,s,c=fixture(); local count=c:getItems():size()
    local a=action(p,s,'culture',true); assert(a.maxTime==-1 and a:checkpoint(.9))
    local batchItem=a.target; local after=c:getItems():size(); assert(after==count-4)
    assert(batchItem~=s and c:contains(s) and batchItem.id=='SurvivorMedicine.ProductionBatch')
    a:stop(); assert(#batchItem:getModData().SM_Batch.work.culture.units==1)
    local b=action(p,batchItem,'culture',false); assert(b:complete())
    assert(c:getItems():size()==after and batchItem:getModData().SM_Batch.phase=='growing')
    assert(b:complete() and c:getItems():size()==after)
end)
test('a verified batch can save one starter for two pills and then package its remaining yield',function()
    local p,s,c=fixture();local a=action(p,s,'culture',false);assert(a:complete())
    local vessel=a.target;local b=vessel:getModData().SM_Batch
    assert(not M.Clinic.check(p,vessel,'backup'));M.Lab.advance(b,M.now()+1440)
    assert(not M.Clinic.check(p,vessel,'backup'))
    assert(action(p,vessel,'process',false):complete())
    local assay=action(p,vessel,'test',true);assert(assay:checkpoint(1));local after=c:getItems():size()
    assert(assay:checkpoint(1) and assay:checkpoint(1) and c:getItems():size()==after)
    local expected=b.yield;assert(b.usable)
    assert(action(p,vessel,'backup',false):complete())
    assert(b.backupReserved and b.yield==expected-2 and not M.Clinic.check(p,vessel,'backup'))
    local pack=action(p,vessel,'package',false);assert(pack:complete() and pack:complete())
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
            local first=action(p,vessel,'test',true);assert(first:checkpoint(.9))
            assert(kit:getCurrentUses()==4);first:stop()
            assert(action(p,vessel,'test',false):complete() and kit:getCurrentUses()==4)
        else
            assert(action(p,vessel,'test',false):complete() and kit:getCurrentUses()==5-i)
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
    local p,s,c,surface=fixture(); local a=action(p,s,'culture',true); assert(a:checkpoint(1)); surface(false)
    assert(not a:isValid() and not a:checkpoint(1) and #a.work.units==1)
end)
test('an unsuitable sample remains unsuitable through preparation, processing and a perfect assay',function()
    local p,s,c=fixture();local sample=c:AddItem('SurvivorMedicine.Sample')
    sample:getModData().SM_Sample.suitable=false
    local a=action(p,sample,'culture',true)
    assert(a:checkpoint(1) and a:checkpoint(1) and a:checkpoint(1))
    local vessel=a.target;assert(vessel.id=='SurvivorMedicine.ProductionBatch' and not c:contains(sample))
    local b=vessel:getModData().SM_Batch;assert(b.sample.suitable==false)
    M.Lab.advance(b,M.now()+1440);assert(action(p,vessel,'process',false):complete())
    assert(action(p,vessel,'test',false):complete())
    assert(not b.usable and not M.Clinic.check(p,vessel,'backup') and not M.Clinic.check(p,vessel,'package'))
end)

test('a suitable wild sample produces pills in one growth cycle and can supply a reusable starter',function()
    local p,s,c=fixture();local sample=c:AddItem('SurvivorMedicine.Sample')
    sample:getModData().SM_Sample.suitable=true
    local a=action(p,sample,'culture',false);assert(a:complete())
    local vessel=a.target;local b=vessel:getModData().SM_Batch
    assert(not c:contains(sample) and b.phase=='growing' and b.sample.suitable)
    M.Lab.advance(b,M.now()+1440)
    assert(action(p,vessel,'process',false):complete() and action(p,vessel,'test',false):complete())
    assert(b.usable and M.Clinic.check(p,vessel,'backup') and M.Clinic.check(p,vessel,'package'))
    assert(action(p,vessel,'backup',false):complete())
    local remaining=b.yield;assert(remaining>=2)
    assert(action(p,vessel,'package',false):complete())
    local bottles,starters=0,0
    for _,item in ipairs(M.T.inventory(c)) do
        if item.id=='Base.Antibiotics' then bottles=bottles+1;assert(item.uses==remaining) end
        if item.id=='SurvivorMedicine.Culture' then starters=starters+1 end
    end
    assert(bottles==1 and starters==2)
end)

test('manual study teaches native surface recipes as well as context procedures',function()
    local p,s,c=fixture(); M.state(p).clinicKnowledge=nil
    assert(action(p,c:AddItem('SurvivorMedicine.ClinicManual'),'study',false):complete())
    for _,name in ipairs(M.Lab.recipeNames) do assert(p:getKnownRecipes():contains(name)) end
end)
test('antiseptic is drawn from the B42 fluid bottle without deleting the bottle',function()
    local p,s,c=fixture(); local bottle
    for _,item in ipairs(M.T.inventory(c)) do if item.id=='Base.Disinfectant' then bottle=item end end
    assert(action(p,s,'culture',false):complete())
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
    assert(M.canPrepareCulture(sample));local a=action(p,sample,'culture',true);assert(a:checkpoint(1))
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

test('colony isolation reacts to operator condition and skill without changing the assay',function()
    local p,s=fixture()
    p.getPerkLevel=function() return 0 end
    p.getStats=function() return {get=function() return 1 end} end
    local hard=action(p,s,'culture',true)
    local hardLane,hardWobble=hard.game.logic.lane,hard.traits.wobble
    assert(#hard.game.logic.objects>=8)
    hard:stop()
    p.getPerkLevel=function() return 10 end
    p.getStats=function() return {get=function() return 0 end} end
    local easy=action(p,s,'culture',true)
    assert(easy.game.logic.lane>hardLane and easy.traits.wobble<hardWobble)
    easy:stop()
end)

test('a carried colony cannot cross contaminant growth or reroll its position on reset',function()
    local p,s=fixture();local a=action(p,s,'culture',true);local l=a.game.logic
    a.work.units={1};l:reset();l.traits.wobble=0
    local source=l.objects[10];local x,y=source.x,source.y
    local center=a.work.colonyLayout.center
    l.lane=.5;l:press(center.x,center.y)
    for i=1,16 do l:move(center.x+(x-center.x)*i/16,center.y+(y-center.y)*i/16) end
    assert(not l.held and #a.work.units==1 and (a.work.faults[2] or 0)>0)
    assert(l.feedback==getText('UI_SM_ColonyContact'))
    l:reset();assert(l.objects[10].x==x and l.objects[10].y==y)
    a:stop()
end)

test('randomized colony layouts keep every cut and transfer completable',function()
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
        local w={kind='isolate',colonyLayout=layout,total=3,seed=seed,units={},paid={},faults={}}
        local faults=0
        local l=M.P.Logic.new(w,{skill=0,preparation=.2,tolerance=.035,wobble=0},
            function(q) w.units[#w.units+1]={quality=q};return true end,function() faults=faults+1 end)
        local start=M.P.colonyCut(w,0);l:press(start.x,start.y)
        local direction=seed%2==0 and 1 or -1
        for i=1,64 do local q=M.P.colonyCut(w,direction*i/64);l:move(q.x,q.y) end
        for unit=2,3 do
            local path=M.P.colonyRoute(w,unit);l:press(path[1].x,path[1].y)
            SM_CHALLENGE.route(l)
        end
        assert(l.done and #w.units==3 and faults==0,'blocked randomized layout '..seed)
    end
end)

test('unpaid reopening preserves the layout and a paid vessel keeps it when the starter is reused',function()
    local p,s=fixture();local a=action(p,s,'culture',true)
    local layout=a.work.colonyLayout
    local x,y,badX=layout.center.x,layout.center.y,layout.bad[1].x
    a:stop()
    local reopened=action(p,s,'culture',true)
    assert(reopened.work.colonyLayout.center.x==x and reopened.work.colonyLayout.center.y==y
        and reopened.work.colonyLayout.bad[1].x==badX)
    assert(reopened:checkpoint(1))
    local vessel=reopened.target
    assert(not s:getModData().SM_CultureLayout and vessel:getModData().SM_Batch.colonyLayout.center.x==x)
    reopened:stop()
    local resumed=action(p,vessel,'culture',true)
    assert(resumed.work.colonyLayout.center.x==x and resumed.game.logic.unit==2)
    resumed:stop()
    assert(M.Lab.sourceLayout(s)~=layout,'starter reused its previous batch layout')
end)

test('colony preparation traces one complete cut before lifting and transferring the same plug',function()
    local p,s,c=fixture();local a=action(p,s,'culture',true);local l=a.game.logic
    l.traits.wobble=0
    local start=M.P.colonyCut(a.work,0)
    l:press(start.x,start.y);l:release(start.x,start.y);assert(#a.work.units==0)
    l:press(start.x,start.y);local shortcut=M.P.colonyCut(a.work,.75);l:move(shortcut.x,shortcut.y)
    assert(not l.held and #a.work.units==0,'cut shortcut accepted')
    l:press(start.x,start.y)
    for i=1,32 do local q=M.P.colonyCut(a.work,i/64);l:move(q.x,q.y) end
    local halfway=M.P.colonyCut(a.work,.5);l:release(halfway.x,halfway.y)
    local sweep=l.cutSweep;l:press(start.x,start.y);assert(not l.held and l.cutSweep==sweep,'distant regrip accepted: '..tostring(l.cutSweep)..' / '..tostring(sweep))
    l:press(halfway.x,halfway.y)
    assert(l.held,'halfway regrip failed: '..tostring(l.cutTip and l.cutTip.x)..','..tostring(l.cutTip and l.cutTip.y)..' / '..halfway.x..','..halfway.y..' / '..l.phase..' / '..tostring(l.feedback))
    for i=33,64 do
        local q=M.P.colonyCut(a.work,i/64);l:move(q.x,q.y)
        assert(l.held or l.unit==2,'cut released at '..i..' / '..tostring(l.feedback)..' / '..tostring(l.cutAngle))
    end
    assert(#a.work.units==1 and a.work.kind=='isolate' and l.unit==2,'cut incomplete: '..#a.work.units..' / '..l.unit..' / '..tostring(l.cutSweep))
    local count=c:getItems():size()
    for unit=2,3 do
        local path=M.P.colonyRoute(a.work,unit);l:press(path[1].x,path[1].y)
        SM_CHALLENGE.route(l)
    end
    assert(a.committed and #a.work.units==3 and c:getItems():size()==count,'transfer incomplete: '..#a.work.units..' / '..l.unit..' / '..c:getItems():size()..' / '..count)
    a:stop()
end)

test('the colony perimeter can be cut in either direction without changing checkpoint costs',function()
    local p,s,c=fixture();local a=action(p,s,'culture',true);local l=a.game.logic;l.traits.wobble=0
    local start=M.P.colonyCut(a.work,0);l:press(start.x,start.y)
    for i=1,64 do local q=M.P.colonyCut(a.work,-i/64);l:move(q.x,q.y) end
    assert(#a.work.units==1 and l.unit==2 and a.batch.paid.culture)
    a:stop()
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
    local a=action(p,target,kind,true);a.game:setX(0);a.game:setY(0)
    if progress then
        for i=1,a.work.total-1 do assert(a:checkpoint(.8)) end
        a.game.logic:reset()
        if kind=='test' then a.game.logic.tension=.6 end
    end
    SM_UI_COMMANDS={};a.game:prerender();a.game.field:prerender();a.game.info:prerender()
    return {commands=SM_UI_COMMANDS,width=a.game.width,height=a.game.height}
end

test('batch assay uses automatic timing and accepts each stopped reference without dragging',function()
    local p,s,c=fixture();local item=c:AddItem('SurvivorMedicine.ProductionBatch')
    local batch=M.Lab.newBatch(M.now(),.8);batch.phase='untested';item:getModData().SM_Batch=batch
    local a=action(p,item,'test',true);local l=a.game.logic
    for i=1,3 do
        assert(l.phase=='tension')
        l.traits.wobble=0
        SM_CHALLENGE.tension(l)
        assert(#a.work.units==i)
    end
    assert(a.committed)
    a:stop()
end)

function SM_CLINIC_LAB_ANIMATION(kind)
    SM_UI_FONT=22;SM_UI_SCREEN_W=1280;SM_UI_SCREEN_H=800;SM_UI_SPEED=1
    local p,starter,c=fixture();local target=starter
    if kind=='test' then
        target=c:AddItem('SurvivorMedicine.ProductionBatch');local batch=M.Lab.newBatch(M.now(),.8)
        batch.phase='untested';target:getModData().SM_Batch=batch
    end
    local a=action(p,target,kind,true);local g=a.game;g:setX(0);g:setY(0)
    local l=g.logic;l.traits.wobble=0;local frames={}
    local function snap(n)
        for i=1,n or 1 do
            l:update(.05)
            SM_UI_COMMANDS={};g:prerender();g.field:prerender();g.info:prerender()
            frames[#frames+1]={width=g.width,height=g.height,commands=SM_UI_COMMANDS}
        end
    end
    local function input(pt,method) g.field:input(pt.x*g.field.width,pt.y*g.field.height,method) end
    snap(6)
    if kind=='test' then
        for unit=1,3 do
            assert(l.phase=='tension','assay timing')
            for i=1,150 do
                snap()
                local band=l.tensionGreen or l.tensionBand
                if l.tension>=band[1] and l.tension<=band[2] then
                    g:onKeyPress(Keyboard.KEY_SPACE);break
                end
            end
            assert(#a.work.units==unit,'assay stage '..unit)
        end
    else
        input(M.P.colonyCut(a.work,0),'press');snap(2)
        for i=1,100 do input(M.P.colonyCut(a.work,i/100),'move');snap();if #a.work.units>0 then break end end
        assert(#a.work.units==1,'colony cut')
        for unit=2,3 do
            input(l:route(0),'press');snap(2)
            for i=1,100 do input(l:route(i/100),'move');snap();if #a.work.units>=unit then break end end
            assert(#a.work.units==unit,'colony transfer '..unit)
        end
    end
    snap(6);assert(a.committed and #a.work.units==3)
    assert(a.batch.paid[kind]);a:stop();return frames
end
test('tool washing uses the same pure-water rule as wound washing',function()
 local p,starter,c=fixture();local tool=c:AddItem('Base.Scalpel');c:AddItem('Base.Soap2')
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

test('required culture minigames block automatic crafting and preserve kit uses until Careful work',function()
    local previous=SandboxVars;SandboxVars={SurvivorMedicine={RequireMinigames=true,Minigames=false}}
    local ok,err=pcall(function()
        local p,starter,c=fixture();local before=c:getItems():size()
        assert(not M.canPrepareCulture(nil) and not M.canTest(nil))
        assert(not M.Clinic.begin(p,starter,'culture',false):finish() and c:getItems():size()==before)
        local prep=M.Clinic.begin(p,starter,'culture',true)
        for i=1,prep.work.total do assert(prep:checkpoint(1)) end
        local vessel=prep.target;local batch=vessel:getModData().SM_Batch
        assert(prep.committed and batch.phase=='growing');M.Lab.advance(batch,M.now()+1440)
        assert(M.Clinic.begin(p,vessel,'process',false):finish() and batch.phase=='untested')
        local kit;for _,item in ipairs(M.T.inventory(c)) do if item.id=='SurvivorMedicine.AssayKit' then kit=item end end
        local uses=kit:getCurrentUses()
        assert(not M.Clinic.begin(p,vessel,'test',false):finish() and kit:getCurrentUses()==uses)
        assert(not M.Lab.apply(p,vessel,'test',1) and batch.phase=='untested')
        local assay=M.Clinic.begin(p,vessel,'test',true)
        for i=1,assay.work.total do assert(assay:checkpoint(1)) end
        assert(assay.committed and batch.phase=='tested' and kit:getCurrentUses()==uses-1)
    end)
    SandboxVars=previous;assert(ok,tostring(err))
end)
test('culture isolation and batch assay use panel-relative drawing at a moved window position',function()
    for _,kind in ipairs({'culture','test'}) do
        local p,s,c=fixture();local target=s
        if kind=='test' then
            target=c:AddItem('SurvivorMedicine.ProductionBatch');local batch=M.Lab.newBatch(M.now(),.8)
            batch.phase='untested';target:getModData().SM_Batch=batch
        end
        local a=action(p,target,kind,true);local g=a.game;local f=g.field;local count=0
        g:setX(173);g:setY(117)
        local line=f.drawLine
        f.drawLine2=function() error('raw screen lines in '..kind) end
        f.drawLine=function(self,...) count=count+1;return line(self,...) end
        local steps=#a.work.units;f:prerender()
        assert(count>0 and #a.work.units==steps,kind)
        a:stop()
    end
end)
return results
