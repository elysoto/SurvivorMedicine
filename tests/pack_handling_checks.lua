local M=SurvivorMedicine
local results={}
local function test(name,fn)
    local queue,utility,types=ISTimedActionQueue,ISInventoryTransferUtil,instanceof
    local ok,err=pcall(fn)
    ISTimedActionQueue=queue;ISInventoryTransferUtil=utility;instanceof=types
    results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
end
local function fixture()
    local player,w=SM_UI_PLAYER('cut');local root=player:getInventory()
    local inner={};local origin={carried=true,room=true};local contents={}
    local function list(values) return {size=function() return #values end,get=function(_,i) return values[i+1] end} end
    local backpack={getInventory=function() return origin end,getContainer=function() return root end,
        getFullType=function() return 'Base.Bag_Satchel' end}
    local pack={container=origin,getInventory=function() return inner end,
        getContainer=function(self) return self.container end,getFullType=function() return 'SurvivorMedicine.MedicalPack' end}
    local bottle
    for _,item in ipairs(M.T.inventory(root)) do if item:getFullType()=='Base.Disinfectant' then bottle=item end end
    root:Remove(bottle);contents[1]=bottle;bottle.getContainer=function() return inner end
    function root:getItems() return list(pack.container==root and {backpack,pack} or {backpack}) end
    function origin:getItems() return list(pack.container==origin and {pack} or {}) end
    function origin:isInCharacterInventory(p) return self.carried and p==player end
    function origin:hasRoomFor(p,item) return self.room and p==player and item==pack end
    function origin:getContainingItem() return backpack end
    function inner:getContainingItem() return pack end
    function inner:getItems() return list(contents) end
    function inner:contains(item) return item==bottle end
    local original=instanceof
    instanceof=function(obj,kind)
        if type(obj)=='table' and obj.getInventory then return kind=='InventoryContainer' end
        return original(obj,kind)
    end
    local pending={}
    ISTimedActionQueue={add=function(action) pending[#pending+1]=action end,
        queueActions=function(p,fn,...) pending[#pending+1]={callback=fn,player=p,args={...}} end,
        getTimedActionQueue=function() return {resetQueue=function() for i=#pending,1,-1 do pending[i]=nil end end} end}
    ISInventoryTransferUtil={newInventoryTransferAction=function(p,item,source,dest,time)
        assert(p==player and item==pack and time==nil)
        return {transfer=true,item=item,source=source,dest=dest}
    end}
    local function nextAction()
        local action=table.remove(pending,1);assert(action)
        if action.callback then action.callback(action.player,unpack(action.args))
        elseif action.transfer then assert(pack.container==action.source);pack.container=action.dest end
        return action
    end
    return player,w,pack,origin,inner,bottle,pending,nextAction
end
test('Quick care transfers only the nested pack out and back; partly consumed fluid stays inside',function()
    local p,w,pack,origin,inner,bottle,pending,nextAction=fixture()
    M.queue(p,w.id,'disinfect',false)
    assert(#pending==1 and pending[1].callback)
    nextAction();assert(#pending==3 and pending[1].transfer and pending[2].Type=='SMTreatmentAction')
    assert(nextAction().dest==p:getInventory() and pack.container==p:getInventory())
    local treatment=nextAction()
    treatment.action={setActionAnim=function() end,setOverrideHandModelsObject=function() end,
        setAnimVariable=function() end,setJobDelta=function() end}
    treatment:start();assert(treatment:complete())
    assert(bottle:getContainer()==inner and inner:contains(bottle))
    assert(math.abs(bottle:getFluidContainer():getAmount()-.45)<.000001)
    nextAction();assert(#pending==1 and pending[1].transfer)
    assert(nextAction().dest==origin and pack.container==origin and #pending==0)
    assert(bottle:getContainer()==inner and inner:contains(bottle))
end)
test('pack return respects a dropped or full original backpack and cancellation',function()
    for _,problem in ipairs({'carried','room','cancel'}) do
        local p,w,pack,origin,inner,bottle,pending,nextAction=fixture()
        M.queue(p,w.id,'disinfect',false);nextAction();nextAction()
        assert(pack.container==p:getInventory());table.remove(pending,1)
        if problem=='cancel' then
            ISTimedActionQueue.getTimedActionQueue(p):resetQueue()
        else
            origin[problem]=false;nextAction()
        end
        assert(#pending==0 and pack.container==p:getInventory() and bottle:getContainer()==inner)
    end
end)
test('supply hover respects a nested complete medical pack without transfers or spending',function()
    local p,w,pack,origin,inner,bottle,pending=fixture()
    local plan=M.T.plan(p,'disinfect');assert(#plan==1 and plan[1].item==bottle)
    local amount=bottle:getFluidContainer():getAmount()
    local text=M.treatmentTooltip(p,w,'disinfect',false,true)
    assert(string.find(text,bottle:getDisplayName(),1,true))
    assert(string.find(text,getText('UI_SM_TipLitres','0.05'),1,true))
    assert(#pending==0 and pack.container==origin and bottle:getContainer()==inner)
    assert(bottle:getFluidContainer():getAmount()==amount)
end)

test('required minigames route direct Health buttons to Careful actions',function()
    local previous=SandboxVars;SandboxVars={SurvivorMedicine={RequireMinigames=true}}
    local ok,err=pcall(function()
        local p,w=SM_UI_PLAYER('deep');w.contamination=.8;local queued
        ISTimedActionQueue={add=function(a) queued=a end,getTimedActionQueue=function() return {queue={}} end}
        M.queue(p,w.id,'clean',false)
        assert(queued and queued.careful and queued.maxTime==-1)
    end)
    SandboxVars=previous;assert(ok,tostring(err))
end)
return results
