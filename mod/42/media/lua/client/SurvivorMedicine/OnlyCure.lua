local M=require "SurvivorMedicine/Engine"
local C={}
-- PZ also auto-loads client files. Publish the optional adapter only after all
-- TOC dependencies and hooks are ready; bleed/UI reads can run before then.
local function owns(player) return M.enabled and not isClient() and player and player:isLocalPlayer() end
function C.controller(player) return C.Data.GetReady(player:getUsername()) end
function C.isMissing(player,index)
    if not owns(player) then return false end
    local dc=C.controller(player)
    local name=BodyPartType.ToString(player:getBodyDamage():getBodyParts():get(index):getType())
    return dc and C.Static.LIMBS_IND_STR[name] and dc:getIsCut(name) or false
end
function C.clear(player,index)
    local part=player:getBodyDamage():getBodyParts():get(index)
    if M.state(player).tourniquets[index] or #M.onPart(M.state(player),index)>0 or C.Heal.HasAnything(part)
        or M.Native.read(part,"bandaged") or M.Native.read(part,"getStitchTime")>0
        or M.Native.read(part,"isSplint") then part:RestoreToFullHealth() end
end
function C.amputated(player,limb)
    if not owns(player) then return end
    C.clear(player,BodyPartType.ToIndex(BodyPartType[limb]))
    for _,child in ipairs(C.Static.LIMBS_DEPENDENCIES_IND_STR[limb]) do
        C.clear(player,BodyPartType.ToIndex(BodyPartType[child]))
    end
end
function C.stump(player,limb)
    local state=M.state(player)
    local id=state.tocStumps and state.tocStumps[limb]
    return id and M.find(state,id)
end
function C.mark(player,limb,w,dc)
    local state=M.state(player)
    state.tocStumps=state.tocStumps or {};state.tocStumps[limb]=w.id
    w.tocStump=limb
    -- The amputation has already exposed and divided the tissue. Its planned
    -- follow-up stitches must not demand a second exploratory/repair operation.
    w.stages.explore=true;w.stages.repair=true
    w.recoveryDays=dc:getCicatrizationMax(limb)/24
    w.contamination=dc:getWoundDirtyness(limb);w.tocDirt=w.contamination
end
function C.tourniquet(state,w)
    -- Apply the external device to bleeding wounds, like our own tourniquet
    -- treatment. Its secondary nerve injury must not spawn more nerve injuries.
    if not M.catalog[w.kind].open then return end
    -- Resolve this exact state, independent of which player last synchronized.
    local player=state and M.patientByState[state]
    if not owns(player) or M.find(state,w.id)~=w then return end
    local limb=w.tocStump or BodyPartType.ToString(BodyPartType.FromIndex(w.part))
    if C.Static.LIMBS_IND_STR[limb] and C.Tourniquet.CheckTourniquetOnLimb(player,limb) then
        w.tocTourniquetSince=w.tocTourniquetSince or M.now()
        return w.tocTourniquetSince
    end
    w.tocTourniquetSince=nil
end
function C.sync(player)
    if not owns(player) or not C.installed then return end
    local dc=C.controller(player);if not dc then return end
    local state=M.state(player);state.tocStumps=state.tocStumps or {}
    for _,limb in ipairs(C.Static.LIMBS_STR) do
        if dc:getIsCut(limb) then
            C.clear(player,BodyPartType.ToIndex(BodyPartType[limb]))
            if dc:getIsVisible(limb) then
                local w=C.stump(player,limb)
                if state.tocStumps[limb]==nil and not dc:getIsCicatrized(limb) then
                    local index=BodyPartType.ToIndex(BodyPartType[C.Static.LIMBS_ADJACENT_IND_STR[limb]])
                    local first=state.nextId
                    M.importPart(player,state,index,M.now())
                    for _,candidate in ipairs(M.onPart(state,index)) do
                        if candidate.id>=first and candidate.kind=="deep" then w=candidate;break end
                    end
                    w=w or M.add(state,"deep",index,1,M.now())
                    C.mark(player,limb,w,dc)
                    -- Preserve an existing TOC postoperative infection when first
                    -- attaching the adapter; future progression has one owner.
                    w.infection=M.clamp(dc:getSepsis(limb)/100,0,1)
                    state.sepsis=math.max(state.sepsis,w.infection)
                end
                if w then
                    local dirt=dc:getWoundDirtyness(limb)
                    if dirt~=w.tocDirt then w.contamination=dirt
                    else dc:setWoundDirtyness(limb,w.contamination) end
                    w.tocDirt=w.contamination
                end
                dc:setSepsis(limb,state.sepsis*100)
            end
        end
    end
end
function C.addMenu(panel,part,context)
    if not C.installed or not owns(panel:getPatient()) then return end
    for _,class in ipairs(C.Menu) do
        local handler=class:new(panel,part,panel:getPatient():getUsername())
        panel:checkItems({handler});handler:addToMenu(context)
    end
end
function C.footerHeight(panel)
    if not C.installed then return 0 end
    local dc=C.controller(panel:getPatient())
    if dc and (C.PostOp.IsInShock(dc) or C.PostOp.ConvalescenceLeft(dc)>0) then
        return getTextManager():getFontHeight(UIFont.Small)+4
    end
    return 0
end
function C.render(panel)
    if not C.installed then return end
    local username=panel:getPatient():getUsername()
    local highest=C.Cache.GetHighestAmputatedLimbs(username)
    if highest then
        for _,group in ipairs(C.Static.AMP_GROUPS_STR) do
            panel:tryDrawAmputation(highest,group,username)
            panel:tryDrawProsthesis(highest,group,username)
        end
    end
    local dc=C.controller(panel:getPatient())
    if dc and C.PostOp.IsInShock(dc) then
        panel:drawText(getText("IGUI_TOC_HP_Shock"),panel.healthPanel.x,panel.healthPanel:getBottom()+2,.95,.3,.3,1,UIFont.Small)
    elseif dc and C.PostOp.ConvalescenceLeft(dc)>0 then
        local hours=C.PostOp.ConvalescenceLeft(dc)
        panel:drawText(getText("IGUI_TOC_HP_Convalescence",tostring(math.floor(hours/24)),tostring(math.floor(hours%24))),
            panel.healthPanel.x,panel.healthPanel:getBottom()+2,.95,.75,.3,1,UIFont.Small)
    end
end
function C.install()
    if C.installed then return end
    C.Static=require "TOC/StaticData"
    C.Data=require "TOC/Controllers/DataController"
    C.Cache=require "TOC/Handlers/CachedDataHandler"
    C.Heal=require "TOC/Plus/CutLimbHeal"
    C.PostOp=require "TOC/Plus/PostOp"
    C.Tourniquet=require "TOC/Controllers/TourniquetController"
    local A=require "TOC/Handlers/AmputationHandler"
    local Clean=require "TOC/TimedActions/CleanWoundAction"
    local Cauterize=require "TOC/TimedActions/CauterizeAction"
    require "TOC/UI/HealthPanel"
    C.Menu={require "TOC/UI/Interactions/CutLimbInteractionHandler",
        require "TOC/UI/Interactions/WoundCleaningInteractionHandler",
        require "TOC/UI/Interactions/ExamineWoundInteractionHandler"}
    local clear=C.Heal.Clear
    C.Heal.Clear=function(part)
        clear(part)
        local player=part and part:getParentChar()
        if owns(player) and #M.onPart(M.state(player),part:getIndex())>0 then part:RestoreToFullHealth() end
    end
    local execute=A.execute
    function A:execute(damagePlayer,...)
        local result=execute(self,damagePlayer,...)
        if owns(self.patientPl) and not damagePlayer then
            -- Trait/admin amputations explicitly request no surgical damage.
            -- Remember that handoff instead of inventing a stump next update.
            local state=M.state(self.patientPl)
            state.tocStumps=state.tocStumps or {};state.tocStumps[self.limbName]=false
        end
        return result
    end
    local damage=A.damageAfterAmputation
    function A:damageAfterAmputation(...)
        if not owns(self.patientPl) then return damage(self,...) end
        local p=self.patientPl;local state=M.state(p)
        local index=BodyPartType.ToIndex(BodyPartType[C.Static.LIMBS_ADJACENT_IND_STR[self.limbName]])
        M.importPart(p,state,index,M.now())
        local result=damage(self,...)
        M.importPart(p,state,index,M.now())
        for _,w in ipairs(M.onPart(state,index)) do
            -- A stump injury merges with an existing deep wound in this body
            -- part, so its record does not necessarily receive a new ID.
            if w.kind=="deep" then C.mark(p,self.limbName,w,C.controller(p));break end
        end
        return result
    end
    local stitches=A.PrepareStitchesAction
    A.PrepareStitchesAction=function(previous,limb,surgeon,patient,item)
        local action=stitches(previous,limb,surgeon,patient,item)
        if owns(patient) then
            action.smTOCStumpLimb=limb;action.smTreatmentId=nil
            action.maxTime=action:getDuration()
        end
        return action
    end
    local during=A.ApplyDamageDuringAmputation
    A.ApplyDamageDuringAmputation=function(player,limb)
        if not owns(player) then return during(player,limb) end
        local state=M.state(player);local index=BodyPartType.ToIndex(BodyPartType[limb])
        M.importPart(player,state,index,M.now())
        during(player,limb)
        if M.NativeWounds and not isClient() and not isServer() then
            local part=player:getBodyDamage():getBodyParts():get(index)
            local snapshot=M.NativeWounds.read(part)
            local rt=M.runtimeFor(player);rt.tocSaw=rt.tocSaw or {}
            local w=rt.tocSaw[limb] and M.find(state,rt.tocSaw[limb])
            if not w then
                local previous
                for _,existing in ipairs(M.onPart(state,index)) do
                    if existing.kind=="cut" then previous=existing.nativeScale or 40*existing.severity;break end
                end
                w=M.add(state,"cut",index,M.clamp(snapshot.cut/40,.6,1.6),M.now())
                w.nativeScale=(previous or 0)+math.max(snapshot.cut,24)
                rt.tocSaw[limb]=w.id
            end
            w.clot=0
            M.NativeWounds.projectOne(player,state,index)
            return
        end
        local snapshot=M.capture(player:getBodyDamage():getBodyParts():get(index))
        if not snapshot then return end
        local rt=M.runtimeFor(player);rt.tocSaw=rt.tocSaw or {}
        local w=rt.tocSaw[limb] and M.find(state,rt.tocSaw[limb])
        if not w then w=M.add(state,"cut",index,M.clamp(snapshot.cut/40,.6,1.6),M.now());rt.tocSaw[limb]=w.id end
        w.clot=0
    end
    local hourly=C.PostOp.HourlySepsis
    C.PostOp.HourlySepsis=function(dc,player,limb,dirt)
        if not owns(player) then return hourly(dc,player,limb,dirt) end
        C.sync(player)
        -- Survivor Medicine owns bacterial progression and actual antibiotic
        -- coverage. TOC's hourly display must not inflict a second sepsis model.
        return M.state(player).sepsis*100,{}
    end
    local effects=C.PostOp.ApplyEffects
    C.PostOp.ApplyEffects=function(player,limb,fx)
        if not owns(player) then return effects(player,limb,fx) end
        local copy={};for key,value in pairs(fx or {}) do
            if key~="woundInfection" and key~="sepsis" and key~="sickness" and key~="healthDelta" then copy[key]=value end
        end
        return effects(player,limb,copy)
    end
    local clean=Clean.perform
    function Clean:perform()
        if not owns(self.patient) then return clean(self) end
        local power=Clean.CleanPower(self.item)
        local result=clean(self)
        local limb=BodyPartType.ToString(self.bodyPart:getType())
        local w=C.stump(self.patient,limb)
        if w and power then w.infection=math.max(0,w.infection-.1*power) end
        C.sync(self.patient)
        return result
    end
    local cauterize=Cauterize.perform
    function Cauterize:perform()
        local result=cauterize(self)
        if owns(self.character) then
            local w=C.stump(self.character,self.limbName)
            if w then w.clot=1;w.stages.close=true end
            C.sync(self.character)
        end
        return result
    end
    Events.OnAmputatedLimb.Add(C.amputated)
    C.installed=true
    M.OnlyCure=C
end
return C
