if not isServer() then return end
local M=require "SurvivorMedicine/NetworkAuthority"
require "SurvivorMedicine/AdminHeal"
require "SurvivorMedicine/PackStats"
require "SurvivorMedicine/ActionTransport"
require "SurvivorMedicine/NativeTreatments"
require "SurvivorMedicine/MedicineActions"
require "SurvivorMedicine/InventoryActions"
M.initialize()
Events.OnServerStarted.Add(M.initialize)
Events.OnPlayerGetDamage.Add(M.recordImpact)

print("[SurvivorMedicine] server authority initialized")
