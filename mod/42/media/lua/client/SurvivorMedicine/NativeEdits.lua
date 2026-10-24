local M=require "SurvivorMedicine/Engine"
local E={}
M.NativeEdits=E
local timers={setDeepWoundTime="getDeepWoundTime",setScratchTime="getScratchTime",
    setCutTime="getCutTime",setBiteTime="getBiteTime",setBurnTime="getBurnTime",
    setFractureTime="getFractureTime",setStitchTime="getStitchTime"}
local kinds={deep="getDeepWoundTime",gunshot="getDeepWoundTime",scratch="getScratchTime",
    cut="getCutTime",avulsion="getCutTime",bite="getBiteTime",burn="getBurnTime",fracture="getFractureTime"}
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
                for _,w in ipairs(wounds) do
                    if kinds[w.kind]==getter or (getter=="getStitchTime" and w.stages.close) then
                        w.progress=M.clamp(w.progress+delta/(40*w.severity),0,1)
                    end
                end
            elseif setter=="setWoundInfectionLevel" then
                local delta=(value-part:getWoundInfectionLevel())/100
                for _,w in ipairs(wounds) do w.infection=M.clamp(w.infection+delta,0,1) end
            elseif herbs[setter] then
                local key=herbs[setter]; local now=M.now()
                -- Native compress factors are percentage strengths. Reuse our
                -- existing 12-hour topical model, without creating antibiotic doses.
                for _,w in ipairs(wounds) do
                    w.topicals=w.topicals or {}
                    w.topicals[key]={strength=M.clamp(value/100,0,1),expires=now+720}
                end
            else
                for _,w in ipairs(wounds) do
                    if w.kind=="burn" then
                        if setter=="setNeedBurnWash" then
                            if value then w.burnWashReference=nil
                            else
                                w.burnWashReference=M.burnSeverity(w)
                                w.contamination=math.min(w.contamination,.24)
                            end
                        elseif value>0 then w.burnWashReference=value end
                    end
                end
            end
            -- No write to Java: its medical clocks must stay inactive.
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
