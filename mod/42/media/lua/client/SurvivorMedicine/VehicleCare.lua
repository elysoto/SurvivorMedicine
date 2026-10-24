local M=require "SurvivorMedicine/Engine"
local V={}
M.VehicleCare=V

-- PVI 42.21 converts configured hours to these native clocks. Preserve its
-- nominal durations (including belt/airbag/trait reductions) as recovery
-- baselines; our care, infection and sandbox modifiers still apply normally.
-- Its generated deep/glass wounds ignore injuryTime upstream, so those do not
-- receive a fabricated duration here.
V.daysPerUnit={scratch=1/(.934*24),cut=1/(.34*24),fracture=1/(1.943*24)}
local function localOwner(player)
    return M.enabled and player and player:isLocalPlayer()
end
function V.installSeatbelt(utils)
    local original=utils.getBodyPartsFractures
    utils.getBodyPartsFractures=function(player)
        if not localOwner(player) then return original(player) end
        local result={}; local parts=player:getBodyDamage():getBodyParts()
        for i=0,parts:size()-1 do
            local part=parts:get(i)
            result[part:getType()]=M.Native.read(part,"getFractureTime")
        end
        return result
    end
    -- applyFractureReduction calls this exported reader for its post-crash
    -- values too. Both sides of the calculation now share native coordinates;
    -- projected pre-existing fractures can never be written back as new wounds.
end
local function import(player,daysPerUnit)
    local body=player:getBodyDamage()
    -- Most collision callbacks produce no injury. One raw Java scan avoids
    -- importing every part twice per driving tick; PVI's generated injuries
    -- all satisfy native HasInjury. General import still runs in Engine.update.
    if not M.Native.body.HasInjury(body) then return end
    local state=M.state(player); local parts=body:getBodyParts()
    for i=0,parts:size()-1 do M.importPart(player,state,i,M.now(),daysPerUnit) end
end
function V.wrapCollision(callback)
    return function(...)
        local player=getSpecificPlayer(0)
        if not localOwner(player) then return callback(...) end
        -- Import unrelated pending wounds before PVI runs, then tag only what
        -- its synchronous collision pass generated, even if it ejects the player.
        import(player)
        local ok,result=pcall(callback,...)
        import(player,V.daysPerUnit)
        -- Keep upstream failures visible (notably PVI's helmet typo); merely
        -- ensure any partially generated wounds enter our medical system.
        if not ok then error(result,0) end
        return result
    end
end
function V.installPVI()
    local tick=Events.OnTick
    local add,remove=tick.Add,tick.Remove
    local callbacks={}
    -- Install at Lua file load, before entering a vehicle can register PVI's
    -- callback. Intercept that callback identity only: replacing the global
    -- checkCollision later would miss closures already held by the event.
    tick.Add=function(callback)
        if callback==checkCollision then
            if not callbacks[callback] then callbacks[callback]=V.wrapCollision(callback) end
            return add(callbacks[callback])
        end
        return add(callback)
    end
    tick.Remove=function(callback) return remove(callbacks[callback] or callback) end
end
if getActivatedMods():contains("ProperVehicleInjuriesMP") then V.installPVI() end
return M
