require "PZAPI/ModOptions"
local M=require "SurvivorMedicine/Core"
local A={};M.Audio=A
-- B42's bundled options API owns client-wide persistence. No world settings,
-- character ModData, custom Options hooks or external settings mod are involved.
A.options=PZAPI.ModOptions:create("SurvivorMedicine", "Survivor Medicine")
A.options:addTitle(getText("UI_SM_423"))
A.options:addDescription("UI_SM_417")
A.options:addSlider("master",getText("UI_SM_239"),0,100,1,65)
A.options:addSlider("interaction",getText("UI_SM_202"),0,100,1,40)
A.options:addSlider("feedback",getText("UI_SM_153"),0,100,1,45)
A.options:addTitle(getText("UI_SM_ProcedureDisplayTitle"))
A.options:addTickBox("procedureDisplay",getText("UI_SM_ProcedureDisplay"),true,getText("UI_SM_ProcedureDisplayHelp"))
function A.showProcedures() return A.options:getOption("procedureDisplay"):getValue() end
function A.settings()
    return {master=A.options:getOption("master"):getValue()/100,
        interaction=A.options:getOption("interaction"):getValue()/100,
        feedback=A.options:getOption("feedback"):getValue()/100}
end
-- Options are registered while Lua loads; read saved values after registration
-- even if the player starts a world without opening the Options screen first.
Events.OnGameStart.Add(function() PZAPI.ModOptions:load() end)
function A.play(player,event)
    if not M.enabled or not player:isLocalPlayer() then return end
    local settings=A.settings()
    local group=event=="handling" and "interaction" or "feedback"
    local volume=settings.master*settings[group]
    if volume<=0 then return end
    local rt=M.runtimeFor(player);rt.audio=rt.audio or {}
    local now=getTimestampMs()
    -- Repeated events must never chatter.
    if rt.audio[event] and now-rt.audio[event]<350 then return end
    rt.audio[event]=now
    local emitter=player:getEmitter()
    local id=emitter:playSound(({handling="SM_MedicalHandling",checkpoint="SM_MedicalCheckpoint"})[event])
    emitter:setVolume(id,volume)
end
return M
