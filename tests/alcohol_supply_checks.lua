local M=SurvivorMedicine;local rows={};local serial=50100
local saved={xp=addXp,recipe=RecipeCodeOnTest,cell=getCell,fluids=Fluid,context=ISContextMenu,tip=ISToolTip,enabled=M.enabled};addXp=function() end
Fluid={Alcohol='RubbingAlcohol',Water='Water',TaintedWater='TaintedWater'};M.enabled=true
local function menu()
 local o={options={}}
 function o:addOption(name,...) local item={name=name,args={...}};self.options[#self.options+1]=item;return item end
 function o:addSubMenu(parent,child) parent.subMenu=child end
 return o
end
ISContextMenu={get=function() return menu() end,getNew=function() return menu() end}
ISToolTip={new=function() return {initialise=function() end} end}
RecipeCodeOnTest={hotFluidContainer=function(item,player)
 assert(player and player.getInventory,'hot-fluid predicate must receive its character')
 return item.hot==true
end}
local function test(name,fn) local ok,err=pcall(fn);rows[#rows+1]={name=name,passed=ok,error=not ok and tostring(err) or nil} end
local function fixture()
 serial=serial+1;local identity=serial;local list,data={},{};local c={}
 function c:getContainingItem() return nil end
 function c:getItems() return {size=function() return #list end,get=function(_,i) return list[i+1] end} end
 function c:contains(item) for _,v in ipairs(list) do if v==item then return true end end;return false end
 function c:Remove(item) for i,v in ipairs(list) do if item==v then table.remove(list,i);return end end end
 function c:AddItem(id)
  local item={data={},uses=1}
  function item:getFullType() return id end;function item:getModData() return self.data end
  function item:getContainer() return c:contains(self) and c or nil end
  function item:getFluidContainer() return self.fluid end
  function item:getTex() return 'texture:'..id end
  function item:getCurrentUses() return self.uses end
  function item:UseAndSync() self.uses=self.uses-1;if self.uses==0 then c:Remove(self) end end
  list[#list+1]=item;return item
 end
 local square={getX=function() return 0 end,getY=function() return 0 end,getZ=function() return 0 end,
  isSomethingTo=function() return false end,getObjects=function() return {size=function() return 1 end,
   get=function() return {isGenericCraftingSurface=function() return true end} end} end}
 getCell=function() return {getGridSquare=function() return square end} end
 local p={getInventory=function() return c end,getDescriptor=function() return {getID=function() return identity end} end,
  getPlayerNum=function() return identity end,getModData=function() return data end,getPerkLevel=function() return 4 end,
  isDead=function() return false end,getCurrentSquare=function() return square end,
  getBodyDamage=function() return {getBodyParts=function() return {get=function() return {setBandaged=function() end} end} end} end}
 local state=M.state(p);local w=M.add(state,'deep',0,1,M.now());state.examined[w.id]=M.now();w.contamination=.8
 return p,c,list,state,w
end
local function bottle(c,id,amount,strength,kind)
 local item=c:AddItem(id);local f={amount=amount,strength=strength or 0}
 function f:getAmount() return self.amount end
 function f:adjustAmount(value) self.amount=value end
 function f:getProperties() return {getAlcohol=function() return f.amount*f.strength end} end
 function f:contains(value) return kind~=nil and value==kind end
 function f:getPrimaryFluidAmount() return self.amount end
 item.fluid=f;return item,f
end
test('all eight vanilla spirits disinfect wounds and spend 0.15 L without deleting the bottle',function()
 for _,id in ipairs({'Brandy','Curacao','Gin','Rum','Scotch','Tequila','Vodka','Whiskey'}) do
  local p,c,list,s,w=fixture();local item,f=bottle(c,'Base.'..id,.5,.4)
  local ok,reason,plan=M.T.check(p,s,w,'disinfect',false);assert(ok,reason)
  assert(#plan==1 and plan[1].fluidAmount==.15 and plan[1].power==.4)
  assert(M.T.finish(p,s,w,'disinfect',.8,plan));assert(math.abs(f.amount-.35)<.000001 and c:contains(item))
  assert(w.contamination<.8 and not w.cavityClean)
 end
end)
test('topical alcohol checks actual concentration, exact vanilla volume gate and container refills',function()
 local p,c,list,s,w=fixture();local item,f=bottle(c,'Base.WaterBottle',.3,.4)
 assert(M.T.check(p,s,w,'disinfect',false))
 for _,strength in ipairs({0,.05,.12,.15,.16,.20,.39}) do f.strength=strength;assert(not M.T.check(p,s,w,'disinfect',false)) end
 f.strength=.4;f.amount=.15;assert(not M.T.check(p,s,w,'disinfect',false))
 f.amount=.1501;assert(M.T.check(p,s,w,'disinfect',false))
 f.amount=0;assert(not M.Care.alcoholEntry(item))
 local rubbing,rf=bottle(c,'Base.Disinfectant',1,.1,Fluid.Alcohol)
 assert(not M.T.check(p,s,w,'disinfect',false))
 rf.strength=1;local ok,_,plan=M.T.check(p,s,w,'disinfect',false);assert(ok and plan[1].fluidAmount==.05)
end)
test('refilled disinfectant bottles accept suitable spirits as well as rubbing alcohol',function()
 local p,c,list,s,w=fixture();local bottleItem,f=bottle(c,'Base.Disinfectant',.5,.4)
 local ok,reason,plan=M.T.check(p,s,w,'disinfect',false);assert(ok,reason)
 assert(plan[1].item==bottleItem and plan[1].fluidAmount==.15)
 assert(M.T.finish(p,s,w,'disinfect',1,plan) and math.abs(f.amount-.35)<.000001)
end)
test('reserved alcohol cannot be spent after dilution or partial emptying',function()
 local p,c,list,s,w=fixture();local item,f=bottle(c,'Base.Vodka',.3,.4)
 local plan=M.T.plan(p,'disinfect');f.strength=.2
 assert(not M.T.finish(p,s,w,'disinfect',1,plan) and f.amount==.3 and w.contamination==.8)
 f.strength=.4;f.amount=.1;assert(not M.T.consume(plan) and f.amount==.1)
end)
test('spirits cannot substitute for deep irrigation fluids or antibiotic culture disinfectant',function()
 local p,c,list,s,w=fixture();bottle(c,'Base.Whiskey',1,.4);c:AddItem('Base.Bandage')
 assert(not M.T.plan(p,'clean'))
end)
test('alcohol and hot water give supplies exactly the same disinfected preparation',function()
 local p,c,list=fixture();local a=c:AddItem('Base.Scalpel');local b=c:AddItem('Base.Bandage')
 local alcohol,f=bottle(c,'Base.Rum',.5,.4)
 local plan=M.Clinic.plan(p,a,'disinfect');assert(plan and plan[1].fluidAmount==.1)
 assert(M.T.consume(plan));assert(M.Clinic.apply(p,a,'disinfect',.8));assert(math.abs(f.amount-.4)<.000001 and c:contains(alcohol))
 local water,wf=bottle(c,'Base.WaterBottle',1,0,Fluid.Water);water.hot=true
 local hot=M.Clinic.plan(p,b,'sterilize');assert(hot and hot.water==water and hot.waterAmount==.5)
 assert(M.canSterilize(water,p));water.hot=false
 assert(not M.canSterilize(water,p) and not M.Clinic.plan(p,b,'sterilize'));water.hot=true
 assert(M.Clinic.apply(p,b,'sterilize',.8))
 local x,y=M.S.condition(a),M.S.condition(b)
 assert(x.state=='disinfected' and y.state==x.state and x.clean==1 and y.clean==1 and x.sterile and y.sterile)
 M.S.useTool(a);assert(not M.Clinic.plan(p,a,'disinfect') and not M.Clinic.plan(p,a,'sterilize'))
 assert(M.S.prepare(a,'wash') and M.Clinic.plan(p,a,'disinfect'))
end)
test('vanilla alcohol bandages and rags use the unified preparation and reusable rag receipt',function()
 local p,c,list,s,w=fixture();local rag=c:AddItem('Base.AlcoholRippedSheets')
 assert(M.S.preparable(rag) and M.S.condition(rag).sterile and M.S.condition(rag).state=='disinfected')
 local ok,_,plan=M.T.check(p,s,w,'ordinary',false);assert(ok)
 assert(M.T.finish(p,s,w,'ordinary',.8,plan) and w.dressing.sterile and w.dressing.capacity==1)
 local random=ZombRand;ZombRand=function() return 0 end
 local completed=M.T.finish(p,s,w,'remove',1,{});ZombRand=random;assert(completed);assert(list[1]:getFullType()=='Base.RippedSheetsDirty')
end)
test('supply menu groups alcohol and heat under one Disinfect heading',function()
 local p,c=fixture();local target=c:AddItem('Base.Needle');bottle(c,'Base.Vodka',1,.4)
 local water=bottle(c,'Base.WaterBottle',1,0,Fluid.Water);water.hot=true
 local context=ISContextMenu.get();M.Clinic.menu(context,p,target)
 local submenu
 for _,option in ipairs(context.options) do if option.name==getText('UI_SM_SupplyDisinfect') then submenu=option.subMenu end end
 assert(submenu and #submenu.options==2)
 assert(submenu.options[1].name==getText('UI_SM_WithAlcohol') and submenu.options[2].name==getText('UI_SM_WithHotWater'))
 for _,option in ipairs(submenu.options) do assert(not option.notAvailable and option.toolTip) end
end)
addXp=saved.xp;RecipeCodeOnTest=saved.recipe;getCell=saved.cell;Fluid=saved.fluids
ISContextMenu=saved.context;ISToolTip=saved.tip;M.enabled=saved.enabled
return rows
