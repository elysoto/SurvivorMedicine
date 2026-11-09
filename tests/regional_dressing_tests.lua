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
assert(close(M.bleedRate(controlled,false,prior),originalRate+.75))
local scratch=M.add(s,'scratch',0,1,5)
assert(#s.injuries==2 and scratch.dressing==cut.dressing)
local other=M.add(s,'burn',1,1,5)
assert(other.dressing~=cut.dressing)
local dressing={kind='ordinary',clean=.9,saturation=0,security=1,itemType='Base.RippedSheets',
 materials={['Base.RippedSheets']=1},capacity=1}
M.setDressing(s,0,dressing)
assert(cut.dressing==dressing and scratch.dressing==dressing)
local cutRate=M.bleedRate(cut,false,s);local scratchRate=M.bleedRate(scratch,false,s)
local unclotted=math.max(0,M.unclottedBleed(cut)-M.clotCapacity(cut))+
 math.max(0,M.unclottedBleed(scratch)-M.clotCapacity(scratch))
assert(close(cutRate+scratchRate,math.max(0,unclotted-.05)))
M.step(s,1,{now=6,strain=false,cold=false,thirst=0,random=function() return 1 end})
assert(close(dressing.clean,.9-1/1440))
assert(close(dressing.saturation,(cutRate+scratchRate)/12))
local function ordered(reverse)
 local value=state()
 local first=M.add(value,reverse and 'scratch' or 'cut',0,1,0)
 local second=M.add(value,reverse and 'cut' or 'scratch',0,1,0)
 local bandage={kind='ordinary',clean=1,saturation=0,security=1,capacity=1}
 M.setDressing(value,0,bandage)
 local result=M.step(value,1,{now=1,strain=false,cold=false,thirst=0,random=function() return 1 end})
 return result.loss,bandage.saturation
end
local lossA,saturationA=ordered(false);local lossB,saturationB=ordered(true)
assert(close(lossA,lossB) and close(saturationA,saturationB))
-- Network serialization copies tables by value; rebinding restores identity.
local copy={injuries={{kind='cut',part=0,dressing={kind='none'}},
 {kind='scratch',part=0,dressing={kind='none'}}},dressings={[0]=dressing}}
M.bindDressings(copy)
assert(copy.injuries[1].dressing==copy.dressings[0] and copy.injuries[2].dressing==copy.dressings[0])
-- Treating one wound applies/removes the same dressing for both, paying and
-- returning its material only once.
local beforeNow,beforeSync,beforeXP,beforePerks,beforeRand=M.now,M.T.syncBandage,addXp,Perks,ZombRand
M.now=function() return 6 end;M.T.syncBandage=function() end;addXp=function() end
Perks={Doctor='Doctor'};ZombRand=function() return 0 end
local returned=0
local inv={AddItem=function(self,id) returned=returned+1;return {} end}
local actor={getPerkLevel=function() return 0 end,getInventory=function() return inv end}
M.patientByState[s]=actor
local ok,err=pcall(function()
 assert(M.T.apply(actor,s,cut,'remove',1,{clean=1}))
 assert(cut.dressing==scratch.dressing and cut.dressing.kind=='none' and returned==1)
 assert(M.T.apply(actor,s,scratch,'ordinary',1,{clean=1,materials={['Base.RippedSheets']=1},
   dressingType='Base.RippedSheets',capacity=1}))
 assert(cut.dressing==scratch.dressing and cut.dressing.kind=='ordinary')
 assert(M.T.apply(actor,s,cut,'remove',1,{clean=1}))
 assert(returned==2 and cut.dressing.kind=='none' and scratch.dressing.kind=='none')
end)
M.now,M.T.syncBandage,addXp,Perks,ZombRand=beforeNow,beforeSync,beforeXP,beforePerks,beforeRand
assert(ok,tostring(err))
local remaining=s.dressings[0]
M.removeInjury(s,1);assert(s.dressings[0]==remaining)
M.removeInjury(s,1);assert(s.dressings[0]==nil)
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
