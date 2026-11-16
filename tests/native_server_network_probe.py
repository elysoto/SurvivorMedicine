"""Run a throwaway loopback server with two PZ protocol-simulated players.

This checks server scheduling in a world, not the full client Lua/UI path.
The game's installed mod, user profile, and saves are not modified.
"""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path
import json, shutil, subprocess, sys, time, tempfile, os

ROOT=Path(__file__).resolve().parent.parent
GAME=game_dir()
CACHE=Path(tempfile.mkdtemp(prefix='native-server-', dir=CACHE))
MOVING='--moving' in sys.argv
ACTIVE='--active' in sys.argv
SERVER=CACHE/'Server'
MOD=CACHE/'mods/SurvivorMedicine'
SERVER.mkdir(parents=True,exist_ok=True)
shutil.copytree(ROOT/'mod',MOD,dirs_exist_ok=True)
# An isolated cache and fresh world are used for every run; never touch a user save.
ini=SERVER/'SurvivorMedicineNativeProbe.ini'
ini.write_text("Open=true\nPublic=false\nDefaultPort=17341\nUDPPort=17342\n"
               "MaxPlayers=2\nMods=\\SurvivorMedicine\nMap=Muldraugh, KY\n"
               "DoLuaChecksum=false\nWorkshopItems=\n",encoding='utf-8')
bootstrap=MOD/'42/media/lua/server/zz_SMNetworkProbe.lua'
bootstrap.parent.mkdir(parents=True,exist_ok=True)
bootstrap_source='''
local M=require "SurvivorMedicine/NetworkAuthority"
local N=M.Net
local started,steps,first,second,initial,secondInitial,movingTicks,echoAccepted,earlyEchoAccepted,staleRejected,timerApplied,effectApplied,reportedFracture,clientHeal=false,0,nil,nil,nil,nil,0,false,false,false,false,false,false,false
Events.OnTick.Add(function()
 if started=="done" then return end
 if not started then
  local players=getOnlinePlayers()
  for i=0,players:size()-1 do
   local p=players:get(i)
   if p:getUsername()=="Client1" then first=p elseif p:getUsername()=="Client2" then second=p end
  end
  if not first or not second then return end
  -- A new character can begin with a cleanly bandaged, non-bleeding wound.
  -- Use an isolated test character so its first authoritative import is new.
  ModData.getOrCreate("SurvivorMedicine.Players")[second:getUsername()]=nil
  second:getModData().SurvivorMedicine=nil
  local starting=second:getBodyDamage():getBodyParts():get(1)
  starting:RestoreToFullHealth();starting:setCutTime(20);starting:setBleedingTime(0)
  starting:setBandaged(true,20,false,"Base.Bandage")
  N.onCommand(N.module,"hello",first,{rid="probe-first",protocol=N.version})
  N.onCommand(N.module,"hello",second,{rid="probe-second",protocol=N.version})
  local saved=N.connections[first:getOnlineID()].saved
  saved.injurySeq=0;saved.injurySeen={};saved.injuryPending={};saved.injuryDiscarded={};saved.injuryHealthSeq={}
  N.nativeBridge=true
  local part=first:getBodyDamage():getBodyParts():get(0)
  part:RestoreToFullHealth();part:setScratched(true,true);part:setScratchTime(30)
  local other=second:getBodyDamage():getBodyParts():get(0)
  other:RestoreToFullHealth();other:setFractureTime(40)
  initial=part:getHealth();secondInitial=other:getHealth();started=true
 end
 steps=steps+1
 -- Simulated clients do not run our Lua heartbeat. Send it frequently enough
 -- to stay fresh even when a loaded test machine runs the server below 10 FPS.
 if steps%5==1 then
  local rec=N.connections[second:getOnlineID()]
  N.onCommand(N.module,"conditions",second,{rid="probe-conditions-"..steps,epoch=rec.epoch,sequence=steps,
   active=PROBE_ACTIVE,cold=false,jumping=false,bright=false})
 end
 if second:isPlayerMoving() then movingTicks=movingTicks+1 end
 if steps==40 or steps==80 then
  local part=first:getBodyDamage():getBodyParts():get(0)
  part:setCut(true,true);M.recordImpact(first,"WEAPONHIT",1)
  if steps==80 then
   local record=N.connections[first:getOnlineID()]
   local before=M.NativeWounds.players[first].parts[0]
   local current=M.NativeWounds.read(part)
   local changes=M.NativeWounds.changes(before,current,true,getGameTime():getMultiplier())
   local evidence=M.NativeWounds.eventSnapshot(current,changes,false)
   if evidence then
    N.onCommand(N.module,"injury",first,{rid="probe-early",epoch=record.epoch,sequence=2,part=0,snapshot=evidence,generation=M.resetGeneration(M.state(first),0)})
    earlyEchoAccepted=record.saved.injurySeq==2
   end
  end
 end
 if steps==50 then
  local record=N.connections[first:getOnlineID()]
  for i=#(record.nativeReceipts or {}),1,-1 do
   local receipt=record.nativeReceipts[i]
   if receipt.part==0 and (receipt.snapshot.cut or 0)>0 then
    N.onCommand(N.module,"injury",first,{rid="probe-echo",epoch=record.epoch,sequence=1,part=0,snapshot=receipt.snapshot,generation=M.resetGeneration(M.state(first),0)})
    echoAccepted=receipt.claimed and record.saved.injurySeq==1
    break
   end
  end
 end
 if steps==60 then
  local other=second:getBodyDamage():getBodyParts():get(0)
  other:AddDamage(5);M.recordImpact(second,"WEAPONHIT",5)
 end
 if steps==85 then
  local record=N.connections[first:getOnlineID()];local state=M.state(first)
  local wound
  for _,w in ipairs(M.onPart(state,0)) do if w.kind=="cut" then wound=w;break end end
  if wound then
   local progress=wound.progress;local part=first:getBodyDamage():getBodyParts():get(0);local health=part:getHealth()
   local adjustment={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
    bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
    timerGetter="getCutTime",timerDelta=5,timerWound=wound.id,timerScale=wound.nativeScale or 40*wound.severity}
   N.onCommand(N.module,"injury",first,{rid="probe-timer",epoch=record.epoch,sequence=3,part=0,snapshot=adjustment,generation=M.resetGeneration(state,0)})
   timerApplied=record.saved.injurySeq==3 and wound.progress>progress and part:getHealth()==health
  end
 end
 if steps==90 then
  local record=N.connections[first:getOnlineID()];local state=M.state(first)
  local other=first:getBodyDamage():getBodyParts():get(1)
  local oldGeneration=M.resetGeneration(state,1)
  other:RestoreToFullHealth()
  local evidence=M.NativeWounds.read(other);evidence.scratch=12;evidence.bleeding=2
  N.onCommand(N.module,"injury",first,{rid="probe-stale",epoch=record.epoch,sequence=4,part=1,snapshot=evidence,generation=oldGeneration})
  staleRejected=record.saved.injurySeq==4 and record.saved.injuryDiscarded[4] and #M.onPart(state,1)==0
 end
 if steps==95 then
  local record=N.connections[first:getOnlineID()];local state=M.state(first);local wound
  for _,w in ipairs(M.onPart(state,0)) do if w.kind=="cut" then wound=w;break end end
  if wound then
   local part=first:getBodyDamage():getBodyParts():get(0);local health=part:getHealth()
   local effect={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
    bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
    healingEffect="plantain",effectValue=25,effectTargets=M.nativeEffectTargets(state,0,"plantain")}
   local request={rid="probe-effect",epoch=record.epoch,sequence=5,part=0,snapshot=effect,generation=M.resetGeneration(state,0)}
   N.onCommand(N.module,"injury",first,request)
   local expires=wound.topicals and wound.topicals.plantain and wound.topicals.plantain.expires
   N.onCommand(N.module,"injury",first,request)
   effectApplied=record.saved.injurySeq==5 and expires and wound.topicals.plantain.expires==expires
    and wound.topicals.plantain.strength==.25 and part:getHealth()==health
  end
 end
 if steps==100 then
  local record=N.connections[first:getOnlineID()];local state=M.state(first)
  local part=first:getBodyDamage():getBodyParts():get(1);local health=part:getHealth()
  local evidence={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
   bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,fractureUpdate=30}
  local request={rid="probe-fracture",epoch=record.epoch,sequence=6,part=1,snapshot=evidence,generation=M.resetGeneration(state,1)}
  N.onCommand(N.module,"injury",first,request);N.onCommand(N.module,"injury",first,request)
  reportedFracture=record.saved.injurySeq==6 and M.Native.read(part,"getFractureTime")==30 and part:getHealth()==health
 end
 if steps==110 then
  local record=N.connections[first:getOnlineID()];local state=M.state(first);local part=first:getBodyDamage():getBodyParts():get(2)
  part:setFractureTime(25);M.syncNativeFractures(first,state,M.now())
  local witness=M.NativeWounds.read(part);witness.nativeFracture=M.Native.read(part,"getFractureTime");witness.generation=M.resetGeneration(state,2)
  witness.serverFractureWrites=(M.Native.fractureWrites and M.Native.fractureWrites[part]) or 0
  local snapshot={health=witness.health,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
   bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
   resetWitness=witness,resetRevision=record.revision,resetImpactSerial=record.healImpactSerial or 0}
  N.onCommand(N.module,"injury",first,{rid="probe-client-heal",epoch=record.epoch,sequence=7,part=2,snapshot=snapshot,generation=witness.generation})
  clientHeal=record.saved.injurySeq==7 and record.saved.injuryDiscarded[7]
   and M.Native.read(part,"getFractureTime")==25 and M.resetGeneration(state,2)==witness.generation
 end
 if steps<120 then return end
 local part=first:getBodyDamage():getBodyParts():get(0)
 local other=second:getBodyDamage():getBodyParts():get(0)
 local state=M.state(first);local count=0;local cuts=0;local cutSeverity=0;local scratch,cut
 for _,w in ipairs(state.injuries) do
  if w.part==0 and w.kind=="scratch" then count=count+1;scratch=w end
  if w.part==0 and w.kind=="cut" then cuts=cuts+1;cut=w;cutSeverity=w.severity end
 end
 local retained=M.Native.read(part,"getScratchTime")>0
 local loss=initial-part:getHealth()
 local fracture=M.Native.read(other,"getFractureTime")>0
 local otherLoss=secondInitial-other:getHealth()
 local starting=M.onPart(M.state(second),1);local startingOK=false
 for _,w in ipairs(starting) do
  if w.kind=="cut" and w.clot==1 and w.dressing.kind=="ordinary" then startingOK=true end
 end
 local separate=scratch and cut and scratch.dressing~=cut.dressing
 -- Untrusted whole-body requests must also leave native and custom state intact.
 local record=N.connections[first:getOnlineID()];local before=M.state(first);local parts=first:getBodyDamage():getBodyParts()
 local bp=parts:get(0);local generation=M.resetGeneration(before,0);local injuries=#before.injuries
 local snapshot={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,resetWitness={},resetWhole=true}
 N.onCommand(N.module,"injury",first,{rid="probe-whole-denied",epoch=record.epoch,sequence=8,part=0,snapshot=snapshot,generation=generation})
 local wholeHeal=record.saved.injurySeq==8 and record.saved.injuryDiscarded[8] and #before.injuries==injuries and M.resetGeneration(before,0)==generation
 -- A bleeding-only report on a fractured region must create an open wound
 -- on the authoritative server instead of losing the bleed on projection.
 local serverRecord=N.connections[second:getOnlineID()];local serverState=M.state(second)
 local bleedPart=second:getBodyDamage():getBodyParts():get(4)
 bleedPart:setFractureTime(20);M.syncNativeFractures(second,serverState,M.now())
 M.NativeWounds.projectOne(second,serverState,4)
 local bleedSnapshot={health=bleedPart:getHealth(),deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
  bleeding=5,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
  burnWash=false,covered=false,dirty=false,splint=false}
 N.onCommand(N.module,"injury",second,{rid="probe-fracture-bleed",epoch=serverRecord.epoch,
  sequence=serverRecord.saved.injurySeq+1,part=4,snapshot=bleedSnapshot,generation=M.resetGeneration(serverState,4)})
 local bleedFracture,bleedCut
 for _,w in ipairs(M.onPart(serverState,4)) do
  if w.kind=="fracture" then bleedFracture=w elseif w.kind=="cut" then bleedCut=w end
 end
 local serverBleeding=bleedFracture and bleedCut and M.bleedRate(bleedCut,false,serverState)>0
 -- A queued infection reduction must not heal a new wound on the same part.
 local oldInfection=M.add(serverState,"cut",3,1,M.now());oldInfection.infection=.8
 local infectionTargets=M.Native.infectionTargets(serverState,3)
 local newInfection=M.add(serverState,"bite",3,1,M.now());newInfection.infection=.9
 local infectionSnapshot={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
  bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
  burnWash=false,covered=false,dirty=false,splint=false,infectionDelta=-20,infectionTargets=infectionTargets}
 N.onCommand(N.module,"injury",second,{rid="probe-infection-target",epoch=serverRecord.epoch,
  sequence=serverRecord.saved.injurySeq+1,part=3,snapshot=infectionSnapshot,generation=M.resetGeneration(serverState,3)})
 local targetedInfection=math.abs(oldInfection.infection-.6)<.001 and newInfection.infection==.9
 -- A wash recorded before more dirt arrives must not clear that new dirt.
 local dirtyBurn=M.add(serverState,"burn",3,1,M.now());dirtyBurn.contamination=.5
 local washTargets=M.nativeEffectTargets(serverState,3,"burnClean")
 dirtyBurn.contamination=.9
 local washSnapshot={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,
  bleeding=0,stitch=0,infection=0,bandageLife=0,bullet=false,glass=false,infected=false,
  burnWash=false,covered=false,dirty=false,splint=false,healingEffect="burnClean",effectValue=0,effectTargets=washTargets}
 N.onCommand(N.module,"injury",second,{rid="probe-wash-target",epoch=serverRecord.epoch,
  sequence=serverRecord.saved.injurySeq+1,part=3,snapshot=washSnapshot,generation=M.resetGeneration(serverState,3)})
 local targetedWash=dirtyBurn.contamination==.9
 -- Native fracture completion leaves splint bits set in Java; verify the
 -- authoritative cleanup and preservation of an arriving new fracture.
 local supportPart=second:getBodyDamage():getBodyParts():get(5)
 supportPart:setFractureTime(30);supportPart:setSplint(true,1);supportPart:setSplintItem("Base.Splint")
 M.syncNativeFractures(second,serverState,M.now())
 supportPart:setFractureTime(0);M.syncNativeFractures(second,serverState,M.now())
 M.reconcileHealedBandages(second,serverState)
 local splintRetained=M.Native.read(supportPart,"isSplint") and M.Native.read(supportPart,"getSplintItem")=="Base.Splint"
 -- A healed splint stays in native state and the vanilla removal action
 -- returns the item even when an unrelated custom wound shares the region.
 local actionPart=second:getBodyDamage():getBodyParts():get(15)
 actionPart:setFractureTime(25);M.syncNativeFractures(second,serverState,M.now())
 local supplied=second:getInventory():AddItem("Base.Splint")
 local applying=ISSplint:new(second,second,nil,supplied,actionPart,true)
 local applied=applying:complete()
 actionPart:setFractureTime(0);M.syncNativeFractures(second,serverState,M.now())
 M.add(serverState,"scratch",15,1,M.now())
 local removing=ISSplint:new(second,second,nil,nil,actionPart,false)
 local removed=removing:complete()
 local itemReturned=second:getInventory():contains("Base.Splint")
 local vanillaRemoval=applied and removed and itemReturned and not M.Native.read(actionPart,"isSplint")
 local emptyPart=second:getBodyDamage():getBodyParts():get(14)
 emptyPart:setSplint(true,.1);emptyPart:setSplintItem("")
 local beforeEmpty=second:getInventory():getItems():size()
 local emptyRemoved=ISSplint:new(second,second,nil,nil,emptyPart,false):complete()
 local itemlessRemoval=emptyRemoved and not M.Native.read(emptyPart,"isSplint")
  and second:getInventory():getItems():size()==beforeEmpty
 -- Exercise the actual vanilla event dispatch and the mod's observer on the
 -- isolated server. The permission stub grants this one synthetic admin only.
 local priorPermissions=checkPermissions
 checkPermissions=function(who,cap) return who==first and cap==Capability.UseHealthCheat end
 local patientState=M.state(second);patientState.blood=30;patientState.cells=40;patientState.sepsis=.8
 local adminArgs={id=second:getOnlineID(),bodyPartIndex=0,action="healthFullBody"}
 local adminPart=second:getBodyDamage():getBodyParts():get(0)
 M.add(patientState,"scratch",0,1,M.now());adminPart:setScratchTime(10)
 triggerEvent("OnClientCommand","player","onHealthCheatCurrentPlayer",second,adminArgs)
 local deniedUnsolicited=patientState.blood==30 and patientState.cells==40 and patientState.sepsis==.8
 local vanillaUnsolicitedHeals=#M.onPart(patientState,0)==0 and M.Native.read(adminPart,"getScratchTime")==0
 M.add(patientState,"scratch",0,1,M.now());adminPart:setScratchTime(10)
 triggerEvent("OnClientCommand","player","onHealthCheat",first,adminArgs)
 triggerEvent("OnClientCommand","player","onHealthCheatCurrentPlayer",second,adminArgs)
 local approvedAdmin=patientState.blood==100 and patientState.cells==100 and patientState.sepsis==0
  and #M.onPart(patientState,0)==0 and M.Native.read(adminPart,"getScratchTime")==0
 checkPermissions=priorPermissions
 -- Missing first activity report deliberately leaves a small amount of native
 -- damage uncompensated while the remote player joins.
 local activityOK=otherLoss>=5 and otherLoss<5.3
 local ok=count==1 and cuts==1 and cutSeverity>1 and cutSeverity<1.8 and separate and retained and loss<.4 and fracture and activityOK and echoAccepted and earlyEchoAccepted and staleRejected and startingOK and timerApplied and effectApplied and reportedFracture and clientHeal and wholeHeal and deniedUnsolicited and approvedAdmin and serverBleeding and splintRetained and vanillaRemoval and itemlessRemoval and targetedInfection and targetedWash
 print("[SM_NATIVE_NETWORK_PROBE] "..(ok and "PASS" or "FAIL").." scratches="..count.." cuts="..cuts.." cutSeverity="..cutSeverity.." separate="..tostring(separate).." echo="..tostring(echoAccepted).." earlyEcho="..tostring(earlyEchoAccepted).." timerApplied="..tostring(timerApplied).." effectApplied="..tostring(effectApplied).." reportedFracture="..tostring(reportedFracture).." clientHealDenied="..tostring(clientHeal).." wholeHealDenied="..tostring(wholeHeal).." unsolicitedSystemicDenied="..tostring(deniedUnsolicited).." vanillaUnsolicitedPartHeal="..tostring(vanillaUnsolicitedHeals).." adminApproved="..tostring(approvedAdmin).." fractureBleeding="..tostring(serverBleeding).." splintRetained="..tostring(splintRetained).." vanillaRemoval="..tostring(vanillaRemoval).." itemlessRemoval="..tostring(itemlessRemoval).." infectionTarget="..tostring(targetedInfection).." washTarget="..tostring(targetedWash).." staleRejected="..tostring(staleRejected).." starting="..tostring(startingOK).." retained="..tostring(retained).." loss="..tostring(loss).." fracture="..tostring(fracture).." secondLoss="..tostring(otherLoss).." movingTicks="..movingTicks.." players=2")
 started="done"
end)
'''
if MOVING:
 bootstrap_source=bootstrap_source.replace('second:getBodyDamage():getBodyParts():get(0)','second:getBodyDamage():getBodyParts():get(13)')
 bootstrap_source=bootstrap_source.replace('local activityOK=otherLoss>=5 and otherLoss<5.3',
                                          'local activityOK=movingTicks>20 and otherLoss>5.3 and otherLoss<20')
if ACTIVE:
 bootstrap_source=bootstrap_source.replace('local activityOK=otherLoss>=5 and otherLoss<5.3',
                                          'local activityOK=otherLoss>5.3 and otherLoss<20')
bootstrap_source=bootstrap_source.replace('PROBE_ACTIVE','true' if ACTIVE else 'false')
bootstrap.write_text(bootstrap_source,encoding='utf-8')
scenario={
 'version':'42.21.0',
 'config':{'client':{'connection':{'serverHost':'127.0.0.1','serverPort':17341,'interval':500,'timeout':20000,'delay':1000},'statistics':{'period':10,'id':-1}},
  'player':{'fps':30,'predict':100},'movement':{'radius':10,'motion':{'aim':1,'sneak':1,'sneakrun':2,'walk':2,'run':3,'sprint':4,'pedestrian':{'min':1,'max':2},'vehicle':{'min':10,'max':20}}}},
 'movements':[{'id':1,'spawn':{'x':10600,'y':9500},'motion':'Walk','type':'Stay','speed':0},
              {'id':2,'spawn':{'x':10603,'y':9500},'motion':'Walk','type':'Stay','speed':0}]}
if MOVING: scenario['movements'][1].update({'type':'Line','speed':4,'direction':'E'})
scenario_file=CACHE/'scenarios.json';scenario_file.write_text(json.dumps(scenario),encoding='utf-8')
java=str(GAME/'jre64/bin/java.exe')
common=[java,'--enable-native-access=ALL-UNNAMED','--add-exports=java.base/jdk.internal.misc=ALL-UNNAMED',
        '-Djava.awt.headless=true','-Xmx2048m','-Djava.library.path=./natives/;./natives/win64/;./','-cp','./;projectzomboid.jar']
server_args=common+['zombie.network.GameServer','-nosteam','-cachedir='+str(CACHE),'-servername','SurvivorMedicineNativeProbe',
                    '-adminpassword','SM-probe-local-only','-ip','127.0.0.1']
client_args=common+['zombie.network.FakeClientManager','-scenarios='+str(scenario_file),'-loglevel=2']
server_log=CACHE/'server-output.log';client_log=CACHE/'client-output.log';client2_log=CACHE/'client2-output.log'
server=None;clients=[];result='timeout'
with server_log.open('w',encoding='utf-8') as sout,client_log.open('w',encoding='utf-8') as cout,client2_log.open('w',encoding='utf-8') as cout2:
 try:
  server=subprocess.Popen(server_args,cwd=GAME,stdin=subprocess.PIPE,stdout=sout,stderr=subprocess.STDOUT,text=True,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0))
  deadline=time.monotonic()+105
  while time.monotonic()<deadline and server.poll() is None:
   if '*** SERVER STARTED ****' in server_log.read_text(encoding='utf-8',errors='replace'): break
   time.sleep(.5)
  else: raise RuntimeError('server did not start')
  for ident,output in ((1,cout),(2,cout2)):
   clients.append(subprocess.Popen(client_args+[f'-id={ident}'],cwd=GAME,stdout=output,stderr=subprocess.STDOUT,text=True,creationflags=getattr(subprocess,'CREATE_NO_WINDOW',0)))
  deadline=time.monotonic()+100
  while time.monotonic()<deadline and server.poll() is None and all(p.poll() is None for p in clients):
   content=server_log.read_text(encoding='utf-8',errors='replace')
   lines=[line for line in content.splitlines() if '[SM_NATIVE_NETWORK_PROBE]' in line]
   if lines: result=lines[-1];break
   time.sleep(.5)
 finally:
  for client in clients:
   if client.poll() is None: client.terminate();client.wait(timeout=15)
  if server and server.poll() is None:
   try: server.stdin.write('quit\n');server.stdin.flush();server.wait(timeout=25)
   except Exception: server.terminate();server.wait(timeout=15)
server_text=server_log.read_text(encoding='utf-8',errors='replace')
errors=[line for line in server_text.splitlines()
        if ('ERROR: Lua' in line and ('Survivor' in line or 'SMNetworkProbe' in line))
        or ('[SurvivorMedicine]' in line and ('failed' in line.lower() or 'exception' in line.lower()))]
connected=sum('connected as "Client%d"'%ident in path.read_text(encoding='utf-8',errors='replace')
              for ident,path in ((1,client_log),(2,client2_log)))
print(json.dumps({'result':result,'serverLog':str(server_log),'clientLogs':[str(client_log),str(client2_log)],
                  'modErrors':errors,'fullGameClients':0,'simulatedNetworkPlayers':connected,'userSavesChanged':False}),flush=True)
raise SystemExit(0 if '[SM_NATIVE_NETWORK_PROBE] PASS' in result and connected==2 and not errors else 1)
