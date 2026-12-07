local M=require "SurvivorMedicine/Action"
local S={}
M.WoundSummary=S
S.labelColor={.95,.95,.95}
S.valueColor={.65,.75,.8}
function S.dressingStatus(w)
    local d=w.dressing
    if d.kind=="none" then return nil end
    local compromised=d.clean<=.5 or d.saturation>.8 or d.security<.5
    return getText(d.kind=="tourniquet" and "UI_SM_474" or "UI_SM_Bandaged"),
        compromised and {1,.75,.4} or {.65,.85,.75}
end
function S.dressingDetails(w,state)
    local d=w.dressing;local rows={}
    if d.kind=="none" then return rows end
    rows[1]={text=M.dressingName(d.kind),color=S.valueColor}
    rows[2]={text=getText(d.clean<=.5 and "UI_SM_108" or "UI_SM_076"),color=d.clean<=.5 and {1,.75,.4} or {.65,.85,.75}}
    if d.saturation>.8 then rows[#rows+1]={text=getText("UI_SM_Saturated"),color={1,.75,.4}} end
    if d.security<.5 then rows[#rows+1]={text=getText("UI_SM_235"),color={1,.75,.4}} end
    return rows
end
function S.title(w,state)
    local status=S.dressingStatus(w)
    return M.woundLabel(state,w)..(status and " · "..status or "")
end
function S.antibioticActive(state)
    return M.antibioticStrength(state,M.now())>0
end
-- A single presentation contract for the Health pane and rich-text hover:
-- labels use the action-title color; their values use the purpose-text color.
function S.display(text,width,dressingColor)
    local rows={};local prefix;local title;local valueColor=S.valueColor
    if dressingColor then
        -- Numbered titles are not literal catalog labels. The caller supplies
        -- dressing metadata only for title rows, so split their common divider.
        local divider=string.find(text," · ",1,true)
        if divider then
            title=string.sub(text,1,divider-1);prefix=string.sub(text,1,divider+2)
            valueColor=dressingColor
        end
    end
    for _,def in pairs(M.catalog) do
        if prefix then break end
        local candidate=def.label.." · "
        if string.sub(text,1,#candidate)==candidate then
            -- Dressing condition is metadata, not visible tags embedded in a
            -- string. Both main and mini views pass the actual wound's color.
            prefix=candidate;title=def.label;valueColor=dressingColor or S.valueColor
            break
        end
    end
    for _,candidate in ipairs({getText("UI_SM_176")}) do
        if prefix then break end
        if string.sub(text,1,#candidate)==candidate then prefix=candidate;break end
    end
    local function add(value,color,indent)
        for _,line in ipairs(M.wrapText(value,width-indent)) do rows[#rows+1]={text=line,color=color,indent=indent,gap=0} end
    end
    if prefix then
        local value=string.sub(text,#prefix+1)
        if getTextManager():MeasureStringX(UIFont.Small,text)<=width then
            rows[1]={text=value,label=prefix,labelColor=S.labelColor,color=valueColor,
                indent=getTextManager():MeasureStringX(UIFont.Small,prefix),gap=0}
        else
            add(title or string.gsub(prefix,"%s+$",""),S.labelColor,0)
            add(value,valueColor,10)
        end
    else
        local color=S.labelColor
        -- Treatment/support status is mint; labels remain neutral and warnings amber.
        for _,profile in pairs(M.Care.supports) do
            if text==getText(profile.labelKey) then color={.65,.85,.75};break end
        end
        if text==getText("UI_SM_192") or text==getText("UI_SM_037") or text==getText("UI_SM_036") then color={.65,.85,.75} end
        if text==getText("UI_SM_Bleeding_light") then color={1,.65,.65}
        elseif text==getText("UI_SM_Bleeding_moderate") then color={1,.48,.48}
        elseif text==getText("UI_SM_Bleeding_heavy") or text==getText("UI_SM_Bleeding_extreme") or text==getText("UI_SM_DeepBleeding") then color={1,.3,.3}
        elseif text==getText("UI_SM_SummaryForeign") then color={.78,.65,1}
        else
            for _,key in ipairs({"UI_SM_426","UI_SM_232","UI_SM_027","UI_SM_198","UI_SM_091","UI_SM_162","UI_SM_AvoidMovingFracture","UI_SM_SummaryReopened","UI_SM_RemoveCastFirst","UI_SM_DirtyWound","UI_SM_SummaryTissueRepair","UI_SM_SummaryStitches"}) do
                if text==getText(key) then color={1,.75,.4};break end
            end
        end
        add(text,color,0)
    end
    if #rows>0 then rows[#rows].gap=5 end
    return rows
end
local function examined(state,w) return state.examined[w.id]~=nil end
local function identified(state,w) return not M.catalog[w.kind].internal or examined(state,w) end
function S.next(player,state,w)
    if not identified(state,w) then return "examine" end
    local function recommend(key)
        if M.T.eligible(state,w,key,true) then return key end
    end
    if M.bleedRate(w,M.runtimeFor(player).pressure==w.id,state)>.02 then
        if not M.catalog[w.kind].internal and not (w.emergencyClosed and w.stages.close) then return "direct" end
        -- External pressure cannot treat an internal injury. Offer only the
        -- next eligible surgical stage after its diagnosis has been established.
        for _,key in ipairs({"repair"}) do
            if M.T.required(w,key) then
                local nextKey=recommend(key);if nextKey then return nextKey end
            end
        end
        return nil
    end
    if w.kind=="fracture" and not w.supported then return recommend("stabilize") end
    if not examined(state,w) then return "examine" end
    if (w.abscess or 0)>.1 then return recommend("drain") end
    if (w.deadTissue or 0)>.1 or (w.kind=="necrosis" and not w.debrided) then return recommend("debride") end
    if w.stages.close and w.contamination>.45 then return recommend("rework") end
    if M.Care.needsCleaning(w) then return recommend(M.Care.cleaningKind(w)=="wash" and "wash" or "clean") end
    if w.dressing.kind~="none" and (w.dressing.clean<=.5 or w.dressing.saturation>.8 or w.dressing.security<.5) then return "remove" end
    if w.kind=="dislocation" and not w.reduced then return recommend("reduce") end
    if M.catalog[w.kind].orthopedic and not w.supported then return recommend("support") end
    -- Do not turn an infected wound's unfinished closure into advice to seal it.
    -- The treatment list remains authoritative for supplies and prerequisites.
    if w.infection>.25 then return nil end
    for _,key in ipairs(M.T.stages) do
        if M.T.required(w,key) and not w.stages[key] then
            local nextKey=recommend(key);if nextKey then return nextKey end
        end
    end
end
function S.compact(player,state,w)
    if not identified(state,w) then return {} end
    local rows={}
    local function add(text) rows[#rows+1]=text end
    local rate=M.bleedRate(w,M.runtimeFor(player).pressure==w.id,state)
    if rate>0 then add(w.emergencyClosed and w.stages.close and getText("UI_SM_DeepBleeding") or M.bleedingText(player,w)) end
    local d=w.dressing
    if d.kind~="none" then
        if d.kind=="tourniquet" and M.now()-(d.applied or M.now())>90 then add(getText("UI_SM_475")) end
    end
    if examined(state,w) then
        if M.Care.needsCleaning(w) or (w.stages.close and ((w.contamination or 0)>.25 or w.irrigationNeeded)) then add(getText("UI_SM_DirtyWound")) end
        -- Inflammation and infection are wound conditions, listed with the other
        -- clinical statuses; the dressing disclosure holds only dressing state.
        if (w.infection>.05 or (w.abscess or 0)>.1) then add(M.infectionStage(w)) end
        if w.retained then add(getText("UI_SM_SummaryForeign")) end
        if w.progress>.3 and w.infection<=.25 and not M.poorSurgery(w,"repair") and not M.poorSurgery(w,"close") then
            add(w.progress>.75 and getText("UI_SM_SummaryHealingWell") or getText("UI_SM_176")..getText("UI_SM_Improving"))
        end
    end
    if w.supported then
        add(M.supportName(w))
        if w.kind=="fracture" and M.limb(w.part) and not M.supportProfile(w).rigid then add(getText("UI_SM_162")) end
    elseif w.kind=="fracture" then
        add(getText("UI_SM_AvoidMovingFracture"))
    end
    if w.reopened then add(getText("UI_SM_SummaryReopened")) end
    if M.poorSurgery(w,"repair") then add(getText("UI_SM_SummaryTissueRepair")) end
    if M.poorSurgery(w,"close") then add(getText("UI_SM_SummaryStitches")) end
    local key=S.next(player,state,w)
    if key then add(M.treatmentLabel(key,w)) end
    return rows
end
function S.more(player,state,w)
    if not identified(state,w) then return {} end
    local rows,seen={},{}
    for _,text in ipairs(S.compact(player,state,w)) do seen[text]=true end
    local function add(text)
        if not seen[text] then rows[#rows+1]=text;seen[text]=true end
    end
    if examined(state,w) then
        -- A new wound's default phase is not evidence of healing. Recovery text
        -- belongs in compact() only after meaningful recovery has accumulated.
        for _,source in ipairs(M.infectionSources(w)) do
            -- Abscess already has its own clinical status; preserve the source
            -- in the infection model without repeating it in the UI.
            if source~=getText("UI_SM_522") then add(source) end
        end
        if w.cavityOpen and not w.cavityClean then add(getText("UI_SM_295")) end
        if (w.numbness or 0)>.2 then add(getText("UI_SM_SummaryNumb")) end
        if (w.sterileUntil or 0)>M.now() then add(getText("UI_SM_037")) end
        local explored=w.procedures and w.procedures.explore
        if explored and explored.findings then
            for _,finding in ipairs(explored.findings) do
                -- Cleaning advice is live, rather than a stale exploration
                -- snapshot that can survive successful washing/irrigation.
                if finding~=getText("UI_SM_378") and finding~=getText("UI_SM_092") and M.P.showFinding(finding) then add(finding) end
            end
        end
    end
    for _,key in ipairs({"plantain","garlic","comfrey"}) do
        local effect=w.topicals and w.topicals[key]
        if effect and effect.expires>M.now() then
            add(M.treatmentLabels[key].." / "..string.format(getText("UI_SM_SummaryLasts"),(effect.expires-M.now())/60))
        end
    end
    return rows
end
-- The full clinical summary has no secondary disclosure. Keep the suggested
-- treatment last so the main view can replace that line with a button.
function S.consolidated(player,state,w)
    local key=S.next(player,state,w)
    local nextText=key and M.treatmentLabel(key,w)
    local rows,seen={},{}
    local function add(text)
        if text~=nextText and not seen[text] then rows[#rows+1]=text;seen[text]=true end
    end
    for _,text in ipairs(S.compact(player,state,w)) do add(text) end
    for _,text in ipairs(S.more(player,state,w)) do add(text) end
    if nextText then rows[#rows+1]=nextText end
    return rows,key
end
return M
