require "XpSystem/ISUI/ISCharacterInfoWindow"
require "ISHealthPanel"
require "TimedActions/ISApplyBandage"
require "TimedActions/ISTakePillAction"
require "TimedActions/ISEatFoodAction"
local M=require "SurvivorMedicine/Panel"
require "SurvivorMedicine/Compensation"
require "SurvivorMedicine/PackStats"
require "SurvivorMedicine/NativeWounds"
require "SurvivorMedicine/NetworkClient"
require "SurvivorMedicine/GiveMedicine"
require "SurvivorMedicine/Trauma"
require "SurvivorMedicine/Adapters"
require "SurvivorMedicine/Medicines"
require "SurvivorMedicine/Clinic"
require "SurvivorMedicine/MiniHealth"
require "SurvivorMedicine/NativeTreatments"
require "SurvivorMedicine/VehicleCare"
require "SurvivorMedicine/Washing"
require "SurvivorMedicine/NativeEdits"
local onlyCure
if getActivatedMods():contains("TheOnlyCurePlus") then onlyCure=require "SurvivorMedicine/OnlyCure" end

M.initialize()

-- The real Health tab stays installed. Enhancement hooks are installed after
-- other mods load, preserving Fitness and Antibodies' original entry points.
require "SurvivorMedicine/HealthUI"

Events.OnFillInventoryObjectContextMenu.Add(function(playerNum,context,items)
    if not M.enabled then return end
    for _,item in ipairs(ISInventoryPane.getActualItems(items)) do
        M.Clinic.menu(context,getSpecificPlayer(playerNum),item)
    end
end)

require "SurvivorMedicine/MedicineActions"

Events.OnGameBoot.Add(M.initialize)
Events.OnGameStart.Add(function()
    M.initialize()
    if not M.enabled then
        local player=getSpecificPlayer(0)
        if player then M.tell(player,M.disabledReason) end
        print("[SurvivorMedicine] "..M.disabledReason)
    else
        M.Native.install(getSpecificPlayer(0))
        if onlyCure then onlyCure.install() end
        M.HealthUI.install()
        M.installAdapters()
        print("[SurvivorMedicine] initialized")
    end
end)
Events.OnPlayerUpdate.Add(function(player)
    if isClient() then M.Net.clientTick(player)
    else M.Compensation.updateLocal(player) end
    M.resumePressure(player)
    M.MiniHealth.sync(player)
end)
Events.OnPlayerGetDamage.Add(M.recordImpact)
Events.OnCreatePlayer.Add(function(index,player)
    M.Compensation.forget(player);M.NativeWounds.forget(player)
    M.runtime[M.playerKey(player)]=nil
    if isClient() then M.Net.reset(player) end
    if M.enabled then
        M.Native.install(player)
        -- Never charge offline time; game age in the saved state is the clock.
        -- Clear stale transient direct-pressure/action references on each load.
        M.runtimeFor(player)
    end
end)
return M
