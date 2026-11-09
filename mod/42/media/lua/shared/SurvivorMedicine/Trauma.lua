local M=require "SurvivorMedicine/Engine"
function M.recordImpact(player,source,amount)
    if not M.enabled then return end
    -- OnPlayerGetDamage is also raised for hit zombies and mod NPCs (e.g.
    -- Bandits); only a real player has the player-only methods used below.
    if not instanceof(player,"IsoPlayer") then return end
    if M.Compensation then M.Compensation.noteDamage(player) end
    if isClient() and player:isLocalPlayer() then
        if source=="WEAPONHIT" or source=="FALLDOWN" then M.Net.request(player,"impact",{source=source,amount=amount}) end
        return
    end
    if not M.authority(player) then return end
    -- Ignore BLEEDING and systemic hazards: they must not recursively create
    -- trauma. This records only documented acute impact event categories.
    if source~="WEAPONHIT" and source~="FALLDOWN" then return end
    local rt=M.runtimeFor(player)
    rt.impact={source=source,amount=amount}
end
function M.extended(player,state,rt,now,elapsed)
    local parts=player:getBodyDamage():getBodyParts()
    local worst,index=0,7
    rt.health=rt.health or {}
    for i=0,parts:size()-1 do
        local health=parts:get(i):getHealth()
        local delta=(rt.health[i] or health)-health
        if delta>worst then worst,index=delta,i end
        rt.health[i]=health
    end
    if not M.option("ExtendedInjuries") then rt.impact=nil; return end
    if rt.impact then
        local impact=rt.impact; rt.impact=nil
        local severity=M.clamp((impact.amount or worst)/20,.5,1.5)
        local fresh=false
        -- Suppress duplicate trauma only where a wound was just imported.
        -- An unrelated fresh arm wound must not hide a leg impact.
        for _,w in ipairs(state.injuries) do
            if w.part==index and now-w.created<.01 then fresh=true;break end
        end
        if worst>0 and not fresh then
            M.add(state,"bruise",index,severity,now)
            local probability=M.option("Complications")
            if index==8 and ZombRand(1000)<200*probability then
                M.add(state,"concussion",8,severity,now)
            elseif M.limb(index) and worst>8 and ZombRand(1000)<200*probability then
                M.add(state,impact.source=="FALLDOWN" and "sprain" or "dislocation",index,severity,now)
            elseif index>=6 and index<=10 and worst>18 and ZombRand(1000)<100*probability then
                M.add(state,"internal",index,severity,now)
            end
        end
    end
    local square=player:getCurrentSquare()
    if square and square:isOutside() and getClimateManager():getTemperature()<0
        and M.isCold(player) then
        state.coldExposure=(state.coldExposure or 0)+elapsed
        if state.coldExposure>=60 then
            state.coldExposure=state.coldExposure-60
            local extremities={0,1,15,16}
            local part=extremities[ZombRand(4)+1]
            local exists=false
            for _,w in ipairs(M.onPart(state,part)) do if w.kind=="frostbite" then exists=true end end
            if not exists then M.add(state,"frostbite",part,.6,now) end
        end
    else state.coldExposure=math.max(0,(state.coldExposure or 0)-elapsed*2) end
end
return M
