SM_CHALLENGE={}
local S=SM_CHALLENGE
local function dist(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
function S.wait(l,time) for i=1,math.ceil(time/.025) do l:update(.025) end end
function S.press(l,p)
 if l.work.kind=='control' and l.phase=='place' then p=l:controlHandle(l:targetAngle()) end
 if l.work.kind=='fracture' then l:turnTool(-l.toolAngle) end
 l:press(p.x,p.y)
end
function S.route(l,to)
 local unit=l.unit;to=to or 1
 local start=l.traceProgress or 0
 local count=math.max(8,math.ceil((to-start)*100))
 for i=1,count do
  if l.done or l.unit~=unit or not l.held then break end
  local t=start+(to-start)*i/count
  if l.work.kind=='reduce' then
   local wanted=SurvivorMedicine.P.reductionPoint(l.work,l.unit,t).angle
   l:turnTool(wanted-l.toolAngle)
   if l.force>.66 then
    l:release(l.mouse.x,l.mouse.y)
    for tick=1,100 do if l.force<=.40 then break end;l:update(.025) end
    assert(l.force<=.40,'traction did not ease');S.press(l,l.reductionPoint)
   end
   for tick=1,100 do if l.force>=.40 or not l.held then break end;l:update(.025) end
   assert(l.force>=.40 or not l.held,'traction did not build')
  end
  local p=l:route(t);l:move(p.x,p.y);l:update(.025)
 end
end
function S.move(l,a,b)
 local k=l.work.kind
 local traced=k=='suture' or k=='control' and l.phase=='ligate' or k=='repair' and l.phase=='secure' or k=='reduce'
  or k=='debride' and l.phase~='lift' or k=='dress' and l.unit>1 and l.unit<5 or k=='drain' and l.phase~='drain' or k=='isolate' and l.unit>1
 if traced and l.held and l.phase~='tension' then
  local best,to=math.huge,0
  for i=0,100 do local d=dist(l:route(i/100),b);if d<best then best,to=d,i/100 end end
  S.route(l,to);return
 end
 local count=math.max(1,math.ceil(dist(a,b)/.008))
 for i=1,count do l:move(a.x+(b.x-a.x)*i/count,a.y+(b.y-a.y)*i/count);l:update(.025) end
end
function S.tension(l)
 if SurvivorMedicine.P.timingKinds[l.work.kind] then
  local center=(l.tensionBand[1]+l.tensionBand[2])/2
  for i=1,1000 do
   if math.abs(l.tension-center)<.009 and l.tensionCooldown<=0 then assert(l:stopTension());return end
   l:update(.01)
  end
  error('timed knot never reached target')
 end
 local handle={x=.18+.64*l.tension,y=.86};S.press(l,handle)
 local target={x=.18+.64*(l.tensionBand[1]+l.tensionBand[2])/2,y=.86}
 S.move(l,handle,target);S.wait(l,l.work.kind=='test' and .65 or .4)
 l:release(target.x,target.y)
end
function S.explore(l)
 local a,b=l.points[1],l.points[2]
 S.press(l,a);local opening={x=a.x+(b.x-a.x)*.68,y=a.y+(b.y-a.y)*.68}
 S.move(l,a,opening);l:release(opening.x,opening.y);assert(l.phase=='inspect')
 for i=3,5 do
  S.press(l,l.points[i]);local timing=l.exploreTiming;assert(timing)
  for frame=1,300 do
   if timing.value>=timing.low and timing.value<=timing.high then break end
   l:update(.016)
  end
  assert(l:stopExploration())
 end
end
function S.repair(l)
 local a,b,c=l.points[1],l.points[2],l.points[3]
 S.press(l,a);S.move(l,a,b);l:release(b.x,b.y);assert(l.phase=='secure')
 S.press(l,c);S.route(l);l:release(b.x,b.y);assert(l.phase=='tension');S.tension(l)
end
function S.irrigate(l)
 local unit=l.unit
 for i,target in ipairs(l.points) do
  local dx,dy=-1,0
  for frame=1,4000 do
   if l.unit~=unit or l.done or l.blocked then return end
   if l.cleanLoads[i]<=0 then break end
   local offset=.012*math.sin(frame*.13)
   local x,y=target.x+dx*offset,target.y+dy*offset
   if l.cleanPressure<.48 and not l.held then l:press(x,y) end
   if l.cleanPressure>.61 and l.held then l:release(x,y) end
   l:move(x,y);l:update(.025)
  end
  assert(l.cleanLoads[i]<=0,'unclean target '..i)
 end
end
function S.drain(l)
 if l.unit<3 then
  S.press(l,l.points[1]);S.route(l)
  if l.phase=='drain' then
   for i=1,500 do
    if l.phase~='drain' or l.done then break end
    if not l.held and l.force<.45 then S.press(l,l.points[2]) end
    if l.held and l.force>.62 then l:release(l.mouse.x,l.mouse.y) end
    l:update(.025)
   end
  end
 else local a,b=l.points[1],l.points[2];S.press(l,a);S.move(l,a,b);l:release(b.x,b.y) end
end
