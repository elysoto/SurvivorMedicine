local M=SurvivorMedicine
local oldEnabled=M.enabled;M.enabled=true
local savedRuntime=M.runtime;M.runtime={}
local function fixture()
 local p={getPlayerNum=function() return 77 end,setIsFarming=function() end,data={}}
 function p:getModData() return self.data end
 function p:getInventory() return {getItems=function() return {size=function() return 0 end} end} end
 function p:getPerkLevel() return 0 end
 function p:getTimedActionToRetrigger() return self.retrigger end
 function p:setTimedActionToRetrigger(action) self.retrigger=action end
 function p:getCharacterActions() return {isEmpty=function() return not self.nativeBusy end,size=function() return 0 end,contains=function() return false end} end
 function p:isLocalPlayer() return true end
 function p:isDead() return self.dead==true end
 function p:isAsleep() return self.asleep==true end
 function p:isRunning() return self.running==true end
 function p:isSprinting() return self.sprinting==true end
 function p:isAiming() return self.aiming==true end
 function p:isAttacking() return self.attacking==true end
 function p:isDriving() return self.driving==true end
 function p:isPlayerMoving() return self.moving==true end
 local q=ISTimedActionQueue.getTimedActionQueue(p)
 local rt=M.runtimeFor(p);rt.pressureReturn=nil
 local function action(key)
  return {character=p,key=key,begin=function(a) a.started=true end,
   isStarted=function(a) return a.started==true end,
   isValidStart=function() return true end,forceCancel=function(a) a.wasCancelled=true end}
 end
 local active=action('direct');active.started=true;active.patient=p;active.id=1;active.cleanup=M.Action.cleanup
 q.queue={active};q.current=active;rt.treatmentAction=active;rt.pressure=1;rt.pressureOwner=active
 function p:StopAllActionQueue() active.finished=true;rt.treatmentAction=nil;rt.pressure=nil end
 return p,q,rt,active,action
end
for _,route in ipairs({'add','direct','after'}) do
 local p,q,rt,active,action=fixture();local next=action('ordinary')
 if route=='add' then ISTimedActionQueue.add(next)
 elseif route=='direct' then q:addToQueue(next)
 else ISTimedActionQueue.addAfter(active,next) end
 assert(active.finished and not rt.pressure and q.queue[1]==next and next.started,route)
end
local p,q,rt,active,action=fixture()
local first,second,third=action('first'),action('second'),action('third')
q.queue={active,first,third}
ISTimedActionQueue.addAfter(first,second)
assert(not rt.pressure and #q.queue==3 and q.queue[1]==first and q.queue[2]==second and q.queue[3]==third)
assert(not first.wasCancelled and not third.wasCancelled)
for _,blocked in ipairs({'ignored','invalid','same','missing','full','favorite','allowed'}) do
 local p,q,rt,active,action=fixture();local transfer=action()
 transfer.Type='ISInventoryTransferAction'
 local item={isFavorite=function() return blocked=='favorite' end}
 local src={contains=function() return blocked~='missing' end,isRemoveItemAllowed=function() return true end}
 local dest={contains=function() return false end,isItemAllowed=function() return true end,isInside=function() return false end,
  hasRoomFor=function() return blocked~='full' end,isInCharacterInventory=function() return false end}
 transfer.item=item;transfer.srcContainer=src;transfer.destContainer=blocked=='same' and src or dest
 transfer.ignoreAction=blocked=='ignored';transfer.isValid=function() return true end
 transfer.isValidStart=function() return blocked~='invalid' end
 ISTimedActionQueue.add(transfer)
 if blocked=='allowed' then assert(not rt.pressure and q.queue[1]==transfer)
 else assert(rt.pressure==1 and not active.finished,blocked) end
end
-- Exercise queue-idle return separately from rendering/native action creation.
local savedBegin=M.Action.begin;local savedOnlyCure=M.OnlyCure;M.OnlyCure=nil
M.Action.begin=function(a) a.started=true;M.bindTreatmentAction(a,true) end
local function injured()
 local p,q,rt,active,action=fixture()
 local w=M.add(M.state(p),'gunshot',0,1,0)
 return p,q,rt,active,action,w
end
local p,q,rt,active,action,w=injured()
local drink,clothes=action(),action();drink.Type='ISTakeWaterAction';clothes.Type='ISWearClothing'
ISTimedActionQueue.add(drink);ISTimedActionQueue.add(clothes)
assert(not rt.pressure and rt.pressureReturn and #q.queue==2)
M.resumePressure(p);assert(q.queue[1]==drink)
q:onCompleted(drink);M.resumePressure(p);assert(q.queue[1]==clothes and not rt.pressure)
q:onCompleted(clothes);M.resumePressure(p);assert(not rt.pressure)
M.resumePressure(p);assert(rt.pressure==w.id and not rt.pressureReturn and q.queue[1].key=='direct')
-- Toggle stops active pressure without requeueing it, and can start it again.
M.queue(p,w.id,'direct',false);assert(not rt.pressure and #q.queue==0)
M.queue(p,w.id,'direct',false);assert(rt.pressure==w.id)
M.queue(p,w.id,'direct',false);assert(not rt.pressure and not rt.pressureReturn)
-- Toggle while suspended cancels only the return, not the clothing action.
local p,q,rt,active,action,w=injured();local wear=action();ISTimedActionQueue.add(wear)
M.queue(p,w.id,'direct',false);assert(not rt.pressureReturn and q.queue[1]==wear)
q:onCompleted(wear);M.resumePressure(p);M.resumePressure(p);assert(not rt.pressure and #q.queue==0)
-- The door path cancels before enqueueing, so its retrigger signal must
-- survive the normal stop/reset and create a fresh hold after the door.
local p,q,rt,active,action,w=injured()
active.action={};p:setTimedActionToRetrigger(active.action)
M.Action.stop(active)
assert(active.finished and active.cancelled and not rt.pressure and rt.pressureReturn.id==w.id)
assert(not p:getTimedActionToRetrigger())
local door=action();door.Type='ISOpenCloseDoor';door.retriggerLastAction=true
ISTimedActionQueue.add(door);assert(q.queue[1]==door and rt.pressureReturn)
q:onCompleted(door);M.resumePressure(p);M.resumePressure(p)
assert(rt.pressure==w.id and q.queue[1]~=active and q.queue[1].key=='direct')
-- Explicit cancellation and reset must not resurrect the hold later.
for _,mode in ipairs({'clear','reset'}) do
 local p,q,rt,active,action,w=injured();ISTimedActionQueue.add(action())
 if mode=='clear' then ISTimedActionQueue.clear(p) else q:resetQueue() end
 M.resumePressure(p);M.resumePressure(p);assert(not rt.pressureReturn and not rt.pressure)
end
-- The wound must still bleed after the completed treatment, and invalid posture cancels return.
local p,q,rt,active,action,w=injured();local care=action();ISTimedActionQueue.add(care)
w.clot=1;q:onCompleted(care);M.resumePressure(p);M.resumePressure(p);assert(not rt.pressureReturn and not rt.pressure)
for _,flag in ipairs({'running','sprinting','aiming','attacking','asleep','dead','driving'}) do
 local p,q,rt,active,action,w=injured();local busy=action();ISTimedActionQueue.add(busy)
 p[flag]=true;q:onCompleted(busy);M.resumePressure(p);assert(not rt.pressureReturn and not rt.pressure,flag)
end
local p,q,rt,active,action,w=injured();local busy=action();ISTimedActionQueue.add(busy)
w.part=13;p.moving=true;q:onCompleted(busy);M.resumePressure(p);M.resumePressure(p)
assert(not rt.pressureReturn and not rt.pressure)
M.Action.begin=savedBegin;M.OnlyCure=savedOnlyCure
assert(not M.releasePressureFor({character={}}))
M.runtime=savedRuntime;M.enabled=oldEnabled
