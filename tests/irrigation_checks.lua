local M=SurvivorMedicine
local function make(kind,skill,seed,part)
 local w={id=seed or 41,part=part or 0,kind=kind or 'deep',severity=1}
 local work=M.P.work(w,'clean');local score,faults=nil,0
 local l=M.P.Logic.new(work,{skill=skill or 0,tolerance=.035,wobble=0,preparation=.8},function(value) score=value;return false end,function(value) faults=faults+value end)
 return l,function() return score,faults end
end
local l=make();local last=#l.points;local p=l.points[last]
l:press(p.x,p.y);l.cleanPressure=.5
local before={x=p.x,y=p.y};l:update(.1)
assert((p.x~=before.x or p.y~=before.y) and l.cleanLoads[1]==1,'any dirt may be pushed first without moving the nozzle')
local first=l.points[1];l:move(first.x,first.y)
assert(l.held,'switching dirt must not require releasing')
local firstX,firstY=first.x,first.y;l:update(.1);assert(first.x~=firstX or first.y~=firstY)
local left,top=first.x,first.y;l:release(first.x,first.y);l:update(.1)
assert(first.x==left and first.y==top,'releasing stops dirt movement even while pressure remains')
for i,d in ipairs(l.cleanDebris) do assert(d.kind>=1 and d.kind<=3 and d.size>=.8 and d.size<=1.3) end
l=make();l:press(.05,.05);l.cleanPressure=.5;l:update(.1)
for _,load in ipairs(l.cleanLoads) do assert(load==1,'aiming away from all dirt cannot wash it') end
l=make();p=l.points[1];local debris=l.cleanDebris[1]
debris.limit=.2;l:press(p.x,p.y);l.cleanPressure=.5
local target=math.acos(M.clamp(debris.dx*(l.aspect or 1.7),-1,1));if debris.dy<0 then target=-target end
l.toolAngle=target+1;local oldAngle=l.toolAngle;local x,y=p.x,p.y;l:update(.025)
assert(math.cos(l.toolAngle-target)>math.cos(oldAngle-target),'syringe rotates smoothly toward the debris exit')
assert((p.x-x)*debris.dx+(p.y-y)*debris.dy>0 and l.cleanLoads[1]<1,'dirt moves outward and begins breaking up')
local experienced=make('deep',10);local novice=make('deep',0)
experienced:press(experienced.points[1].x,experienced.points[1].y);novice:press(novice.points[1].x,novice.points[1].y)
experienced:update(.1);novice:update(.1)
assert(math.abs(novice.cleanPressure-.18)<.000001 and math.abs(experienced.cleanPressure-.09)<.000001)
assert(experienced.cleanBand[1]<novice.cleanBand[1] and experienced.cleanBand[2]>novice.cleanBand[2])
local read;l,read=make();p=l.points[1];l:press(p.x,p.y);l.cleanPressure=.95;l:update(.1)
local _,faults=read();assert(faults>0 and l.cleanPenalty>0,'excessive pressure must reduce quality but still rinse')
local first=make('bite',0,42);local same=make('bite',0,42);local other=make('bite',0,43)
assert(#first.points==5 and first.points[1].x==same.points[1].x)
assert(first.points[1].x~=other.points[1].x or first.points[1].y~=other.points[1].y)
for _,kind in ipairs({'avulsion','gunshot','bite','deep','burn'}) do
 local game=make(kind)
 for _,target in ipairs(game.points) do
  if game.cleanBurn then assert(M.BurnCutting.contains(game.cleanBurn,target))
  else
   local shape=M.P.shape(game.work);local edge=M.P.woundAt(game.work,(target.y-shape.top)/(shape.bottom-shape.top))
   assert(target.x>=edge.left and target.x<=edge.right)
  end
 end
end
assert(M.P.count({severity=1},'clean')==1)
local legacy={id=73,part=0,kind='cut',severity=1,procedures={clean={kind='clean',total=6,units={{quality=.8}},paid={irrigation=1},faults={[1]=.3,[2]=.4}}}}
local resumed=M.P.work(legacy,'clean');assert(resumed.total==1 and #resumed.units==0 and resumed.paid.irrigation==1 and math.abs(resumed.faults[1]-.7)<.000001)
l,read=make()
local work=l.work;assert(work.total==1)
SM_CHALLENGE.irrigate(l)
for i,p in ipairs(l.points) do
 assert(l.cleanLoads[i]==0)
 assert(l.cleanDebris[i].travel<=.080001,'dirt breaks up after a short outward movement')
end
local score=read();assert(score and score>.9,'controlled pressure earns good quality')
for _,kind in ipairs({'avulsion','gunshot','bite','deep','burn'}) do
 for seed=1,12 do
  local game=make(kind,seed%11,seed)
  SM_CHALLENGE.irrigate(game)
  assert(game.cleanRunoff<=.0001,'all random exits must be reachable')
  for i,p in ipairs(game.points) do
   assert(game.cleanLoads[i]==0 and game.cleanDebris[i].travel<=.080001)
  end
 end
end
for seed=1,30 do
 local chest=make('burn',seed%11,seed,6)
 assert(chest.work.profile=='surface' and chest.cleanBurn and #chest.points==3)
 SM_CHALLENGE.irrigate(chest)
 assert(chest.cleanRunoff<=.0001 and chest.blocked,'chest burns must reach their completion callback')
end
return true
