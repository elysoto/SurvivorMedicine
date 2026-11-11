-- Native wound compensation. The caller owns scheduling and authority; this
-- module does not register events or enable native wounds by itself.
local M=require "SurvivorMedicine/Engine"
local C={players=setmetatable({},{__mode="k"}),events=setmetatable({},{__mode="k"})}
M.Compensation=C

local function read(part,name)
    return M.Native.read(part,name)
end
local function medical(part,multiplier)
    local signature=0
    local covered=read(part,"bandaged");if covered then signature=signature+1 end
    local stitched=read(part,"stitched");if stitched then signature=signature+2 end
    local bullet=read(part,"haveBullet");if bullet then signature=signature+4 end
    if read(part,"haveGlass") then signature=signature+8 end
    local scratch=read(part,"getScratchTime")>0;if scratch then signature=signature+16 end
    local cut=read(part,"getCutTime")>0;if cut then signature=signature+32 end
    local bite=read(part,"getBiteTime")>0;if bite then signature=signature+64 end
    local deep=read(part,"getDeepWoundTime")>0;if deep then signature=signature+128 end
    local burn=read(part,"getBurnTime")>0;if burn then signature=signature+256 end
    local fracture=read(part,"getFractureTime")>0;if fracture then signature=signature+512 end
    local splinted=read(part,"isSplint");if splinted then signature=signature+1024 end
    local amount=0
    if deep and not stitched then amount=amount+(covered and 1.5625 or 3.125) end
    if scratch and not covered then amount=amount+.9375 end
    if cut and not covered then amount=amount+1.875 end
    if bite and not covered then amount=amount+2.1875 end
    if bullet then amount=amount+(covered and 1.5625 or 3.125) end
    if burn and not covered then amount=amount+3.75 end
    if amount==0 and (not fracture or splinted) then return signature,0,0 end
    local factor=part:getDamageScaler()*multiplier
    return signature,amount*factor,(fracture and not splinted) and 3.125*factor or 0
end
local function activities(player)
    local moving=player:isPlayerMoving()
    local action=player:isAttacking() or player:isAiming()
    local queue=player:getCharacterActions()
    if queue and not queue:isEmpty() then action=true end
    -- Timed actions run on the owning client and may not appear in the
    -- server's character action queue. Missing or stale reports are treated
    -- as use: a small amount of native damage is safer than false healing.
    if isServer() then
        local rt=M.runtimeFor(player)
        if not rt.actionReportedAt or getTimestampMs()-rt.actionReportedAt>2500 or rt.actionActive then action=true end
    end
    return moving,action
end
function C.used(index,moving,action)
    if index<=5 or index==8 then return action end
    if index>=11 then return moving end
    return moving or action
end
function C.noteDamage(player)
    if player then C.events[player]=(C.events[player] or 0)+1 end
end
function C.forget(player)
    -- Fracture synchronization also uses this serial to detect intervening
    -- damage. Keep it monotonic when discarding compensation snapshots: a
    -- later hit must never reuse an earlier guard's serial.
    C.players[player]=nil
end
function C.tick(player,multiplier,baselineOnly)
    -- CombatManager skips native wound and fracture damage for invulnerable
    -- characters. Never refund unrelated damage that occurred in that state.
    if player.isInvulnerable and player:isInvulnerable() then
        C.players[player]=nil
        return
    end
    local parts=player:getBodyDamage():getBodyParts()
    local previous=C.players[player] or {}
    local moving,action=activities(player)
    local nextSnapshots={}
    local events=C.events[player] or 0
    for i=0,parts:size()-1 do
        local part=parts:get(i)
        local used=C.used(i,moving,action)
        local current=part:getHealth()
        local sig,wound,fracture=medical(part,multiplier)
        local old=previous[i]
        if not baselineOnly and old and old.part==part and current>0 and old.used==used and old.events==events and old.signature==sig then
            local delta=old.health-current
            -- FPS and game-speed multipliers may change between callbacks.
            -- The smaller value deliberately under-refunds on transitions.
            local scale=old.multiplier>0 and math.min(1,math.max(0,multiplier/old.multiplier)) or 0
            local refund=math.min(old.dose*scale,math.max(0,delta-old.fracture*scale))
            if refund>0 then part:AddHealth(refund) end
        end
        -- At rest, offset the native ongoing fracture damage. During use,
        -- retain half of it while leaving direct hits and other damage intact.
        local compensableFracture=used and fracture*.5 or fracture
        if wound>0 or fracture>0 then
            nextSnapshots[i]={part=part,health=part:getHealth(),signature=sig,used=used,events=events,multiplier=multiplier,
                dose=wound+compensableFracture,fracture=fracture-compensableFracture}
        end
    end
    C.players[player]=nextSnapshots
end
function C.updateLocal(player)
    if not M.enabled or player:isDead() then return end
    local multiplier=getGameTime():getMultiplier()
    C.tick(player,multiplier)
    M.update(player)
    -- Start the next native-update interval after custom physiology has run.
    C.tick(player,multiplier,true)
end
return M
