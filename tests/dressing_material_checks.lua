local M=SurvivorMedicine;local T=M.T
local saved={vars=SandboxVars,xp=addXp,bridge=M.OnlyCure,random=ZombRand};SandboxVars=nil;addXp=function() end;M.OnlyCure=nil
local results={};local serial=81000
local function successfulRoll() return 0 end
ZombRand=successfulRoll
local function test(name,fn) local ok,err=pcall(fn);results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil} end
local function fixture(types,kind)
 serial=serial+1;local identity=serial;local list,data={},{};local c={}
 function c:getContainingItem() return nil end
 function c:getItems() return {size=function() return #list end,get=function(_,i) return list[i+1] end} end
 function c:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
 function c:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i);return end end end
 function c:AddItem(id)
  local item={data={}}
  function item:getFullType() return id end
  function item:getType() return string.sub(id,6) end
  function item:getModData() return self.data end
  function item:hasModData() return self.data.example~=nil end
  function item:isCustomName() return self.custom==true end
  function item:getName() return self.name or id end
  function item:setName(value) self.name=value end
  function item:setCustomName(value) self.custom=value end
  function item:isFavorite() return self.favorite==true end
  function item:setFavorite(value) self.favorite=value end
  function item:getContainer() return c end
  function item:getFluidContainer() return nil end
  function item:isEquipped() return self.equipped==true end
  function item:getCondition() return self.condition or 10 end
  function item:setCondition(value) self.condition=value end
  function item:getCurrentUses() return self.uses or 0 end
  function item:UseAndSync() self.uses=self.uses-1;if self.uses==0 then c:Remove(self) end end
  list[#list+1]=item;return item
 end
 for _,id in ipairs(types) do c:AddItem(id) end
 local part={setBandaged=function() end,setSplint=function() end,setSplintItem=function() end,getSplintItem=function() return nil end,getFractureTime=function() return 0 end}
 local p={getDescriptor=function() return {getID=function() return identity end} end,getPlayerNum=function() return identity end,
  getModData=function() return data end,getInventory=function() return c end,getPerkLevel=function() return 4 end,
  getBodyDamage=function() return {getBodyParts=function() return {get=function() return part end} end} end}
 local state=M.state(p);local w=M.add(state,kind or 'deep',0,1,M.now());state.examined[w.id]=M.now()
 return p,state,w,c,list
end
local function apply(p,s,w,key)
 local plan=T.plan(p,key,T.activeWork(w,key));assert(plan)
 assert(T.finish(p,s,w,key,.8,plan));return w.dressing
end
local function counts(list)
 local out={};for _,item in ipairs(list) do local id=item:getFullType();out[id]=(out[id] or 0)+1 end;return out
end
test('packing requires three dressings and retains the forceps',function()
 local p,s,w,c,list=fixture({'Base.Bandage','Base.RippedSheets','Base.Tweezers'})
 assert(not T.plan(p,'packing'))
 c:AddItem('Base.RippedSheets')
 local d=apply(p,s,w,'packing')
 assert(d.materials['Base.Bandage']==1 and d.materials['Base.RippedSheets']==2)
 assert(#list==1 and list[1]:getFullType()=='Base.Tweezers')
end)
test('fracture stabilization requires one small-part cloth or two large-part cloths',function()
 local p,s,w,c,list=fixture({'Base.RippedSheets'},'fracture')
 w.part=0
 local hand=T.plan(p,'stabilize',nil,nil,nil,nil,w)
 assert(hand and #hand==1 and hand[1].item==list[1])
 w.part=13
 assert(not T.plan(p,'stabilize',nil,nil,nil,nil,w))
 c:AddItem('Base.Bandage')
 local thigh=T.plan(p,'stabilize',nil,nil,nil,nil,w)
 assert(thigh and #thigh==2 and thigh[1].item~=thigh[2].item)
 local p2,s2,w2=fixture({'Base.Bandaid'},'fracture');w2.part=0
 assert(not T.plan(p2,'stabilize',nil,nil,nil,nil,w2))
end)
test('stabilization returns each actual cloth independently when removed or upgraded',function()
 for _,case in ipairs({{'Base.RippedSheets','Base.RippedSheetsDirty',49,true},{'Base.RippedSheets','Base.RippedSheetsDirty',50,false},
   {'Base.Bandage','Base.BandageDirty',74,true},{'Base.Bandage','Base.BandageDirty',75,false}}) do
  local p,s,w,c,list=fixture({case[1]},'fracture');w.part=0
  local plan=T.plan(p,'stabilize',nil,nil,nil,nil,w);assert(plan and T.finish(p,s,w,'stabilize',1,plan))
  assert(w.supportMaterials[case[1]]==1 and #list==0)
  ZombRand=function() return case[3] end
  assert(T.finish(p,s,w,'unsupport',1,{}));assert(#list==(case[4] and 1 or 0))
  if case[4] then assert(list[1]:getFullType()==case[2]) end
  T.apply(p,s,w,'unsupport',1,{clean=1});assert(#list==(case[4] and 1 or 0))
 end
 ZombRand=successfulRoll
 local p,s,w,c,list=fixture({'Base.RippedSheets','Base.Bandage','Base.Splint'},'fracture');w.part=13
 local plan=T.plan(p,'stabilize',nil,nil,nil,nil,w);assert(T.finish(p,s,w,'stabilize',1,plan))
 assert(w.supportMaterials['Base.RippedSheets']==1 and w.supportMaterials['Base.Bandage']==1)
 SM_STABILIZATION_SAVE=w.supportMaterials
 plan=T.plan(p,'support');assert(plan and T.finish(p,s,w,'support',1,plan))
 local got=counts(list);assert(got['Base.RippedSheetsDirty']==1 and got['Base.BandageDirty']==1 and not w.supportMaterials)
end)
test('completed splint replaces rigid support and dressings, including resumed procedure work',function()
 local p,s,w,c,list=fixture({'Base.Splint'},'fracture')
 local plan=T.plan(p,'support');assert(plan and #plan==1 and plan[1].group=='support' and plan[1].item==list[1])
 assert(T.finish(p,s,w,'support',1,plan) and w.supported and w.supportType=='Base.Splint' and #list==0)
 local paid={paid={support=1},supportType='Base.Splint'}
 local resumed=T.plan(p,'support',paid);assert(resumed and #resumed==0)
 local p2,s2,w2=fixture({'Base.Plank','Base.RippedSheets','Base.Bandage'},'fracture')
 plan=T.plan(p2,'support');assert(plan and #plan==3)
 local p3=fixture({'Base.Plank','Base.RippedSheets'},'fracture');assert(not T.plan(p3,'support'))
 local p4=fixture({'Base.Splint','Base.RippedSheets','Base.Bandage'},'fracture')
 local resumedPlank=T.plan(p4,'support',{paid={support=1},supportType='Base.Plank'})
 assert(resumedPlank and #resumedPlank==2 and resumedPlank[1].group=='dressing' and resumedPlank[2].group=='dressing')
end)
test('pressure dressing capacity and dirty cloth returns match rags, bandages and mixtures exactly once',function()
 for _,case in ipairs({{{'Base.RippedSheets','Base.RippedSheets'},2,0,2},{{'Base.Bandage','Base.Bandage'},3,2,0},{{'Base.Bandage','Base.RippedSheets'},2.5,1,1}}) do
  local p,s,w,c,list=fixture(case[1]);local d=apply(p,s,w,'pressure')
  assert(d.capacity==case[2] and #list==0)
  if case[2]==2.5 then
   SM_DRESSING_SAVE={capacity=d.capacity,materials={}}
   for id,count in pairs(d.materials) do SM_DRESSING_SAVE.materials[id]=count end
  end
  assert(T.finish(p,s,w,'remove',1,{}));local got=counts(list)
  assert((got['Base.BandageDirty'] or 0)==case[3] and (got['Base.RippedSheetsDirty'] or 0)==case[4])
  for _,item in ipairs(list) do assert(not M.S.condition(item).sterile and M.S.condition(item).clean==.1) end
  assert(not T.finish(p,s,w,'remove',1,{}));T.apply(p,s,w,'remove',1,{clean=1});assert(#list==2)
 end
end)
test('material capacity changes saturation speed without changing initial pressure reduction',function()
 local rows={}
 for _,types in ipairs({{'Base.RippedSheets','Base.RippedSheets'},{'Base.Bandage','Base.RippedSheets'},{'Base.Bandage','Base.Bandage'}}) do
  local p,s,w=fixture(types);apply(p,s,w,'pressure');local rate=M.bleedRate(w,false,s)
  M.step(s,1,{now=M.now()+1,strain=false,random=function() return 1 end})
  rows[#rows+1]={rate=rate,saturation=w.dressing.saturation}
 end
 assert(rows[1].rate==rows[2].rate and rows[2].rate==rows[3].rate)
 assert(math.abs(rows[1].saturation/rows[2].saturation-1.25)<.000001)
 assert(math.abs(rows[1].saturation/rows[3].saturation-1.5)<.000001)
end)
test('deep bleeding under emergency stitches does not soak an external dressing',function()
 local p,s,w=fixture({'Base.Bandage'})
 w.kind='gunshot';w.bleed=.75;w.part=6;w.clot=0
 w.emergencyCap=M.emergencyClosureCap(w);w.emergencyClosed=true;w.deepClot=0;w.stages.close=true
 local d=apply(p,s,w,'ordinary');local before=s.blood
 M.step(s,10,{now=M.now()+10,strain=false,thirst=1,random=function() return 1 end})
 assert(s.blood<before and d.saturation==0 and d.clean<1)
end)
test('mixed cleanliness takes the worst material and sterility requires all dressing pieces',function()
 local p,s,w,c,list=fixture({'Base.Bandage','Base.RippedSheetsDirty'});local d=apply(p,s,w,'pressure')
 assert(d.clean==.1 and not d.sterile and d.capacity==2.5)
 p,s,w,c,list=fixture({'Base.AlcoholBandage','Base.RippedSheets'});d=apply(p,s,w,'pressure');assert(not d.sterile)
 p,s,w,c,list=fixture({'Base.Bandage','Base.RippedSheets'})
 for _,item in ipairs(list) do assert(M.S.prepare(item,'sterilize')) end
 d=apply(p,s,w,'pressure');assert(d.sterile and d.clean==1)
end)
test('packing cleanliness depends on dressings, not old instrument state',function()
 for _,case in ipairs({{'Base.RippedSheets',1},{'Base.RippedSheetsDirty',.1}}) do
  local p,s,w,c,list=fixture({'Base.Bandage','Base.RippedSheets',case[1],'Base.Tweezers'})
  list[4]:getModData().SM_Preparation={state='used',clean=.2,sterile=false}
  local d=apply(p,s,w,'packing')
  assert(d.clean==case[2] and list[1]:getFullType()=='Base.Tweezers')
 end
end)
test('prepared pads add absorbency but disposable dressings, adhesives and packing are never refunded',function()
 local p,s,w,c,list=fixture({'SurvivorMedicine.PressurePad','Base.RippedSheets'});local d=apply(p,s,w,'pressure')
 assert(d.capacity==3 and d.security==1)
 assert(T.finish(p,s,w,'remove',1,{}));assert(#list==1 and list[1]:getFullType()=='Base.RippedSheetsDirty')
 for _,case in ipairs({{'adhesive',{'Base.Bandaid'}},{'ordinary',{'SurvivorMedicine.BurnDressing'}},{'packing',{'Base.Bandage','Base.RippedSheets','Base.RippedSheets','Base.Tweezers'}}}) do
  p,s,w,c,list=fixture(case[2]);apply(p,s,w,case[1]);assert(T.finish(p,s,w,'remove',1,{}))
  if case[1]=='packing' then assert(#list==1 and list[1]:getFullType()=='Base.Tweezers') else assert(#list==0) end
 end
end)
test('replacement returns the old cloth and records only the newly consumed dressing',function()
 local p,s,w,c,list=fixture({'Base.RippedSheets','Base.RippedSheets'});apply(p,s,w,'pressure')
 c:AddItem('Base.Bandage');apply(p,s,w,'ordinary')
 assert(#list==2 and counts(list)['Base.RippedSheetsDirty']==2)
 assert(w.dressing.capacity==1.5 and w.dressing.materials['Base.Bandage']==1 and not w.dressing.materials['Base.RippedSheets'])
 assert(T.finish(p,s,w,'remove',1,{}));assert(#list==3 and counts(list)['Base.BandageDirty']==1)
end)
test('tourniquets require one cloth or belt and a retained windlass',function()
 for _,id in ipairs({'Base.Belt2','Base.Bandage','Base.RippedSheets','Base.RippedSheetsDirty'}) do
  local p,s,w,c,list=fixture({id,'Base.Screwdriver'});local strap,tool=list[1],list[2];tool.condition=3
  tool.custom=true;tool.name='Favorite screwdriver';tool.favorite=true;tool.data.example='preserved'
  strap.equipped=true;assert(not T.plan(p,'tourniquet',nil,nil,nil,id));strap.equipped=false
  tool.equipped=true;assert(not T.plan(p,'tourniquet',nil,nil,nil,id));tool.equipped=false
  tool.condition=0;assert(not T.plan(p,'tourniquet',nil,nil,nil,id));tool.condition=3
  local plan=T.plan(p,'tourniquet',nil,nil,nil,id);assert(plan and #plan==2)
  tool.equipped=true;assert(not T.consume(plan) and #list==2);tool.equipped=false
  assert(T.finish(p,s,w,'tourniquet',1,plan));assert(#list==0 and s.tourniquets[w.part])
  SM_WINDLASS_SAVE={windlass=s.tourniquets[w.part].windlass}
  assert(T.finish(p,s,w,'release',1,{}));assert(#list==1 and list[1]:getFullType()=='Base.Screwdriver' and list[1]:getCondition()==3)
  assert(list[1].custom and list[1].name=='Favorite screwdriver' and list[1].favorite and list[1].data.example=='preserved')
  assert(not T.finish(p,s,w,'release',1,{}) and #list==1)
 end
 for _,tool in ipairs(T.items.windlass) do
  local p=fixture({'Base.RippedSheets',tool});assert(T.plan(p,'tourniquet'))
 end
 for _,id in ipairs({'Base.Rope','Base.Twine','Base.WoodenStick2','Base.WoodenStick_Broken'}) do
  local p=fixture({'Base.RippedSheets',id});assert(not T.plan(p,'tourniquet'))
 end
end)
test('failed windlass return retains the tourniquet for a retry',function()
 local p,s,w,c,list=fixture({'Base.RippedSheets','Base.SmallHandle'})
 local plan=T.plan(p,'tourniquet');assert(T.finish(p,s,w,'tourniquet',1,plan))
 local add=c.AddItem;c.AddItem=function() return nil end
 assert(not T.finish(p,s,w,'release',1,{}) and s.tourniquets[w.part])
 c.AddItem=add;assert(T.finish(p,s,w,'release',1,{}) and #list==1)
end)
test('a failed windlass restoration cannot duplicate it on retry',function()
 local p,s,w,c,list=fixture({'Base.RippedSheets','Base.SmallHandle'})
 assert(T.finish(p,s,w,'tourniquet',1,T.plan(p,'tourniquet')))
 local add=c.AddItem
 c.AddItem=function(self,id) local item=add(self,id);item.setCondition=function() error('restore failed') end;return item end
 assert(not pcall(function() T.finish(p,s,w,'release',1,{}) end))
 assert(#list==1 and s.tourniquets[w.part] and not s.tourniquets[w.part].windlass)
 c.AddItem=add;assert(T.finish(p,s,w,'release',1,{}) and #list==1)
end)
test('active TOC disables custom application but preserves release and inactive TOC preserves standalone care',function()
 local original=getActivatedMods
 local ok,err=pcall(function()
  local active=true;getActivatedMods=function() return {contains=function(_,id) return active and id=='TheOnlyCurePlus' end} end
  local p,s,w=fixture({'Base.RippedSheets','Base.Screwdriver'})
  assert(not T.eligible(s,w,'tourniquet',true));assert(not T.check(p,s,w,'tourniquet'))
  assert(not T.plan(p,'tourniquet'));assert(not T.plan(p,'tourniquet',nil,nil,nil,'Base.Rope'))
  s.tourniquets[w.part]={applied=M.now(),security=1}
  assert(T.eligible(s,w,'release',true));assert(T.finish(p,s,w,'release',1,{}));assert(not s.tourniquets[w.part])
  active=false;assert(T.check(p,s,w,'tourniquet'))
 end)
 getActivatedMods=original;assert(ok,err)
end)
test('bandages recover at 75 percent and rags at 50 percent, including dirty and disinfected variants',function()
 local ok,err=pcall(function()
  for id,dirty in pairs(M.dressingClothReturns) do
   local chance=dirty=='Base.BandageDirty' and 75 or 50
   for _,roll in ipairs({chance-1,chance}) do
    local p,s,w,c,list=fixture({id});apply(p,s,w,'ordinary')
    local calls=0;ZombRand=function(limit) assert(limit==100);calls=calls+1;return roll end
    assert(T.finish(p,s,w,'remove',1,{}));assert(calls==1)
    assert(#list==(roll<chance and 1 or 0))
    if #list==1 then assert(list[1]:getFullType()==dirty) end
    ZombRand=successfulRoll
   end
  end
 end)
 ZombRand=successfulRoll;assert(ok,err)
end)
test('each pressure-dressing piece rolls separately and repeated removal cannot reroll losses',function()
 local ok,err=pcall(function()
  local p,s,w,c,list=fixture({'Base.RippedSheets','Base.RippedSheets'});apply(p,s,w,'pressure')
  local calls=0;ZombRand=function(limit) assert(limit==100);calls=calls+1;return calls==1 and 49 or 50 end
  assert(T.finish(p,s,w,'remove',1,{}));assert(#list==1 and calls==2)
  assert(not T.finish(p,s,w,'remove',1,{}));T.apply(p,s,w,'remove',1,{clean=1})
  assert(#list==1 and calls==2)
 end)
 ZombRand=successfulRoll;assert(ok,err)
end)
test('stabilization scales with First Aid for non-limb fractures and casts remain limb-only',function()
 local savedRead=M.Native.read
 M.Native.read=function(part,name,...) if type(part)=='table' then return part[name](part,...) end return savedRead(part,name,...) end
 local ok,err=pcall(function()
 for _,index in ipairs({6,7,8,9,10}) do
  for _,level in ipairs({0,1,2,5,10}) do
   local p,s,w=fixture({},'fracture');w.part=index;w.nativeFracture=true
   p.getPerkLevel=function() return level end
   local part=p:getBodyDamage():getBodyParts():get(index)
   function part:setSplint(active,factor) self.active=active;self.factor=factor end
   T.apply(p,s,w,'stabilize',1,{materials={},clean=1})
   assert(part.active and math.abs(part.factor-(.25+level/4))<.0001)
   assert(not T.eligible(s,w,'support',true) and not T.eligible(s,w,'cast',true))
   local advice=M.recoveryAdvice(s,w)
   for _,text in ipairs(advice) do assert(text~=getText('UI_SM_162')) end
  end
 end
 for _,index in ipairs({0,1,2,3,4,5,11,12,13,14,15,16}) do
  local p,s,w=fixture({},'fracture');w.part=index;w.nativeFracture=true
  local part=p:getBodyDamage():getBodyParts():get(index)
  function part:setSplint(active,factor) self.factor=factor end
  T.apply(p,s,w,'stabilize',1,{materials={},clean=1})
  assert(part.factor==.1 and T.eligible(s,w,'support',true))
  w.supportType='Base.Splint';w.alignmentQuality=.8
  assert(T.eligible(s,w,'cast',true))
 end
 end)
 M.Native.read=savedRead;assert(ok,err)
end)
SandboxVars=saved.vars;addXp=saved.xp;M.OnlyCure=saved.bridge;ZombRand=saved.random
return results
