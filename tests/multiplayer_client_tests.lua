local M=SurvivorMedicine;local N=M.Net
local saved={isClient=isClient,isServer=isServer,getTimestampMs=getTimestampMs,getPlayerByOnlineID=getPlayerByOnlineID,sendClientCommand=sendClientCommand}
isClient=function() return true end;isServer=function() return false end
getTimestampMs=function() return SM_MP_CLOCK end
getPlayerByOnlineID=function(id) return SM_MP_PLAYERS[id] end
local sent={};sendClientCommand=function(player,module,command,args) sent[#sent+1]={command=command,args=args} end
local function test(name,fn)
 local ok,err=pcall(fn);SM_MP_RESULTS[#SM_MP_RESULTS+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local doctor=SM_MP_PLAYERS[101];local patient=SM_MP_PLAYERS[102]
doctor.isLocalPlayer=function() return true end
N.clients[0]={player=doctor,epoch='client-fixture'}
test('client accepts vessel-to-repair stage handoff without finishing the action',function()
 local switched,resets=0,0
 local work={kind='control',total=2,units={{quality=.8}}}
 local game={logic={reset=function() resets=resets+1 end},switchWork=function(self,nextWork)
  switched=switched+1;assert(nextWork.kind=='repair')
 end,recordQuality=function() error('stage transition is not a repair checkpoint') end}
 local action={character=doctor,key='repair',work=work,netToken='stage-test',game=game}
 N.checkpoint(action,.8)
 local request=sent[#sent];assert(request.command=='checkpoint' and request.args.step==2)
 N.onServer(N.module,'reply',{rid=request.args.rid,ok=true,committed=false,
  work={kind='repair',total=3,units={},paid={suture=1}}})
 assert(switched==1 and resets==1 and action.work==work and work.kind=='repair' and not action.committed)
end)
test('native bridge handshake routes injury observation without clearing clocks',function()
 local p=SM_MP_player(9800,'native-handshake');p.getPlayerNum=function() return 4 end
 p.isLocalPlayer=function() return true end
 local rid=N.request(p,'hello',{protocol=N.version})
 N.onServer(N.module,'reply',{rid=rid,ok=true,epoch='native-epoch',injurySeq=0,nativeBridge=true})
 assert(N.clients[4].nativeBridge and not N.clients[4].clientHealReset and N.clients[4].epoch=='native-epoch')
 N.mirrors[p.id]={epoch='native-epoch',received=SM_MP_CLOCK}
 local original=N.observeNative;local called=0
 N.observeNative=function(who,index) assert(who==p and index==0);called=called+1;return true end
 local ok,err=pcall(function() assert(M.importPart(p,M.state(p),0,M.now()) and called==1) end)
 N.observeNative=original;N.reset(p)
 assert(ok,tostring(err))
end)
test('candidate native observation queues a fresh injury once and ignores projection echoes',function()
 local p=SM_MP_player(9801,'native-observer');p.getPlayerNum=function() return 5 end
 p.isLocalPlayer=function() return true end
 N.clients[5]={player=p,epoch='native-fixture'};N.mirrors[p.id]={epoch='native-fixture',received=SM_MP_CLOCK,revision=1}
 local W=M.NativeWounds;local read,desired,nativeRead=W.read,W.desired,M.Native.read
 M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
 local current={health=100,scratch=0,cut=0,bite=0,burn=0,deep=0,bleeding=0,stitch=0,infection=0,
   bullet=false,glass=false,infected=false,burnWash=false,covered=false,bandageLife=0,dirty=false,splint=false}
 local expected={scratch=0,cut=0,bite=0,burn=0,deep=0,stitch=0,bullet=false,glass=false}
 W.read=function() return N.copy(current) end;W.desired=function() return N.copy(expected) end
 local state=M.state(p)
 local oldClock=SM_MP_CLOCK
 local ok,err=pcall(function()
  assert(not N.observeNative(p,0,state))
  current.scratch=12;current.bleeding=5;current.health=99
  assert(N.observeNative(p,0,state) and #N.clients[5].nativePending==1)
  assert(not N.observeNative(p,0,state) and #N.clients[5].nativePending==1)
  SM_MP_CLOCK=SM_MP_CLOCK+600;N.mirrors[p.id].revision=2;N.flushNative(p,state,SM_MP_CLOCK)
  assert(#p.data.SM_NativeOutbox==1 and #N.clients[5].nativePending==0)
  current.cut=20;assert(N.observeNative(p,0,state))
  expected.cut=20;SM_MP_CLOCK=SM_MP_CLOCK+600;N.mirrors[p.id].revision=3;N.flushNative(p,state,SM_MP_CLOCK)
  assert(#p.data.SM_NativeOutbox==1 and #N.clients[5].nativePending==0)
  current.burn=30;current.health=98;assert(N.observeNative(p,0,state))
  local event=N.clients[5].nativePending[1]
  N.clients[5].nativeReceipts={{id=1,part=0,snapshot=N.copy(event.snapshot)}}
  SM_MP_CLOCK=SM_MP_CLOCK+600;N.mirrors[p.id].revision=4;N.flushNative(p,state,SM_MP_CLOCK)
  assert(#p.data.SM_NativeOutbox==1 and #N.clients[5].nativePending==0)
  current.deep=25;current.health=97;assert(N.observeNative(p,0,state))
  state.nativeResets={[0]=1};SM_MP_CLOCK=SM_MP_CLOCK+600;N.mirrors[p.id].revision=5
  N.flushNative(p,state,SM_MP_CLOCK)
  assert(#p.data.SM_NativeOutbox==1 and #N.clients[5].nativePending==0)
 end)
 W.read,W.desired,M.Native.read=read,desired,nativeRead;SM_MP_CLOCK=oldClock;N.reset(p)
 assert(ok,tostring(err))
end)
test('client reports new native fractures once without reporting ordinary healing',function()
 local p=SM_MP_player(9805,'client-fracture');p.getPlayerNum=function() return 9 end;p.isLocalPlayer=function() return true end
 N.clients[9]={player=p,epoch='fracture-epoch',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='fracture-epoch',received=SM_MP_CLOCK,revision=0}
 local W=M.NativeWounds;local read,desired,nativeRead=W.read,W.desired,M.Native.read
 local current={health=100,scratch=0,cut=0,bite=0,burn=0,deep=0,bleeding=0,stitch=0,infection=0,
  bullet=false,glass=false,infected=false,burnWash=false,covered=false,bandageLife=0,dirty=false,splint=false}
 W.read=function() return N.copy(current) end;W.desired=function() return {} end
 M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
 local state=M.state(p);local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  N.observeNative(p,0,state);local before=#sent
  part:setFractureTime(40);N.observeNative(p,0,state)
  assert(#sent==before+1 and sent[#sent].command=='injury' and sent[#sent].args.snapshot.fractureUpdate==40)
  part:setFractureTime(39);N.observeNative(p,0,state);assert(#sent==before+1)
  part:setFractureTime(50);N.observeNative(p,0,state)
  assert(#sent==before+2 and sent[#sent].args.snapshot.fractureUpdate==50)
 end)
 W.read,W.desired,M.Native.read=read,desired,nativeRead;N.reset(p);assert(ok,tostring(err))
end)
test('remote fracture readers see the authoritative mirrored timer and support',function()
 local w={nativeInitial=40,progress=.25,supported=true,nativeSupportFactor=.1,nativeSupportItem='Base.RippedSheets'}
 assert(M.Native.remoteFracture('getFractureTime',0,w)==30)
 assert(M.Native.remoteFracture('getFractureTime',35,w)==30)
 assert(M.Native.remoteFracture('isSplint',false,w))
 assert(M.Native.remoteFracture('getSplintFactor',0,w)==.1)
 assert(M.Native.remoteFracture('getSplintItem',nil,w)=='Base.RippedSheets')
 w.supported=false
 assert(not M.Native.remoteFracture('isSplint',true,w) and M.Native.remoteFracture('getSplintFactor',1,w)==0)
end)
test('server heal clears an unchanged confirmed fracture but preserves a changed one',function()
 for number,mode in ipairs({'unchanged','timer','write','event','pending','forgotten-event'}) do
  local p=SM_MP_player(9808+number,'reset-fracture');p.getPlayerNum=function() return 11+number end;p.isLocalPlayer=function() return true end
  N.clients[p:getPlayerNum()]={player=p,epoch='reset-fracture',injurySeq=0,nativeBridge=true}
  N.mirrors[p.id]={epoch='reset-fracture',received=SM_MP_CLOCK,revision=0}
  local nativeRead=M.Native.read
  M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
  local state=M.state(p);local w=M.add(state,'fracture',0,1,0);w.nativeFracture=true;w.nativeInitial=40
  local packet=N.copy(state);local healed=N.copy(state);healed.injuries={};healed.nativeResets={[0]=1}
  local part=p:getBodyDamage():getBodyParts():get(0)
  local ok,err=pcall(function()
   if mode=='forgotten-event' then M.Compensation.noteDamage(p) end
   N.onServer(N.module,'state',{patient=p.id,epoch='reset-fracture',revision=1,injurySeq=0,character='fracture',state=packet})
   assert(part:getFractureTime()==40)
   if mode=='timer' then part:setFractureTime(39) end
   if mode=='write' then M.Native.fractureWrites[part]=(M.Native.fractureWrites[part] or 0)+1 end
   if mode=='event' then M.Compensation.events[p]=(M.Compensation.events[p] or 0)+1 end
   if mode=='pending' then N.clients[p:getPlayerNum()].nativePending={{part=0}} end
   if mode=='forgotten-event' then M.Compensation.forget(p);M.Compensation.noteDamage(p) end
   N.onServer(N.module,'state',{patient=p.id,epoch='reset-fracture',revision=2,injurySeq=0,character='fracture',state=healed})
   assert(part:getFractureTime()==(mode=='unchanged' and 0 or (mode=='timer' and 39 or 40)))
  end)
  M.Native.read=nativeRead;N.reset(p);assert(ok,tostring(err))
 end
end)
test('server-created fracture reaches local native state without erasing a newer injury',function()
 local p=SM_MP_player(9806,'server-fracture');p.getPlayerNum=function() return 10 end;p.isLocalPlayer=function() return true end
 N.clients[10]={player=p,epoch='fracture-server',injurySeq=0,nativeBridge=true,nativeParts={[0]={fractureObserved=0}}}
 N.mirrors[p.id]={epoch='fracture-server',received=SM_MP_CLOCK,revision=0}
 local nativeRead=M.Native.read
 M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
 local state=M.state(p);local wound=M.add(state,'fracture',0,1,0);wound.nativeFracture=true;wound.nativeInitial=40
 local server=N.copy(state);local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  N.onServer(N.module,'state',{patient=p.id,epoch='fracture-server',revision=1,injurySeq=0,character='fracture',state=server})
  assert(part:getFractureTime()==40 and N.clients[10].nativeParts[0].fractureObserved==40)
  part:setFractureTime(60)
  N.onServer(N.module,'state',{patient=p.id,epoch='fracture-server',revision=2,injurySeq=0,character='fracture',state=server})
  assert(part:getFractureTime()==60)
 end)
 M.Native.read=nativeRead;N.reset(p);assert(ok,tostring(err))
end)
test('fracture preserved after a server reset is reported under the new generation',function()
 local p=SM_MP_player(9815,'preserved-fracture');p.getPlayerNum=function() return 16 end;p.isLocalPlayer=function() return true end
 N.clients[16]={player=p,epoch='preserved-fracture',injurySeq=0,nativeBridge=true,nativeParts={}}
 N.mirrors[p.id]={epoch='preserved-fracture',received=SM_MP_CLOCK,revision=0}
 local W=M.NativeWounds;local read,desired,nativeRead=W.read,W.desired,M.Native.read
 M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
 W.read=function() return {health=100,scratch=0,cut=0,bite=0,burn=0,deep=0,bleeding=0,stitch=0,infection=0,
  bullet=false,glass=false,infected=false,burnWash=false,covered=false,bandageLife=0,dirty=false,splint=false} end
 W.desired=function() return {} end
 local state=M.state(p);local w=M.add(state,'fracture',0,1,0);w.nativeFracture=true;w.nativeInitial=40
 local original=N.copy(state);local healed=N.copy(state);healed.injuries={};healed.nativeResets={[0]=1}
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  N.onServer(N.module,'state',{patient=p.id,epoch='preserved-fracture',revision=1,injurySeq=0,character='fracture',state=original})
  N.clients[16].nativeParts[0]={fractureObserved=40}
  part:setFractureTime(39)
  N.onServer(N.module,'state',{patient=p.id,epoch='preserved-fracture',revision=2,injurySeq=0,character='fracture',state=healed})
  local count=#sent;N.observeNative(p,0,M.state(p))
  assert(#sent==count+1 and sent[#sent].args.generation==1 and sent[#sent].args.snapshot.fractureUpdate==39)
 end)
 W.read,W.desired,M.Native.read=read,desired,nativeRead;N.reset(p);assert(ok,tostring(err))
end)
test('pending infection healing does not affect newly injured or worsened tissue',function()
 local p=SM_MP_player(9891,'infection-client');p.getPlayerNum=function() return 47 end;p.isLocalPlayer=function() return true end
 N.clients[47]={player=p,epoch='infection-client',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='infection-client',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local wound=M.add(state,'cut',0,1,0);wound.infection=.8
 local before=N.copy(state);local targets=M.Native.infectionTargets(state,0)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  M.Native.adjustInfection(state,0,-20,targets);N.reportInfectionReduction(p,0,part,-20,targets)
  local added=M.add(before,'bite',0,1,0);added.infection=.9
  N.onServer(N.module,'state',{patient=p.id,epoch='infection-client',revision=1,injurySeq=0,character='infection',state=before})
  assert(math.abs(M.find(M.state(p),wound.id).infection-.6)<.001 and M.find(M.state(p),added.id).infection==.9)
  before.injuries[1].infection=.95
  N.onServer(N.module,'state',{patient=p.id,epoch='infection-client',revision=2,injurySeq=0,character='infection',state=before})
  assert(M.find(M.state(p),wound.id).infection==.95)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending external timer healing survives state refresh and is not applied twice',function()
 local p=SM_MP_player(9802,'timer-adjustment');p.getPlayerNum=function() return 6 end
 p.isLocalPlayer=function() return true end
 N.clients[6]={player=p,epoch='timer-epoch',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='timer-epoch',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local w=M.add(state,'cut',0,1,0);local base=N.copy(state)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  assert(M.Native.adjustTimer(state,0,'getCutTime',10) and w.progress==.25)
  N.reportTimerAdjustment(p,0,part,'getCutTime',10,w.id,w.nativeScale or 40*w.severity)
  N.onServer(N.module,'state',{patient=p.id,epoch='timer-epoch',revision=1,injurySeq=0,character='timer',state=base})
  assert(math.abs(M.state(p).injuries[1].progress-.25)<.001)
  local accepted=N.copy(base);accepted.injuries[1].progress=.25
  N.onServer(N.module,'state',{patient=p.id,epoch='timer-epoch',revision=2,injurySeq=1,character='timer',state=accepted})
  assert(math.abs(M.state(p).injuries[1].progress-.25)<.001 and p.data.SM_TimerAdjustments[1]==nil)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('reset discards pending adjustments from the previous injury generation',function()
 local p=SM_MP_player(9807,'reset-adjustments');p.getPlayerNum=function() return 11 end;p.isLocalPlayer=function() return true end
 N.clients[11]={player=p,epoch='reset-adjustments',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='reset-adjustments',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local w=M.add(state,'cut',0,1,0);w.contamination=.8;w.infection=.5
 local incoming=N.copy(state);incoming.nativeResets={[0]=1}
 p.data.SM_InfectionAdjustments={[1]={part=0,delta=-.4,generation=0}}
 p.data.SM_TimerAdjustments={[2]={part=0,getter='getCutTime',delta=10,generation=0}}
 p.data.SM_NativeEffects={[3]={part=0,effect='plantain',value=10,generation=0}}
 local ok,err=pcall(function()
  N.onServer(N.module,'state',{patient=p.id,epoch='reset-adjustments',revision=1,injurySeq=0,character='reset',state=incoming})
  assert(M.state(p).injuries[1].progress==0)
  assert(p.data.SM_InfectionAdjustments[1]==nil and p.data.SM_TimerAdjustments[2]==nil and p.data.SM_NativeEffects[3]==nil)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending timer healing never moves to a newer wound sharing its clock',function()
 local p=SM_MP_player(9880,'timer-target');p.getPlayerNum=function() return 45 end;p.isLocalPlayer=function() return true end
 N.clients[45]={player=p,epoch='timer-target',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='timer-target',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local original=M.add(state,'cut',0,1,0);local base=N.copy(state)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  assert(M.Native.adjustTimer(state,0,'getCutTime',10));N.reportTimerAdjustment(p,0,part,'getCutTime',10,original.id,original.nativeScale or 40*original.severity)
  local newer=M.add(base,'avulsion',0,2,0)
  N.onServer(N.module,'state',{patient=p.id,epoch='timer-target',revision=1,injurySeq=0,character='timer',state=base})
  assert(M.find(M.state(p),original.id).progress==0 and M.find(M.state(p),newer.id).progress==0)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending timer healing cannot erase a newer hit merged into the same wound',function()
 local p=SM_MP_player(9881,'timer-merged');p.getPlayerNum=function() return 46 end;p.isLocalPlayer=function() return true end
 N.clients[46]={player=p,epoch='timer-merged',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='timer-merged',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local original=M.add(state,'cut',0,1,0);local base=N.copy(state)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  assert(M.Native.adjustTimer(state,0,'getCutTime',10));N.reportTimerAdjustment(p,0,part,'getCutTime',10,original.id,40)
  local merged=M.add(base,'cut',0,1,1);local progress=merged.progress
  N.onServer(N.module,'state',{patient=p.id,epoch='timer-merged',revision=1,injurySeq=0,character='timer',state=base})
  assert(M.find(M.state(p),original.id).progress==progress)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending bathing effects survive refresh until acknowledged',function()
 local p=SM_MP_player(9803,'bath-adjustment');p.getPlayerNum=function() return 7 end;p.isLocalPlayer=function() return true end
 N.clients[7]={player=p,epoch='bath-epoch',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='bath-epoch',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local w=M.add(state,'burn',0,1,0);w.contamination=.8;local base=N.copy(state)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  local targets=M.nativeEffectTargets(state,0,'burnClean');assert(M.applyNativeEffect(state,0,'burnClean',0,M.now(),targets));N.reportNativeEffect(p,0,part,'burnClean',0,targets)
  N.onServer(N.module,'state',{patient=p.id,epoch='bath-epoch',revision=1,injurySeq=0,character='bath',state=base})
  assert(M.state(p).injuries[1].contamination==.24)
  local accepted=N.copy(base);accepted.injuries[1].contamination=.24
  N.onServer(N.module,'state',{patient=p.id,epoch='bath-epoch',revision=2,injurySeq=1,character='bath',state=accepted})
  assert(M.state(p).injuries[1].contamination==.24 and p.data.SM_NativeEffects[1]==nil)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending burn washing cannot clean new or newly dirtied tissue',function()
 local p=SM_MP_player(9892,'burn-target');p.getPlayerNum=function() return 48 end;p.isLocalPlayer=function() return true end
 N.clients[48]={player=p,epoch='burn-target',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='burn-target',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local wound=M.add(state,'burn',0,1,0);wound.contamination=.5
 local base=N.copy(state);local targets=M.nativeEffectTargets(state,0,'burnClean')
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  M.applyNativeEffect(state,0,'burnClean',0,M.now(),targets);N.reportNativeEffect(p,0,part,'burnClean',0,targets)
  base.injuries[1].contamination=.8
  N.onServer(N.module,'state',{patient=p.id,epoch='burn-target',revision=1,injurySeq=0,character='burn',state=base})
  assert(M.find(M.state(p),wound.id).contamination==.8)
  base.injuries[1].contamination=.5;M.add(base,'burn',0,1,1)
  N.onServer(N.module,'state',{patient=p.id,epoch='burn-target',revision=2,injurySeq=0,character='burn',state=base})
  assert(M.find(M.state(p),wound.id).contamination==.5)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
test('pending burn cleaning and timer healing replay in original order',function()
 local p=SM_MP_player(9804,'ordered-bath');p.getPlayerNum=function() return 8 end;p.isLocalPlayer=function() return true end
 N.clients[8]={player=p,epoch='ordered-bath',injurySeq=0,nativeBridge=true}
 N.mirrors[p.id]={epoch='ordered-bath',received=SM_MP_CLOCK,revision=0}
 local state=M.state(p);local wound=M.add(state,'burn',0,1,0);wound.contamination=.8;local base=N.copy(state)
 local part=p:getBodyDamage():getBodyParts():get(0)
 local ok,err=pcall(function()
  local targets=M.nativeEffectTargets(state,0,'burnClean');assert(M.applyNativeEffect(state,0,'burnClean',0,M.now(),targets));N.reportNativeEffect(p,0,part,'burnClean',0,targets)
  assert(M.Native.adjustTimer(state,0,'getBurnTime',10));N.reportTimerAdjustment(p,0,part,'getBurnTime',10,wound.id,wound.nativeScale or 40*wound.severity)
  N.onServer(N.module,'state',{patient=p.id,epoch='ordered-bath',revision=1,injurySeq=0,character='bath',state=base})
  local current=M.state(p).injuries[1]
  assert(math.abs(current.progress-.25)<.001 and math.abs(current.burnWashReference-40)<.001)
 end)
 N.reset(p);assert(ok,tostring(err))
end)
local w=M.add(M.state(patient),'cut',0,1,0);local work=M.P.work(w,'close')
local resets,animations,stopped,ratings=0,0,0,0
local action={character=doctor,patient=patient,id=w.id,key='close',work=N.copy(work),netToken='test-token'}
action.game={recordQuality=function() ratings=ratings+1 end,logic={reset=function() resets=resets+1 end},startSutureFinish=function() animations=animations+1 end}
function action:forceStop() stopped=stopped+1 end
local rid
test('client checkpoint waits for authority before saving or advancing',function()
 assert(N.checkpoint(action,.8)==nil)
 assert(action.netPending and #action.work.units==0 and #work.units==0 and resets==0 and ratings==0)
 assert(sent[#sent].command=='checkpoint');rid=sent[#sent].args.rid
 local logic={commit=function() return nil end}
 M.P.Logic.accept(logic,.8)
 assert(logic.pending and logic.blocked)
end)
test('authority acknowledgement advances one visual checkpoint exactly once',function()
 local accepted=N.copy(work);accepted.units[1]={quality=.8}
 local packet={rid=rid,ok=true,work=accepted,committed=false}
 N.onServer(N.module,'reply',packet)
 assert(not action.netPending and #action.work.units==1 and resets==1 and animations==1)
 N.onServer(N.module,'reply',packet)
 assert(resets==1 and animations==1 and ratings==1)
end)
test('tissue repair acknowledgement animates the finished stitch',function()
 local repair={character=doctor,patient=patient,key='repair',work={kind='repair',units={}},netToken='repair-token'}
 local animated=0
 repair.game={recordQuality=function() end,logic={reset=function() end},startSutureFinish=function(_,unit) assert(unit==1);animated=animated+1 end}
 N.checkpoint(repair,.8)
 local request=sent[#sent].args.rid
 N.onServer(N.module,'reply',{rid=request,ok=true,work={kind='repair',units={{quality=.8}}},committed=false})
 assert(animated==1 and not repair.netPending)
end)
test('only the matching active action responds to cancellation',function()
 M.runtimeFor(doctor).treatmentAction=action
 N.onServer(N.module,'cancel',{token='other-token',reason='interrupted'});assert(stopped==0)
 N.onServer(N.module,'cancel',{token=action.netToken,reason='interrupted'});assert(stopped==1)
end)
test('respawn clears stale sessions and makes a saved injury outbox retryable',function()
 doctor:getModData().SM_NativeOutbox={{sequence=9,sending=true,snapshot={}}}
 N.reset(doctor)
 assert(N.clients[0]==nil and not doctor:getModData().SM_NativeOutbox[1].sending)
end)
test('waiting minigame checkpoint survives UI updates and resumes after acknowledgement',function()
 local stopped=0;local previous=ISCollapsableWindow.update;ISCollapsableWindow.update=function() end
 local game={last=SM_MP_CLOCK,work={kind='close'},logic={blocked=true,pending=true,update=function() end},
  actionOwner={finished=false,forceStop=function() stopped=stopped+1 end},
  paused=function() return false end,hasFinishAnimation=function() return false end,
  updateExploration=function() end,updateSuturing=function() end,updateReduction=function() end,updateQuality=function() end}
 M.ProcedureGame.update(game);local waiting=stopped
 game.logic.pending=nil;M.ProcedureGame.update(game)
 ISCollapsableWindow.update=previous
 assert(waiting==0 and stopped==1,'pending acknowledgements must not cancel; actual failures must cancel')
end)

test('loose culture update refreshes the matching world item without replacing it',function()
 local previous=getCell;local a={SM_Batch={phase='growing',progress=0}};local b={SM_Batch={phase='growing',progress=0}}
 local function item(id,data) return {getID=function() return id end,getModData=function() return data end,
  setName=function() end,setCustomName=function() end,setTexture=function() end} end
 local other,target=item(5000,a),item(5001,b)
 getCell=function() return {getGridSquare=function() return {getWorldObjects=function() return {
  size=function() return 2 end,get=function(_,i) return {getItem=function() return i==0 and other or target end} end} end} end} end
 N.onServer(N.module,'culture',{x=1,y=2,z=0,item=5001,batch={phase='grown',progress=1440}})
 getCell=previous
 assert(a.SM_Batch.phase=='growing' and b.SM_Batch.phase=='grown' and b.SM_Batch.progress==1440)
end)

test('treatment requested before handshake fails without leaving a pending request',function()
 N.reset(doctor);local received
 local rid=N.request(doctor,'begin',{},function(result) received=result end)
 assert(rid==nil and received and not received.ok and received.reason=='unavailable')
 for _,pending in pairs(N.pending) do assert(pending.command~='begin') end
end)



test('stalled handshake has one pending request and bounded retries',function()
 N.reset(doctor);N.clientTick(doctor)
 local first=N.clients[0].hello;assert(first and N.pending[first])
 for tick=1,7 do SM_MP_CLOCK=SM_MP_CLOCK+1600;N.clientTick(doctor) end
 assert(N.pending[first] and N.pending[first].attempts==8)
 local count=0;for _,pending in pairs(N.pending) do if pending.player==doctor then count=count+1 end end
 assert(count==1)
 SM_MP_CLOCK=SM_MP_CLOCK+1600;N.clientTick(doctor)
 assert(not N.pending[first] and N.clients[0].hello~=first)
 count=0;for _,pending in pairs(N.pending) do if pending.player==doctor then count=count+1 end end
 assert(count==1)
 N.reset(doctor)
end)

test('rejected handshake keeps its retry interval instead of resending every frame',function()
 N.reset(doctor);N.clientTick(doctor);local first=N.clients[0].hello
 N.onServer(N.module,'reply',{rid=first,ok=false,reason='invalid'})
 local count=#sent;N.clientTick(doctor);assert(#sent==count and not N.clients[0].hello)
 SM_MP_CLOCK=SM_MP_CLOCK+3000;N.clientTick(doctor)
 assert(N.clients[0].hello and N.clients[0].hello~=first and #sent==count+1)
 N.reset(doctor)
end)

test('missing initial state does not prevent request retries and timeout callbacks',function()
 N.reset(doctor);N.clients[0]={player=doctor,epoch='waiting-for-state'};local timedOut=0
 local rid=N.request(doctor,'watch',{patient=patient.id},function(result) if result.reason=='timeout' then timedOut=timedOut+1 end end)
 for tick=1,8 do SM_MP_CLOCK=SM_MP_CLOCK+1600;N.clientTick(doctor) end
 assert(not N.pending[rid] and timedOut==1)
 N.reset(doctor)
end)

test('local state rejects old sessions and remains gated until matching handshake/state',function()
 N.reset(doctor);local before=M.state(doctor);local incoming=N.copy(before);incoming.blood=72
 local function packet(epoch,revision,blood)
  local state=N.copy(incoming);state.blood=blood
  return {patient=doctor.id,epoch=epoch,revision=revision,character='new-character',state=state}
 end
 N.onServer(N.module,'state',packet('old-session',999,1))
 assert(not N.hasState(doctor) and N.mirrors[doctor.id]==nil and M.state(doctor)==before)
 N.clients[0]={player=doctor,epoch='current-session'}
 N.mirrors[doctor.id]={epoch='old-session',revision=999,received=SM_MP_CLOCK}
 assert(not N.hasState(doctor))
 N.onServer(N.module,'state',packet('current-session',1,72))
 assert(N.hasState(doctor) and M.state(doctor).blood==72)
 N.onServer(N.module,'state',packet('old-session',1000,1))
 N.onServer(N.module,'state',packet('current-session',0,2))
 assert(N.hasState(doctor) and M.state(doctor).blood==72 and N.mirrors[doctor.id].epoch=='current-session')
 N.reset(doctor)
end)

test('cleanup releases patient and doctor references while preserving newer actions',function()
 local a={character=doctor,patient=patient,committed=true}
 local doctorRT,patientRT=M.runtimeFor(doctor),M.runtimeFor(patient)
 doctorRT.treatmentAction=a;patientRT.action=a;N.stopAction(a)
 assert(doctorRT.treatmentAction==nil and patientRT.action==nil)
 local newer={};doctorRT.treatmentAction=newer;patientRT.action=newer;N.stopAction(a)
 assert(doctorRT.treatmentAction==newer and patientRT.action==newer)
 doctorRT.treatmentAction=nil;patientRT.action=nil
 local self={character=doctor,committed=true};doctorRT.treatmentAction=self;doctorRT.action=self
 N.stopAction(self);assert(doctorRT.treatmentAction==nil and doctorRT.action==nil)
end)

test('failed Quick finish stops immediately without submitting another finish',function()
 N.clients[0]={player=doctor,epoch='terminal-failure'}
 local a={character=doctor,patient=doctor,key='ordinary',netToken='failed-quick',netStarted=SM_MP_CLOCK-2000,
  netDuration=1,action={setJobDelta=function() end}}
 local tells=0;local tell=M.tell;M.tell=function() tells=tells+1 end
 function a:forceStop() self.finished=true;N.stopAction(self) end
 local rt=M.runtimeFor(doctor);rt.action=a;rt.treatmentAction=a
 local ok,err=pcall(function()
  N.actionTick(a);local finish
  for index=#sent,1,-1 do if sent[index].command=='finish' then finish=sent[index].args.rid;break end end
  assert(finish and a.netPending)
  N.onServer(N.module,'reply',{rid=finish,ok=false,reason='unavailable'})
  assert(a.netFailed and a.finished and tells==1 and rt.action==nil and rt.treatmentAction==nil)
  local count=#sent;N.actionTick(a);assert(#sent==count)
 end)
 M.tell=tell;N.reset(doctor);assert(ok,tostring(err))
end)

test('shared MP binding waits for authority and leaves server-owned pressure intact on cleanup',function()
 N.reset(doctor);N.clients[0]={player=doctor,epoch='shared-ownership'}
 local rt=M.runtimeFor(doctor);local w=M.add(M.state(doctor),'gunshot',0,1,0)
 local a={character=doctor,patient=doctor,id=w.id,key='direct',careful=false}
 local animate=M.startTreatmentAnim;M.startTreatmentAnim=function() end
 rt.pressure=99;rt.pressureOwner='server-session'
 local ok,err=pcall(function()
  N.startAction(a,false)
  assert(rt.treatmentAction==a and rt.action~=a and rt.pressure==99)
  local rid=sent[#sent].args.rid
  N.onServer(N.module,'reply',{rid=rid,ok=true,token='shared-token',duration=3600,careful=false})
  assert(rt.treatmentAction==a and rt.action==a and rt.pressure==99 and rt.pressureOwner=='server-session')
  N.stopAction(a)
  assert(rt.treatmentAction==nil and rt.action==nil and rt.pressure==99 and rt.pressureOwner=='server-session')
 end)
 M.startTreatmentAnim=animate;rt.pressure=nil;rt.pressureOwner=nil;N.reset(doctor)
 assert(ok,tostring(err))
end)
test('client tick cannot route received treatment as the local doctors outgoing action',function()
 N.reset(doctor);N.clients[0]={player=doctor,epoch='distinct-roles',conditions=SM_MP_CLOCK}
 N.mirrors[doctor.id]={epoch='distinct-roles',revision=1,received=SM_MP_CLOCK}
 local outgoing={character=doctor,patient=patient,key='direct',netToken='outgoing'}
 local incoming={character=patient,patient=doctor,key='direct',netToken='incoming'}
 local stops=0;outgoing.forceStop=function() stops=stops+1 end
 M.bindTreatmentAction(outgoing,true);M.bindTreatmentAction(incoming,true)
 local import,cold=M.importPart,M.isCold;M.importPart=function() end;M.isCold=function() return false end
 local enabled=M.enabled;M.enabled=true
 local ok,err=pcall(function()
  N.clientTick(doctor)
  assert(M.runtimeFor(doctor).treatmentAction==outgoing and M.runtimeFor(doctor).action==incoming)
  N.onServer(N.module,'cancel',{token='incoming',reason='interrupted'});assert(stops==0)
  N.onServer(N.module,'cancel',{token='outgoing',reason='interrupted'});assert(stops==1)
 end)
 M.enabled=enabled;M.importPart=import;M.isCold=cold;M.releaseTreatmentAction(outgoing);M.releaseTreatmentAction(incoming);N.reset(doctor)
 assert(ok,tostring(err))
end)
test('client reports action transitions without waiting for the heartbeat',function()
 N.reset(doctor);N.clients[0]={player=doctor,epoch='activity-client'}
 N.mirrors[doctor.id]={epoch='activity-client',revision=1,received=SM_MP_CLOCK}
 local import,enabled,cold=M.importPart,M.enabled,M.isCold;M.importPart=function() end;M.isCold=function() return false end;M.enabled=true
 local ok,err=pcall(function()
  doctor.actions=false;N.clientTick(doctor)
  local first=sent[#sent];assert(first.command=='conditions' and first.args.active==false)
  doctor.actions=true;N.clientTick(doctor)
  local second=sent[#sent];assert(second.command=='conditions' and second.args.active==true and second.args.sequence>first.args.sequence)
  doctor.actions=false;N.clientTick(doctor)
  local third=sent[#sent];assert(third.command=='conditions' and third.args.active==false and third.args.sequence>second.args.sequence)
 end)
 doctor.actions=false;M.importPart=import;M.isCold=cold;M.enabled=enabled;N.reset(doctor);assert(ok,tostring(err))
end)
test('medical waking only reaches the matching local character session',function()
 local clients=N.clients;local awake=doctor.forceAwake;local wakes=0
 doctor.forceAwake=function() wakes=wakes+1 end
 N.clients={[0]={player=doctor,epoch='medical-sleep'}}
 local ok,err=pcall(function()
  N.onServer(N.module,'medicalWake',{player=101,epoch='old-session'});assert(wakes==0)
  N.onServer(N.module,'medicalWake',{player=102,epoch='medical-sleep'});assert(wakes==0)
  N.onServer(N.module,'medicalWake',{player=101,epoch='medical-sleep'});assert(wakes==1)
  N.clients[0]={player={},epoch='medical-sleep'}
  N.onServer(N.module,'medicalWake',{player=101,epoch='medical-sleep'});assert(wakes==1)
 end)
 N.clients=clients;doctor.forceAwake=awake;assert(ok,tostring(err))
end)
for key,value in pairs(saved) do _G[key]=value end
