local M=require "SurvivorMedicine/Treatments"
M.S={}
local S=M.S
function S.preparable(item)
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
    if not S.preparable(item) then return false end
    local old=S.condition(item)
    if operation=="wash" then item:getModData().SM_Preparation={state="clean",clean=.85,sterile=false}
    elseif (operation=="disinfect" or operation=="sterilize") and old.state~="used" then
        item:getModData().SM_Preparation={state="disinfected",clean=1,sterile=true}
    else return false end
    return true
end
return M
