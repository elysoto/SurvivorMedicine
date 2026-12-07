local M=SurvivorMedicine
local T,P=M.T,M.P
local results={}
local function test(name,fn)
    local ok,err=pcall(fn)
    results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local function state()
    return {blood=100,cells=100,injuries={},nextId=1,sepsis=0,lastDose=-100000,doses={},antibioticCourse=0,examined={}}
end
local function fixture(types)
    local list={}
    local container={}
    local items={size=function() return #list end,get=function(self,i) return list[i+1] end}
    function container:getContainingItem() return nil end
    function container:getItems() return items end
    function container:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
    function container:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i); return end end end
    function container:AddItem(id)
        local item={id=id,data={}}
        function item:getFullType() return self.id end
        function item:getType() return string.sub(self.id,6) end
        function item:getModData() return self.data end
        function item:getContainer() return container end
        function item:getFluidContainer() return nil end
        list[#list+1]=item;return item
    end
    for _,id in ipairs(types) do
        list[#list+1]={id=id,getModData=function(self) self.data=self.data or {}; return self.data end,getID=function(self) return tostring(self) end,getFullType=function(self) return self.id end,getType=function(self) return string.sub(self.id,6) end,
            getFluidContainer=function(self)
                if self:getFullType()~='Base.Disinfectant' then return nil end
                self.fluid=self.fluid or {amount=.5,contains=function() return true end,getAmount=function(f) return f.amount end,adjustAmount=function(f,a) f.amount=a end}
                return self.fluid
            end,getContainer=function() return container end,UseAndSync=function(self) container:Remove(self) end}
    end
    local part={setBandaged=function(self,flag) self.covered=flag end}
    local player={getDescriptor=function() return {getID=function() return 101 end} end,getInventory=function() return container end,getPerkLevel=function() return 0 end,
        getBodyDamage=function() return {getBodyParts=function() return {get=function() return part end} end} end}
    return player,container,part
end
local function packFixture(types)
    local player,root=fixture(types);local contents={};local inner={}
    function inner:getItems() return {size=function() return #contents end,get=function(self,i) return contents[i+1] end} end
    function inner:contains(item) for _,v in ipairs(contents) do if v==item then return true end end return false end
    local pack={getFullType=function() return 'SurvivorMedicine.MedicalPack' end,
        getInventory=function() return inner end,getContainer=function() return root end}
    function inner:getContainingItem() return pack end
    local rootItems=root:getItems();local originalGet,originalSize=rootItems.get,rootItems.size
    function rootItems:size() return originalSize()+1 end
    function rootItems:get(i) if i==originalSize() then return pack end;return originalGet(self,i) end
    local function put(item)
        root:Remove(item);contents[#contents+1]=item;item.getContainer=function() return inner end
    end
    return player,root,pack,contents,put
end

test('all automatic treatments take one quarter of their original baseline',function()
    local player=fixture({})
    for key,def in pairs(T.defs) do
        if key~='direct' and key~='ordinary' and key~='adhesive' then
            local expected=(def.fraction and 600*def.fraction or def.seconds)/4
            assert(math.abs(T.duration(player,key,nil,{})-expected)<.000001,key)
        end
    end
end)
test('ordinary and adhesive bandaging follow vanilla First Aid timing',function()
    local player=fixture({})
    for _,skill in ipairs({0,5,10}) do
        player.getPerkLevel=function() return skill end
        for _,key in ipairs({'ordinary','adhesive'}) do
            assert(math.abs(T.duration(player,key,nil,{})-(120-4*skill)/48)<.000001)
        end
    end
end)
test('requested quick procedures use matching durations at every First Aid skill',function()
    local player=fixture({})
    for _,skill in ipairs({0,5,10}) do
        player.getPerkLevel=function() return skill end
        local extraction=T.duration(player,'extract',nil,{})
        assert(math.abs(T.duration(player,'support',nil,{})-extraction)<.000001)
        assert(math.abs(T.duration(player,'cast',nil,{})-extraction)<.000001)
        assert(math.abs(T.duration(player,'close',nil,{})-extraction)<.000001)
        assert(math.abs(T.duration(player,'repair',nil,{})-extraction)<.000001)
        assert(math.abs(T.duration(player,'debride',nil,{})-extraction)<.000001)
        assert(math.abs(T.duration(player,'drain',nil,{})-T.duration(player,'reduce',nil,{}))<.000001)
    end
end)

test('complete carried medical pack supplies earn one 25-percent Quick bonus and are selected',function()
    local player,root,pack,contents,put=packFixture({'Base.Bandage','Base.Needle','Base.Thread'})
    local bandage,needle,thread=root:getItems():get(0),root:getItems():get(1),root:getItems():get(2)
    assert(T.duration(player,'ordinary')==2.5)
    put(bandage)
    assert(T.duration(player,'ordinary')==1.875)
    assert(T.plan(player,'ordinary')[1].item==bandage)
    put(needle)
    assert(T.duration(player,'close')==16.25)
    put(thread)
    assert(T.duration(player,'close')==12.1875)
    assert(T.packForPlan(player,T.plan(player,'close'))==pack)
    local loose={getFullType=function() return 'Base.Thread' end,getContainer=function() return root end}
    assert(T.duration(player,'close',nil,{{item=needle},{item=loose}})==16.25)
    player.getPerkLevel=function() return 10 end
    assert(math.abs(T.duration(player,'close')-12.1875/4)<.000001)
    assert(T.duration(player,'examine')==2/4)
    assert(T.duration(player,'direct')==3600/4)
    assert(T.duration(player,'remove')==1.25/4)
    assert(T.duration(player,'rework')==5/4)
end)

test('medical pack timing respects partial surgery and the exact selected native supplies',function()
    local player,root,pack,contents,put=packFixture({'Base.Bandage','Base.Bandage'})
    local packed,loose=root:getItems():get(0),root:getItems():get(1);put(packed)
    assert(T.duration(player,'ordinary',nil,{{item=packed}})==1.875)
    assert(T.duration(player,'ordinary',nil,{{item=loose}})==2.5)
    -- A two-dressing treatment cannot pool one packed and one loose dressing.
    assert(T.duration(player,'pressure')==3)
    put(loose);assert(T.duration(player,'pressure')==2.25)
    local original=pack.getFullType;pack.getFullType=function() return 'Base.Bag_Satchel' end
    assert(T.duration(player,'ordinary',nil,{{item=packed}})==2.5)
    pack.getFullType=original
end)

test('injury anatomy is shared across procedures and resumes',function()
    local s=state()
    for _,kind in ipairs({'cut','deep','gunshot','bite','avulsion','burn'}) do
        local w=M.add(s,kind,0,1,0)
        local first=P.work(w,'clean');local second=P.work(w,'repair')
        assert(first.profile==second.profile and first.seed==second.seed)
        assert(P.work(w,'clean')==first and P.shape(first)==P.shape(second))
    end
end)
test('suture holes flank the real margins and move inward with closure',function()
    for _,profile in ipairs({'linear','curved','ragged','puncture','bite'}) do
      for variant=0,2 do
        local w={profile=profile,seed=variant,total=6,units={}}
        for i=1,w.total do
            local entry,exit=P.suturePair(w,i,0);local site=P.sutureSite(w,i)
            assert(entry.y<site.left and exit.y>site.right)
            assert(math.abs((entry.y+exit.y)/2-site.x)<.00001)
        end
        local a,b=P.suturePair(w,1,0)
        w.units[1]={quality=1}
        local closedA,closedB=P.suturePair(w,1,0)
        assert(closedA.y>a.y and closedB.y<b.y and closedA.y<closedB.y)
      end
    end
end)
test('dressing failure balances pressure loss and saturation without breaking clots',function()
    local s=state();local w=M.add(s,'gunshot',0,1,0)
    w.clot=0;w.progress=0;w.dressing.kind='none'
    local bare=M.bleedRate(w,false)
    w.dressing.kind='pressure';local fresh=M.bleedRate(w,false)
    w.dressing.security=.9;local settled=M.bleedRate(w,false)
    assert(settled>fresh and settled<fresh*1.2,'minor settling defeated pressure')
    w.dressing.security=.5;local loose=M.bleedRate(w,false)
    w.dressing.security=1;w.dressing.saturation=.8
    assert(M.bleedRate(w,false)==fresh)
    w.dressing.saturation=1;local soaked=M.bleedRate(w,false)
    assert(fresh<loose and loose<soaked,'heavy saturation should outweigh partial loosening')
    w.dressing.security=0;local failed=M.bleedRate(w,false)
    assert(math.abs(soaked-failed)<.000001 and math.abs(failed-bare)<.000001,'a failed dressing should lose capacity without increasing raw bleeding')
    assert(M.bleedRate(w,true)<loose,'held pressure did not override dressing failure')
    w.dressing.clean=0;assert(M.bleedRate(w,false)==failed,'dirt directly increased blood loss')
    w.clot=1;assert(M.bleedRate(w,false)==0,'dressing failure erased an established clot')
    w.clot=0;w.dressing.security=1;s.tourniquets={[w.part]={applied=0,security=1}}
    assert(math.abs(M.bleedRate(w,false,s)-bare*.1)<.000001,'secure regional tourniquet must reduce bleeding by 90%')
    w.dressing.kind='none';w.kind='internal';local internal=M.bleedRate(w,false)
    w.dressing.kind='pressure';w.dressing.security=0
    assert(M.bleedRate(w,false)==internal,'external dressing altered internal bleeding')
end)

test('constant blood recovery: scratches are absorbed, deep wounds overwhelm it, thirst and infection lower it',function()
    local function bleed(kinds,env,minutes)
        local s=state()
        for _,kind in ipairs(kinds) do M.add(s,kind,2,1,M.now()) end
        for n=1,minutes do
            M.step(s,1,{now=M.now()+n,thirst=env and env.thirst,random=function() return .999 end})
        end
        return s
    end
    local scratches={};for i=1,10 do scratches[i]='scratch' end
    assert(bleed(scratches,nil,60).blood==100,'ten scratches must not cost blood')
    local one=bleed({'deep'},nil,60).blood
    assert(one>92 and one<94,'a fresh 0.4 deep wound should exceed refill while building clot capacity')
    assert(bleed({'deep','deep'},nil,60).blood<85,'two deep wounds overwhelm recovery')
    assert(bleed({'deep'},{thirst=.5},60).blood<one-5,'thirst must lower what the body can absorb')
    local s=state();s.cells=50;s.sepsis=1
    M.step(s,60,{now=M.now()+60,random=function() return .999 end})
    assert(s.cells==50,'sepsis must stop red-cell production')
    s=state();s.cells=50
    M.step(s,60,{now=M.now()+60,random=function() return .999 end})
    assert(s.cells>50)
end)

test('packing is reserved for deep wounds and final dressing is retired',function()
    local s=state()
    local scratch=M.add(s,'scratch',0,1,M.now())
    assert(scratch.bleed>0 and T.eligible(s,scratch,'ordinary'))
    assert(not T.eligible(s,scratch,'pressure') and not T.eligible(s,scratch,'packing') and not T.eligible(s,scratch,'dress'))
    assert(T.eligible(s,M.add(s,'cut',3,1,M.now()),'pressure'))
    local cut=M.add(s,'cut',1,1,M.now())
    assert(not T.eligible(s,cut,'packing') and not T.eligible(s,cut,'dress'))
    cut.stages.close={time=M.now(),quality=1}
    assert(not T.eligible(s,cut,'dress') and T.eligible(s,cut,'ordinary'))
    local deep=M.add(s,'deep',2,1,M.now())
    assert(deep.bleed>0 and T.eligible(s,deep,'packing') and not T.required(deep,'dress'))
    -- Old saves may retain a completed final-dressing marker. It must not
    -- prevent replacing or removing the existing dressing after retirement.
    deep.stages.dress={time=M.now(),quality=1}
    deep.dressing={kind='pressure',clean=1,saturation=0,security=1}
    assert(T.eligible(s,deep,'ordinary') and T.eligible(s,deep,'pressure') and T.eligible(s,deep,'remove'))
    assert(P.kind(deep,'dress')==nil and not T.eligible(s,deep,'dress'))
end)

test('bites are contaminated and can be dressed without mandatory closure',function()
    local s=state();local w=M.add(s,'bite',0,1,M.now())
    assert(w.contamination==.65 and w.infection==0)
    assert(not T.required(w,'close') and not T.required(w,'dress'))
    assert(not T.eligible(s,w,'close') and not T.eligible(s,w,'dress') and T.eligible(s,w,'ordinary'))
    w.contamination=0;s.examined[w.id]=M.now()
    assert(not T.eligible(s,w,'close'))
    w.part=8;w.retained=false
    assert(T.eligible(s,w,'close'))
    w.infection=.1;assert(not T.eligible(s,w,'close'));w.infection=0
    w.created=M.now()-361;assert(not T.eligible(s,w,'close'));w.created=M.now()
    w.abscess=.2;assert(not T.eligible(s,w,'close'));w.abscess=0
    w.severity=1.3;assert(not T.eligible(s,w,'close'))
end)
local savedXP=addXp; addXp=function() end
test('emergency stitches leave deep bleeding and plan reopening before repair',function()
    local player=fixture({'Base.SutureNeedle','Base.Scalpel','Base.SutureNeedleHolder'})
    local s=state();local w=M.add(s,'gunshot',6,1,0);s.examined[w.id]=0
    assert(T.eligible(s,w,'close'))
    assert(T.apply(player,s,w,'close',.8,{clean=1}))
    assert(w.emergencyClosed and w.stages.close and not w.stages.repair)
    w.clot=.8
    local expected=.14*1.5*M.option('Bleeding')
    assert(math.abs(M.bleedRate(w,false,s)-expected)<.000001)
    assert(M.bleedRate(w,true,s)==M.bleedRate(w,false,s))
    M.step(s,1,{now=1,strain=false,random=function() return 1 end})
    assert(math.abs(w.deepClot-.0005)<.00000001 and M.bleedRate(w,false,s)<expected)
    assert(T.eligible(s,w,'repair',true) and not T.eligible(s,w,'repair'))
    local steps=T.accessSteps(s,w,'repair');assert(#steps==1 and steps[1].key=='rework')
    w.dressing.kind='ordinary'
    local ok,reason,plan,preview=T.preview(player,s,w,'repair')
    assert(ok,tostring(reason));assert(#preview==2 and preview[1].key=='remove' and preview[2].key=='rework')
    w.dressing.kind='none'
    local internal=M.add(s,'internal',6,.7,0);assert(#s.injuries==2)
    assert(math.abs(M.bleedRate(internal,false,s)-expected)<.000001)
    assert(T.apply(player,s,w,'rework',1,{clean=1}))
    assert(not w.stages.close and not w.emergencyClosed and T.eligible(s,w,'repair'))
    assert(T.apply(player,s,w,'repair',1,{clean=1}))
    -- The stitches are out and the deep tissue is repaired: nothing is left to
    -- pack, and the wound must be stitched again before it heals.
    assert(w.reopened and not T.eligible(s,w,'packing') and T.eligible(s,w,'close'))
    -- An examined infection must not hide stitching after repair (the wound
    -- could then neither be stitched nor heal).
    w.infection=.3;assert(T.eligible(s,w,'close'));w.infection=0
    local progress=w.progress
    M.step(s,60,{now=61,strain=false,random=function() return 1 end});assert(w.progress==progress)
    assert(T.apply(player,s,w,'close',1,{clean=1}) and not w.emergencyClosed and not w.reopened)
    M.step(s,60,{now=121,strain=false,random=function() return 1 end});assert(w.progress>progress)
end)
test('re-injuring a wound that was never stitched does not mark it reopened',function()
    local s=state();local w=M.add(s,'cut',6,1,0);M.add(s,'cut',6,1,0)
    assert(not w.reopened)
end)
test('emergency stitches cannot restart a fully clotted gunshot',function()
    local player=fixture({'Base.SutureNeedle'});local s=state();local w=M.add(s,'gunshot',6,1,0)
    w.clot=1;assert(M.bleedRate(w,false,s)==0)
    assert(T.apply(player,s,w,'close',1,{clean=1}) and w.emergencyClosed)
    assert(w.emergencyCap==0 and M.bleedRate(w,false,s)==0)
end)
test('emergency gunshot stitching remains available after infection is examined',function()
    local p=fixture({'Base.SutureNeedle'});local s=state()
    for _,part in ipairs({0,6}) do
        local w=M.add(s,'gunshot',part,1,0);w.infection=.297
        assert(T.eligible(s,w,'close',true));s.examined[w.id]=0
        assert(T.eligible(s,w,'close',true))
        w.dressing.kind='packing'
        local ok,why,_,steps=T.preview(p,s,w,'close')
        assert(ok,tostring(why));assert(#steps==1 and steps[1].key=='remove')
        w.dressing.kind='none';assert(T.apply(p,s,w,'close',.8,{clean=1}))
        assert(w.stages.close and w.emergencyClosed and w.infection==.297)
    end
end)
test('emergency stitches do not increase a partly clotted gunshot',function()
    local player=fixture({'Base.SutureNeedle'});local s=state();local w=M.add(s,'gunshot',6,1,0)
    w.clot=.9;local before=M.bleedRate(w,false,s)
    assert(T.apply(player,s,w,'close',1,{clean=1}) and w.emergencyClosed)
    assert(M.bleedRate(w,false,s)<=before+.00000001)
end)
test('a limb tourniquet still reduces deep bleeding and prevents clotting',function()
    local player=fixture({'Base.SutureNeedle'});local s=state();local w=M.add(s,'gunshot',2,1,0)
    s.tourniquets={[2]={security=1,applied=0}}
    local before=M.bleedRate(w,false,s)
    assert(T.apply(player,s,w,'close',1,{clean=1}))
    assert(M.bleedRate(w,false,s)<=before and M.bleedRate(w,false,s)>0)
    M.step(s,1,{now=1,strain=false,random=function() return 1 end})
    assert(w.deepClot==0)
end)
test('hands and feet bleed at three quarters of other limbs',function()
    for _,part in ipairs({0,1,15,16}) do assert(M.location(part)==.75) end
    for _,part in ipairs({2,3,4,5,11,12,13,14}) do assert(M.location(part)==1) end
end)
test('dressing sterility uses current gauze preparation rather than a sterile tool or item ID',function()
    local player,c=fixture({'Base.SutureNeedleHolder','Base.Bandage','Base.AlcoholBandage'})
    local tool,gauze,alcohol=c:getItems():get(0),c:getItems():get(1),c:getItems():get(2)
    assert(not T.materials({{item=tool,group='clamp'},{item=gauze,group='dressing'}}).sterile)
    assert(T.materials({{item=alcohol,group='dressing'}}).sterile)
    M.S.prepare(alcohol,'wash')
    assert(not T.materials({{item=alcohol,group='dressing'}}).sterile)
end)



test('legacy control checkpoints do not apply a dressing',function()
    for _,pair in ipairs({{'Base.AlcoholBandage','Base.Bandage'},
        {'Base.Bandage','Base.AlcoholBandage'},{'Base.AlcoholBandage','Base.AlcoholBandage'}}) do
        for _,quick in ipairs({false,true}) do
            local player,c=fixture({pair[1],pair[2],'Base.SutureNeedleHolder','Base.SutureNeedle'})
            local s=state();local w=M.add(s,'gunshot',0,1.5,0);local work=T.beginWork(w,'control')
            assert(T.commitAutomatic(player,s,w,'control',work,.8,.5))
            if quick then
                local plan=T.plan(player,'control',work);assert(plan and T.finish(player,s,w,'control',.8,plan))
            else
                while #work.units<work.total do assert(T.commitAutomatic(player,s,w,'control',work,.8,.5)) end
            end
            assert(w.stages.control and work.paid.dressing==2)
            assert(w.dressing.kind=='none')
        end
    end
end)


test('a bite heals with regular cleaning and dressings but no sutures',function()
    local s=state();local w=M.add(s,'bite',0,1,0);local player=fixture({})
    w.clot=1;w.quality=.8
    for hour=1,400 do
        if hour%24==1 then
            w.dressing.kind='none'
            assert(T.apply(player,s,w,'clean',.8,{clean=1,sterile=false,mechanicalOnly=true,cleaningFraction=1}))
            w.dressing.kind='ordinary';w.dressing.clean=1;w.dressing.saturation=0;w.dressing.security=1
        end
        M.step(s,60,{now=hour*60,random=function() return .999 end})
        if #s.injuries==0 then break end
    end
    assert(#s.injuries==0 and not w.stages.close)
end)

local function work(kind,total)
    return {kind=kind,joint=kind=='reduce' and 'wrist' or nil,profile="ragged",total=total or 1,units={},paid={},clean=1,sterile=false,seed=41,
        material=kind=='extract' and (total and total>1 and 'glass' or 'bullet') or nil}
end
local traits={preparation=.5,skill=0}
test('glass uses one extraction and unfinished older work keeps its paid supplies',function()
    local wound={id=71,part=0,kind='deep',severity=1,debris=true,
        procedures={extract={kind='extract',total=3,seed=41,units={{quality=.8}},paid={dressing=1},faults={[1]=.2,[2]=.3}}}}
    local w=P.work(wound,'extract')
    assert(P.count(wound,'extract')==1 and w.total==1 and #w.units==0 and w.paid.dressing==1)
end)
test('generated targets stay within the visible treatment board',function()
    for seed=1,100 do
        for _,kind in ipairs({'control','extract','debride','explore'}) do
            local w=work(kind,kind=='debride' and 6 or 3); w.seed=seed
            local l=P.Logic.new(w,traits)
            for _,p in ipairs(l.points) do assert(p.x>=0 and p.x<=1 and p.y>=0 and p.y<=1,kind) end
            for _,p in ipairs(l.objects) do assert(p.x>=.2 and p.x<=.8 and p.y>=.2 and p.y<=.8,kind) end
        end
    end
end)
test('routine wound care cannot overwrite poor repair and closure grades',function()
    local player=fixture({});player.Say=function() end
    local s=state();local w=M.add(s,'gunshot',0,1,0)
    w.stages.control={quality=.8};w.stages.explore={quality=.8}
    assert(T.apply(player,s,w,'repair',.2,{clean=1}))
    assert(T.apply(player,s,w,'close',.3,{clean=1}))
    assert(T.apply(player,s,w,'pressure',1,{clean=1}))
    assert(T.apply(player,s,w,'iodine',1,{clean=1}))
    assert(w.quality==1 and M.healingQuality(w)==.2 and w.stages.close.quality==.3)
    local before=w.progress
    M.step(s,10,{now=10,random=function() return .999 end})
    local recovery=10/(M.catalog[w.kind].days*1440)*(.65+.7*.2)
    assert(math.abs(w.progress-before-recovery)<1e-8,'healing used the dressing grade')
    M.step(s,1,{now=11,strain=true,random=function() return .00006 end})
    assert(w.reopened and not w.stages.close,'reopening risk used the dressing grade')
    assert(not T.eligible(s,w,'rework'))
    assert(T.apply(player,s,w,'remove',1,{clean=1}))
    assert(T.eligible(s,w,'rework') and T.apply(player,s,w,'rework',1,{clean=1}))
    assert(not w.stages.repair and not w.repaired and T.eligible(s,w,'repair'))
    assert(T.apply(player,s,w,'repair',.9,{clean=1}))
    assert(T.apply(player,s,w,'close',.8,{clean=1}))
    assert(T.apply(player,s,w,'ordinary',.1,{clean=1}))
    assert(M.healingQuality(w)==.8,'new surgical grade was replaced by a dressing')
end)

test('temporary closure is not an available treatment',function()
    assert(T.defs.temporary==nil)
    for _,key in ipairs(T.order) do assert(key~='temporary') end
    local s=state();local w=M.add(s,'deep',0,1,0);w.bleed=0
    assert(T.eligible(s,w,'ordinary'))
    local internal=M.add(s,'internal',7,1,0)
    assert(not T.eligible(s,internal,'ordinary'))
end)

test('partial suturing pays once, resumes without another needle, and completes once',function()
    local player,container=fixture({'Base.SutureNeedle'})
    local s=state(); local w=M.add(s,'cut',0,1,0); local p=T.beginWork(w,'close')
    assert(T.commitAutomatic(player,s,w,'close',p,.6,.5))
    assert(container:getItems():size()==0 and p.paid.suture==1 and #p.units==1)
    assert(T.check(player,s,w,'close'))
    assert(T.beginWork(w,'close')==p)
    while #p.units<p.total do assert(T.commitAutomatic(player,s,w,'close',p,.6,.5)) end
    assert(w.stages.close and p.paid.suture==1 and not T.commitAutomatic(player,s,w,'close',p,.6,.5))
end)
test('each automatic or interrupted stage consumes only its unpaid materials',function()
    local player,container=fixture({'Base.SutureNeedle'})
    local s=state(); local w=M.add(s,'cut',0,1,0); local p=T.beginWork(w,'close')
    assert(T.commitAutomatic(player,s,w,'close',p,.6,0))
    local partial=p.units[1].quality
    local plan=T.plan(player,'close',p); assert(plan and #plan==0)
    assert(T.finish(player,s,w,'close',.6,plan))
    assert(#p.units==p.total and P.mean(p)<.6 and p.units[1].quality==partial)
    assert(container:getItems():size()==0)
end)
test('material checkpoints allocate both dressings without paying them twice',function()
  for _,id in ipairs({'Base.SutureNeedleHolder','Base.Forceps_Forged'}) do
    local player,container=fixture({'Base.Bandage','Base.RippedSheets',id,'Base.SutureNeedle'})
    local s=state(); local w=M.add(s,'gunshot',0,1.5,0); local p=T.beginWork(w,'control')
    local rate=M.bleedRate(w,false)
    assert(T.commitAutomatic(player,s,w,'control',p,.6,.5))
    assert(p.paid.dressing==1 and p.paid.suture==1 and container:getItems():size()==2 and M.bleedRate(w,false)<rate)
    assert(T.commitAutomatic(player,s,w,'control',p,.6,.5))
    assert(p.paid.dressing==2 and container:getItems():size()==1)
    assert(w.stages.control and p.paid.dressing==2)
    assert(not T.commitAutomatic(player,s,w,'control',p,.6,.5) and container:getItems():size()==1)
    assert(container:getItems():get(0):getFullType()==id)
  end
  local player=fixture({'Base.Tweezers','Base.Bandage','Base.Bandage','Base.SutureNeedle'})
  assert(not T.plan(player,'control'))
end)
test('bleeding control reuses one forceps and needle with one thread supply',function()
    local player,container=fixture({'Base.SutureNeedleHolder','Base.Needle','Base.Thread','Base.Bandage','Base.Bandage'})
    local s=state();local w=M.add(s,'gunshot',0,1.5,0);local p=T.beginWork(w,'control')
    for i=1,p.total do assert(T.commitAutomatic(player,s,w,'control',p,.6,.5)) end
    assert(p.sutureMethod=='needle' and p.paid.thread==1 and p.paid.dressing==2)
    assert(container:getItems():size()==2 and not w.stages.close)
    assert(container:getItems():get(0):getFullType()=='Base.SutureNeedleHolder')
    assert(container:getItems():get(1):getFullType()=='Base.Needle')
end)
test('a finished splint is paid at placement and does not consume extra straps',function()
    local player,container=fixture({'Base.Splint','Base.Bandage','Base.Bandage'})
    local s=state(); local w=M.add(s,'fracture',0,1,0); local p=T.beginWork(w,'support')
    assert(T.commitAutomatic(player,s,w,'support',p,.6,.5))
    assert(T.commitAutomatic(player,s,w,'support',p,.6,.5))
    assert(container:getItems():size()==3 and not p.paid.support)
    assert(T.commitAutomatic(player,s,w,'support',p,.6,.5))
    assert(container:getItems():size()==2 and p.paid.support==1)
    assert(T.commitAutomatic(player,s,w,'support',p,.6,.5))
    assert(container:getItems():size()==2 and w.supported and w.supportType=='Base.Splint')
end)
test('removing a required tool stops procedure work before any additional payment',function()
    local player,container=fixture({'Base.Tweezers','Base.Bandage'})
    local s=state(); local w=M.add(s,'gunshot',0,1,0,{retained=true,debris=true}); local p=T.beginWork(w,'extract')
    local tool=container:getItems():get(0); container:Remove(tool)
    assert(not T.commitAutomatic(player,s,w,'extract',p,.6,.5) and #p.units==0 and w.retained and container:getItems():size()==1)
end)
test('surgical repair preserves a retained bullet for optional separate extraction',function()
    local player=fixture({'Base.Scalpel','Base.SutureNeedle','Base.SutureNeedleHolder'})
    local s=state(); local w=M.add(s,'gunshot',0,1,0,{retained=true})
    w.stages.control=true; w.stages.explore=true
    assert(T.finish(player,s,w,'repair',.7,T.plan(player,'repair')))
    assert(w.retained and w.repaired)
end)
test('cleaning checkpoints do not double-apply cleaning on final completion',function()
    local player=fixture({'Base.Disinfectant','Base.Bandage'})
    local s=state(); local w=M.add(s,'deep',0,1,0); w.contamination=1
    local p=T.beginWork(w,'clean')
    for i=1,p.total do assert(T.commitAutomatic(player,s,w,'clean',p,.5,.5)) end
    assert(math.abs(w.contamination-.24)<1e-8,w.contamination)
    assert(not M.Care.needsCleaning(w) and not w.sterileUntil)
end)
test('repeatable cleaning starts a new paid procedure, never a free replay',function()
    local player=fixture({'Base.Disinfectant','Base.Bandage'})
    local s=state(); local w=M.add(s,'deep',0,1,0); w.contamination=1; local p=T.beginWork(w,'clean')
    for i=1,p.total do assert(T.commitAutomatic(player,s,w,'clean',p,.6,.5)) end
    local fresh=T.beginWork(w,'clean'); assert(fresh~=p and #fresh.units==0)
    assert(not T.check(player,s,w,'clean'))
    assert(T.duration(player,'clean',w)==6.25)
end)
test('closed joint and nerve damage do not offer skin or generic tissue surgery',function()
    local s=state()
    for _,kind in ipairs({'joint','nerve'}) do
        local w=M.add(s,kind,0,1,0)
        assert(not T.required(w,'control') and not T.required(w,'explore'))
        assert(not T.required(w,'repair') and not T.required(w,'close'))
        assert(not T.eligible(s,w,'repair') and not T.eligible(s,w,'close'))
    end
    local joint=M.add(s,'joint',2,1,0);assert(T.eligible(s,joint,'support') and not T.eligible(s,joint,'reduce'))
    local dislocated=M.add(s,'dislocation',2,1,0);assert(T.eligible(s,dislocated,'reduce'))
    local wound=M.add(s,'gunshot',2,1,0);assert(T.eligible(s,wound,'repair') and T.eligible(s,wound,'close'))
    local internal=M.add(s,'internal',6,1,0);assert(T.eligible(s,internal,'repair') and not T.eligible(s,internal,'close'))
end)
test('surgical control responds to clotting rather than temporary dressings',function()
    local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
    assert(T.required(w,'control') and T.eligible(s,w,'control'))
    w.dressing={kind='packing',clean=1,saturation=0,security=1}
    assert(M.bleedRate(w,false,s)==0 and T.required(w,'control'))
    w.clot=1
    assert(not T.required(w,'control') and not T.eligible(s,w,'control'))
    assert(T.eligible(s,w,'repair',true))
    w.clot=0;assert(T.required(w,'control') and T.eligible(s,w,'repair',true))
end)
test('tissue repair saves vessel control and reuses suture supplies',function()
    local player,container=fixture({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'})
    local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
    local vessel=T.beginWork(w,'repair');assert(vessel.kind=='control' and vessel.total==2)
    assert(T.commitAutomatic(player,s,w,'repair',vessel,.8,.5),'first vessel checkpoint')
    assert(w.controlProgress>0 and not w.stages.control and not w.stages.repair)
    assert(T.beginWork(w,'repair')==vessel)
    assert(T.commitAutomatic(player,s,w,'repair',vessel,.8,.5),'second vessel checkpoint')
    assert(w.stages.control and not w.stages.repair and w.dressing.kind=='none')
    local repair=T.beginWork(w,'repair');assert(repair.kind=='repair' and repair.paid.suture==1)
    assert(container:getItems():size()==2)
    for i=1,repair.total do assert(T.commitAutomatic(player,s,w,'repair',repair,.8,.5),'repair checkpoint '..i) end
    assert(w.stages.repair and w.repaired and container:getItems():size()==2)
end)
test('tissue repair skips vessel stage when bleeding has clotted',function()
    local s=state();local w=M.add(s,'deep',0,1,0);w.clot=1
    assert(T.beginWork(w,'repair').kind=='repair')
end)
test('automatic milestones pay once and preserve the completed vessel stage',function()
    local player,c=fixture({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'})
    local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
    local work=T.beginWork(w,'repair');assert(work.kind=='control')
    local ok,nextWork,done=T.commitAutomatic(player,s,w,'repair',work,.8,.5)
    assert(ok and nextWork==work and not done and #work.units==1 and c:getItems():size()==2)
    assert(work.units[1].quality>=.68 and work.units[1].quality<=.8)
    ok,nextWork,done=T.commitAutomatic(player,s,w,'repair',work,.8,.5)
    assert(ok and nextWork.kind=='repair' and not done and w.stages.control and not w.stages.repair)
    work=nextWork
    for i=1,work.total do
        ok,nextWork,done=T.commitAutomatic(player,s,w,'repair',work,.8,.5)
        assert(ok and (i<work.total or done))
    end
    assert(w.stages.repair and c:getItems():size()==2)
end)
test('automatic quality ignores old instrument cleanliness',function()
    local function outcome(dirty)
        local player=fixture({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'})
        if dirty then
            for _,item in ipairs(T.inventory(player:getInventory())) do
                if item:getFullType()=='Base.Scalpel' then
                    item:getModData().SM_Preparation={state='used',clean=.2,sterile=false}
                end
            end
        end
        local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
        local work=T.beginWork(w,'repair')
        assert(T.commitAutomatic(player,s,w,'repair',work,.8,.5))
        return work.units[1].quality
    end
    assert(outcome(false)==outcome(true))
end)
test('quick repair includes vessel control without applying a dressing',function()
    local player,c=fixture({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'})
    local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
    local plan=T.plan(player,'repair');assert(plan and T.finish(player,s,w,'repair',.8,plan))
    assert(w.stages.control and w.stages.repair and w.controlProgress==.8)
    assert(w.dressing.kind=='none' and c:getItems():size()==2)
end)
test('quick repair continues a partially completed vessel without another suture',function()
    local player,c=fixture({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'})
    local s=state();local w=M.add(s,'deep',0,1,0);s.examined[w.id]=0
    local vessel=T.beginWork(w,'repair')
    assert(T.commitAutomatic(player,s,w,'repair',vessel,.8,.5) and c:getItems():size()==2)
    local plan=T.plan(player,'repair',T.activeWork(w,'repair'))
    assert(plan and T.finish(player,s,w,'repair',.8,plan))
    assert(w.stages.control and w.stages.repair and c:getItems():size()==2)
end)
test('stronger character preparation and First Aid raise the shown preparation and skill',function()
    local player=fixture({})
    function player:getStats() return {get=function() return .3 end} end
    function player:isEquippedClothing() return false end
    function player:getCurrentSquare() return nil end
    function player:isSitOnGround() return false end
    function player:getBodyDamage() return {getPainReduction=function() return 0 end} end
    local w=M.add(state(),'cut',0,1,0)
    local novice=T.traits(player,w)
    function player:getPerkLevel() return 10 end
    local trained=T.traits(player,w)
    assert(trained.skill>novice.skill and trained.preparation>novice.preparation)
end)
test('prepare a real interrupted work record for native save serialization',function()
    local player=fixture({'Base.SutureNeedle'})
    local s=state(); local w=M.add(s,'cut',0,1,0); local p=T.beginWork(w,'close')
    assert(T.commitAutomatic(player,s,w,'close',p,.6,.5))
    SM_PROCEDURE_SAVE=s
end)


test('tissue repair needs one reusable regular or forged forceps alongside its scalpel',function()
    local player=fixture({'Base.Scalpel','Base.SutureNeedle'})
    assert(not T.plan(player,'repair'))
    for _,id in ipairs({'Base.SutureNeedleHolder','Base.Forceps_Forged'}) do
        local p,container=fixture({'Base.Scalpel','Base.SutureNeedle',id})
        local s=state();local w=M.add(s,'gunshot',0,1.5,0)
        w.stages.control=true;w.stages.explore=true
        local plan=T.plan(p,'repair');assert(plan)
        assert(T.finish(p,s,w,'repair',.7,plan))
        assert(container:getItems():size()==2)
        assert(container:getItems():get(0):getFullType()=='Base.Scalpel')
        assert(container:getItems():get(1):getFullType()==id)
    end
end)
test('tissue repair sites and stitch endpoints stay within every wound profile',function()
    for _,profile in ipairs({'linear','curved','ragged','puncture','bite','surface'}) do
        for variant=1,3 do
            local w=work('repair',3);w.profile=profile;w.seed=variant
            w.shallowSites=true;w.deepFirst=true;w.siteDepthVersion=4
            for i=1,3 do
                local a,b,c=P.repairSite(w,i);local region=P.repairRegion(w,i)
                for _,p in ipairs({a,b,c}) do
                    assert(p.x>region.left and p.x<region.right and p.y==region.y)
                end
            end
        end
    end
end)

test('reduction motions connect between stages',function()
    for i=1,2 do
        local a,b=P.reductionPoint({joint='wrist'},i,1),P.reductionPoint({joint='wrist'},i+1,0)
        assert(a.x==b.x and a.y==b.y)
    end
end)
test('all twelve limb regions select their own joint and unsupported regions cannot be reduced',function()
    local expected={[0]='wrist',[1]='wrist',[2]='elbow',[3]='elbow',[4]='shoulder',[5]='shoulder',
        [11]='hip',[12]='hip',[13]='knee',[14]='knee',[15]='ankle',[16]='ankle'}
    for part=0,16 do
        local s=state();local w=M.add(s,'dislocation',part,1,0)
        if expected[part] then assert(P.work(w,'reduce').joint==expected[part])
        else assert(not T.eligible(s,w,'reduce')) end
    end
end)
test('every joint follows its own connected translation and rotation through all three stages',function()
    for _,joint in ipairs({'shoulder','hip','elbow','knee','wrist','ankle'}) do
        local w=work('reduce',3);w.joint=joint
        for unit=1,2 do
            local a,b=P.reductionPoint(w,unit,1),P.reductionPoint(w,unit+1,0)
            assert(a.x==b.x and a.y==b.y and a.angle==b.angle)
        end
        assert(P.reductionPoint(w,3,1).angle==0)
    end
end)
test('distinct wounds require and retain separate dressings',function()
    local p,c,part=fixture({'Base.Bandage','Base.RippedSheets','Base.Bandage','Base.Bandage'})
    local s=state();local a=M.add(s,'gunshot',0,1,0);local b=M.add(s,'cut',0,1,0)
    local plan=T.plan(p,'ordinary');assert(T.finish(p,s,a,'ordinary',1,plan))
    assert(c:getItems():size()==3 and a.dressing.kind=='ordinary' and b.dressing.kind=='none')
    assert(not part.covered and not M.bandageView(s,0).bandaged)
    assert(math.abs(M.bleedRate(a,false,s)+M.bleedRate(b,false,s)-((a.bleed+b.bleed)*M.location(0)-.05))<.000001)
    assert(T.finish(p,s,a,'remove',1,{}))
    assert(a.dressing.kind=='none' and b.dressing.kind=='none' and not part.covered)
    assert(M.woundLabel(s,a)==M.catalog.gunshot.label and M.woundLabel(s,b)==M.catalog.cut.label)
end)
test('regional tourniquets preserve wound dressings and stop clotting',function()
    local p=fixture({});local s=state()
    local a=M.add(s,'gunshot',0,1,0);a.clot=.2
    T.apply(p,s,a,'ordinary',1,{clean=1})
    local b=M.add(s,'cut',0,1,0)
    local baseline=M.bleedRate(a,false,s);local otherBaseline=M.bleedRate(b,false,s)
    assert(T.apply(p,s,a,'tourniquet',1,{clean=1}))
    assert(a.dressing.kind=='ordinary' and math.abs(M.bleedRate(a,false,s)-baseline*.1)<.000001)
    assert(b.dressing~=a.dressing and math.abs(M.bleedRate(b,false,s)-otherBaseline*.1)<.000001)
    local clot=a.clot
    M.step(s,1,{now=1,strain=false,random=function() return 1 end})
    assert(a.clot==clot and b.clot==0)
    assert(T.apply(p,s,b,'release',1,{clean=1}))
    assert(not M.tourniquet(s,a) and a.dressing.kind=='ordinary')
end)
test('held pressure adds to packing and clotting has no flow cutoff',function()
    local s=state();local w=M.add(s,'gunshot',2,1,0)
    w.bleed=.65 -- Explicit boundary fixture, independent of the catalog balance.
    w.dressing={kind='packing',clean=1,security=1,saturation=0}
    assert(math.abs(M.bleedRate(w,false,s)-.25)<.000001 and M.bleedRate(w,true,s)==0)
    M.step(s,1,{now=1,strain=false,random=function() return 1 end});assert(w.clot>0)
    local s2=state();local other=M.add(s2,'gunshot',2,1,0);other.bleed=1.5
    M.step(s2,1,{now=1,strain=false,random=function() return 1 end});assert(math.abs(M.clotCapacity(other)-.001)<.000001)
end)
test('minor and major wounds gain the same fixed clot capacity regardless of location or severity',function()
    for _,entry in ipairs({{'scratch',0,1},{'cut',6,1},{'deep',9,1},{'gunshot',0,1},{'avulsion',9,2}}) do
        local s=state();local w=M.add(s,entry[1],entry[2],entry[3],0)
        M.step(s,10,{now=10,strain=false,random=function() return 1 end})
        assert(math.abs(M.clotCapacity(w)-.01)<.000001)
    end
    assert(M.catalog.deep.bleed==.4 and M.catalog.gunshot.bleed==.75 and M.catalog.avulsion.bleed==.75)
end)
test('low volume and exertion slow clot capacity while red cells and infection do not',function()
    for _,blood in ipairs({100,50,40,25,10}) do
        for _,moving in ipairs({false,true}) do
            for _,cells in ipairs({1,100}) do
                local s=state();s.blood=blood;s.cells=cells;s.sepsis=.9
                local w=M.add(s,'gunshot',9,1,0);w.infection=.9;w.abscess=.5
                M.step(s,1,{now=1,strain=moving,random=function() return 1 end})
                local expected=.001*M.clamp(blood/50,.25,1)*(moving and .5 or 1)
                assert(math.abs(M.clotCapacity(w)-expected)<.000001)
            end
        end
    end
end)
test('clot capacity subtracts independently of healing and dressings and never produces negative flow',function()
    local s=state();local w=M.add(s,'gunshot',9,1,0)
    w.clot=.2;w.progress=.5
    assert(math.abs(M.clotCapacity(w)-.3)<.000001)
    assert(math.abs(M.bleedRate(w,false,s)-.45)<.000001)
    w.dressing.kind='pressure';assert(math.abs(M.bleedRate(w,false,s)-.25)<.000001)
    w.progress=.99;assert(M.bleedRate(w,false,s)==0)
    local clot=w.clot;M.step(s,1,{now=1,random=function() return 1 end})
    assert(w.clot==clot,'healing discarded established capacity or banked excess clotting')
    w.kind='internal';w.progress=0;w.clot=1
    assert(M.bleedRate(w,true,s)==M.unclottedBleed(w))
    M.step(s,1,{now=2,random=function() return 1 end});assert(w.clot==1)
end)
test('traumatized wounds can build enough capacity to seal without an artificial normalized cap',function()
    local s=state();local w=M.add(s,'gunshot',0,1,0);w.trauma=.2;w.clot=1
    assert(M.bleedRate(w,false,s)>0)
    M.step(s,300,{now=300,random=function() return 1 end})
    assert(w.clot>1 and M.bleedRate(w,false,s)<.000001)
end)
test('fixed-capacity clotting keeps the approved single-wound emergency balance',function()
    local function outcome(kind,part,dressing,pressure)
        local s=state();local w=M.add(s,kind,part,1,0);local damage=0
        for minute=1,1440 do
            w.dressing={kind=dressing,clean=1,saturation=0,security=1}
            damage=damage+M.step(s,1,{now=minute,pressure=pressure and w.id or nil,random=function() return 1 end}).damage
            if damage>=100 then return minute end
            if s.blood>=25 and M.bleedRate(w,pressure,s)<=M.bloodRecovery(s,{}) then return nil end
        end
        error('unresolved balance scenario')
    end
    local limb=outcome('gunshot',2,'none',false)
    assert(limb>=220 and limb<=225)
    local deep=outcome('deep',9,'none',false)
    assert(deep>=195 and deep<=200)
    local packedNeck=outcome('gunshot',9,'packing',false)
    assert(packedNeck>=120 and packedNeck<=125)
    assert(outcome('gunshot',2,'pressure',false)==nil)
    assert(outcome('deep',9,'pressure',false)==nil)
end)
test('blood-loss damage accelerates cubically at critical circulation',function()
    assert(M.bloodDamage(100)==0 and M.bloodDamage(25)==0)
    assert(math.abs(M.bloodDamage(20)-.08)<.000001)
    assert(math.abs(M.bloodDamage(10)-2.16)<.000001 and M.bloodDamage(0)==10)
    assert(M.location(9)==2.0 and M.location(8)==1.75 and M.location(10)==1.25 and M.location(6)==1.5 and M.location(7)==1.5 and M.location(0)==.75)
end)
test('invasive procedures require explicit bandage and cast removal after clinical indication',function()
    for _,key in ipairs({'extract','drain','debride','control','repair','close','rework'}) do
        local s=state();local w=M.add(s,'gunshot',0,1,0);s.examined[w.id]=0
        w.retained=true
        if key=='drain' then w.abscess=.5 end
        if key=='debride' then w.deadTissue=.5 end
        if key=='repair' then w.stages.control=true end
        if key=='close' then w.stages.repair=true end
        if key=='rework' then w.stages.close=true end
        assert(T.eligible(s,w,key),'uncovered procedure should be indicated: '..key)
        w.dressing.kind='pressure'
        local ok,reason,access=T.eligible(s,w,key)
        assert(not ok and access=='remove' and reason==getText('UI_SM_RemoveBandageFirst'),key)
        assert(T.eligible(s,w,'ordinary'),'surface dressing replacement remains available: '..key)
        w.dressing.kind='none'
        local cast=M.add(s,'fracture',0,1,0);cast.supported=true;cast.supportType='SurvivorMedicine.CastKit'
        ok,reason,access=T.eligible(s,w,key)
        assert(not ok and access=='uncast' and reason==getText('UI_SM_RemoveCastFirst'),key)
        assert(T.eligible(s,cast,'uncast'))
        cast.supported=false;assert(T.eligible(s,w,key))
    end
end)
test('covering a wound blocks Quick and procedure commits without spending supplies or saved work',function()
    local s=state();local w=M.add(s,'gunshot',0,1,0);w.retained=true
    local p,container=fixture({'Base.Tweezers','Base.Bandage'})
    local work=T.beginWork(w,'extract');local plan=T.plan(p,'extract',work)
    w.dressing.kind='pressure'
    assert(not T.finish(p,s,w,'extract',.8,plan))
    assert(not T.commitAutomatic(p,s,w,'extract',work,.8,.5))
    assert(container:getItems():size()==2 and #work.units==0 and w.retained and w.dressing.kind=='pressure')
end)
addXp=savedXP
return results
