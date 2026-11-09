local M=require "SurvivorMedicine/Core"
function M.projectAntibodies(record,native,enum,state)
    local W,T,I=enum.BodyPart.Wound,enum.BodyPart.Treatment,enum.BodyPart.Infection
    local map={gunshot=W.DEEP_WOUNDED,deep=W.DEEP_WOUNDED,cut=W.CUT,avulsion=W.CUT,
        scratch=W.SCRATCHED,bite=W.BITTEN,burn=W.BURNT}
    local bandaged,clean,sterile=false,true,true
    local uncovered=false
    for _,w in ipairs(M.onPart(state,native:getIndex())) do
        if w.progress<1 or w.infection>.05 then
            if map[w.kind] then record.wound[map[w.kind]]=true end
            if M.bleedRate(w,false,state)>.01 then record.wound[W.BLEEDING]=true end
            if w.stages.close then record.wound[W.STICHED]=true end
            if w.infection>.3 then record.infection[I.REGULAR]=true end
        end
        if w.retained then record.wound[w.debris and W.HAVE_GLASS or W.HAVE_BULLET]=true end
        if M.catalog[w.kind].open and w.progress<1 and w.dressing.kind=="none" then uncovered=true end
        if w.dressing.kind~="none" then
            bandaged=true; clean=clean and w.dressing.clean>.5
            sterile=sterile and w.dressing.sterile==true
            record:setTreatmentSkill(T.BANDAGED,w.doctorSkill or 0)
            record:setTreatmentSkill(T.CLEAN_BANDAGE,w.doctorSkill or 0)
            record:setTreatmentSkill(T.STERILIZED_BANDAGE,w.doctorSkill or 0)
        end
        if w.sterileUntil and w.sterileUntil>M.now() then
            record.treatment[T.STERILIZED_WOUND]=true
            record:setTreatmentSkill(T.STERILIZED_WOUND,w.doctorSkill or 0)
        end
    end
    if bandaged and not uncovered then
        record.treatment[T.BANDAGED]=true
        record.treatment[T.CLEAN_BANDAGE]=clean
        record.treatment[T.STERILIZED_BANDAGE]=sterile and clean
    end
    -- Antibodies identifies the exposure route using wound timers, not just the
    -- Knox bit. Restore its READ MODEL from our injuries, never viral state.
    if native:IsInfected() then
        record.infection[I.KNOX_BITE]=record.wound[W.BITTEN]==true
        record.infection[I.KNOX_CUT]=record.wound[W.CUT]==true
        record.infection[I.KNOX_SCRATCH]=record.wound[W.SCRATCHED]==true
    end
end
function M.owned(player,part)
    return M.enabled and player and player:isLocalPlayer() and #M.onPart(M.state(player),part:getIndex())>0
end
function M.fillOwnedMenu(context,player,part)
    for _,w in ipairs(M.onPart(M.state(player),part:getIndex())) do
        if M.hasMenuTreatments(player,w) then
            local option=context:addOption(M.woundLabel(M.state(player),w)..getText("UI_SM_019"))
            option.iconTexture=getTexture(M.catalog[w.kind].internal and not M.state(player).examined[w.id] and M.P.actionIcons.examine or M.P.injuryIcons[w.kind])
            local sub=ISContextMenu:getNew(context); context:addSubMenu(option,sub)
            M.addTreatmentMenus(sub,player,w)
        end
    end
end
function M.installMedicineMoodles(moodles)
    local original=moodles.Medicines.Antibiotics.getValue
    moodles.Medicines.Antibiotics.getValue=function(self,player)
        if not M.enabled or not player:isLocalPlayer() then return original(self,player) end
        local now=M.now()
        local strength,expires=M.antibioticStrength(M.state(player),now)
        -- This mod's percentage means remaining duration; report the latest
        -- active dose's remaining fraction, with combined strength separately.
        return M.clamp((expires-now)/M.antibiotics.doseMinutes,0,1),self.MoodleType.Good,strength
    end
end
function M.installAdapters()
    if M.adaptersInstalled then return end
    M.adaptersInstalled=true
    if getActivatedMods():contains("WorkingSeatbelt") then
        M.VehicleCare.installSeatbelt(require "WorkingSeatbelt_ServerUtils")
    end
    if getActivatedMods():contains("MedicineMoodlesB42") then
        M.installMedicineMoodles(ModMedicineMoodles)
    end
    if getActivatedMods():contains("lgd_antibodies") then
        local BodyPart=require "antibodies_body_part"
        local Enum=require "antibodies_enum"
        local probe=BodyPart.probeBodyPart
        BodyPart.probeBodyPart=function(self,native)
            probe(self,native)
            if not native then return end
            local player=native:getParentChar()
            if M.enabled and player:isLocalPlayer() then M.projectAntibodies(self,native,Enum,M.state(player)) end
        end
    end
    if getActivatedMods():contains("HardshipInertia") then
        local HI=HardshipInertia
        local original=HI.legHurt
        HI.legHurt=function(player)
            local worst,weight=original(player)
            if not M.enabled or not player:isLocalPlayer() then return worst,weight end
            local perPart={}
            for _,w in ipairs(M.state(player).injuries) do
                if not w.nativeFracture and w.part>=11 and w.progress<.75 then
                    local grade=(w.kind=="fracture" or w.kind=="dislocation") and 2
                        or ((M.catalog[w.kind].major or w.kind=="sprain") and 1 or 0)
                    if grade>0 then perPart[w.part]=math.max(perPart[w.part] or 0,grade) end
                end
            end
            local owned=0
            for _,grade in pairs(perPart) do
                worst=math.max(worst,grade)
                owned=owned+(grade==2 and HI.MOM_W.fracture or HI.MOM_W.deep)
            end
            -- Native visual deep-wound flags may overlap transferred injuries;
            -- max avoids charging the same leg twice and retains HI's own cap.
            return worst,math.min(HI.MOM_W.legsMax,math.max(weight,owned))
        end
    end
    if getActivatedMods():contains("MiniHealthPlus") then
        local mhp=TwisTonFire_MHP
        local treatment=mhp.MiniHealthTreatment
        local original=treatment.doBodyPartContextMenu
        local function wrapped(self,part,context)
            local player=mhp.handle and mhp.handle.player
            if M.owned(player,part) then M.fillOwnedMenu(context,player,part); return end
            return original(self,part,context)
        end
        treatment.doBodyPartContextMenu=wrapped
        -- MiniHealth restores this cached function after option changes.
        treatment._MiniHealthOwn_doBodyPartContextMenu=wrapped
        local panel=mhp.MiniHealthPanel or mhp.ISMiniHealth
        -- Only one mini-health display while our integrated widget is enabled.
        -- Use MHP's visibility lifecycle so its idle avatar/settings also close;
        -- no config is changed, and its normal display returns if ours is off.
        local visibility=panel.refreshGameModOptionVisibility
        panel.refreshGameModOptionVisibility=function(self,enabled,onlyTreatment)
            if M.enabled and M.option("MiniHealth") then enabled=false end
            return visibility(self,enabled,onlyTreatment)
        end
        if mhp.handle then
            mhp.handle:refreshGameModOptionVisibility(mhp.handle.enabled,mhp.handle.onlyShowTreatmentNeeded)
        end
        local needs=panel.playerNeedsTreatment
        panel.playerNeedsTreatment=function(player)
            if M.enabled and player and player:isLocalPlayer() and #M.state(player).injuries>0 then return true end
            return needs(player)
        end
    end
    if getActivatedMods():contains("ReBandaged") then
        local original=ReBandaged.ContextMenuBuilder.Build
        ReBandaged.ContextMenuBuilder.Build=function(context,part,doctor,patient)
            if M.owned(patient,part) then return end
            return original(context,part,doctor,patient)
        end
    end
end
return M
