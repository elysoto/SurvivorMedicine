local M=require "SurvivorMedicine/Core"

function M.doseAntibiotic(state,now,strength,fraction,source)
    strength=strength or 1
    fraction=M.clamp(fraction or 1,0,1)
    if fraction<=0 or strength<=0 then return false end
    state.doses=state.doses or {}
    state.doses[#state.doses+1]={start=now,expires=now+M.antibiotics.doseMinutes,
        strength=strength*fraction,source=source or "Base.Antibiotics"}
    state.lastDose=now
    return true
end
function M.antibioticStrength(state,now)
    local strength,untilTime=0,now
    for _,dose in ipairs(state.doses or {}) do
        if dose.start<=now and dose.expires>now then
            strength=strength+dose.strength; untilTime=math.max(untilTime,dose.expires)
        end
    end
    return math.min(1,strength),untilTime
end
function M.antibioticMinutes(state,first,last)
    if not state.doses or #state.doses==0 then return 0 end
    -- Integrate at every dose boundary. Applying the cap after integration
    -- would make simultaneous weak remedies stronger on long simulation ticks.
    local boundaries={first,last}
    for _,d in ipairs(state.doses or {}) do
        if d.start>first and d.start<last then boundaries[#boundaries+1]=d.start end
        if d.expires>first and d.expires<last then boundaries[#boundaries+1]=d.expires end
    end
    table.sort(boundaries)
    local total=0
    for i=2,#boundaries do
        local a,b=boundaries[i-1],boundaries[i]
        total=total+(b-a)*M.antibioticStrength(state,(a+b)/2)
    end
    for i=#(state.doses or {}),1,-1 do
        if state.doses[i].expires<=last then table.remove(state.doses,i) end
    end
    return total
end
return M
