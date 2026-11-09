local M=SurvivorMedicine
local oldRuntime,oldOnlyCure,oldAudio,oldEnabled,oldTell,oldVars=M.runtime,M.OnlyCure,M.Audio,M.enabled,M.tell,SandboxVars
M.runtime={};M.OnlyCure=nil;M.Audio={play=function() end};M.enabled=true;M.tell=function() end;SandboxVars=nil
addXp=function() end
local serial=200
local function fixture(types)
    serial=serial+1
    local list,data={},{}
    local c={}
    function c:getContainingItem() return nil end
    function c:getItems() return {size=function() return #list end,get=function(_,i) return list[i+1] end} end
    function c:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
    function c:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i);return end end end
    for _,id in ipairs(types) do
        local item={data={}}
        function item:getFullType() return id end
        function item:getDisplayName() return id end
        function item:getContainer() return c end
        function item:getModData() return self.data end
        function item:getFluidContainer() return nil end
        list[#list+1]=item
    end
    local part={setBandaged=function() end,setSplint=function() end,setSplintItem=function() end}
    local index=serial
    local p={level=4,getPlayerNum=function() return index end,getDescriptor=function() return {getID=function() return index end} end,
        getModData=function() return data end,getInventory=function() return c end,getPerkLevel=function(self) return self.level end,
        isDead=function() return false end,isLocalPlayer=function() return true end,setIsFarming=function() end,
        getBodyDamage=function() return {getBodyParts=function() return {get=function() return part end} end} end}
    function p:getCharacterActions() return {size=function() return 0 end,isEmpty=function() return true end,contains=function() return false end} end
    local queue=ISTimedActionQueue.getTimedActionQueue(p)
    function p:StopAllActionQueue() local a=queue.queue[1];if a then a:stop() end end
    local state=M.state(p);local w=M.add(state,'gunshot',0,1,0);w.retained=true;w.dressing.kind='pressure';state.examined[w.id]=0
    local cast=M.add(state,'fracture',0,1,0);cast.supported=true;cast.supportType='SurvivorMedicine.CastKit'
    local neighbor=M.add(state,'cut',0,1,0)
    return p,queue,state,w,cast,neighbor,list
end
M.Action.begin=function(a)
    a.started=true;a.plan=M.T.plan(a.character,a.key,M.T.activeWork(M.find(M.state(a.patient),a.id),a.key));a.baseQuality=.8
    M.bindTreatmentAction(a,true)
end
ISQueueActionsAction.begin=function(a) a.created=true;if not a:waitToStart() then a:start() else a.waiting=true end end
ISQueueActionsAction.forceComplete=function(a) a.ready=true end
ISQueueActionsAction.forceStop=function(a) a.failed=true;a:stop() end
for _,types in ipairs({{'Base.Tweezers','Base.Bandage'},{'Base.Scissors','Base.Tweezers'}}) do
    local p,q,s,w,cast,neighbor,list=fixture(types)
    assert(M.menuAvailable(s,w,'extract'))
    assert(not M.T.preview(p,s,w,'extract',false))
    M.queue(p,w.id,'extract',false)
    assert(#q.queue==0 and cast.supported and w.dressing.kind=='pressure' and #list==#types)
end
do
    local p,q,s,w,cast=fixture({'Base.Scissors','Base.Tweezers','Base.Bandage'})
    SandboxVars={SurvivorMedicine={RequireFirstAid=true}};p.level=0
    M.queue(p,w.id,'extract',true)
    assert(#q.queue==0 and cast.supported and w.dressing.kind=='pressure')
    SandboxVars=nil
end
for _,careful in ipairs({false,true}) do
    local p,q,s,w,cast,neighbor,list=fixture({'Base.Scissors','Base.Tweezers','Base.Bandage'})
    local ok,reason,plan,steps=M.T.preview(p,s,w,'extract',careful)
    assert(ok and #steps==2 and steps[1].id==cast.id and steps[2].id==w.id)
    assert(not M.T.eligible(s,w,'extract') and not M.T.finish(p,s,w,'extract',.8,plan))
    M.queue(p,w.id,'extract',careful)
    local cut=q.queue[1];local afterCut=q.queue[2]
    assert(cut.key=='uncast' and cut.id==cast.id and cast.supported)
    cut:perform()
    assert(afterCut.waiting and afterCut:waitToStart() and cast.supported)
    assert(cut:complete() and not cast.supported and w.dressing.kind=='pressure')
    assert(not afterCut:waitToStart());afterCut:start();afterCut:perform()
    local remove=q.queue[1];local afterRemove=q.queue[2]
    assert(remove.key=='remove' and remove.id==w.id)
    remove:perform();assert(afterRemove.waiting and w.dressing.kind=='pressure')
    assert(remove:complete() and w.dressing.kind=='none' and neighbor.dressing.kind=='none')
    afterRemove:start();afterRemove:perform()
    local treatment=q.queue[1]
    assert(treatment.key=='extract' and treatment.id==w.id and treatment.careful==careful and #list==3)
    if careful then
        treatment:stop();assert(w.retained and #list==3)
    else
        treatment:perform();assert(treatment:complete() and not w.retained and #list==2)
    end
end
do
    local p,q,s,w,cast=fixture({'Base.Scissors','Base.Tweezers','Base.Bandage'})
    M.queue(p,w.id,'extract',false);local cut=q.queue[1]
    cut:stop();assert(#q.queue==0 and cast.supported and w.dressing.kind=='pressure' and w.retained)
    assert(not cut:complete())
end
do
    local p,q,s,w,cast=fixture({'Base.Scissors','Base.Tweezers','Base.Bandage'})
    M.queue(p,w.id,'extract',false);local cut=q.queue[1]
    cut:perform();assert(cut:complete())
    ISTimedActionQueue.clear(p)
    assert(#q.queue==0 and not cast.supported and w.dressing.kind=='pressure' and w.retained)
end
-- Selecting another mode while preparation is queued must not add another
-- removal or surgery, and cancelling the existing queue permits a retry.
do
    local p,q,s,w=fixture({'Base.Scissors','Base.Tweezers','Base.Bandage'})
    local messages=0;M.tell=function() messages=messages+1 end
    M.queue(p,w.id,'extract',false);assert(#q.queue==2)
    local first,second=q.queue[1],q.queue[2]
    assert(M.queue(p,w.id,'extract',true)==false and messages==1)
    assert(#q.queue==2 and q.queue[1]==first and q.queue[2]==second)
    ISTimedActionQueue.clear(p)
    M.queue(p,w.id,'extract',true);assert(#q.queue==2 and q.queue[2].smTreatmentRequest)
    M.tell=function() end
end
M.runtime=oldRuntime;M.OnlyCure=oldOnlyCure;M.Audio=oldAudio;M.enabled=oldEnabled;M.tell=oldTell;SandboxVars=oldVars
