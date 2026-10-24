local M=require "SurvivorMedicine/Therapeutics"

function M.infectionStage(w)
    if (w.abscess or 0)>.1 then return getText("UI_SM_027") end
    if w.infection>.65 then return getText("UI_SM_426") end
    if w.infection>.25 then return getText("UI_SM_232") end
    if w.infection>.05 then return getText("UI_SM_198") end
    if w.contamination>.25 then return getText("UI_SM_091") end
    return getText("UI_SM_279")
end
-- Physiology asks only whether a source exists. Keep the predicates shared
-- with UI descriptions without allocating or translating text during simulation.
local sourceRules={
    {label="UI_SM_522",present=function(w) return (w.abscess or 0)>.1 end},
    {label="UI_SM_520",present=function(w) return (w.deadTissue or 0)>.1 or (w.kind=="necrosis" and not w.debrided) end},
    {label="UI_SM_519",present=function(w) return w.stages.close and w.contamination>.45 end},
}
function M.hasInfectionSource(w)
    for _,rule in ipairs(sourceRules) do if rule.present(w) then return true end end
    return false
end
function M.infectionSources(w)
    local sources={}
    for _,rule in ipairs(sourceRules) do if rule.present(w) then sources[#sources+1]=getText(rule.label) end end
    return sources
end
function M.infectionStep(w,minutes,treated,now,multiplier)
    local source=0
    if M.option("RichInfections") then
        -- Abscess is a sustained high-infection branch in deep wounds, not a
        -- compulsory stage or a random penalty attached to a retained bullet.
        local deep=M.catalog[w.kind].major or w.kind=="bite"
        if deep and w.infection>.65 and w.contamination>.45 then
            w.abscess=M.clamp((w.abscess or 0)+minutes/5760*multiplier,0,1)
        end
        if w.infection>.85 then
            w.deadTissue=M.clamp((w.deadTissue or 0)+minutes/11520*multiplier,0,1)
        end
        if w.kind=="necrosis" and not w.debrided then w.deadTissue=math.max(.5,w.deadTissue or 0) end
        source=math.max(0,(w.abscess or 0)-.1)+math.max(0,(w.deadTissue or 0)-.1)
        if w.stages.close and w.contamination>.45 then source=source+.15 end
    end
    local growth=((w.contamination-.25)+source*.8)*minutes/2880*multiplier
    if growth>0 and (w.sterileUntil or 0)>now then growth=growth*.5 end
    growth=growth-treated/1440/(1+source*2)
    -- Topical garlic is local adjunct care, never antibiotic coverage or source
    -- control. An abscess/necrotic source still requires its actual treatment.
    if source==0 then growth=growth-minutes*M.topicalStrength(w,"garlic",now)/2880 end
    if w.contamination<.15 and w.infection<.4 and source==0 then growth=growth-minutes/2880 end
    w.infection=M.clamp(w.infection+growth,0,1)
end
return M
