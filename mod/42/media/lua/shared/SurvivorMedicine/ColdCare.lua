local M=require "SurvivorMedicine/Crafting"
local C={};M.Cold=C
function C.part(key)
    if type(key)~="string" then return nil end
    local index=tonumber(string.match(key,"^coldpack(%d+)$"))
    if index and index>=0 and index<=16 and key=="coldpack"..index then return index end
end
local function pool(player,state,index)
    return math.max(0,player:getBodyDamage():getBodyParts():get(index):getStiffness()-(state.ownedStiffness and state.ownedStiffness[index] or 0))
end
-- Remember strain actually added by tourniquets, including after removal.
-- Native recovery retires this contribution; cooling never spends it.
function C.reconcile(player,state)
    for index,record in pairs(state.tourniquetStrain or {}) do
        local current=pool(player,state,index)
        record.amount=math.max(0,math.min(current,record.amount-math.max(0,record.last-current)))
        record.last=current
        if record.amount<=0 then state.tourniquetStrain[index]=nil end
    end
end
function C.record(state,index,before,after,owned)
    if after<=before then return end
    state.tourniquetStrain=state.tourniquetStrain or {}
    local record=state.tourniquetStrain[index] or {amount=0}
    record.amount=record.amount+after-before;record.last=math.max(0,after-owned)
    state.tourniquetStrain[index]=record
end
function C.available(player,index,ongoing)
    if type(index)~="number" or index%1~=0 or index<0 or index>16 then return false end
    local state=M.state(player)
    if not ongoing and state.cooling and state.cooling[index] and state.cooling[index].expires>M.now() then return false end
    if state.tourniquets and state.tourniquets[index] then return false end
    for _,w in ipairs(state.injuries) do
        if w.part==index then
            local def=M.catalog[w.kind]
            if M.tourniquet(state,w) or (w.progress<1 and ((M.limb(index) and def.limbStrain) or def.orthopedic or w.kind=="nerve" or w.kind=="concussion")) then return false end
        end
    end
    local current=pool(player,state,index)
    local record=state.tourniquetStrain and state.tourniquetStrain[index]
    local protected=record and math.max(0,math.min(current,record.amount-math.max(0,record.last-current))) or 0
    -- Hide it while any known tourniquet strain remains in this region.
    return protected<=0 and current>=(ongoing and .000001 or 5)
end
function C.apply(player,index)
    if not C.available(player,index) then return false end
    local state=M.state(player);local now=M.now()
    state.cooling=state.cooling or {};state.cooling[index]={last=now,expires=now+240}
    return true
end
function C.tick(player,state,now)
    C.reconcile(player,state)
    for index,treatment in pairs(state.cooling or {}) do
        local elapsed=math.max(0,math.min(now,treatment.expires)-treatment.last)
        treatment.last=now
        -- Recheck source exclusions, allowing the existing timer and low strain.
        if elapsed>0 and C.available(player,index,true) then
            local part=player:getBodyDamage():getBodyParts():get(index)
            part:setStiffness(math.max(0,part:getStiffness()-math.min(pool(player,state,index),elapsed/6)))
        end
        if now>=treatment.expires then state.cooling[index]=nil end
    end
end
return M
