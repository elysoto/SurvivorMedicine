-- Detached research code only. Not part of the installed mod.
local function state(p)
    return {p:bandaged(),p:stitched(),p:haveBullet(),p:haveGlass(),
        p:getScratchTime()>0,p:getCutTime()>0,p:getBiteTime()>0,
        p:getDeepWoundTime()>0,p:getBurnTime()>0,p:getFractureTime()>0,p:isSplint()}
end
local function same(a,b)
    for i=1,#a do if a[i]~=b[i] then return false end end
    return true
end
local function dose(p,m)
    local n=0;local covered=p:bandaged()
    if p:getDeepWoundTime()>0 and not p:stitched() then n=n+(covered and 1.5625 or 3.125) end
    if p:getScratchTime()>0 and not covered then n=n+.9375 end
    if p:getCutTime()>0 and not covered then n=n+1.875 end
    if p:getBiteTime()>0 and not covered then n=n+2.1875 end
    if p:haveBullet() then n=n+(covered and 1.5625 or 3.125) end
    if p:getBurnTime()>0 and not covered then n=n+3.75 end
    return n*p:getDamageScaler()*m
end
SM_ImpactCount={}
Events.OnPlayerGetDamage.Add(function(player)
    if player then SM_ImpactCount[player]=(SM_ImpactCount[player] or 0)+1 end
end)
function SM_CompSnapshot(p,m,fractureUsed)
    local fracture=0
    if p:getFractureTime()>0 and not p:isSplint() then fracture=3.125*p:getDamageScaler()*m end
    if fractureUsed==nil then fractureUsed=true end
    local refundFracture=not fractureUsed and fracture or 0
    return {health=p:getHealth(),signature=state(p),dose=dose(p,m)+refundFracture,
        fracture=fracture-refundFracture,fractureUsed=fractureUsed,
        player=p:getParentChar(),events=SM_ImpactCount[p:getParentChar()] or 0}
end
function SM_CompFinish(p,s,fractureUsed)
    local current=p:getHealth()
    if fractureUsed==nil then fractureUsed=true end
    local changed=not same(s.signature,state(p)) or fractureUsed~=s.fractureUsed
    local delta=s.health-current
    local suspect=s.events~=(SM_ImpactCount[s.player] or 0)
    local refund=0
    if current>0 and not changed and not suspect then
        refund=math.min(s.dose,math.max(0,delta-s.fracture))
        p:AddHealth(refund)
    end
    return refund,changed,suspect
end

-- Called at the player update boundary. Previous snapshots are settled before
-- capturing the next update. Real-world timing and extra updates remain to be
-- measured; this is deliberately not installed into the mod.
SM_CompPlayers=setmetatable({}, {__mode="k"})
function SM_CompTick(player,m,used)
    local parts=player:getBodyDamage():getBodyParts()
    local previous=SM_CompPlayers[player] or {}
    local nextSnapshots={}
    for i=0,parts:size()-1 do
        local part=parts:get(i)
        local active=used and used[i] or false
        local old=previous[i]
        if old and old.part==part then SM_CompFinish(part,old,active) end
        nextSnapshots[i]=SM_CompSnapshot(part,m,active)
        nextSnapshots[i].part=part
    end
    SM_CompPlayers[player]=nextSnapshots
end
function SM_CompDisconnect(player)
    SM_CompPlayers[player]=nil
    SM_ImpactCount[player]=nil
end
function SM_CompServerTick(players,m,activity)
    for i=0,players:size()-1 do
        local player=players:get(i)
        SM_CompTick(player,m,activity and activity[player] or nil)
    end
end
