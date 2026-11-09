require "ISUI/ISInventoryPaneContextMenu"
local M=require "SurvivorMedicine/WoundSummary"
function M.medicines(self)
    local button=self.smMedicines
    local context=ISContextMenu.get(self.playerNum,button:getAbsoluteX(),button:getAbsoluteY()+button:getHeight())
    local count=0
    local doctor=self:getDoctor();local patient=self:getPatient()
    local function add(label,item,food)
        if doctor~=patient then context:addOption(label,doctor,M.queueMedicine,patient,item)
        elseif food then context:addOption(label,{item},ISInventoryPaneContextMenu.onEatItems,1,self.playerNum)
        else context:addOption(label,{item},ISInventoryPaneContextMenu.onPillsItems,self.playerNum) end
    end
    local patientState,doctorState=M.state(patient),M.state(doctor)
    for _,item in ipairs(M.T.inventory(doctor:getInventory())) do
        local allowed,power=M.medicineOffer(item,patientState,doctorState)
        if allowed then
            local label=item:getDisplayName();local food=false
            if M.isAntibiotic(item) then
                label=label..getText("UI_SM_010")..item:getCurrentUses()..getText("UI_SM_020")
            elseif power>0 then
                label=label..string.format(getText("UI_SM_009"),M.medicineStrength(power)*100)
                food=instanceof(item,"Food")
            end
            add(label,item,food);count=count+1
        end
    end
    if count==0 then context:addOption(getText("UI_SM_274")).notAvailable=true end
end
M.treatmentLabels={adhesive=getItemName("Base.Bandaid"),wash=getText("UI_SM_501"),washSoap=getText("UI_SM_504"),iodine=getText("UI_SM_209"),elastic=getText("UI_SM_134"),sling=getText("UI_SM_048"),cast=getText("UI_SM_038"),uncast=getText("UI_SM_100"),disinfect=getText("UI_SM_112"),plantain=getText("UI_SM_311"),garlic=getText("UI_SM_165"),comfrey=getText("UI_SM_086"),examine=getText("UI_SM_135"),direct=getText("UI_SM_107"),ordinary=getText("UI_SM_124"),pressure=getText("UI_SM_320"),packing=getText("UI_SM_301"),
    tourniquet=getText("UI_SM_474"),remove=getText("UI_SM_348"),release=getText("UI_SM_344"),clean=getText("UI_SM_210"),support=getText("UI_SM_424"),
    stabilize=getText("UI_SM_Stabilize"),unsupport=getText("UI_SM_354"),warm=getText("UI_SM_329"),reduce=getText("UI_SM_340"),extract=getText("UI_SM_351"),debride=getText("UI_SM_347"),
    drain=getText("UI_SM_120"),rework=getText("UI_SM_380"),control=getText("UI_SM_093"),explore=getText("UI_SM_144"),
    repair=getText("UI_SM_360"),close=getText("UI_SM_081")}
-- Button captions stay short; menus and hover descriptions retain full names.
M.buttonLabels={examine=getText("UI_SM_135"),direct=getText("UI_SM_Button_direct"),remove=getText("ContextMenu_Remove"),
    wash=getText("UI_SM_MenuWash"),washSoap=getText("UI_SM_MenuWash"),
    control=getText("UI_SM_Button_control"),explore=getText("UI_SM_Button_explore"),
    repair=getText("UI_SM_Button_repair"),close=getText("UI_SM_Button_close"),
    clean=getText("UI_SM_Button_clean"),drain=getText("UI_SM_Button_drain"),
    debride=getText("UI_SM_Button_debride"),support=getText("UI_SM_Button_support"),stabilize=getText("UI_SM_Stabilize"),
    reduce=getText("UI_SM_Button_reduce"),extract=getText("UI_SM_Button_extract"),
    warm=getText("UI_SM_Button_warm"),rework=getText("UI_SM_Button_rework")}
function M.treatmentLabel(key,w)
    if key=="clean" and w and w.kind=="burn" then return getText("UI_SM_CleanBurn") end
    return M.treatmentLabels[key]
end
function M.buttonLabel(key,w)
    if key=="clean" and w and w.kind=="burn" then return getText("UI_SM_076") end
    return M.buttonLabels[key]
end
return M
