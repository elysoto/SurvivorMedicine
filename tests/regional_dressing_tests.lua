-- Detached actual-Kahlua checks, invoked by validate_mod.py.
local M=SurvivorMedicine
local function state()
 return {blood=100,cells=100,injuries={},nextId=1,sepsis=0,lastDose=-100000,
   doses={},antibioticCourse=0,examined={},tourniquets={}}
end
local function close(a,b) return math.abs(a-b)<1e-7 end
local s=state()
local cut=M.add(s,'cut',0,1,0)
cut.progress=.5;cut.clot=.7;cut.stages.close={quality=.7}
local again=M.add(s,'cut',0,1,5)
assert(again==cut and #s.injuries==1 and cut.severity==2 and close(cut.progress,.25))
assert(close(cut.bleed,.3) and cut.clot==0 and not cut.stages.close)
local prior=state()
local controlled=M.add(prior,'gunshot',0,1,0)
controlled.controlProgress=1;controlled.nativeScale=30;controlled.stages.control=true;controlled.stages.repair=true
controlled.repaired=true;controlled.procedures={control={},repair={}}
local originalRate=M.bleedRate(controlled,false,prior)
M.add(prior,'gunshot',0,1,1)
assert(controlled.controlProgress==.5 and controlled.nativeScale==70 and not controlled.stages.control and not controlled.stages.repair)
assert(not controlled.procedures.control and not controlled.procedures.repair)
assert(close(M.bleedRate(controlled,false,prior),originalRate+.75*M.location(0)))
local scratch=M.add(s,'scratch',0,1,5)
assert(#s.injuries==2 and scratch.dressing~=cut.dressing)
local dressing={kind='ordinary',clean=.9,saturation=0,security=1,itemType='Base.RippedSheets',
 materials={['Base.RippedSheets']=1},capacity=1}
cut.dressing=dressing
assert(not M.bandageView(s,0).bandaged)
local cutRate=M.bleedRate(cut,false,s);local scratchRate=M.bleedRate(scratch,false,s)
assert(close(scratchRate,math.max(0,M.unclottedBleed(scratch)-M.clotCapacity(scratch))))
M.step(s,1,{now=6,strain=false,cold=false,thirst=0,random=function() return 1 end})
assert(close(dressing.clean,.9-1/8640) and close(dressing.saturation,cutRate/12))
local legacy={injuries={{kind='cut',part=0,bleed=.15,dressing=dressing},
 {kind='scratch',part=0,bleed=.025,dressing=dressing}},dressings={[0]=dressing}}
M.bindDressings(legacy)
assert(legacy.dressings==nil and legacy.injuries[1].dressing==dressing
 and legacy.injuries[2].dressing.kind=='none')
local beforeNow,beforeSync,beforeXP,beforePerks,beforeRand=M.now,M.T.syncBandage,addXp,Perks,ZombRand
M.now=function() return 6 end;M.T.syncBandage=function() end;addXp=function() end
Perks={Doctor='Doctor'};ZombRand=function() return 0 end
local returned=0
local inv={AddItem=function(self,id) returned=returned+1;return {} end}
local actor={getPerkLevel=function() return 0 end,getInventory=function() return inv end}
M.patientByState[s]=actor
local ok,err=pcall(function()
 assert(M.T.apply(actor,s,scratch,'ordinary',1,{clean=1,materials={['Base.RippedSheets']=1},
   dressingType='Base.RippedSheets',capacity=1}))
 assert(M.bandageView(s,0).bandaged and cut.dressing==dressing and scratch.dressing~=dressing)
 assert(M.T.apply(actor,s,cut,'remove',1,{clean=1}))
 assert(cut.dressing.kind=='none' and scratch.dressing.kind=='ordinary' and returned==1)
 assert(not M.bandageView(s,0).bandaged)
end)
M.now,M.T.syncBandage,addXp,Perks,ZombRand=beforeNow,beforeSync,beforeXP,beforePerks,beforeRand
assert(ok,tostring(err))
-- Multiple detailed wound types map to vanilla's one slot per type. A
-- gunshot and a deep wound share its deep timer, without summing the timers.
local projection=state()
local deep=M.add(projection,'deep',2,1,0);deep.progress=.5
local shot=M.add(projection,'gunshot',2,1.5,0,{retained=true});shot.progress=.25
local bite=M.add(projection,'bite',2,1,0)
local fracture=M.add(projection,'fracture',2,1,0)
local native=M.NativeWounds.desired(projection,2)
assert(close(native.deep,45) and close(native.bite,40) and native.bullet and not native.glass)
shot.stages.close={quality=1};native=M.NativeWounds.desired(projection,2)
assert(close(native.deep,20) and close(native.stitch,13.25) and native.bullet)
shot.retained=false;native=M.NativeWounds.desired(projection,2)
assert(not native.bullet and close(native.deep,20))
local old={cut=50,deep=20,bullet=false,glass=false}
local change=M.NativeWounds.changes(old,{cut=49.999,deep=19.999,bullet=false},false,.8)
assert(not change.new.cut and not change.healed.cut)
change=M.NativeWounds.changes(old,{cut=18,deep=19.999,bullet=false},true,.8)
assert(change.new.cut==18 and not change.healed.cut)
change=M.NativeWounds.changes(old,{cut=18,deep=19.999,bullet=false},false,.8)
assert(change.healed.cut==18 and not change.new.cut)
change=M.NativeWounds.changes(old,{cut=49.999,deep=19.999,bullet=true},true,.8)
assert(change.bullet and not change.new.cut)
local reading={health=80,fracture=0,deep=20,scratch=0,cut=49.999,bite=0,burn=0,
 bleeding=0,stitch=0,infection=0,bullet=false,glass=false,infected=false,burnWash=false,
 covered=false,bandageLife=0,dirty=false,splint=false}
change=M.NativeWounds.changes(old,reading,false,.8)
assert(not M.NativeWounds.eventSnapshot(reading,change,false))
reading.bullet=true;change=M.NativeWounds.changes(old,reading,true,.8)
local incoming=M.NativeWounds.eventSnapshot(reading,change,false)
assert(incoming.bullet and incoming.deep==0 and incoming.cut==0)
reading.bullet=false;reading.stitch=25;change=M.NativeWounds.changes(old,reading,false,.8)
incoming=M.NativeWounds.eventSnapshot(reading,change,false)
assert(incoming.stitch==25 and incoming.cut==0)
SM_REGIONAL_DRESSING_TESTS_PASSED=true
