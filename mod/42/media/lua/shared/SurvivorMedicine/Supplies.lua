local M=require "SurvivorMedicine/Treatments"
M.S={}
local S=M.S
S.tools={['Base.Scalpel']=true,['Base.Tweezers']=true,['Base.Tweezers_Forged']=true,['Base.SutureNeedleHolder']=true,
    ['Base.Forceps_Forged']=true,['Base.Needle']=true,['Base.Needle_Forged']=true,
    ['Base.Needle_Bone']=true,['Base.Needle_Brass']=true}
-- Stitch-removal alternatives use the same preparation/contact tracking.
for _,id in ipairs(M.T.items.stitchCutter) do S.tools[id]=true end
function S.preparable(item)
    if S.tools[item:getFullType()] then return true end
    for _,id in ipairs(M.T.items.dressing) do if item:getFullType()==id then return true end end
    return false
end
function S.condition(item)
    local d=item:getModData().SM_Preparation
    if d then return d end
    local id=item:getFullType()
    local treated=id=="Base.AlcoholBandage" or id=="Base.AlcoholRippedSheets"
    return {state=treated and "disinfected" or M.T.isDirtyItem(item) and "used" or "clean",
        clean=M.T.isDirtyItem(item) and .1 or 1,sterile=treated}
end
function S.prepare(item,operation)
    local old=S.condition(item)
    if operation=="wash" then item:getModData().SM_Preparation={state="clean",clean=.85,sterile=false}
    elseif (operation=="disinfect" or operation=="sterilize") and old.state~="used" then
        item:getModData().SM_Preparation={state="disinfected",clean=1,sterile=true}
    else return false end
    return true
end
function S.useTool(item,source)
    local old=S.condition(item)
    -- Contact with this same wound is not a second cross-contamination event.
    -- The tool still needs cleaning before storage or work on another wound.
    local contact=(source and old.source==source) and old.contactClean or old.clean
    item:getModData().SM_Preparation={state="used",clean=.2,sterile=false,source=source,contactClean=contact}
end
return M
