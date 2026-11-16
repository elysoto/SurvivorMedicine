-- Native representation of Survivor Medicine's detailed wound records.
-- The same authoritative bridge is used in single-player and on the server.
local M=require "SurvivorMedicine/Engine"
local W={}
M.NativeWounds=W
W.players=setmetatable({},{__mode="k"})
local kinds={"scratch","cut","bite","burn","deep"}

function W.read(part)
    local native=M.Native
    return {health=part:getHealth(),fracture=0,
        scratch=native.read(part,"getScratchTime"),cut=native.read(part,"getCutTime"),
        bite=native.read(part,"getBiteTime"),burn=native.read(part,"getBurnTime"),
        deep=native.read(part,"getDeepWoundTime"),bleeding=native.read(part,"getBleedingTime"),
        stitch=native.read(part,"getStitchTime"),infection=native.read(part,"getWoundInfectionLevel"),
        bullet=native.read(part,"haveBullet"),glass=native.read(part,"haveGlass"),
        infected=native.read(part,"isInfectedWound"),burnWash=native.read(part,"isNeedBurnWash"),
        covered=native.read(part,"bandaged"),dressingType=native.read(part,"getBandageType"),
        bandageLife=native.read(part,"getBandageLife"),dirty=native.read(part,"isBandageDirty"),
        splint=native.read(part,"isSplint"),splintItem=native.read(part,"getSplintItem")}
end

-- Compare successive native readings without mistaking vanilla's tiny normal
-- healing decrement for a new injury. Damage evidence is needed to interpret
-- a large downward reset as a repeated wound instead of external healing.
function W.changes(previous,current,damaged,multiplier)
    local result={new={},healed={},bullet=false,glass=false,stitch=false}
    local tolerance=math.max(.05,math.max(0,multiplier or 0)*.0003)
    for _,kind in ipairs(kinds) do
        local before=previous and (previous[kind] or 0) or 0
        local after=current[kind] or 0
        -- DamageUpdate raises a small, uncovered deep-wound clock to 3 even
        -- without a new hit. The projection restores our actual remaining
        -- severity below; this native minimum is not a second injury.
        local nativeDeepFloor=kind=="deep" and before>0 and before<3
            and math.abs(after-3)<.001 and (current.glass or not current.covered)
        if after>0 and (before<=0 or (after>before+tolerance and not nativeDeepFloor) or (damaged and after<before-tolerance)) then
            result.new[kind]=after
        elseif before>0 and after<before-tolerance and not damaged then
            result.healed[kind]=after
        end
    end
    result.bullet=current.bullet==true and not (previous and previous.bullet)
    result.glass=current.glass==true and not (previous and previous.glass)
    result.stitch=(current.stitch or 0)>0 and not (previous and (previous.stitch or 0)>0)
    return result
end

-- Filter a regional reading down to new evidence. Existing native clocks must
-- never be imported again simply because they remain active for Java.
function W.eventSnapshot(current,changes,initial)
    local out={health=current.health,fracture=0,deep=changes.new.deep or 0,
        scratch=changes.new.scratch or 0,cut=changes.new.cut or 0,
        bite=changes.new.bite or 0,burn=changes.new.burn or 0,
        bleeding=current.bleeding,stitch=(initial or changes.stitch) and current.stitch or 0,
        infection=current.infection,infected=current.infected,burnWash=current.burnWash,
        covered=current.covered,dressingType=current.dressingType,bandageLife=current.bandageLife,
        dirty=current.dirty,splint=current.splint,splintItem=current.splintItem}
    out.bullet=changes.bullet or (out.deep>0 and current.bullet and not changes.glass) or false
    -- Existing glass already belongs to its detailed wound. Do not create a
    -- second shard wound merely because a different deep injury arrived.
    out.glass=changes.glass or false
    if out.deep>0 or out.scratch>0 or out.cut>0 or out.bite>0 or out.burn>0
        or out.bullet or out.glass or out.stitch>0 or out.bleeding>0
        or out.infected or out.infection>0 then return out end
end

-- Java has one timer per wound type and only one deep-wound timer for both
-- gunshots and other deep wounds. Use the most severe remaining timer rather
-- than summing distinct records and creating unbounded movement penalties.
function W.desired(state,index)
    local out={scratch=0,cut=0,bite=0,burn=0,deep=0,stitch=0,bullet=false,glass=false}
    local function stitch(progress)
        -- Vanilla stitch time increases as a closure matures, unlike injury
        -- timers, which count down. The least mature closure governs a region.
        local age=1+49*M.clamp(progress or 0,0,1)
        out.stitch=out.stitch>0 and math.min(out.stitch,age) or age
    end
    for _,w in ipairs(state.injuries) do
        if w.part==index and M.catalog[w.kind].open then
            local scale=w.nativeScale or 40*w.severity
            local remaining=math.max(0,1-w.progress)*scale
            if w.retained then
                if w.debris then out.glass=true else out.bullet=true end
            end
            if w.kind=="scratch" then out.scratch=math.max(out.scratch,remaining)
            elseif w.kind=="cut" or w.kind=="avulsion" then
                out.cut=math.max(out.cut,remaining)
                if w.stages.close then stitch(w.progress) end
            elseif w.kind=="bite" then out.bite=math.max(out.bite,remaining)
            elseif w.kind=="burn" then
                out.burn=math.max(out.burn,remaining)
                out.burnWash=M.burnNeedsWash(w)
                out.burnWashReference=w.burnWashReference or 0
            elseif w.kind=="deep" or w.kind=="gunshot" then
                if w.stages.close then stitch(w.progress)
                else out.deep=math.max(out.deep,remaining) end
            end
        end
    end
    return out
end

-- Client-side candidate for an injury report. Server-projected native clocks
-- may arrive after a state packet; an unchanged matching projection is an
-- acknowledgement, not another hit. This is deliberately separate from
-- transport so retries and out-of-order state packets can be tested first.
function W.clientEvidence(previous,current,expected,damaged,multiplier)
    local changes=W.changes(previous,current,damaged,multiplier)
    if not damaged then
        for kind,value in pairs(changes.new) do
            local target=math.min(100,math.max(0,expected[kind] or 0))
            if target>0 and math.abs(value-target)<.05 then changes.new[kind]=nil end
        end
        if expected.bullet then changes.bullet=false end
        if expected.glass then changes.glass=false end
        if (expected.stitch or 0)>0 then changes.stitch=false end
    end
    local bleed=current.bleeding or 0
    local oldBleed=previous and (previous.bleeding or 0) or 0
    local freshBleed=bleed>0 and (oldBleed<=0 or bleed>oldBleed+.05)
    local freshInfection=(current.infected and not (previous and previous.infected))
        or (current.infection or 0)>(previous and previous.infection or 0)+.05
    local newClock=false
    for _ in pairs(changes.new) do newClock=true;break end
    if not (newClock or changes.bullet or changes.glass or changes.stitch or freshBleed or freshInfection) then return end
    local filtered={}
    for key,value in pairs(current) do filtered[key]=value end
    if not freshBleed then filtered.bleeding=0 end
    if not freshInfection then filtered.infected=false;filtered.infection=0 end
    return W.eventSnapshot(filtered,changes,false)
end

-- Match a native server event to a possible echo observed on its client.
-- Clocks are floats on the wire; a close but unrelated hit must not be
-- discarded merely because it happened to affect the same body part.
function W.sameEvidence(a,b)
    -- Injury and health packets can arrive separately. Allow a meaningful
    -- health difference while requiring the native wound clocks themselves
    -- to match closely, so a delayed health packet does not duplicate a hit.
    if not a or not b or math.abs((a.health or 0)-(b.health or 0))>25 then return false end
    local marker=false
    for _,kind in ipairs(kinds) do
        local x,y=a[kind] or 0,b[kind] or 0
        if math.abs(x-y)>.01 then return false end
        if x>0 then marker=true end
    end
    for _,kind in ipairs({"bullet","glass"}) do
        if (a[kind]==true)~=(b[kind]==true) then return false end
        if a[kind] then marker=true end
    end
    return marker
end

-- Recognize a newly received server projection that arrived before its state
-- packet. Requiring both a changed projection and the actual visible clock
-- avoids discarding a fresh hit just because that wound type already existed.
function W.projectionEvidence(evidence,before,after)
    local marker,advanced=false,false
    for _,kind in ipairs(kinds) do
        local value=evidence[kind] or 0
        if value>0 then
            marker=true
            local target=math.min(100,math.max(0,after[kind] or 0))
            if math.abs(value-target)>.05 then return false end
            if (after[kind] or 0)>(before[kind] or 0)+.05 then advanced=true end
        end
    end
    for _,kind in ipairs({"bullet","glass"}) do
        if evidence[kind] then
            marker=true;if not after[kind] then return false end
            if not before[kind] then advanced=true end
        end
    end
    return marker and advanced
end

-- Write only the wound clocks/fragment flags. Fragment setters can themselves
-- create deep wounds or bleeding, so they must run before the final clocks.
-- The caller must import new native trauma before invoking this function.
function W.writeTimers(part,desired)
    local native=M.Native
    if native.read(part,"haveBullet")~=desired.bullet then part:setHaveBullet(desired.bullet,0) end
    if native.read(part,"haveGlass")~=desired.glass then part:setHaveGlass(desired.glass) end
    local timers={
        {"scratch","getScratchTime","setScratchTime"},
        {"cut","getCutTime","setCutTime"},
        {"bite","getBiteTime","setBiteTime"},
        {"burn","getBurnTime","setBurnTime"},
        {"deep","getDeepWoundTime","setDeepWoundTime"},
        {"stitch","getStitchTime","setStitchTime"},
    }
    for _,entry in ipairs(timers) do
        local value=math.min(100,math.max(0,desired[entry[1]] or 0))
        if math.abs(native.read(part,entry[2])-value)>.001 then part[entry[3]](part,value) end
    end
    if desired.burnWash~=nil then
        if native.read(part,"isNeedBurnWash")~=desired.burnWash then part:setNeedBurnWash(desired.burnWash) end
        local reference=desired.burnWashReference or 0
        if math.abs(native.read(part,"getLastTimeBurnWash")-reference)>.001 then part:setLastTimeBurnWash(reference) end
    end
    -- Native setters for the timers do not maintain the corresponding visual
    -- flags. Vanilla's bandage removal reconstructs all of them from timers.
    -- Only refresh an uncovered part when those flags actually differ, and do
    -- not touch the independent Knox infection flags.
    if not native.read(part,"bandaged") then
        local refresh=native.read(part,"scratched")~=((desired.scratch or 0)>0)
            or native.read(part,"isCut")~=((desired.cut or 0)>0)
            or native.read(part,"bitten")~=((desired.bite or 0)>0)
            or native.read(part,"deepWounded")~=((desired.deep or 0)>0)
            or native.read(part,"stitched")~=((desired.stitch or 0)>0)
        if refresh then
            local plantain=native.read(part,"getPlantainFactor")
            local garlic=native.read(part,"getGarlicFactor")
            local comfrey=native.read(part,"getComfreyFactor")
            local bandageXP=part:isGetBandageXp()
            part:setBandaged(true,0,false,nil)
            part:setBandaged(false,0,false,nil)
            part:setPlantainFactor(plantain);part:setGarlicFactor(garlic);part:setComfreyFactor(comfrey)
            part:setGetBandageXp(bandageXP)
        end
    end
    -- Bleeding is simulated by Survivor Medicine, including dressings and
    -- pressure. Keeping the native timer would impose a second health drain.
    if native.read(part,"getBleedingTime")>0 then part:setBleedingTime(0) end
    if native.read(part,"bleeding") then part:setBleeding(false) end
    -- Local bacterial infection is also owned by our wound model. Keep the
    -- independent Knox infection and fake-infection flags untouched.
    if native.read(part,"isInfectedWound") then part:setInfectedWound(false) end
    if native.read(part,"getWoundInfectionLevel")~=0 then
        if native.rawInfectionSetter then native.rawInfectionSetter(part,0)
        else part:setWoundInfectionLevel(0) end
    end
end

local function nativeKind(w)
    if w.kind=="gunshot" or w.kind=="deep" then return "deep" end
    if w.kind=="avulsion" then return "cut" end
    if w.kind=="scratch" or w.kind=="cut" or w.kind=="bite" or w.kind=="burn" then return w.kind end
end

-- Apply one already-filtered injury event from a local observation or an
-- acknowledged client injury report.
function W.importEvidence(player,state,index,incoming,now,daysPerUnit,options)
    local before={}
    for _,w in ipairs(M.onPart(state,index)) do before[w.id]=w.nativeScale or 40*w.severity end
    M.importSnapshot(player,state,index,incoming,now,daysPerUnit,options)
    for _,kind in ipairs(kinds) do
        local value=incoming[kind] or 0
        if value>0 then
            local actual=(kind=="deep" and incoming.bullet) and "gunshot" or kind
            for _,w in ipairs(M.onPart(state,index)) do
                if w.kind==actual then w.nativeScale=(before[w.id] or 0)+value;break end
            end
        end
    end
    if incoming.bullet and incoming.glass then
        for _,w in ipairs(M.onPart(state,index)) do
            if w.kind=="deep" and w.debris then
                local value=(incoming.deep or 0)>0 and incoming.deep or 24
                w.nativeScale=(before[w.id] or 0)+value;break
            end
        end
    end
end

-- Reconcile one authoritative body part. The caller provides damage evidence
-- collected since the prior reading and retains the returned snapshot. This
-- is kept separate from scheduling so server and single-player use the same
-- state transition and tests can exercise it with real Java body parts.
function W.observePart(player,state,index,previous,now,damaged,multiplier,options)
    local part=player:getBodyDamage():getBodyParts():get(index)
    local current=W.read(part)
    local changes=W.changes(previous,current,damaged,multiplier)
    local existing={}
    for _,w in ipairs(M.onPart(state,index)) do
        local kind=nativeKind(w)
        if kind then existing[kind]=existing[kind] or {};existing[kind][#existing[kind]+1]=w end
    end
    if not previous then
        -- A saved record already owns the corresponding native timer. The
        -- first observation must not import it again on load/reconnect.
        for kind in pairs(existing) do changes.new[kind]=nil end
        for _,w in ipairs(M.onPart(state,index)) do
            if w.retained then
                if w.debris then changes.glass=false else changes.bullet=false end
            end
            if w.stages and w.stages.close then changes.stitch=false end
        end
    end
    local incoming=W.eventSnapshot(current,changes,options and options.initial)
    if incoming then
        W.importEvidence(player,state,index,incoming,now,options and options.daysPerUnit,options)
    end
    -- Honor another mod's native bandage action when no new injury caused the
    -- transition. A fresh hit can clear vanilla's flag; in that case retain
    -- each existing wound's dressing and import the new wound uncovered.
    if previous and not incoming and previous.covered~=current.covered then
        local open
        for _,w in ipairs(M.onPart(state,index)) do
            if M.catalog[w.kind].open and ((current.covered and w.dressing.kind=="none")
                or (not current.covered and w.dressing.kind~="none")) then open=w;break end
        end
        if open then
            if current.covered and open.dressing.kind=="none" then
                local item=current.dressingType
                if item and not M.dressingClothReturns[item] and M.dressingClothReturns["Base."..item] then item="Base."..item end
                local d={kind=(item=="Base.Bandaid" or item=="Bandaid") and "adhesive" or "ordinary",
                    itemType=item,clean=current.dirty and .25 or M.clamp(.5+current.bandageLife/60,.5,1),
                    saturation=0,security=1}
                if item and M.dressingClothReturns[item] then d.materials={[item]=1} end
                open.dressing=d
            elseif not current.covered and open.dressing.kind~="none" then
                open.dressing={kind="none",clean=1,saturation=0,security=1}
            end
        end
    end
    if previous and not incoming and previous.covered and current.covered and previous.dirty~=current.dirty then
        for _,w in ipairs(M.onPart(state,index)) do
            if M.catalog[w.kind].open and w.dressing.kind~="none" then
                if current.dirty then w.dressing.clean=math.min(w.dressing.clean,.25)
                else w.dressing.clean=M.clamp(.5+current.bandageLife/60,.5,1) end
                break
            end
        end
    end
    -- Another treatment or mod may remove a native fragment directly. Honor
    -- that transition instead of silently putting it back on the next write.
    if previous then
        local removedBullet=previous.bullet and not current.bullet
        local removedGlass=previous.glass and not current.glass
        if removedBullet or removedGlass then
            for _,w in ipairs(M.onPart(state,index)) do
                if w.retained and ((w.debris and removedGlass) or (not w.debris and removedBullet)) then
                    w.retained=false
                end
            end
        end
        if previous.burnWash and not current.burnWash then
            for _,w in ipairs(M.onPart(state,index)) do
                if w.kind=="burn" then
                    w.burnWashReference=M.burnSeverity(w)
                    w.contamination=math.min(w.contamination or 0,.24)
                end
            end
        end
        -- Native stitch time grows as sutures mature. Translate meaningful
        -- external increases to our recovery clock; tiny vanilla per-frame
        -- changes are excluded so they do not add a second healing system.
        local oldStitch=previous.stitch or 0
        local stitchGain=(current.stitch or 0)-oldStitch
        if oldStitch>0 and stitchGain>math.max(.05,math.max(0,multiplier or 0)*.001) then
            local selected,least,ties=nil,2,0
            for _,w in ipairs(M.onPart(state,index)) do
                if w.stages and w.stages.close and w.progress<1 then
                    if w.progress<least-.0001 then selected,least,ties=w,w.progress,1
                    elseif math.abs(w.progress-least)<=.0001 then ties=ties+1 end
                end
            end
            if selected and ties==1 then selected.progress=M.clamp(selected.progress+stitchGain/49,0,1) end
        end
    end
    -- Explicit external reductions are translated into progress instead of
    -- letting the next projection silently undo another mod's healing.
    for kind,value in pairs(changes.healed) do
        -- Vanilla stitching clears the deep clock as it creates a stitch
        -- clock; that is wound closure, not instantaneous full healing.
        local closedByStitch=kind=="deep" and value<=0 and changes.stitch
        if not closedByStitch then
            local selected,best,ties=nil,-1,0
            for _,w in ipairs(existing[kind] or {}) do
                -- Deep/gunshot and cut/avulsion share one Java timer. Only
                -- its unique largest contributor can safely receive an
                -- external reduction; tied contributors are ambiguous.
                if not (kind=="deep" and w.stages.close) then
                    local scale=w.nativeScale or 40*w.severity
                    local projected=math.min(100,math.max(0,1-w.progress)*scale)
                    if projected>best+.001 then selected,best,ties=w,projected,1
                    elseif math.abs(projected-best)<=.001 then ties=ties+1 end
                end
            end
            if selected and ties==1 then
                local scale=selected.nativeScale or 40*selected.severity
                if scale>0 then selected.progress=math.max(selected.progress,M.clamp(1-value/scale,0,1)) end
            end
        end
    end
    -- A native hit may have dropped the regional flag. Recompute it after
    -- importing the hit, including any newly uncovered wound.
    if incoming then
        local hasOpen=false
        for _,w in ipairs(M.onPart(state,index)) do if M.catalog[w.kind].open then hasOpen=true;break end end
        if hasOpen then
            local bandage=M.bandageView(state,index)
            if bandage.bandaged~=M.Native.read(part,"bandaged") then M.T.syncBandage(player,state,index) end
        end
    end
    if M.Native.read(part,"bandaged") then
        local bandage=M.bandageView(state,index)
        if bandage.bandaged and math.abs(M.Native.read(part,"getBandageLife")-bandage.getBandageLife)>.01 then
            part:setBandageLife(bandage.getBandageLife)
        end
    end
    W.writeTimers(part,W.desired(state,index))
    return W.read(part),incoming~=nil,incoming
end
function W.forget(player) W.players[player]=nil end
function W.noteBandageSync(player,index)
    local runtime=W.players[player];local previous=runtime and runtime.parts[index]
    if not previous then return end
    local current=W.read(player:getBodyDamage():getBodyParts():get(index))
    for _,key in ipairs({"covered","bandageLife","dirty","dressingType"}) do previous[key]=current[key] end
end
function W.forgetPart(player,index)
    local runtime=W.players[player]
    if runtime then runtime.parts[index]=nil end
end
function W.projectOne(player,state,index)
    local part=player:getBodyDamage():getBodyParts():get(index)
    local hasOpen=false
    for _,w in ipairs(M.onPart(state,index)) do
        if M.catalog[w.kind].open then hasOpen=true;break end
    end
    if hasOpen then
        local bandage=M.bandageView(state,index)
        if M.Native.read(part,"bandaged")~=bandage.bandaged then
            M.T.syncBandage(player,state,index)
        end
    end
    W.writeTimers(part,W.desired(state,index))
    local runtime=W.players[player]
    if not runtime then runtime={parts={}};W.players[player]=runtime end
    local snapshot=W.read(part)
    snapshot.events=M.Compensation and (M.Compensation.events[player] or 0) or 0
    runtime.parts[index]=snapshot
end
function W.observeOne(player,state,index,now,multiplier,options)
    local runtime=W.players[player]
    if not runtime then runtime={parts={}};W.players[player]=runtime end
    local events=M.Compensation and (M.Compensation.events[player] or 0) or 0
    local previous=runtime.parts[index]
    local part=player:getBodyDamage():getBodyParts():get(index)
    -- Direct mod damage does not necessarily emit OnPlayerGetDamage.
    local healthDrop=previous and part:getHealth()<(previous.health-.1)
    local eventDamage=previous and events~=(previous.events or 0)
    local damaged=(options and options.forceDamage) or eventDamage or healthDrop
    local snapshot,imported,evidence=W.observePart(player,state,index,previous,now,damaged,multiplier,options)
    snapshot.events=events;runtime.parts[index]=snapshot
    return imported,evidence
end
function W.observePlayer(player,state,now,multiplier,options)
    local parts=player:getBodyDamage():getBodyParts()
    local changed=false;local evidence={}
    for index=0,parts:size()-1 do
        local imported,event=W.observeOne(player,state,index,now,multiplier,options)
        if imported then changed=true;evidence[#evidence+1]={part=index,snapshot=event} end
    end
    return changed,evidence
end
return M
