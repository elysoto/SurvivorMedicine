local M=SurvivorMedicine;local P=M.P;local S=SM_CHALLENGE;local rows={}
local function test(name,fn) local ok,err=pcall(fn);rows[#rows+1]={name=name,passed=ok,error=not ok and tostring(err) or nil} end
local function game(kind,seed,profile)
 local w={kind=kind,total=kind=='fracture' and 4 or kind=='dress' and 5 or kind=='suture' and 5 or kind=='debride' and 6 or 3,
  units={},paid={},faults={},seed=seed or 41,profile=profile or 'linear',joint='hip'}
 if kind=='isolate' then w.colonyLayout=P.newColonyLayout(seed or 41) end
 local l=P.Logic.new(w,{tolerance=.05,wobble=0,skill=4,preparation=.8},function(q)
  w.units[#w.units+1]={quality=q};return true
 end,function(n) local i=#w.units+1;w.faults[i]=(w.faults[i] or 0)+n end)
 return l,w
end
test('repair rejects same-position clicks, requires tissue translation and a real needle pass',function()
 local l,w=game('repair');local a,b=l.points[1],l.points[2]
 l:press(a.x,a.y);l:release(a.x,a.y);assert(l.phase=='place' and #w.units==0)
 S.repair(l);assert(#w.units==1 and w.units[1].quality>.85)
end)
test('exploration rejects over-retraction and cannot finish by quickly visiting inspection points',function()
 local l,w=game('explore');local a,b=l.points[1],l.points[2]
 S.press(l,a);S.move(l,a,b);l:release(b.x,b.y);assert(l.phase=='place' and w.faults[1])
 l:reset();S.press(l,l.points[1]);local p={x=l.points[1].x+(l.points[2].x-l.points[1].x)*.65,y=l.points[1].y}
 S.move(l,l.points[1],p);l:release(p.x,p.y);assert(l.phase=='inspect')
 S.press(l,l.points[3]);for i=3,5 do l:move(l.points[i].x,l.points[i].y) end
 assert(#w.units==0 and not l.covered[3] and not l.covered[4] and not l.covered[5])
 l:release(l.mouse.x,l.mouse.y);l:reset();S.explore(l);assert(#w.units==1)
end)
test('bleeding control requires jaw orientation and a continuously traced needle pass',function()
 local l,w=game('control');local p=l.points[1]
 l:press(p.x,p.y);assert(l.phase=='place')
 local wrong=l:controlHandle(l:targetAngle()+.8);l:press(wrong.x,wrong.y);assert(l.phase=='place' and w.faults[1])
 S.press(l,p);assert(l.phase=='ligate')
 S.press(l,l.points[2]);l:release(l.points[3].x,l.points[3].y);assert(l.phase=='ligate' and #w.units==0)
 S.press(l,l.points[2]);S.route(l);l:release(l.points[3].x,l.points[3].y);S.tension(l);assert(#w.units==1)
end)
test('short needle passes accept ordinary mouse steps without depending on event rate',function()
 local l,w=game('control');S.press(l,l.points[1]);S.press(l,l.points[2])
 for i=1,8 do local p=l:route(i/8);l:move(p.x,p.y);l:update(.025) end
 assert(l.needleReady and l.traceProgress>=.97)
 l:release(l.points[3].x,l.points[3].y);S.tension(l);assert(#w.units==1)
end)
test('sutures reject wide entry clicks, skipped needle paths and unstable knot releases',function()
 local l,w=game('suture');local a,b=l.points[1],l.points[2]
 l:press(a.x+l.hitRadius*1.5,a.y);assert(not l.held)
 S.press(l,a);l:release(b.x,b.y);assert(l.phase=='place' and #w.units==0)
 S.press(l,a);S.route(l);l:release(b.x,b.y);assert(l.phase=='tension')
 local target={x=.18+.64*(l.tensionBand[1]+l.tensionBand[2])/2,y=.86}
 S.press(l,{x=.18+.64*l.tension,y=.86});l:move(target.x,target.y);l:release(target.x,target.y)
 assert(#w.units==0);S.tension(l);assert(#w.units==1)
end)
test('partial debridement resists lifting and resumes the remaining boundary',function()
 local l,w=game('debride');S.press(l,l.points[1]);S.route(l,.4)
 l:release(l.mouse.x,l.mouse.y);assert(l.phase=='lift' and l.cutCompletion<.97)
 S.press(l,l.points[3]);l:move(l.points[3].x+.01,l.points[3].y)
 assert(l.phase=='place' and w.faults[1] and #w.units==0)
 S.press(l,l.traceTip);S.route(l);assert(l.phase=='lift' and l.cutCompletion>=.97)
 S.press(l,l.points[3]);S.move(l,l.points[3],l.points[4]);assert(#w.units==1)
end)
test('joint reduction requires traction and manual rotation without endpoint shortcuts',function()
 local l,w=game('reduce');S.press(l,l.reductionPoint)
 local p=l:route(.15);l:move(p.x,p.y);assert(l.traceProgress==0)
 l:release(l.mouse.x,l.mouse.y);l:reset();l:turnTool(l:targetAngle()-l.toolAngle);S.press(l,l.reductionPoint)
 S.route(l);assert(#w.units==1)
end)
test('fracture fragments snap to their visible targets without manual rotation',function()
 local l,w=game('fracture');local a,b=l.points[1],l.points[2]
 l:press(a.x,a.y);S.move(l,a,b);l:release(b.x+.035,b.y);assert(#w.units==1,'first snap')
 a,b=l.points[1],l.points[2];l:press(a.x,a.y);S.move(l,a,b);l:release(b.x,b.y+.09);assert(#w.units==1 and w.faults[2],'missed target')
 l:press(a.x,a.y);S.move(l,a,b);l:release(b.x,b.y);assert(#w.units==2,'retry')
end)
test('abscess drainage requires a complete incision and controlled pressure before dressing',function()
 local l,w=game('drain');S.drain(l);assert(#w.units==1)
 S.press(l,l.points[1]);S.route(l);assert(l.phase=='drain' and #w.units==1)
 S.wait(l,1);assert(l.drainProgress==0)
 S.drain(l);assert(#w.units==2);S.drain(l);assert(l.done and #w.units==3)
end)
test('irrigation sweeps freely between dirt without clicks or angle requirements',function()
 local l,w=game('clean');local p=l.points[1]
 S.press(l,p);l.cleanPressure=.5
 local before=p.x
 for i=1,8 do l:update(.025) end
 assert(p.x~=before)
 local other=#l.points;local dirt=l.points[other]
 l:move(dirt.x,dirt.y)
 local remaining=dirt.x;l:update(.025);assert(dirt.x~=remaining)
 l:release(dirt.x,dirt.y);remaining=dirt.x;l:update(.025);assert(dirt.x==remaining)
 S.irrigate(l);assert(#w.units==1)
end)

test('forceps rotation takes twice the pointer arc and retains the original hand tremor',function()
 local l=game('control');local target=l:targetAngle()
 local p=l:controlHandle(target+.2);l:move(p.x,p.y)
 assert(math.abs(l.toolAngle-target-.2)<.000001)
 local source=l.points[1]
 local dx,dy=p.x-source.x,p.y-source.y
 local length=math.sqrt(dx*dx+dy*dy)
 local expected=target-math.pi*.5+.4
 assert(math.abs(dx/length-math.cos(expected))<.000001 and math.abs(dy/length-math.sin(expected))<.000001)
 l.traits.wobble=.004;l.time=1;l.mouse={x=.55,y=.45};l:positionTip()
 assert(math.abs(l.tip.x-(.55+.004*math.sin(3.1)))<.000001)
end)
test('bleeding-control retries clear transient failure cues while preserving work penalties',function()
 local l,w=game('control');S.press(l,l.points[1]);S.press(l,l.points[2])
 local endPoint=l:route(1);l:move(endPoint.x+.04,endPoint.y+.04)
 assert(not l.held and l.traceProgress==0 and l.traceTip==nil and l.faultLock>0 and w.faults[1])
 local faults=w.faults[1];S.press(l,l.traceTip or l.points[2])
 assert(l.held and l.resistance==0 and l.contactLoad==0 and l.faultLock==0)
 assert(w.faults[1]==faults and l:controlMarkerState()=='good')
 S.route(l);l:release(l.points[3].x,l.points[3].y)
 assert(l.phase=='tension' and l.resistance==0 and l.faultLock==0)
 l.tension=l.tensionBand[1]-.01;assert(l:controlMarkerState()=='bad')
 l.tension=(l.tensionBand[1]+l.tensionBand[2])/2;l.stable=0;assert(l:controlMarkerState()=='good')
 l.stable=.3;assert(l:controlMarkerState()=='good')
end)

test('knot timing sweeps smoothly, widens with First Aid, and only commits on a valid stop',function()
 local novice,w=game('control');local expert=game('control')
 novice.phase='tension';expert.phase='tension';novice.traits.skill=0;expert.traits.skill=10
 novice.tensionClock=.1;expert.tensionClock=.1;novice:update(.1);expert:update(.1)
 assert(math.abs(novice.tension-.133)<.000001 and math.abs(expert.tension-.133)<.000001)
 local noviceBand,noviceGreen=P.timingZones(0,.5);local expertBand,expertGreen=P.timingZones(10,.5)
 assert(expertBand[2]-expertBand[1]>noviceBand[2]-noviceBand[1])
 assert(expertGreen[2]-expertGreen[1]>noviceGreen[2]-noviceGreen[1])
 assert(#w.units==0)
 novice.tensionClock=.99;novice:update(.1);assert(novice.tension<1 and novice.tension>.65)
 novice.tension=0;assert(not novice:stopTension() and w.faults[1])
 local faults=w.faults[1];assert(not novice:stopTension() and w.faults[1]==faults)
 for i=1,5 do novice:update(.1) end
 novice.tension=(novice.tensionBand[1]+novice.tensionBand[2])/2
 novice:press(.1,.1);assert(#w.units==1 and novice.phase=='place')
 assert(not novice:stopTension() and #w.units==1)
end)

test('incomplete needle releases restart at the original X and cannot pick up the abandoned position',function()
 local l,w=game('control');S.press(l,l.points[1]);local start=l:route(0)
 S.press(l,start);S.route(l,.5);local abandoned=l:route(.5);l:release(abandoned.x,abandoned.y)
 assert(l.phase=='ligate' and not l.held and l.traceProgress==0 and l.traceTip==nil and not l.needleReady)
 l:press(abandoned.x,abandoned.y);assert(not l.held)
 S.press(l,start);assert(l.held);S.route(l);l:release(l:route(1).x,l:route(1).y)
 assert(l.phase=='tension' and #w.units==0);S.tension(l);assert(#w.units==1)
end)

test('assay readings vary per batch and need a stable match with the bracket retained',function()
 local a,w=game('test',41);local b=game('test',42)
 assert(a.tensionBand[1]~=b.tensionBand[1]);local band=a.tensionBand[1]
 a:reset();assert(a.tensionBand[1]==band)
 S.tension(a);assert(#w.units==1)
end)
test('all six joints remain reducible through traction, alignment and seating',function()
 for _,joint in ipairs({'shoulder','hip','elbow','knee','wrist','ankle'}) do
  local l,w=game('reduce');w.joint=joint;l:reset()
  for unit=1,3 do l:turnTool(l:targetAngle()-l.toolAngle);S.press(l,l.reductionPoint);S.route(l);assert(#w.units==unit,joint..' unit '..unit) end
  assert(l.done)
 end
end)
return rows
