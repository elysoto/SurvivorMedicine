-- Detached Java body-part tests; no running world or save.
local M=SurvivorMedicine;local W=M.NativeWounds
local player,part=SM_BRIDGE_PLAYER,SM_BRIDGE_PART
local oldSandbox=SandboxVars;SandboxVars={SurvivorMedicine={ExtendedInjuries=false}}
M.enabled=true;M.Native.install(player)
local s=M.state(player);local now=100
part:setFractureTime(40);part:setScratched(true,true)
local first=M.Native.read(part,'getScratchTime')
local before,imported=W.observePart(player,s,0,nil,now,false,.8)
assert(imported and #s.injuries==1 and s.injuries[1].kind=='scratch')
local scratch=s.injuries[1]
assert(math.abs(M.Native.read(part,'getScratchTime')-first)<.001 and scratch.nativeScale==first)
assert(math.abs(part:getScratchTime()-first)<.001)
assert(math.abs(M.Native.read(part,'getFractureTime')-40)<.001)
part:DamageUpdate()
local after,again=W.observePart(player,s,0,before,now+1,false,.8)
assert(not again and #s.injuries==1 and math.abs(M.Native.read(part,'getScratchTime')-first)<.001)
-- A native reset below the previous value after damage still represents a
-- second scratch, which must worsen the existing record, not replace it.
part:setScratchTime(2)
local repeated,didImport=W.observePart(player,s,0,after,now+2,true,.8)
assert(didImport and #s.injuries==1 and s.injuries[1]==scratch and scratch.severity>1)
assert(scratch.nativeScale>first and M.Native.read(part,'getScratchTime')>first)
part:setCut(true,true)
local withCut=W.observePart(player,s,0,repeated,now+3,true,.8)
assert(#s.injuries==2 and s.injuries[2].kind=='cut')
assert(s.injuries[1].dressing~=s.injuries[2].dressing)
assert(M.Native.read(part,'getScratchTime')>0 and M.Native.read(part,'getCutTime')>0)
assert(math.abs(M.Native.read(part,'getFractureTime')-40)<.001)
for _,w in ipairs(M.onPart(s,0)) do if M.catalog[w.kind].open then w.dressing={kind='ordinary',clean=1,saturation=0,security=1,itemType='Base.Bandage'} end end
M.T.syncBandage(player,s,0)
withCut=W.observePart(player,s,0,withCut,now+3.2,false,.8)
assert(M.Native.read(part,'bandaged') and #s.injuries==2 and s.injuries[1].dressing~=s.injuries[2].dressing)
for _,w in ipairs(M.onPart(s,0)) do if M.catalog[w.kind].open then w.dressing={kind='none',clean=1,saturation=0,security=1} end end
M.T.syncBandage(player,s,0)
withCut=W.observePart(player,s,0,withCut,now+3.4,false,.8)
assert(not M.Native.read(part,'bandaged') and #s.injuries==2)
-- A large native timer reduction without hit evidence is external healing.
local cut=s.injuries[2];local cutBefore=cut.progress
part:setCutTime(math.max(0,M.Native.read(part,'getCutTime')/2))
local healed=W.observePart(player,s,0,withCut,now+4,false,.8)
assert(#s.injuries==2 and cut.progress>cutBefore)
-- A newly embedded glass shard creates a deep wound without hiding the cut.
part:setDeepWoundTime(20);part:setHaveGlass(true)
local withGlass=W.observePart(player,s,0,healed,now+5,true,.8)
assert(#s.injuries==3 and s.injuries[3].kind=='deep' and s.injuries[3].retained and s.injuries[3].debris)
assert(M.Native.read(part,'haveGlass') and M.Native.read(part,'getDeepWoundTime')>0)
assert(M.Native.read(part,'getBleedingTime')==0 and math.abs(M.Native.read(part,'getFractureTime')-40)<.001)
-- A bullet is a distinct detailed wound even though Java shares a deep timer
-- with the already-present glass wound. Extracting it leaves glass intact.
part:setHaveBullet(true,0)
local withBullet=W.observePart(player,s,0,withGlass,now+5.2,true,.8)
if #s.injuries~=4 then error('unexpected injury count after bullet: '..tostring(#s.injuries)) end
assert(#s.injuries==4 and s.injuries[4].kind=='gunshot' and s.injuries[4].retained)
assert(M.Native.read(part,'haveGlass') and M.Native.read(part,'haveBullet'))
s.injuries[4].retained=false
withGlass=W.observePart(player,s,0,withBullet,now+5.4,false,.8)
assert(not M.Native.read(part,'haveBullet') and M.Native.read(part,'haveGlass'))
assert(M.Native.read(part,'getDeepWoundTime')>0 and #s.injuries==4)
-- Closing one gunshot must not erase a different, still-open deep wound.
local shot=s.injuries[4];shot.stages.close={quality=1}
local stitched=W.observePart(player,s,0,withGlass,now+5.5,false,.8)
assert(M.Native.read(part,'getDeepWoundTime')>0 and M.Native.read(part,'getStitchTime')>0)
stitched=W.observePart(player,s,0,stitched,now+5.6,false,.8)
assert(#s.injuries==4 and shot.stages.close)
shot.stages.close=nil
withGlass=W.observePart(player,s,0,stitched,now+5.7,false,.8)
assert(M.Native.read(part,'getDeepWoundTime')>0 and M.Native.read(part,'getStitchTime')==0 and #s.injuries==4)
-- Native local infection is imported once and cleared to avoid running two
-- bacterial models. Independent Knox infection remains intact.
part:SetInfected(true);M.Native.rawInfectionSetter(part,30)
local infectionSnapshot=W.observePart(player,s,0,withGlass,now+6,false,.8)
local infection=0;for _,w in ipairs(s.injuries) do infection=math.max(infection,w.infection or 0) end
assert(infection>=.3 and M.Native.read(part,'getWoundInfectionLevel')==0 and part:IsInfected())
-- Reconnect/load baseline must not reimport already-owned native clocks.
W.observePart(player,s,0,nil,now+7,false,.8)
assert(#s.injuries==4)
-- Exercise the per-player scan with real Java body parts and a distinct
-- damage-event sequence. It should not reimport stable native timers.
local oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
M.Compensation={events=setmetatable({},{__mode='k'})}
part:setCut(true,true)
local changed,events=W.observePlayer(player,s,now+8,.8)
assert(changed and #events==1 and events[1].part==0 and events[1].snapshot.cut>0)
assert(#s.injuries==1 and s.injuries[1].kind=='cut')
changed,events=W.observePlayer(player,s,now+9,.8)
assert(not changed and #events==0 and #s.injuries==1)
part:setCutTime(2);M.Compensation.events[player]=1
assert(W.observePlayer(player,s,now+10,.8) and #s.injuries==1 and s.injuries[1].severity>1)
W.forget(player)
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player)
part:setHaveBullet(true,0);part:setHaveGlass(true);part:setDeepWoundTime(20)
W.observePart(player,s,0,nil,now+11,true,.8)
local bullet,glass
for _,w in ipairs(s.injuries) do
 if w.kind=='gunshot' and w.retained and not w.debris then bullet=w end
 if w.kind=='deep' and w.retained and w.debris then glass=w end
end
assert(bullet and glass and #s.injuries==2)
assert(M.Native.read(part,'haveBullet') and M.Native.read(part,'haveGlass'))
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player)
part:setHaveBullet(true,0);part:setDeepWoundTime(20)
local bulletOnly=W.observePart(player,s,0,nil,now+12,true,.8)
local oldBullet=s.injuries[1];local priorSeverity=oldBullet.severity
part:setHaveGlass(true);part:setDeepWoundTime(25)
local both=W.observePart(player,s,0,bulletOnly,now+13,true,.8)
assert(#s.injuries==2 and oldBullet.severity==priorSeverity)
assert(s.injuries[2].kind=='deep' and s.injuries[2].debris)
assert(M.Native.read(part,'haveBullet') and M.Native.read(part,'haveGlass'))
-- External vanilla-style removal must stay removed while other debris remains.
part:setHaveBullet(false,0)
local withoutBullet=W.observePart(player,s,0,both,now+14,false,.8)
assert(not oldBullet.retained and s.injuries[2].retained)
assert(not M.Native.read(part,'haveBullet') and M.Native.read(part,'haveGlass'))
part:setHaveGlass(false)
W.observePart(player,s,0,withoutBullet,now+15,false,.8)
assert(not s.injuries[2].retained and not M.Native.read(part,'haveGlass'))
-- Exercise the production single-player importer, including its second poll.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local oldClient,oldServer,oldTime=isClient,isServer,getGameTime
isClient=function() return false end;isServer=function() return false end
getGameTime=function() return {getMultiplier=function() return .8 end} end
part:setScratched(true,true)
assert(M.importPart(player,s,0,now+16) and #s.injuries==1)
local liveTime=M.Native.read(part,'getScratchTime')
assert(liveTime>0)
M.importPart(player,s,0,now+17)
assert(#s.injuries==1 and M.Native.read(part,'getScratchTime')==liveTime)
-- Vanilla imposes a floor of 3 on an uncovered deep wound. It must not be
-- interpreted as a fresh injury once our own remaining severity drops below 3.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local deep=M.add(s,'deep',0,1,now+18);deep.nativeScale=40;deep.progress=.975
W.writeTimers(part,W.desired(s,0))
local prior=W.read(part);part:DamageUpdate()
assert(math.abs(M.Native.read(part,'getDeepWoundTime')-3)<.001)
local nextRead,added=W.observePart(player,s,0,prior,now+19,false,.8)
assert(not added and #s.injuries==1 and math.abs(M.Native.read(part,'getDeepWoundTime')-1)<.001)
part:DamageUpdate()
local again,addedAgain=W.observePart(player,s,0,nextRead,now+20,false,.8)
assert(not addedAgain and #s.injuries==1 and deep.severity==1)
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
part:setBurnTime(40);part:setNeedBurnWash(true)
assert(M.importPart(player,s,0,now+21))
local burn=s.injuries[1];assert(M.Native.read(part,'isNeedBurnWash'))
burn.burnWashReference=M.burnSeverity(burn);burn.contamination=0
M.importPart(player,s,0,now+22)
assert(not M.Native.read(part,'isNeedBurnWash'))
assert(math.abs(M.Native.read(part,'getLastTimeBurnWash')-burn.burnWashReference)<.001)
burn.burnWashReference=nil;burn.contamination=.7
M.importPart(player,s,0,now+23);assert(M.Native.read(part,'isNeedBurnWash'))
part:setNeedBurnWash(false)
M.importPart(player,s,0,now+24)
assert(not M.burnNeedsWash(burn) and burn.contamination==.24)
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo
s=M.state(player);part:setBurnTime(40);part:setNeedBurnWash(true)
assert(M.importPart(player,s,0,now+25) and #s.injuries==1 and s.injuries[1].kind=='burn')
-- Out-of-order server projection is not a second wound report, but a real
-- hit and a genuinely new wound type are still eligible for reporting.
local serverExpected=W.desired(s,0);local serverCurrent=W.read(part)
local older={}
for k,v in pairs(serverCurrent) do older[k]=v end
older.burn=0;older.burnWash=false
assert(not W.clientEvidence(older,serverCurrent,serverExpected,false,.8))
local injury={}
for k,v in pairs(serverCurrent) do injury[k]=v end
injury.scratch=12;injury.bleeding=5
local report=W.clientEvidence(serverCurrent,injury,serverExpected,true,.8)
assert(report and report.scratch==12 and report.bleeding==5)
local echo={};for k,v in pairs(report) do echo[k]=v end
echo.health=report.health-.05
assert(W.sameEvidence(report,echo))
echo.health=report.health-10;assert(W.sameEvidence(report,echo))
echo.scratch=echo.scratch+.1;assert(not W.sameEvidence(report,echo))
echo.scratch=report.scratch;echo.health=report.health-30;assert(not W.sameEvidence(report,echo))
assert(not W.clientEvidence(injury,injury,serverExpected,false,.8))
-- Vanilla closes a deep wound by clearing its deep timer and adding a stitch
-- timer. This must close the wound without marking it completely healed.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local stitchedWound=M.add(s,'deep',0,1,now+26)
M.importPart(player,s,0,now+26)
part:setStitched(true);part:setStitchTime(5)
M.importPart(player,s,0,now+27)
assert(stitchedWound.stages.close and stitchedWound.progress<.01)
assert(M.Native.read(part,'getDeepWoundTime')==0 and M.Native.read(part,'getStitchTime')>0)
stitchedWound.progress=.1;W.writeTimers(part,W.desired(s,0));local earlyPain=part:getPain()
stitchedWound.progress=.5;W.writeTimers(part,W.desired(s,0));local laterPain=part:getPain()
assert(laterPain<earlyPain and M.Native.read(part,'getStitchTime')>20)
W.projectOne(player,s,0);local priorProgress=stitchedWound.progress
part:setStitchTime(M.Native.read(part,'getStitchTime')+10)
M.importPart(player,s,0,now+27.5)
assert(math.abs(stitchedWound.progress-priorProgress-10/49)<.001)
-- The future server receipt path can install an already-imported report and
-- its observation baseline together, so its next poll cannot duplicate it.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local evidence=W.read(part);evidence.deep=20;evidence.bullet=true
W.importEvidence(player,s,0,evidence,now+28)
W.projectOne(player,s,0)
assert(#s.injuries==1 and s.injuries[1].kind=='gunshot' and M.Native.read(part,'haveBullet'))
assert(not W.observeOne(player,s,0,now+29,.8) and #s.injuries==1)
for _,w in ipairs(M.onPart(s,0)) do if M.catalog[w.kind].open then w.dressing={kind='ordinary',clean=1,saturation=0,security=1,itemType='Base.Bandage'} end end
W.projectOne(player,s,0);assert(M.Native.read(part,'bandaged'))
for _,w in ipairs(M.onPart(s,0)) do if M.catalog[w.kind].open then w.dressing={kind='none',clean=1,saturation=0,security=1} end end
W.projectOne(player,s,0);assert(not M.Native.read(part,'bandaged') and M.Native.read(part,'haveBullet'))
-- Wounds already have vanilla pain from their clocks; our burden should add
-- procedure pain only, without adding a second baseline wound-pain value.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local laceration=M.add(s,'cut',0,1,now+30);W.projectOne(player,s,0)
local burden={pain={},stiffness={}};M.applyBurden(player,s,burden)
assert(math.abs(part:getAdditionalPain())<.001 and part:getPain()>0)
laceration.treatmentPain=5;M.applyBurden(player,s,burden)
assert(math.abs(part:getAdditionalPain()-5)<.001)
-- Native bandage changes made by another mod must update the shared record;
-- a new wound underneath must not silently lose the existing dressing.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
part:setCut(true,true);M.importPart(player,s,0,now+31)
part:setBandaged(true,20,false,'Base.RippedSheets');M.importPart(player,s,0,now+32)
assert(s.injuries[1].dressing.kind=='ordinary' and s.injuries[1].dressing.itemType=='Base.RippedSheets')
part:setBandaged(false,0,false,nil);M.importPart(player,s,0,now+33)
assert(s.injuries[1].dressing.kind=='none')
part:setBandaged(true,20,false,'Base.RippedSheets');M.importPart(player,s,0,now+34)
part:setScratched(true,true);M.importPart(player,s,0,now+35)
assert(#s.injuries==2 and not M.Native.read(part,'bandaged'))
assert(s.injuries[1].dressing~=s.injuries[2].dressing and s.injuries[1].dressing.kind=='ordinary')
local sharedDressing=s.injuries[1].dressing;sharedDressing.clean=.8
s.injuries[2].dressing={kind='ordinary',clean=.8,saturation=0,security=1}
M.T.syncBandage(player,s,0)
M.importPart(player,s,0,now+36)
assert(math.abs(M.Native.read(part,'getBandageLife')-18)<.001)
part:setBandageLife(0);M.importPart(player,s,0,now+37)
assert(sharedDressing.clean==.25 and M.Native.read(part,'isBandageDirty'))
part:setBandageLife(20);M.importPart(player,s,0,now+38)
assert(sharedDressing.clean>.8 and not M.Native.read(part,'isBandageDirty'))
local beforeReset=M.resetGeneration(s,0);local otherReset=M.resetGeneration(s,1)
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo
assert(M.resetGeneration(s,0)==beforeReset+1 and M.resetGeneration(s,1)==otherReset)
-- An external reduction of Java's shared deep timer must not heal a second,
-- less-severe wound that happens to use that same native slot.
s=M.state(player);W.forget(player)
local smaller=M.add(s,'deep',0,1,now+39);smaller.progress=.5
local larger=M.add(s,'gunshot',0,1,now+39)
W.projectOne(player,s,0)
part:setDeepWoundTime(10);M.importPart(player,s,0,now+40)
assert(smaller.progress==.5 and math.abs(larger.progress-.75)<.001)
assert(math.abs(M.Native.read(part,'getDeepWoundTime')-20)<.001)
smaller.progress=0;larger.progress=0
assert(not M.Native.adjustTimer(s,0,'getDeepWoundTime',10))
assert(smaller.progress==0 and larger.progress==0)
-- Healing one injury must not remove a regional dressing still covering a
-- second wound, and the native projection must retain only that second wound.
local healing={injuries={},nextId=1,examined={},tourniquets={},blood=100,cells=100,
 sepsis=0,doses={},antibioticCourse=0,lastDose=-100000}
local firstHeal=M.add(healing,'scratch',0,1,now)
local remaining=M.add(healing,'cut',0,1,now)
remaining.dressing={kind='ordinary',clean=1,saturation=0,security=1}
local dressing=remaining.dressing;firstHeal.progress=1;remaining.progress=.2
M.step(healing,1,{now=now+1,strain=false,thirst=0,random=function() return 1 end})
assert(#healing.injuries==1 and healing.injuries[1]==remaining and remaining.dressing==dressing)
assert(W.desired(healing,0).cut>0 and W.desired(healing,0).scratch==0)
-- A second vehicle wound may have a custom duration. Merging it into an
-- existing wound must preserve both the prior recovery and the added work;
-- later ordinary injuries must likewise extend that custom-duration record.
local merged={injuries={},nextId=1,examined={}}
local original=M.add(merged,'scratch',0,1,now);original.progress=.5
local duration=M.catalog.scratch.days
local event={health=90,scratch=10,cut=0,bite=0,burn=0,deep=0,fracture=0,bleeding=0,stitch=0,
 infection=0,infected=false,bullet=false,glass=false,burnWash=false,covered=false,splint=false}
W.importEvidence(player,merged,0,event,now+1,{scratch=.1})
assert(#merged.injuries==1 and math.abs(original.recoveryDays-(duration+1))<.0001)
assert(math.abs(original.progress-(.5*duration/(duration+1)))<.0001)
local completed=original.progress*original.recoveryDays
W.importEvidence(player,merged,0,event,now+2)
assert(#merged.injuries==1 and math.abs(original.recoveryDays-(duration+1+duration*.6))<.0001)
assert(math.abs(original.progress*original.recoveryDays-completed)<.0001)
-- A bleeding-only native event on a fractured region must create an open
-- wound rather than attaching clotting to the fracture and erasing the bleed.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
part:setFractureTime(30);M.syncNativeFractures(player,s,now+41)
W.projectOne(player,s,0);part:setBleedingTime(5)
assert(M.importPart(player,s,0,now+42))
local fracture,bleedingWound
for _,injury in ipairs(M.onPart(s,0)) do
 if injury.kind=='fracture' then fracture=injury elseif injury.kind=='cut' then bleedingWound=injury end
end
assert(fracture and bleedingWound and M.bleedRate(bleedingWound,false,s)>0)
-- When an open wound already exists alongside a fracture, rebleeding belongs
-- to that wound, regardless of injury ordering.
bleedingWound.clot=1;W.projectOne(player,s,0);part:setBleedingTime(5)
assert(M.importPart(player,s,0,now+43) and bleedingWound.clot==0 and #M.onPart(s,0)==2)
-- An ordinary burn has no bleeding rate either, so it must not swallow
-- a separate native bleeding event on the same region.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
local burnOnly=M.add(s,'burn',0,1,now+44);W.projectOne(player,s,0);part:setBleedingTime(5)
assert(M.importPart(player,s,0,now+45))
local newCut
for _,injury in ipairs(M.onPart(s,0)) do if injury.kind=='cut' then newCut=injury end end
assert(burnOnly.bleed==0 and newCut and M.bleedRate(newCut,false,s)>0)
-- Vanilla keeps a healed fracture's splint so it can be removed and reused.
oldInfo=getPlayerInfoPanel;getPlayerInfoPanel=function() return nil end
part:RestoreToFullHealth();getPlayerInfoPanel=oldInfo;s=M.state(player);W.forget(player)
part:setFractureTime(30);part:setSplint(true,1);part:setSplintItem('Base.Splint')
M.syncNativeFractures(player,s,now+46)
part:setFractureTime(0);M.syncNativeFractures(player,s,now+47);M.reconcileHealedBandages(player,s)
assert(M.Native.read(part,'isSplint') and M.Native.read(part,'getSplintItem')=='Base.Splint')
assert(part:getSplintItem()=='Base.Splint' and #M.onPart(s,0)==0)
isClient, isServer, getGameTime=oldClient,oldServer,oldTime
SandboxVars=oldSandbox
SM_NATIVE_BRIDGE_TESTS_PASSED=true
