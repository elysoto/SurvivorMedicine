local M=SurvivorMedicine;local N=M.Net
SM_MP_RESULTS={}
local function test(name,fn)
 local ok,err=pcall(fn);SM_MP_RESULTS[#SM_MP_RESULTS+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local doctor=SM_MP_player(101,'doctor');local patient=SM_MP_player(102,'patient');local second=SM_MP_player(103,'second')
M.enabled=true
SM_MP_command(doctor,'hello');SM_MP_command(patient,'hello');SM_MP_command(second,'hello')
test('action reports are ordered and missing activity is conservative',function()
 local p=SM_MP_player(9901,'activity-report');SM_MP_command(p,'hello')
 local function report(sequence,active)
  return SM_MP_command(p,'conditions',{sequence=sequence,active=active,cold=false,jumping=false,bright=false})
 end
 assert(report(2,true).ok and M.runtimeFor(p).actionActive)
 assert(report(1,false).ok and M.runtimeFor(p).actionActive)
 assert(report(3,false).ok and not M.runtimeFor(p).actionActive)
 assert(report(4,'invalid').ok==false and not M.runtimeFor(p).actionActive)
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
end)
local state=M.state(patient);local w=M.add(state,'cut',0,1,M.now())
local session
local function begin(p,key,careful,id)
 return SM_MP_command(p,'begin',{patient=patient.id,injury=id or w.id,key=key,careful=careful or false})
end
test('combined repair keeps its server session across vessel and tissue stages',function()
 local p=SM_MP_player(1803,'repair-doctor');SM_MP_command(p,'hello')
 local s=M.state(p);local injury=M.add(s,'deep',2,1,M.now());s.examined[injury.id]=M.now()
 local function item(id,kind)
  local result=SM_MP_item(p,id);result.getFullType=function() return kind end;return result
 end
 item(83001,'Base.Scalpel');item(83002,'Base.SutureNeedleHolder');item(83003,'Base.SutureNeedle')
 local started=SM_MP_command(p,'begin',{patient=p.id,injury=injury.id,key='repair',careful=true})
 assert(started.ok and started.work.kind=='control' and started.work.total==2)
 local function step(n)
  SM_MP_CLOCK=SM_MP_CLOCK+1000
  N.sessions[started.token].heartbeat=SM_MP_CLOCK/1000
  return SM_MP_command(p,'checkpoint',{token=started.token,step=n,score=.8})
 end
 local first=step(1);assert(first.ok and not first.committed and injury.controlProgress>0)
 local second=step(2);assert(second.ok and not second.committed and second.work.kind=='repair')
 assert(injury.stages.control and not injury.stages.repair and #p.list==2)
 for n=1,second.work.total do
  local result=step(n);assert(result.ok and (n<second.work.total or result.committed))
 end
 assert(injury.stages.repair and #p.list==2 and not N.sessions[started.token])
end)
test('combined repair resumes correctly after interruptions on either side of the handoff',function()
 local p=SM_MP_player(1804,'interrupted-repair');SM_MP_command(p,'hello')
 local s=M.state(p);local injury=M.add(s,'deep',2,1,M.now());s.examined[injury.id]=M.now()
 for i,kind in ipairs({'Base.Scalpel','Base.SutureNeedleHolder','Base.SutureNeedle'}) do
  local itemType=kind;local it=SM_MP_item(p,84000+i);it.getFullType=function() return itemType end
 end
 local args={patient=p.id,injury=injury.id,key='repair',careful=true}
 local first=SM_MP_command(p,'begin',args);assert(first.ok and first.work.kind=='control')
 SM_MP_CLOCK=SM_MP_CLOCK+1000;N.sessions[first.token].heartbeat=SM_MP_CLOCK/1000
 assert(SM_MP_command(p,'checkpoint',{token=first.token,step=1,score=.8}).ok)
 assert(SM_MP_command(p,'cancel',{token=first.token}).ok and injury.controlProgress>0)
 local resumed=SM_MP_command(p,'begin',args)
 assert(resumed.ok and resumed.work.kind=='control' and #resumed.work.units==1 and #p.list==2)
 SM_MP_CLOCK=SM_MP_CLOCK+1000;N.sessions[resumed.token].heartbeat=SM_MP_CLOCK/1000
 local nextStage=SM_MP_command(p,'checkpoint',{token=resumed.token,step=2,score=.8})
 assert(nextStage.ok and nextStage.work.kind=='repair' and injury.stages.control)
 assert(SM_MP_command(p,'cancel',{token=resumed.token}).ok)
 local again=SM_MP_command(p,'begin',args)
 assert(again.ok and again.work.kind=='repair' and #again.work.units==0 and #p.list==2)
 assert(SM_MP_command(p,'cancel',{token=again.token}).ok)
end)
test('burn debridement commits once on the server and cancellation saves no cut pieces',function()
 local p=SM_MP_player(1801,'burn-doctor');SM_MP_command(p,'hello')
 local s=M.state(p);local burn=M.add(s,'burn',2,1,M.now());burn.deadTissue=.5;s.examined[burn.id]=M.now()
 local dressing=SM_MP_item(p,81001)
 local wipe=SM_MP_item(p,81002);wipe.getFullType=function() return 'Base.AlcoholWipes' end
 function wipe:UseAndSync() self.container:Remove(self) end
 local blade=SM_MP_item(p,81003);blade.getFullType=function() return 'Base.Scalpel' end
 local ok,err=pcall(function()
  local first=SM_MP_command(p,'begin',{patient=p.id,injury=burn.id,key='debride',careful=true})
  assert(first.ok and first.work.burnCut and first.work.total==1 and #first.work.units==0)
  local revision=N.connections[p.id].revision
  assert(SM_MP_command(p,'fault',{token=first.token,step=1,amount=.35}).ok)
  assert(burn.bleed>0 and N.connections[p.id].revision>revision)
  assert(SM_MP_command(p,'cancel',{token=first.token}).ok and burn.deadTissue==.5 and #p.list==3)
  local second=SM_MP_command(p,'begin',{patient=p.id,injury=burn.id,key='debride',careful=true})
  assert(second.ok and second.work.total==1 and #second.work.units==0)
  SM_MP_CLOCK=SM_MP_CLOCK+1000
  local args={token=second.token,step=1,score=.8}
  local done=SM_MP_command(p,'checkpoint',args,'burn-checkpoint-once')
  assert(done.ok and done.committed and burn.deadTissue==0)
  assert(#p.list==1 and p.list[1]==blade)
  assert(SM_MP_command(p,'checkpoint',args,'burn-checkpoint-once').ok and burn.deadTissue==0 and #p.list==1)
 end)
 assert(ok,tostring(err))
end)
test('regular wound debridement commits atomically and publishes cutting faults',function()
 local p=SM_MP_player(1802,'wound-doctor');SM_MP_command(p,'hello')
 local s=M.state(p);local injury=M.add(s,'deep',2,1,M.now());injury.deadTissue=.5;s.examined[injury.id]=M.now()
 local dressing=SM_MP_item(p,82001)
 local wipe=SM_MP_item(p,82002);wipe.getFullType=function() return 'Base.AlcoholWipes' end
 function wipe:UseAndSync() self.container:Remove(self) end
 local blade=SM_MP_item(p,82003);blade.getFullType=function() return 'Base.Scalpel' end
 local args={patient=p.id,injury=injury.id,key='debride',careful=true}
 local first=SM_MP_command(p,'begin',args)
 assert(first.ok and first.work.tissueCut and first.work.total==1 and #first.work.units==0)
 local revision=N.connections[p.id].revision
 assert(SM_MP_command(p,'fault',{token=first.token,step=1,amount=.35}).ok)
 assert(injury.bleed>0 and N.connections[p.id].revision>revision)
 assert(SM_MP_command(p,'cancel',{token=first.token}).ok and injury.deadTissue==.5 and #p.list==3)
 local second=SM_MP_command(p,'begin',args)
 assert(second.ok and second.work.tissueCut and #second.work.units==0)
 SM_MP_CLOCK=SM_MP_CLOCK+1000
 local checkpoint={token=second.token,step=1,score=.8}
 local done=SM_MP_command(p,'checkpoint',checkpoint,'tissue-cut-once')
 assert(done.ok and done.committed and injury.deadTissue==0 and #p.list==1 and p.list[1]==blade)
 assert(SM_MP_command(p,'checkpoint',checkpoint,'tissue-cut-once').ok and #p.list==1)
end)
test('online players have independent runtime despite identical player numbers',function()
 assert(M.runtimeFor(doctor)~=M.runtimeFor(patient))
end)
test('doctor supplies are required, not patient supplies',function()
 SM_MP_item(patient,1001)
 assert(not begin(doctor,'ordinary').ok)
 SM_MP_item(doctor,1002);SM_MP_item(second,1003)
 session=begin(doctor,'ordinary');assert(session.ok)
end)
test('another doctor cannot treat a locked region',function()
 assert(not begin(second,'ordinary').ok)
 local another=M.add(state,'cut',0,1,M.now())
 assert(not begin(second,'ordinary',false,another.id).ok)
end)
test('cannot finish a timed treatment early',function()
 assert(not SM_MP_command(doctor,'finish',{token=session.token}).ok)
 assert(#doctor.list==1 and w.dressing.kind=='none')
end)
test('cooperative treatment affects patient and consumes doctor supply once',function()
 SM_MP_CLOCK=SM_MP_CLOCK+6000
 -- Keep the timed treatment alive through its heartbeat lease.
 N.sessions[session.token].heartbeat=SM_MP_CLOCK/1000
 local result=SM_MP_command(doctor,'finish',{token=session.token},'finish-once')
 assert(result.ok and result.committed and w.dressing.kind=='ordinary')
 assert(#doctor.list==0 and #patient.list==1)
 assert(patient.bandages==1 and doctor.bandages==0)
 local replay=SM_MP_command(doctor,'finish',{token=session.token},'finish-once')
 assert(replay.ok and patient.bandages==1 and #doctor.list==0)
end)
test('movement interrupts and releases treatment lock',function()
 session=begin(doctor,'examine');assert(session.ok)
 patient.x=.3
 local result=SM_MP_command(doctor,'finish',{token=session.token})
 assert(not result.ok and not N.sessions[session.token])
 patient.x=0
 assert(begin(second,'examine').ok)
 SM_MP_command(second,'cancel',{token=N.connections[second.id].active})
end)
test('out-of-range and cross-floor treatment rejected',function()
 doctor.x=3;assert(not begin(doctor,'examine').ok)
 doctor.x=0;doctor.z=1;assert(not begin(doctor,'examine').ok);doctor.z=0
end)
test('pressure exists only during its live session',function()
 w.dressing.kind='none';w.clot=0
 session=begin(doctor,'direct');assert(session.ok and M.runtimeFor(patient).pressure==w.id)
 SM_MP_command(doctor,'cancel',{token=session.token})
 assert(M.runtimeFor(patient).pressure==nil)
end)
test('self-pressure stays active while walking',function()
 local p=SM_MP_player(1201,'walking-pressure');SM_MP_command(p,'hello')
 local injury=M.add(M.state(p),'cut',0,1,M.now())
 local started=SM_MP_command(p,'begin',{patient=p.id,injury=injury.id,key='direct'})
 assert(started.ok and M.runtimeFor(p).pressure==injury.id)
 p.x=1;p.y=1
 assert(SM_MP_command(p,'heartbeat',{token=started.token}).ok)
 assert(N.sessions[started.token] and M.runtimeFor(p).pressure==injury.id)
 SM_MP_command(p,'cancel',{token=started.token});assert(M.runtimeFor(p).pressure==nil)
end)

test('quick self-bandaging can walk while lower-leg care and packing stay stationary',function()
 for n,case in ipairs({{'ordinary',0,true},{'pressure',0,true},{'tourniquet',0,true},{'ordinary',13,false},{'pressure',15,false},{'packing',0,false}}) do
  local p=SM_MP_player(1400+n,'walking-care-'..n);SM_MP_command(p,'hello')
  for i=1,4 do SM_MP_item(p,20000+n*10+i) end
  local tool=SM_MP_item(p,20000+n*10+5);tool.getFullType=function() return 'Base.Tweezers' end
  if case[1]=='tourniquet' then local windlass=SM_MP_item(p,20000+n*10+6);windlass.getFullType=function() return 'Base.Screwdriver' end end
  local w=M.add(M.state(p),'gunshot',case[2],1,M.now())
  local started=SM_MP_command(p,'begin',{patient=p.id,injury=w.id,key=case[1]})
  assert(started.ok,case[1]);p.x=1
  local live=SM_MP_command(p,'heartbeat',{token=started.token})
  assert(live.ok==case[3],case[1]..' part '..case[2])
  if live.ok then SM_MP_command(p,'cancel',{token=started.token}) end
 end
end)

test('running and sprinting interrupt self-pressure',function()
 for i,field in ipairs({'running','sprinting'}) do
  local p=SM_MP_player(1201+i,'fast-pressure-'..field);SM_MP_command(p,'hello')
  local injury=M.add(M.state(p),'cut',0,1,M.now())
  local started=SM_MP_command(p,'begin',{patient=p.id,injury=injury.id,key='direct'})
  assert(started.ok);p[field]=true
  assert(not SM_MP_command(p,'heartbeat',{token=started.token}).ok)
  assert(not N.sessions[started.token] and M.runtimeFor(p).pressure==nil)
 end
end)

test('walking still interrupts pressure applied to another patient',function()
 local started=begin(doctor,'direct');assert(started.ok)
 doctor.x=.3
 assert(not SM_MP_command(doctor,'heartbeat',{token=started.token}).ok)
 assert(not N.sessions[started.token] and M.runtimeFor(patient).pressure==nil)
 doctor.x=0
end)

test('wrong client cannot finish another doctor session',function()
 session=begin(doctor,'examine');assert(session.ok)
 assert(not SM_MP_command(second,'finish',{token=session.token}).ok)
 assert(N.sessions[session.token])
 SM_MP_command(doctor,'cancel',{token=session.token})
end)
test('malformed injury evidence rejected',function()
 local bad=SM_MP_command(patient,'injury',{part=17,sequence=1,snapshot={}})
 assert(bad.ok and bad.discarded)
 assert(not N.number(0/0,0,1));assert(not N.number(math.huge,0,1))
end)
test('native injury retransmission cannot import twice',function()
 local evidence={health=80,deep=0,scratch=8,cut=0,bite=0,burn=0,fracture=0,bleeding=1,stitch=0,infection=0,
 bandageLife=-1,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local before=#state.injuries
 assert(SM_MP_command(patient,'injury',{part=1,sequence=2,snapshot=evidence}).ok)
 assert(#state.injuries==before+1)
 assert(SM_MP_command(patient,'injury',{part=1,sequence=2,snapshot=evidence}).ok)
 assert(#state.injuries==before+1)
end)
test('distinct native injuries arriving out of order are both retained',function()
 local evidence={health=80,deep=0,scratch=8,cut=0,bite=0,burn=0,fracture=0,bleeding=1,stitch=0,infection=0,
 bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local before=#state.injuries
 assert(SM_MP_command(patient,'injury',{part=3,sequence=4,snapshot=evidence}).ok)
 assert(N.connections[patient.id].saved.injurySeq==2)
 assert(SM_MP_command(patient,'injury',{part=4,sequence=3,snapshot=evidence}).ok)
 assert(#state.injuries==before+2 and N.connections[patient.id].saved.injurySeq==4)
end)
test('careful checkpoints are ordered and replay-safe',function()
 SM_MP_item(doctor,1004)
 local extraction=M.add(state,'deep',2,1,M.now());extraction.retained=true
 -- Extraction needs tweezers; focus the checkpoint protocol on examination
 -- without manufacturing supplies or replacing the treatment implementation.
 local check=M.T.check;M.T.check=function() return true,nil,{} end
 local commit=M.T.commitWork;local commits=0
 M.T.commitWork=function(_,_,_,_,work) commits=commits+1;work.units[#work.units+1]={quality=.7};return true end
 session=begin(doctor,'extract',true,extraction.id);assert(session.ok)
 assert(not SM_MP_command(doctor,'checkpoint',{token=session.token,step=2,score=.8}).ok)
 SM_MP_CLOCK=SM_MP_CLOCK+1000
 local first=SM_MP_command(doctor,'checkpoint',{token=session.token,step=1,score=.8},'checkpoint-once')
 assert(first.ok and commits==1)
 assert(SM_MP_command(doctor,'checkpoint',{token=session.token,step=1,score=.8},'checkpoint-once').ok and commits==1)
 assert(not SM_MP_command(doctor,'checkpoint',{token=session.token,step=1,score=.8}).ok and commits==1)
 SM_MP_command(doctor,'cancel',{token=session.token})
 M.T.check=check;M.T.commitWork=commit
end)
test('reconnect preserves state and stops offline advancement',function()
 local prior=N.connections[patient.id];local blood=state.blood
 N.connections[patient.id]=nil;SM_MP_CLOCK=SM_MP_CLOCK+100000
 SM_MP_command(patient,'hello')
 assert(M.state(patient)==state and state.blood==blood and state.last==M.now())
 assert(N.connections[patient.id].epoch~=prior.epoch)
 assert(N.connections[patient.id].saved.injurySeq==4)
end)
test('remote physiology runs without a local timed-action queue or thermoregulator',function()
 local old=M.OnlyCure;M.OnlyCure=nil
 local oldRead=M.Native.read
 M.Native.read=function(part,name,...)
  if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end
  return oldRead(part,name,...)
 end
 state.last=M.now()-1
 local ok,err=pcall(M.update,patient)
 M.Native.read=oldRead
 assert(ok,err)
 assert(state.last==M.now())
 M.OnlyCure=old
end)
test('stale client ModData cannot replace server medical state',function()
 local authoritative=N.connections[patient.id].saved.state
 patient.data.SurvivorMedicine={blood=1,injuries={}}
 assert(M.state(patient)==authoritative and patient.data.SurvivorMedicine==authoritative)
end)
test('a new character does not inherit the previous character injuries',function()
 patient.data={};N.connections[patient.id]=nil
 SM_MP_command(patient,'hello')
 assert(M.state(patient)~=state and #M.state(patient).injuries==0)
end)
test('doctor administers one dose to the patient, including on duplicate completion',function()
 local item=SM_MP_item(doctor,1900);item.uses=10
 function item:getFullType() return 'Base.Antibiotics' end
 function item:getEatTime() return 165 end
 function item:hasTag() return false end
 local target=M.state(patient);target.doses={};M.state(doctor).doses={}
 session=SM_MP_command(doctor,'medicine',{patient=patient.id,item=item.id});assert(session.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+4000
 local done=SM_MP_command(doctor,'finish',{token=session.token},'medicine-once')
 assert(done.ok and done.committed and item.uses==9)
 assert(#target.doses==1 and #M.state(doctor).doses==0)
 assert(SM_MP_command(doctor,'finish',{token=session.token},'medicine-once').ok)
 assert(item.uses==9 and #target.doses==1)
end)
test('duplicate forceps do not stack preparation quality',function()
 local p=SM_MP_player(104,'equipment');local bare=M.T.preparation(p,{contamination=0})
 local holder=SM_MP_item(p,3001);function holder:getFullType() return 'Base.SutureNeedleHolder' end
 local equipped=M.T.preparation(p,{contamination=0})
 for i=2,10 do local extra=SM_MP_item(p,3000+i);extra.getFullType=holder.getFullType end
 assert(math.abs(equipped-bare-.05)<.000001)
 assert(M.T.preparation(p,{contamination=0})==equipped)
end)

test('one fragment belongs only to its penetrating wound in a mixed snapshot',function()
 for _,glass in ipairs({false,true}) do
  local s={injuries={},nextId=1}
  M.importSnapshot(patient,s,0,{deep=40,scratch=20,cut=10,bite=0,burn=0,fracture=0,
   bullet=not glass,glass=glass,infection=0,infected=false,covered=false,bleeding=10,stitch=0},M.now())
  local fragments=0
  for _,wound in ipairs(s.injuries) do if wound.retained then
   fragments=fragments+1;assert(wound.kind==(glass and 'deep' or 'gunshot') and wound.debris==glass)
  end end
  assert(fragments==1)
 end
end)

test('culture growth and readiness synchronize item data and inventory fields',function()
 local item=SM_MP_item(doctor,3100);local batch=M.Lab.newBatch(M.now(),.8);item.data.SM_Batch=batch
 local fields,synced=0,0;function item:syncItemFields() fields=fields+1 end
 function item:setName(name) self.name=name end;function item:setCustomName() end;function item:setTexture() end
 local previous=syncItemModData;syncItemModData=function(p,target) if target==item then assert(p==doctor);synced=synced+1 end end
 M.Clinic.tick(doctor);SM_MP_CLOCK=SM_MP_CLOCK+1000;M.Clinic.tick(doctor)
 local growing=batch.phase=='growing' and batch.progress>0 and fields==1 and synced==1
 SM_MP_CLOCK=SM_MP_CLOCK+1440000;M.Clinic.tick(doctor)
 syncItemModData=previous
 assert(growing and batch.phase=='grown' and fields==2 and synced==2)
end)

test('ground culture growth sends an existing-item update without container packets',function()
 local item=SM_MP_item(doctor,3200);doctor:getInventory():Remove(item)
 local batch=M.Lab.newBatch(M.now(),.8);item.data.SM_Batch=batch
 function item:getWorldItem() return {getSquare=function() return {
  getX=function() return 10 end,getY=function() return 20 end,getZ=function() return 0 end} end} end
 function item:setName() end;function item:setCustomName() end;function item:setTexture() end
 function item:syncItemFields() error('ground item cannot use container field synchronization') end
 local items=M.Clinic.items;M.Clinic.items=function() return {item} end
 SM_MP_CLOCK=SM_MP_CLOCK+1000;M.Clinic.tick(doctor)
 SM_MP_CLOCK=SM_MP_CLOCK+1440000;M.Clinic.tick(doctor);M.Clinic.items=items
 local packet=SM_MP_MESSAGES[#SM_MP_MESSAGES]
 assert(packet.command=='culture' and packet.data.item==3200 and packet.data.x==10 and packet.data.y==20)
 assert(packet.data.batch.phase=='grown')
end)

test('patient disconnect cancels treatment without spending doctor supplies',function()
 local d=SM_MP_player(901,'disconnect-doctor');local p=SM_MP_player(902,'disconnect-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello');local injury=M.add(M.state(p),'cut',0,1,M.now());local item=SM_MP_item(d,9001)
 local job=SM_MP_command(d,'begin',{patient=p.id,injury=injury.id,key='ordinary'});assert(job.ok)
 SM_MP_PLAYERS[p.id]=nil;SM_MP_CLOCK=SM_MP_CLOCK+1000
 local beat=SM_MP_command(d,'heartbeat',{token=job.token})
 assert(not beat.ok and not N.sessions[job.token] and item:getContainer()==d:getInventory() and injury.dressing.kind=='none')
 assert(not SM_MP_command(d,'finish',{token=job.token}).ok)
end)

test('tool contact is patient-specific and stable across an online-ID change',function()
 local a=SM_MP_player(903,'source-a');local b=SM_MP_player(904,'source-b');local sa,sb=M.state(a),M.state(b)
 local wa=M.add(sa,'deep',0,1,M.now());local wb=M.add(sb,'deep',0,1,M.now())
 local first,second=M.T.source(doctor,sa,wa),M.T.source(doctor,sb,wb);assert(first~=second)
 local tool=SM_MP_item(doctor,9002);function tool:getFullType() return 'Base.Tweezers' end
 M.S.prepare(tool,'sterilize');M.S.useTool(tool,first)
 local plan={{item=tool,consume=false,group='forceps'}}
 assert(M.T.materials(plan,first).clean==1 and M.T.materials(plan,second).clean==.2)
 local original=a.getOnlineID;a.getOnlineID=function() return 999 end
 assert(M.T.source(doctor,sa,wa)==first);a.getOnlineID=original
end)

local function transferFixture(id)
 local p=SM_MP_player(id,'transfer-'..id);local root=p:getInventory()
 function root:getType() return 'inventory' end;function root:getParent() return nil end;function root:getSourceGrid() return nil end
 function root:DoRemoveItem(item) self:Remove(item) end
 function root:AddItem(item) p.list[#p.list+1]=item;item.container=self;return item end
 function p:removeAttachedItem() end;function p:isEquipped() return false end
 local function container(parent,square)
  local c={list={}}
  function c:getType() return 'medical-storage' end;function c:getParent() return nil end
  function c:getContainingItem() return parent end;function c:getSourceGrid() return square end
  function c:getItems() return {size=function() return #c.list end,get=function(_,index) return c.list[index+1] end} end
  function c:contains(item) for _,inside in ipairs(self.list) do if inside==item then return true end end return false end
  function c:DoRemoveItem(item) for i,inside in ipairs(self.list) do if inside==item then table.remove(self.list,i);item.container=nil;break end end end
  function c:AddItem(item) self.list[#self.list+1]=item;item.container=self;return item end
  return c
 end
 local function item(i,fullType)
  local obj=SM_MP_item(p,i);function obj:getFullType() return fullType end
  function obj:getType() return string.sub(fullType,string.find(fullType,'.',1,true)+1) end
  return obj
 end
 return p,root,container,item
end

test('real shared transfer preserves each tool preparation state on the server',function()
 local p,root,container,item=transferFixture(905)
 local pack=item(9100,'SurvivorMedicine.MedicalPack');local inner=container(pack)
 function pack:getInventory() return inner end
 local tool=item(9101,'Base.Scalpel');local kept=item(9102,'Base.Tweezers')
 for _,obj in ipairs({tool,kept}) do root:DoRemoveItem(obj);inner:AddItem(obj);M.S.prepare(obj,'sterilize') end
 local moved=ISTransferAction:transferItem(p,tool,inner,root,nil)
 assert(moved==tool and root:contains(tool) and not inner:contains(tool))
 assert(M.S.condition(tool).sterile and M.S.condition(kept).sterile)
end)

test('real single-player transfer registers culture storage after the item moves',function()
 local server=isServer;isServer=function() return false end
 local ok,err=pcall(function()
  local p,root,container,item=transferFixture(906);p.isLocalPlayer=function() return true end
  local square={getX=function() return 10 end,getY=function() return 20 end,getZ=function() return 0 end}
  local cupboard=container(nil,square);local jar=item(9200,'SurvivorMedicine.ProductionBatch');jar.data.SM_Batch=M.Lab.newBatch(M.now(),.8)
  assert(ISTransferAction:transferItem(p,jar,root,cupboard,nil)==jar)
  assert(cupboard:contains(jar) and M.state(p).cultureLocations['10:20:0'])
 end)
 isServer=server;assert(ok,tostring(err))
end)

-- Fault injection exercises cleanup after a supply has already been spent.
test('failed inventory transaction synchronizes partial payment and restores operator',function()
 local p=SM_MP_player(907,'transaction');local item=SM_MP_item(p,9300)
 local previous=N.operator;local sync=N.syncInventory;local calls=0
 N.operator=second
 N.syncInventory=function(actor,before)
  calls=calls+1;assert(actor==p and N.operator==second and item:getContainer()==nil)
  sync(actor,before)
 end
 local ok,err=pcall(function() N.transaction(p,function()
  assert(N.operator==p);p:getInventory():Remove(item);error('injected payment failure')
 end) end)
 N.syncInventory=sync;local restored=N.operator==second;N.operator=previous
 assert(not ok and string.find(tostring(err),'injected payment failure',1,true) and calls==1 and restored)
end)

test('synchronization failure also restores transaction operator',function()
 local previous=N.operator;local sync=N.syncInventory
 N.operator=second;N.syncInventory=function() error('injected synchronization failure') end
 local ok,err=pcall(function() N.transaction(doctor,function() return true end) end)
 N.syncInventory=sync;local restored=N.operator==second;N.operator=previous
 assert(not ok and string.find(tostring(err),'injected synchronization failure',1,true) and restored)
end)

test('shared treatment eligibility rejects dressing irrigation and diagnosed infected closure',function()
 local s=M.state(SM_MP_player(908,'eligibility'));local injury=M.add(s,'cut',0,1,M.now())
 injury.contamination=.8
 injury.dressing.kind='ordinary';assert(not M.T.eligible(s,injury,'wash'))
 injury.dressing.kind='none';assert(M.T.eligible(s,injury,'wash'))
 injury.contamination=0
 injury.infection=.5;s.examined[injury.id]=M.now();assert(not M.T.eligible(s,injury,'close'))
 injury.infection=0;assert(M.T.eligible(s,injury,'close'))
end)

test('shared batch observation neither resets on second observer nor advances twice',function()
 local a=SM_MP_player(909,'culture-a');local b=SM_MP_player(910,'culture-b')
 local item=SM_MP_item(a,9400);local batch=M.Lab.newBatch(M.now(),.8);item.data.SM_Batch=batch
 function item:setName() end;function item:setCustomName() end;function item:setTexture() end
 local items=M.Clinic.items;M.Clinic.items=function() return {item} end
 local ok,err=pcall(function()
  M.Clinic.tick(a);local started=batch.last
  SM_MP_CLOCK=SM_MP_CLOCK+1000;M.Clinic.tick(b)
  assert(batch.progress>0 and batch.last>started)
  local progress,last=batch.progress,batch.last;M.Clinic.tick(a)
  assert(batch.progress==progress and batch.last==last)
  M.Clinic.forgetPlayer(a)
  SM_MP_CLOCK=SM_MP_CLOCK+1440000;M.Clinic.tick(b)
  assert(batch.phase=='grown')
 end)
 M.Clinic.items=items;M.Clinic.forgetPlayer(a);M.Clinic.forgetPlayer(b);assert(ok,tostring(err))
end)

test('inventory snapshot remains unchanged by preferred supply planning and live checks reject spent items',function()
 local p=SM_MP_player(911,'menu-inventory');local first=SM_MP_item(p,9500);local preferred=SM_MP_item(p,9501)
 local snapshot=M.T.inventory(p:getInventory());local plan=M.T.plan(p,'ordinary',nil,preferred,snapshot)
 assert(plan and snapshot[1]==first and snapshot[2]==preferred)
 p:getInventory():Remove(first);p:getInventory():Remove(preferred)
 local s=M.state(p);local injury=M.add(s,'cut',0,1,M.now())
 assert(not M.T.check(p,s,injury,'ordinary',false))
end)

test('injury removal clears its examination while preserving other examinations',function()
 local s=M.state(SM_MP_player(912,'examination-cleanup'))
 local a=M.add(s,'cut',0,1,M.now());local b=M.add(s,'cut',1,1,M.now())
 s.examined[a.id]=1;s.examined[b.id]=2
 assert(M.removeInjury(s,1)==a and s.examined[a.id]==nil and s.examined[b.id]==2 and s.injuries[1]==b)
end)

test('fresh wounds suppress impact duplication only on their own body part',function()
 local p=SM_MP_player(913,'impact-regions');local s=M.state(p);local now=M.now()
 M.add(s,'cut',0,1,now)
 M.extended(p,s,{health={[11]=120},impact={source='FALLDOWN',amount=20}},now,1)
 local bruises=0;for _,w in ipairs(s.injuries) do if w.kind=='bruise' and w.part==11 then bruises=bruises+1 end end
 assert(bruises==1)
 local same=SM_MP_player(914,'impact-duplicate');local t=M.state(same);M.add(t,'cut',11,1,now)
 M.extended(same,t,{health={[11]=120},impact={source='FALLDOWN',amount=20}},now,1)
 assert(#t.injuries==1)
end)

test('native treatment ownership respects another doctor as well as custom locks',function()
 local part=patient:getBodyDamage():getBodyParts():get(0);local original=part.manipulatingUsername
 local key='w:'..patient.id..':0';local previous=N.locks[key];N.locks[key]=nil
 local owner=doctor:getUsername();part.manipulatingUsername=function() return owner end
 local ok,err=pcall(function()
  assert(N.canNativeTreat(doctor,patient,0) and not N.canNativeTreat(second,patient,0))
  owner=nil;assert(N.canNativeTreat(second,patient,0))
  N.locks[key]='custom-session';assert(not N.canNativeTreat(doctor,patient,0))
 end)
 N.locks[key]=previous;part.manipulatingUsername=original;assert(ok,tostring(err))
end)

test('real shared insertion preserves incoming and stored supply preparation',function()
 local p,root,container,item=transferFixture(915)
 local pack=item(9600,'SurvivorMedicine.MedicalPack');local inner=container(pack)
 function pack:getInventory() return inner end
 local kept=item(9601,'Base.Tweezers');root:DoRemoveItem(kept);inner:AddItem(kept);M.S.prepare(kept,'sterilize')
 local incoming=item(9602,'Base.Scalpel');M.S.prepare(incoming,'sterilize')
 assert(ISTransferAction:transferItem(p,incoming,root,inner,nil)==incoming)
 assert(inner:contains(incoming))
 assert(M.S.condition(incoming).sterile and M.S.condition(kept).sterile)
end)

test('patient-recognized callback medicines share menu and server eligibility',function()
 local d,p=SM_MP_player(916,'medicine-doctor'),SM_MP_player(917,'medicine-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local item=SM_MP_item(d,9700)
 function item:getFullType() return 'Example.CallbackRemedy' end
 function item:getReduceInfectionPower() return 0 end
 function item:getEatTime() return 165 end;function item:hasTag() return false end
 local ds,ps=M.state(d),M.state(p);ps.learnedMedicines[item:getFullType()]=20
 local allowed,power=M.medicineOffer(item,ps,ds);assert(allowed and power==20)
 local job=SM_MP_command(d,'medicine',{patient=p.id,item=item.id});assert(job.ok)
 SM_MP_command(d,'cancel',{token=job.token})
 M.registerMedicine(item:getFullType(),0)
 assert(not M.medicineOffer(item,ps,ds) and not SM_MP_command(d,'medicine',{patient=p.id,item=item.id}).ok)
 M.medicineDefinitions[item:getFullType()]=nil
end)

test('doctor-recognized saturated callback remedy still grants its advertised treatment',function()
 local d,p=SM_MP_player(918,'known-doctor'),SM_MP_player(919,'saturated-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local item=SM_MP_item(d,9800)
 function item:getFullType() return 'Example.DoctorKnownRemedy' end
 function item:getReduceInfectionPower() return 0 end
 function item:getEatTime() return 165 end;function item:hasTag() return false end
 function p:getReduceInfectionPower() return 50 end
 local ds,ps=M.state(d),M.state(p);ds.learnedMedicines[item:getFullType()]=20
 local job=SM_MP_command(d,'medicine',{patient=p.id,item=item.id});assert(job.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+4000
 assert(SM_MP_command(d,'finish',{token=job.token}).committed)
 assert(item.uses==0 and #ps.doses==1 and ps.doses[1].strength==.4 and #ds.doses==0)
end)

test('cooperative administration of real half-eaten Food grants only a half dose',function()
 local d,p=SM_MP_player(920,'food-doctor'),SM_MP_player(921,'food-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local item=SM_MP_EDIBLE;d.list[1]=item
 local inventory=d:getInventory()
 function inventory:getFirstTagEvalRecurse() return nil end
 function inventory:getFirstTypeEvalRecurse() return nil end
 local calls=0
 function p:Eat(food,amount) assert(food==item and amount==1);calls=calls+1;food:setHungChange(0) end
 assert(instanceof(item,'Food') and math.abs(M.foodMedicineFraction(item,1)-.5)<1e-6)
 local job=SM_MP_command(d,'medicine',{patient=p.id,item=item:getID()});assert(job.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+60000;N.sessions[job.token].heartbeat=SM_MP_CLOCK/1000
 local done=SM_MP_command(d,'finish',{token=job.token},'half-food-finish')
 assert(done.committed and calls==1 and #M.state(p).doses==1 and M.state(p).doses[1].strength==.5)
 assert(SM_MP_command(d,'finish',{token=job.token},'half-food-finish').committed and calls==1)
end)

test('Quick completion without its supplies returns a terminal failure and releases locks',function()
 local d,p=SM_MP_player(922,'missing-supply-doctor'),SM_MP_player(923,'missing-supply-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local state=M.state(p);local wound=M.add(state,'cut',0,1,M.now());local bandage=SM_MP_item(d,9901)
 local job=SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='ordinary'});assert(job.ok)
 d:getInventory():Remove(bandage);SM_MP_CLOCK=SM_MP_CLOCK+6000;N.sessions[job.token].heartbeat=SM_MP_CLOCK/1000
 local done=SM_MP_command(d,'finish',{token=job.token},'missing-supply-finish')
 assert(not done.ok and done.reason=='unavailable' and not done.committed)
 assert(not N.sessions[job.token] and not N.locks['w:'..p.id..':0'] and not N.connections[d.id].active)
 assert(wound.dressing.kind=='none')
 local retry=SM_MP_command(d,'finish',{token=job.token},'missing-supply-finish')
 assert(not retry.ok and retry.reason=='unavailable' and wound.dressing.kind=='none')
end)

test('server rejects Quick requests for required minigames and accepts Careful treatment',function()
 local previous=SandboxVars;SandboxVars={SurvivorMedicine={RequireMinigames=true,Minigames=false}}
 local ok,err=pcall(function()
  local d,p=SM_MP_player(940,'required-doctor'),SM_MP_player(941,'required-patient')
  SM_MP_command(d,'hello');SM_MP_command(p,'hello')
  local needle=SM_MP_item(d,10700);function needle:getFullType() return 'Base.SutureNeedle' end
  local w=M.add(M.state(p),'cut',0,1,M.now())
  local quick=SM_MP_command(d,'begin',{patient=p.id,injury=w.id,key='close',careful=false})
  assert(not quick.ok and not w.stages.close)
  local careful=SM_MP_command(d,'begin',{patient=p.id,injury=w.id,key='close',careful=true})
  assert(careful.ok and careful.careful and careful.work and not w.stages.close)
  assert(not SM_MP_command(d,'finish',{token=careful.token}).ok)
  assert(SM_MP_command(d,'cancel',{token=careful.token}).ok)
  assert(not SM_MP_command(d,'clinic',{key='test',item=10700,careful=false}).ok)
 end)
 SandboxVars=previous;assert(ok,tostring(err))
end)

test('server requires explicit dressing removal and rechecks access before paying for surgery',function()
 local d,p=SM_MP_player(8810,'access-doctor'),SM_MP_player(8811,'access-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local needle=SM_MP_item(d,18810);function needle:getFullType() return 'Base.SutureNeedle' end
 local wound=M.add(M.state(p),'cut',0,1,M.now());wound.dressing.kind='pressure'
 local denied=SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='close'})
 assert(not denied.ok and #d.list==1 and not N.connections[d.id].active)
 local removal=SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='remove'})
 assert(removal.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+removal.duration*1000+200
 N.sessions[removal.token].heartbeat=SM_MP_CLOCK/1000
 assert(SM_MP_command(d,'finish',{token=removal.token}).ok and wound.dressing.kind=='none' and #d.list==1)
 local surgery=SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='close'})
 assert(surgery.ok)
 wound.dressing.kind='pressure'
 SM_MP_CLOCK=SM_MP_CLOCK+surgery.duration*1000+200
 N.sessions[surgery.token].heartbeat=SM_MP_CLOCK/1000
 assert(not SM_MP_command(d,'finish',{token=surgery.token}).ok)
 assert(#d.list==1 and not wound.stages.close and wound.dressing.kind=='pressure' and not N.sessions[surgery.token])
end)

test('selected dressing material is server validated, retained and never substituted at completion',function()
 local d,p=SM_MP_player(8890,'material-doctor'),SM_MP_player(8891,'material-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local bandage=SM_MP_item(d,18890)
 local wound=M.add(M.state(p),'cut',0,1,M.now())
 local function request(material)
  return SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='ordinary',material=material})
 end
 assert(not request('Base.RippedSheets').ok)
 assert(not request('Base.Bandaid').ok)
 assert(not request({}).ok)
 local rag=SM_MP_item(d,18891);function rag:getFullType() return 'Base.RippedSheets' end
 local action=request('Base.RippedSheets');assert(action.ok and N.sessions[action.token].material=='Base.RippedSheets')
 SM_MP_CLOCK=SM_MP_CLOCK+action.duration*1000+200;N.sessions[action.token].heartbeat=SM_MP_CLOCK/1000
 local result=SM_MP_command(d,'finish',{token=action.token,material='Base.Bandage'})
 assert(result.ok and #d.list==1 and d.list[1]==bandage)
 local replacement=SM_MP_item(d,18892);function replacement:getFullType() return 'Base.RippedSheets' end
 action=request('Base.RippedSheets');assert(action.ok)
 d:getInventory():Remove(replacement)
 SM_MP_CLOCK=SM_MP_CLOCK+action.duration*1000+200;N.sessions[action.token].heartbeat=SM_MP_CLOCK/1000
 assert(not SM_MP_command(d,'finish',{token=action.token}).ok)
 assert(#d.list==1 and d.list[1]==bandage)
end)

test('server returns exact dirty cloth to the treating doctor once and ignores replayed removal',function()
 local d,p=SM_MP_player(8930,'cloth-doctor'),SM_MP_player(8931,'cloth-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 SM_MP_item(d,18930);local rag=SM_MP_item(d,18931);function rag:getFullType() return 'Base.RippedSheets' end
 local wound=M.add(M.state(p),'deep',0,1,M.now())
 local function begin(key) return SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key=key}) end
 local function finish(action,rid)
  SM_MP_CLOCK=SM_MP_CLOCK+action.duration*1000+200;N.sessions[action.token].heartbeat=SM_MP_CLOCK/1000
  return SM_MP_command(d,'finish',{token=action.token},rid)
 end
 local bandage=begin('pressure');assert(bandage.ok and finish(bandage).ok)
 assert(#d.list==0 and #p.list==0 and wound.dressing.capacity==2.5)
 assert(wound.dressing.materials['Base.Bandage']==1 and wound.dressing.materials['Base.RippedSheets']==1)
 local removal=begin('remove');local random=ZombRand;ZombRand=function() return 0 end
 local completed=removal.ok and finish(removal,'return-cloth-once').ok;ZombRand=random;assert(completed)
 assert(#d.list==2 and #p.list==0 and wound.dressing.kind=='none')
 local types={};for _,item in ipairs(d.list) do types[item:getFullType()]=(types[item:getFullType()] or 0)+1 end
 assert(types['Base.BandageDirty']==1 and types['Base.RippedSheetsDirty']==1)
 assert(SM_MP_command(d,'finish',{token=removal.token},'return-cloth-once').ok and #d.list==2)
 assert(not begin('remove').ok and #d.list==2)
end)

test('separate wound dressing remains independent across doctors and copied state',function()
 local d,p,second=SM_MP_player(8950,'shared-doctor'),SM_MP_player(8951,'shared-patient'),SM_MP_player(8952,'shared-second')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello');SM_MP_command(second,'hello')
 SM_MP_item(d,18950)
 local state=M.state(p);local cut=M.add(state,'cut',0,1,M.now());local bite=M.add(state,'bite',0,1,M.now())
 assert(cut.dressing~=bite.dressing)
 local begin=SM_MP_command(d,'begin',{patient=p.id,injury=cut.id,key='ordinary'})
 assert(begin.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+begin.duration*1000+200;N.sessions[begin.token].heartbeat=SM_MP_CLOCK/1000
 assert(SM_MP_command(d,'finish',{token=begin.token}).ok)
 assert(#d.list==0 and cut.dressing.kind=='ordinary' and bite.dressing.kind=='none')
 SM_MP_item(d,18951)
 local secondDressing=SM_MP_command(d,'begin',{patient=p.id,injury=bite.id,key='ordinary'})
 assert(secondDressing.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+secondDressing.duration*1000+200;N.sessions[secondDressing.token].heartbeat=SM_MP_CLOCK/1000
 assert(SM_MP_command(d,'finish',{token=secondDressing.token}).ok and #d.list==0)
 -- Simulate the copied server state arriving on a client: table references
 -- are copied separately, so the normal binding must restore the shared one.
 local mirror=N.copy(state);M.bindDressings(mirror)
 assert(mirror.injuries[1].dressing~=mirror.injuries[2].dressing and mirror.injuries[1].dressing.kind=='ordinary' and mirror.injuries[2].dressing.kind=='ordinary')
 local removal=SM_MP_command(second,'begin',{patient=p.id,injury=cut.id,key='remove'})
 assert(removal.ok)
 SM_MP_CLOCK=SM_MP_CLOCK+removal.duration*1000+200;N.sessions[removal.token].heartbeat=SM_MP_CLOCK/1000
 local random=ZombRand;ZombRand=function() return 0 end
 local ok=SM_MP_command(second,'finish',{token=removal.token},'shared-remove-once').ok;ZombRand=random
 assert(ok and cut.dressing.kind=='none' and bite.dressing.kind=='ordinary' and #second.list==1)
 assert(SM_MP_command(second,'finish',{token=removal.token},'shared-remove-once').ok and #second.list==1)
end)

test('server spends the doctor spirit dose once, keeps the bottle, and rejects diluted reserves',function()
 local d,p=SM_MP_player(8940,'alcohol-doctor'),SM_MP_player(8941,'alcohol-patient')
 SM_MP_command(d,'hello');SM_MP_command(p,'hello')
 local bottle=SM_MP_item(d,18940);function bottle:getFullType() return 'Base.Vodka' end
 local fluid={amount=.5,strength=.4,getAmount=function(self) return self.amount end,adjustAmount=function(self,n) self.amount=n end}
 function fluid:getProperties() local f=self;return {getAlcohol=function() return f.amount*f.strength end} end
 function bottle:getFluidContainer() return fluid end
 local wound=M.add(M.state(p),'deep',0,1,M.now());wound.contamination=.8
 local function begin() return SM_MP_command(d,'begin',{patient=p.id,injury=wound.id,key='disinfect'}) end
 local function finish(action,rid)
  SM_MP_CLOCK=SM_MP_CLOCK+action.duration*1000+200;N.sessions[action.token].heartbeat=SM_MP_CLOCK/1000
  return SM_MP_command(d,'finish',{token=action.token},rid)
 end
 local first=begin();assert(first.ok and finish(first,'alcohol-dose-once').ok)
 assert(math.abs(fluid.amount-.35)<.000001 and #d.list==1 and #p.list==0 and wound.sterileUntil>M.now())
 assert(SM_MP_command(d,'finish',{token=first.token},'alcohol-dose-once').ok and math.abs(fluid.amount-.35)<.000001)
 wound.sterileUntil=0
 local second=begin();assert(second.ok);fluid.strength=.2;local before=wound.contamination
 assert(not finish(second).ok and fluid.amount==.35 and wound.contamination==before)
end)

test('staged native server scheduler settles every tick and rebases after physiology',function()
 local p=SM_MP_player(9901,'native-scheduler');SM_MP_command(p,'hello')
 local connection=N.connections[p.id]
 local connections,sessions,bridge=N.connections,N.sessions,N.nativeBridge
 local compensation,observe,update,clinic=M.Compensation.tick,M.NativeWounds.observePlayer,M.update,M.Clinic.tick
 local players,time=getOnlinePlayers,getGameTime
 local calls={};local initialSeen={}
 N.connections={[p.id]=connection};N.sessions={};N.nativeBridge=true
 getOnlinePlayers=function() return {size=function() return 1 end,get=function() return p end} end
 getGameTime=function() return {getMultiplier=function() return .8 end} end
 M.Compensation.tick=function(_,_,baseline) calls[#calls+1]=baseline and 'baseline' or 'settle' end
 M.NativeWounds.observePlayer=function(_,_,_,_,options) calls[#calls+1]='observe';initialSeen[#initialSeen+1]=options and options.initial or false;return false end
 M.update=function() calls[#calls+1]='physiology' end;M.Clinic.tick=function() end
 local ok,err=pcall(function()
  connection.lastTick=nil;connection.lastSend=nil;N.serverTick()
  assert(table.concat(calls,',')=='settle,observe,physiology,baseline')
  assert(initialSeen[1]==true and connection.nativeInitial==false)
  calls={};SM_MP_CLOCK=SM_MP_CLOCK+100
  M.NativeWounds.observePlayer=function()
   calls[#calls+1]='observe';return true,{{part=0,snapshot={health=90,scratch=12}}}
  end
  N.serverTick()
  assert(table.concat(calls,',')=='settle,observe,baseline')
  assert(#connection.nativeReceipts==1 and connection.nativeReceipts[1].snapshot.scratch==12)
 end)
 N.connections,N.sessions,N.nativeBridge=connections,sessions,bridge
 M.Compensation.tick,M.NativeWounds.observePlayer,M.update,M.Clinic.tick=compensation,observe,update,clinic
 getOnlinePlayers,getGameTime=players,time;SM_MP_PLAYERS[p.id]=nil;connections[p.id]=nil
 assert(ok,tostring(err))
end)
test('staged native receipt rolls back failed projection and retries once',function()
 local p=SM_MP_player(9902,'native-receipt');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne
 local attempts=0;N.nativeBridge=true
 M.NativeWounds.observeOne=function() return false end
 M.NativeWounds.projectOne=function()
  attempts=attempts+1;if attempts==1 then error('injected projection failure') end
 end
 local state=M.state(p)
 local evidence={health=90,deep=20,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=true,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local ok,err=pcall(function()
  local failed=SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0})
  assert(not failed.ok and #state.injuries==0,'first: ok='..tostring(failed.ok)..', count='..#state.injuries..', attempts='..attempts)
  local recovered=SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0})
  -- A gunshot may legitimately generate a joint complication. Check the
  -- imported gunshot and the complete result separately from that random roll.
  local count,gunshots=#state.injuries,0
  for _,wound in ipairs(state.injuries) do if wound.kind=='gunshot' then gunshots=gunshots+1 end end
  assert(recovered.ok and gunshots==1 and state.injuries[1].nativeScale==20,
   'retry: ok='..tostring(recovered.ok)..', count='..#state.injuries..', scale='..tostring(state.injuries[1] and state.injuries[1].nativeScale)..', attempts='..attempts)
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok and #state.injuries==count and state.injuries[1].severity==1)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)
test('staged native receipt acknowledges an exact server echo but keeps a distinct hit',function()
 local p=SM_MP_player(9903,'native-echo');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end
 M.NativeWounds.observeOne=function() return false end
 local state=M.state(p)
 local evidence={health=90,deep=0,scratch=0,cut=12,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local ok,err=pcall(function()
  M.NativeWounds.importEvidence(p,state,0,evidence,M.now())
  local before=state.injuries[1].severity
  N.connections[p.id].nativeReceipts={{id=1,part=0,snapshot=N.copy(evidence),created=SM_MP_CLOCK/1000}}
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok)
  assert(#state.injuries==1 and state.injuries[1].severity==before)
  local second=N.copy(evidence);second.cut=19;second.health=88
  assert(SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=second,generation=0}).ok)
  assert(#state.injuries==1 and state.injuries[1].severity>before)
  local after=state.injuries[1].severity
  N.connections[p.id].nativeReceipts={{id=2,part=0,snapshot=N.copy(evidence),created=SM_MP_CLOCK/1000-11}}
  assert(SM_MP_command(p,'injury',{part=0,sequence=3,snapshot=evidence,generation=0}).ok)
  assert(state.injuries[1].severity>after)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)
test('staged receipt sees a native hit before the next server tick without importing its echo twice',function()
 local p=SM_MP_player(9904,'native-early');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end
 local evidence={health=90,deep=0,scratch=12,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local state=M.state(p)
 M.NativeWounds.observeOne=function(player,s,index,now)
  M.NativeWounds.importEvidence(player,s,index,evidence,now);return true,evidence
 end
 local ok,err=pcall(function()
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok)
  assert(#state.injuries==1 and state.injuries[1].kind=='scratch' and state.injuries[1].severity==.6)
  assert(#N.connections[p.id].nativeReceipts==1 and N.connections[p.id].nativeReceipts[1].claimed)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)
test('staged receipt retains a different native hit already awaiting observation',function()
 local p=SM_MP_player(9905,'native-concurrent');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end
 local server={health=90,deep=0,scratch=12,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local client=N.copy(server);client.scratch=0;client.cut=15;client.health=88
 local state=M.state(p)
 M.NativeWounds.observeOne=function(player,s,index,now)
  M.NativeWounds.importEvidence(player,s,index,server,now);return true,server
 end
 local ok,err=pcall(function()
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=client,generation=0}).ok)
  assert(#state.injuries==2 and state.injuries[1].kind=='scratch' and state.injuries[2].kind=='cut')
  assert(state.injuries[1].dressing~=state.injuries[2].dressing)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)
test('healing an injury interrupts its active multiplayer pressure session',function()
 local p=SM_MP_player(9913,'healed-pressure');SM_MP_command(p,'hello')
 local state=M.state(p);local wound=M.add(state,'cut',0,1,M.now())
 local started=SM_MP_command(p,'begin',{patient=p.id,injury=wound.id,key='direct'})
 assert(started.ok and M.runtimeFor(p).pressure==wound.id)
 for i=#state.injuries,1,-1 do if state.injuries[i]==wound then M.removeInjury(state,i) end end
 local result=SM_MP_command(p,'heartbeat',{token=started.token})
 assert(not result.ok and not N.sessions[started.token] and M.runtimeFor(p).pressure==nil)
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
end)
test('a delayed injury from before a full heal cannot recreate the wound',function()
 local p=SM_MP_player(9906,'native-heal-order');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end;M.NativeWounds.observeOne=function() return false end
 local state=M.state(p);state.nativeResets={[0]=1}
 local evidence={health=90,deep=0,scratch=12,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local ok,err=pcall(function()
  local stale=SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0})
  assert(stale.ok and stale.discarded and #state.injuries==0)
  local fresh=SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=evidence,generation=1})
  assert(fresh.ok and not fresh.discarded and #state.injuries==1)
  -- A future-sequence report can be buffered before a heal. Recheck its
  -- generation when the missing earlier sequence eventually arrives.
  assert(SM_MP_command(p,'injury',{part=0,sequence=4,snapshot=evidence,generation=1}).ok)
  state.nativeResets[0]=2
  assert(SM_MP_command(p,'injury',{part=1,sequence=3,snapshot=evidence,generation=0}).ok)
  assert(N.connections[p.id].saved.injuryDiscarded[4] and #M.onPart(state,0)==1 and #M.onPart(state,1)==1)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)
test('client heal witness is rejected without altering injuries',function()
 local p=SM_MP_player(9915,'denied-client-heal');SM_MP_command(p,'hello')
 local state=M.state(p);M.add(state,'scratch',0,1,0)
 local snap={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,resetWitness={}}
 local result=SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=snap,generation=0})
 assert(result.ok and result.discarded and #M.onPart(state,0)==1 and M.resetGeneration(state,0)==0)
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
end)
test('future-generation injury waits for earlier sequence before applying',function()
 local p=SM_MP_player(9914,'future-generation');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end;M.NativeWounds.observeOne=function() return false end
 local state=M.state(p);local saved=N.connections[p.id].saved;local part=p:getBodyDamage():getBodyParts():get(0)
 local evidence={health=90,deep=0,scratch=12,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 local ok,err=pcall(function()
  local receipt={id=1,part=0,snapshot=N.copy(evidence),created=SM_MP_CLOCK/1000}
  N.connections[p.id].nativeReceipts={receipt}
  local before=part:getHealth()
  assert(SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=evidence,generation=1}).ok)
  assert(saved.injuryPending[2] and not saved.injuryPending[2].serverEcho and not receipt.claimed
   and not saved.injuryDiscarded[2] and part:getHealth()==before)
  state.nativeResets={[0]=1}
  local first=N.copy(evidence);first.health=before
  assert(SM_MP_command(p,'injury',{part=1,sequence=1,snapshot=first,generation=0}).ok)
  assert(saved.injurySeq==2 and not saved.injuryDiscarded[2] and #M.onPart(state,0)==1 and part:getHealth()==90)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil;assert(ok,tostring(err))
end)
test('retry of buffered pre-heal injury cannot lower restored health',function()
 local p=SM_MP_player(9912,'native-heal-retry');SM_MP_command(p,'hello')
 local bridge=N.nativeBridge;N.nativeBridge=true
 local saved=N.connections[p.id].saved;local state=M.state(p);state.nativeResets={[0]=1}
 local part=p:getBodyDamage():getBodyParts():get(0)
 local evidence={health=30,deep=0,scratch=12,cut=0,bite=0,burn=0,fracture=0,bleeding=2,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false}
 saved.injuryPending[2]={part=0,snapshot=evidence,generation=0}
 local ok,err=pcall(function()
  local before=part:getHealth()
  local reply=SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=evidence,generation=0})
  assert(reply.ok and reply.discarded and part:getHealth()==before and saved.injuryDiscarded[2])
 end)
 N.nativeBridge=bridge;N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil;assert(ok,tostring(err))
end)
test('client fracture reports preserve a newer server fracture and do not change health',function()
 local p=SM_MP_player(9911,'client-fracture');SM_MP_command(p,'hello')
 local bridge,project,observe,nativeRead=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne,M.Native.read;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end;M.NativeWounds.observeOne=function() return false end
 M.Native.read=function(part,name) if type(part)=='table' and name=='getFractureTime' then return part:getFractureTime() end return nativeRead(part,name) end
 local evidence={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,fractureUpdate=40}
 local part=p:getBodyDamage():getBodyParts():get(0);local health=part:getHealth()
 local ok,err=pcall(function()
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok)
  assert(part:getFractureTime()==40 and part:getHealth()==health)
  part:setFractureTime(50);evidence.fractureUpdate=20
  assert(SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=evidence,generation=0}).ok)
  assert(part:getFractureTime()==50 and part:getHealth()==health)
  evidence.fractureUpdate=-1
  local rejected=SM_MP_command(p,'injury',{part=0,sequence=3,snapshot=evidence,generation=0})
  assert(rejected.ok and rejected.discarded and part:getFractureTime()==50)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne,M.Native.read=bridge,project,observe,nativeRead
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil;assert(ok,tostring(err))
end)
test('external bathing effects are ordered, validated and do not change body health',function()
 local p=SM_MP_player(9910,'native-bath-effects');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end;M.NativeWounds.observeOne=function() return false end
 local state=M.state(p);local w=M.add(state,'burn',0,1,0);w.contamination=.8
 local evidence={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
  healingEffect='plantain',effectValue=25,effectTargets=M.nativeEffectTargets(state,0,'plantain')}
 local part=p:getBodyDamage():getBodyParts():get(0);local health=part:getHealth()
 local ok,err=pcall(function()
  local wash=N.copy(evidence);wash.healingEffect='burnClean';wash.effectValue=0
  assert(SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=wash,generation=0}).ok)
  assert(w.contamination==.8 and not w.topicals)
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok)
  assert(w.topicals.plantain.strength==.25 and w.contamination==.24 and w.burnWashReference and part:getHealth()==health)
  local expires=w.topicals.plantain.expires;SM_MP_CLOCK=SM_MP_CLOCK+60000
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok and w.topicals.plantain.expires==expires)
  local invalid=N.copy(evidence);invalid.healingEffect='unknown'
  local result=SM_MP_command(p,'injury',{part=0,sequence=3,snapshot=invalid,generation=0})
  assert(result.ok and result.discarded and part:getHealth()==health)
  local stale=N.copy(wash);w.contamination=.9
  assert(SM_MP_command(p,'injury',{part=0,sequence=4,snapshot=stale,generation=0}).ok and w.contamination==.9)
  w.contamination=.8;M.add(state,'burn',0,1,1);local before=w.contamination
  assert(SM_MP_command(p,'injury',{part=0,sequence=5,snapshot=stale,generation=0}).ok and w.contamination==before)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil;assert(ok,tostring(err))
end)
test('infection reductions affect only unchanged wounds observed at request time',function()
 local p=SM_MP_player(9890,'infection-target');SM_MP_command(p,'hello')
 local bridge=N.nativeBridge;N.nativeBridge=true
 local state=M.state(p);local first=M.add(state,'cut',0,1,0);first.infection=.8
 local second=M.add(state,'burn',0,1,0);second.infection=.5
 local targets=M.Native.infectionTargets(state,0)
 local newer=M.add(state,'bite',0,1,0);newer.infection=.9
 local snapshot={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
  infectionDelta=-20,infectionTargets=targets}
 local ok,err=pcall(function()
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=snapshot,generation=0}).ok)
  assert(math.abs(first.infection-.6)<.001 and math.abs(second.infection-.3)<.001 and newer.infection==.9)
  local current=M.Native.infectionTargets(state,0)
  M.add(state,'cut',0,1,1);local before=first.infection
  second.infection=.9
  snapshot.infectionTargets=current
  assert(SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=snapshot,generation=0}).ok)
  assert(first.infection==before and second.infection==.9)
  local malformed=N.copy(snapshot);malformed.infectionTargets[1].scale=-1
  local result=SM_MP_command(p,'injury',{part=0,sequence=3,snapshot=malformed,generation=0})
  assert(result.ok and result.discarded)
 end)
 N.nativeBridge=bridge;N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil;assert(ok,tostring(err))
end)
test('external timer healing is validated, applied once and does not change body health',function()
 local p=SM_MP_player(9907,'native-timer-healing');SM_MP_command(p,'hello')
 local bridge,project,observe=N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne;N.nativeBridge=true
 M.NativeWounds.projectOne=function() end;M.NativeWounds.observeOne=function() return false end
 local state=M.state(p);local w=M.add(state,'cut',0,1,0)
 local evidence={health=1,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
  bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
  timerGetter='getCutTime',timerDelta=10,timerWound=w.id,timerScale=w.nativeScale or 40*w.severity}
 local part=p:getBodyDamage():getBodyParts():get(0);local health=part:getHealth()
 local ok,err=pcall(function()
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok)
  assert(math.abs(w.progress-.25)<.001 and part:getHealth()==health)
  assert(SM_MP_command(p,'injury',{part=0,sequence=1,snapshot=evidence,generation=0}).ok and math.abs(w.progress-.25)<.001)
  local invalid=N.copy(evidence);invalid.timerGetter='getFractureTime'
  local rejected=SM_MP_command(p,'injury',{part=0,sequence=2,snapshot=invalid,generation=0})
  assert(rejected.ok and rejected.discarded and math.abs(w.progress-.25)<.001)
  local newer=M.add(state,'avulsion',0,2,0)
  local stale=SM_MP_command(p,'injury',{part=0,sequence=3,snapshot=evidence,generation=0})
  assert(stale.ok and math.abs(w.progress-.25)<.001 and newer.progress==0)
  for i=#state.injuries,1,-1 do if state.injuries[i]==newer then M.removeInjury(state,i) end end
  M.add(state,'cut',0,1,1);local mergedProgress=w.progress
  local merged=SM_MP_command(p,'injury',{part=0,sequence=4,snapshot=evidence,generation=0})
  assert(merged.ok and w.progress==mergedProgress)
 end)
 N.nativeBridge,M.NativeWounds.projectOne,M.NativeWounds.observeOne=bridge,project,observe
 N.connections[p.id]=nil;SM_MP_PLAYERS[p.id]=nil
 assert(ok,tostring(err))
end)

M.Native.install=SM_MP_NATIVE_INSTALL
for key,value in pairs(SM_MP_SAVED) do
 if key=='now' then M.now=value elseif key=='capture' then M.capture=value else _G[key]=value end
end
