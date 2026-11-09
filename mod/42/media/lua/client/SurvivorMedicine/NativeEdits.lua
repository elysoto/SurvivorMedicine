local M=require "SurvivorMedicine/Engine"
local E={}
M.NativeEdits=E
local timers={setDeepWoundTime="getDeepWoundTime",setScratchTime="getScratchTime",
    setCutTime="getCutTime",setBiteTime="getBiteTime",setBurnTime="getBurnTime",
    setStitchTime="getStitchTime"}
local herbs={setPlantainFactor="plantain",setComfreyFactor="comfrey",setGarlicFactor="garlic"}

function E.install(player)
    if E.installed then return end
    local methods=getmetatable(player:getBodyDamage():getBodyParts():get(0)).__index
    local setters={"setWoundInfectionLevel","setPlantainFactor","setComfreyFactor","setGarlicFactor",
        "setNeedBurnWash","setLastTimeBurnWash"}
    for setter in pairs(timers) do setters[#setters+1]=setter end
    for _,setter in ipairs(setters) do
        local original=methods[setter]
        assert(type(original)=="function","Survivor Medicine: missing BodyPart setter "..setter)
        methods[setter]=function(part,value,...)
            local scope=E.scope
            -- Setter semantics change ONLY inside an explicitly registered healing
            -- callback, on its own player. Damage generators remain native.
            if not scope or part:getParentChar()~=scope.player then return original(part,value,...) end
            local wounds=M.onPart(scope.state,part:getIndex())
            if #wounds==0 then return original(part,value,...) end
            local getter=timers[setter]
            if getter then
                local before=part[getter](part)
                if before<=0 then return original(part,value,...) end
                local delta=before-math.max(0,value)
                if getter=="getStitchTime" and scope.stitchMatures then delta=-delta end
                local changed,target,scale
                if delta~=0 then changed,target,scale=M.Native.adjustTimer(scope.state,part:getIndex(),getter,delta) end
                if changed and isClient() and M.Net and M.Net.hasState(scope.player) and M.Net.reportTimerAdjustment then
                    M.Net.reportTimerAdjustment(scope.player,part:getIndex(),part,getter,delta,target,scale)
                end
            elseif setter=="setWoundInfectionLevel" then
                local delta=M.clamp(value,0,100)-part:getWoundInfectionLevel()
                local targets=delta<0 and M.Native.infectionTargets(scope.state,part:getIndex()) or nil
                M.Native.adjustInfection(scope.state,part:getIndex(),delta,targets)
                if delta<0 and isClient() and M.Net and M.Net.hasState(scope.player)
                    and M.Net.reportInfectionReduction and #targets>0 then
                    M.Net.reportInfectionReduction(scope.player,part:getIndex(),part,delta,targets)
                end
            else
                local effect=herbs[setter]
                if setter=="setNeedBurnWash" then effect=value and "burnDirty" or "burnClean"
                elseif setter=="setLastTimeBurnWash" and value>0 then effect="burnReference" end
                local effectValue=type(value)=="number" and M.clamp(value,0,effect=="burnReference" and 10000 or 100) or 0
                local targets=effect and M.nativeEffectTargets(scope.state,part:getIndex(),effect)
                if effect and M.applyNativeEffect(scope.state,part:getIndex(),effect,effectValue,M.now(),targets)
                    and isClient() and M.Net and M.Net.hasState(scope.player) and M.Net.reportNativeEffect then
                    M.Net.reportNativeEffect(scope.player,part:getIndex(),part,effect,effectValue,targets)
                end
            end
            -- The detailed state owns this healing change; the native bridge
            -- projects the updated clock on its next observation.
        end
    end
    E.installed=true
end

local function pack(...) return {n=select("#",...),...} end
function E.withHealing(player,options,callback,...)
    if not M.enabled or not player or not player:isLocalPlayer() then return callback(...) end
    E.install(player)
    local previous=E.scope
    if not previous then
        local state=M.state(player); local parts=player:getBodyDamage():getBodyParts()
        for i=0,parts:size()-1 do M.importPart(player,state,i,M.now()) end
    end
    E.scope={player=player,state=M.state(player),stitchMatures=options and options.stitchMatures}
    local result=pack(pcall(callback,...))
    E.scope=previous
    -- Preserve nil/multiple return values and restore the scope even on failure.
    -- Already applied treatment is retained, as with native partial callbacks.
    if not result[1] then error(result[2],0) end
    return unpack(result,2,result.n)
end

function E.importStarting(player)
    if not M.enabled or not player:isLocalPlayer() then return end
    local state=M.state(player); local parts=player:getBodyDamage():getBodyParts()
    for i=0,parts:size()-1 do M.importPart(player,state,i,M.now(),nil,{initial=true}) end
end

function E.installBath(benefits)
    local original=benefits.apply
    function benefits:apply(...)
        return E.withHealing(self.character,{stitchMatures=true},original,self,...)
    end
end
if getActivatedMods():contains("TakeABathAndShowerNew") then
    E.installBath(require "Bathing/TABAS_BathingBenefits")
end
if getActivatedMods():contains("OCsChallengeTraits") then
    -- Load its registration first: the initializer is private, so use the
    -- public new-game event after it, rather than replacing its trait logic.
    require "StartingInjuriesMain"
    Events.OnNewGame.Add(E.importStarting)
end
return M
