require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISToolTip"
local M=require "SurvivorMedicine/ProcedureLogic"
local P=M.P
local Game=ISCollapsableWindow:derive("SMProcedureGame")
local Field=ISPanel:derive("SMProcedureField")
local Info=ISPanel:derive("SMProcedureInfo")
M.ProcedureGame=Game
-- UI key consumption suppresses Lua key events, but B42's character input
-- component independently polls Space for melee. Guard that native path while
-- a Space-based procedure owns input. Keep the guard until key-up on closing,
-- so the final timing press cannot turn into a shove after the window vanishes.
local spaceGuards={}
local function releaseSpaceGuards()
    if isKeyDown and isKeyDown(Keyboard.KEY_SPACE) then return end
    for player,guard in pairs(spaceGuards) do
        if guard.windows==0 then
            player:setAuthorizedHandToHandAction(guard.previous)
            spaceGuards[player]=nil
        end
    end
end
Events.OnTick.Add(releaseSpaceGuards)
Events.OnPlayerUpdate.Add(function(player)
    if spaceGuards[player] then player:setAuthorizedHandToHandAction(false) end
end)
function Game:captureProcedureInput()
    if self.inputGuardPlayer or (not P.timingKinds[self.work.kind] and self.work.kind~="clean" and self.work.kind~="explore") then return end
    local player=self.actionOwner.character
    local guard=spaceGuards[player]
    if not guard then
        guard={previous=player:isAuthorizedHandToHandAction(),windows=0}
        spaceGuards[player]=guard
    end
    guard.windows=guard.windows+1
    player:setAuthorizedHandToHandAction(false)
    self.inputGuardPlayer=player
end
function Game:releaseProcedureInput()
    local player=self.inputGuardPlayer
    if not player then return end
    self.inputGuardPlayer=nil
    local guard=spaceGuards[player]
    if guard then guard.windows=guard.windows-1 end
    releaseSpaceGuards()
end
local C={skin={.51,.33,.25},dark={.16,.07,.065},blood={.72,.13,.14},guide={.4,.85,.75},
    tool={.85,.9,.92},good={.4,.83,.55},target={.48,1,.63},gold={.94,.73,.34}}
local burnRegionForPart={[0]="hand",[1]="hand",[2]="arm",[3]="arm",[4]="upperarm",[5]="upperarm",
    [6]="torso",[7]="abdomen",[8]="head",[9]="neck",[10]="abdomen",
    [11]="thigh",[12]="thigh",[13]="leg",[14]="leg",[15]="foot",[16]="foot"}
-- Body illustrations are shared by the surface procedures. The skin layer is
-- tinted separately, so fabric, hair and the dark backdrop retain their colors.
local bodyRegionForPart={[0]="hand",[1]="hand",[2]="arm",[3]="arm",[4]="upperarm",[5]="upperarm",
    [6]="torso",[7]="abdomen",[8]="head",[9]="neck",[10]="groin",
    [11]="thigh",[12]="thigh",[13]="leg",[14]="leg",[15]="foot",[16]="foot"}
-- Multipliers are relative to the light base artwork and correspond to the
-- five colors in B42's character-creation selector. Unknown custom indices
-- fall back to the base rather than guessing an unrelated tone.
local bodyTones={{1,1,1},{.98,.87,.68},{.80,.71,.63},{.54,.42,.35},{.36,.28,.20}}
local function patientBody(action)
    local patient=action.patient or action.character
    local wound=action.subject or (patient and action.id and M.find(M.state(patient),action.id))
    local part=wound and wound.part
    local region=bodyRegionForPart[part]
    if not region then return nil end
    local female=false
    if patient and patient.isFemale then
        local ok,value=pcall(function() return patient:isFemale() end)
        female=ok and value or false
    end
    if region=="head" or region=="torso" or region=="abdomen" then
        region=region..(female and "_female" or "_male")
    end
    local index=0
    if patient and patient.getHumanVisual then
        local ok,value=pcall(function() return patient:getHumanVisual():getSkinTextureIndex() end)
        if ok and type(value)=="number" and value>=0 and value<=4 then index=math.floor(value) end
    end
    return {region=region,tone=bodyTones[index+1]}
end
local extractionIcons={['Base.Tweezers']="Item_Tweezers",['Base.Tweezers_Forged']="Item_Tweezers_Forged",['Base.Forceps_Forged']="Item_Forceps_Forged",
    ['Base.SutureNeedleHolder']="Item_SutureNeedleHolder"}
local function tissueTint(action)
    local patient=action.patient or action.character
    local wound=action.subject or (patient and action.id and M.find(M.state(patient),action.id))
    if wound and (wound.infection>.25 or (wound.abscess or 0)>.1) then return {.91,.88,.72} end
    if wound and wound.infection>.05 then return {.91,.76,.73} end
    return {.89,.86,.82}
end
local function selectedInstrument(action)
    for _,entry in ipairs(action.plan or {}) do
        if entry.group=="forceps" or entry.group=="clamp" then return entry.item:getFullType() end
    end
end
local reductionPhases={"traction","alignment","seating"}
local phaseNames={traction=getText("UI_SM_ReduceTraction"),alignment=getText("UI_SM_ReduceAlign"),seating=getText("UI_SM_ReduceSeat"),place=getText("UI_SM_Place"),inspect=getText("UI_SM_135"),lift=getText("UI_SM_229"),
    secure=getText("UI_SM_412"),ligate=getText("UI_SM_Ligate"),tension=getText("UI_SM_Tension"),descend=getText("UI_SM_Extract_Descend"),align=getText("UI_SM_Extract_align"),
    rotate=getText("UI_SM_Extract_rotate"),withdraw=getText("UI_SM_Extract_withdraw"),drain=getText("UI_SM_ChallengeDrain")}
local procedurePhases={suture={"place","tension"},extract={"descend","withdraw"},
    control={"place","ligate","tension"},explore={"place","inspect"},debride={"place","lift"},
    repair={"place","secure","tension"},reduce=reductionPhases,fracture={"place","tension"},
    clean={"place"},drain={"place","drain"},isolate={"place"},
    test={"place","tension"}}
local function procedureInstructions(work)
    if work.burnCut or work.tissueCut then return {getText("UI_SM_BurnCutHelp"),getText("UI_SM_BurnCutAfter")} end
    return P.instructions[work.kind]
end
local controlHelp={place="UI_SM_ControlPlaceHelp",ligate="UI_SM_ControlPassHelp",tension="UI_SM_ControlKnotHelp"}
local function stepText(work,unit,phase)
    if phase=="retract" then return getText("UI_SM_RetractStep") end
    if work.kind=="control" then
        local step=phase=="place" and 1 or phase=="ligate" and 2 or 3
        local key=({place="UI_SM_ClampVessel",ligate="UI_SM_PassThread",tension="UI_SM_TightenKnot"})[phase]
        return getText("UI_SM_431")..step..getText("UI_SM_021").."3 - "..getText(key)
    end
    if work.kind=="isolate" or work.kind=="test" then
        local key=work.kind=="test" and "UI_SM_LabCompare" or ({"UI_SM_ColonyCut","UI_SM_ColonyLift","UI_SM_LabTransfer"})[math.min(unit,3)]
        return getText("UI_SM_431")..math.min(work.total,unit).."/"..work.total..": "..getText(key)
    end
    if work.kind=="drain" then
        local label=({"UI_SM_291","UI_SM_119","UI_SM_304"})[math.min(unit,3)]
        return getText("UI_SM_431")..math.min(work.total,unit)..getText("UI_SM_021")..work.total.." - "..getText(label)
    end
    if work.kind=="reduce" then phase=reductionPhases[math.min(unit,3)] end
    local label=phaseNames[phase]
    if work.kind=="clean" then label=getText("UI_SM_IrrigationStep") end
    return getText("UI_SM_431")..math.min(work.total,unit)..getText("UI_SM_021")..work.total.." - "..label
end
function Game:new(action)
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    local line=getTextManager():getFontHeight(UIFont.Small)+4
    local width=math.min(980,sw-32)
    local height=math.min(sh-40,math.max(660,line*10+420))
    local o=ISCollapsableWindow.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.actionOwner=action; o.work=action.work; o.line=line
    o.explorationOpening={0,0,0}
    o.clampGap=2.8
    o.sutureClosure={}
    for i=1,action.work.total do o.sutureClosure[i]=i<=#action.work.units and 1 or 0 end
    o.title=""; o.resizable=false; o.pin=true; o.last=getTimestampMs()
    o.backgroundColor={r=.055,g=.075,b=.085,a=.98}
    o.logic=P.Logic.new(action.work,action.traits,function(score)
        local unit=o.logic.unit
        local ok=action:checkpoint(score)
        if ok and o.work~=action.work then
            o:switchWork(action.work)
            return true
        end
        if ok then o:recordQuality(unit) end
        if ok and (action.work.kind=="suture" or action.work.kind=="control" or action.work.kind=="repair") then o:startSutureFinish(unit) end
        if ok and action.work.kind=="reduce" and #action.work.units==action.work.total then
            -- Briefly show the seated head. Work is already paid and must not
            -- be recommitted if the player closes this final visual feedback.
            o.reductionFinish={elapsed=0}
        end
        return ok
    end,function(amount) action:mistake(amount) end)
    return o
end
function Game:switchWork(work)
    self.work=work;self.logic.work=work
    self.sutureClosure={}
    for i=1,work.total do self.sutureClosure[i]=i<=#work.units and 1 or 0 end
    self.sutureFinish=nil;self.controlCamera=nil
    local a=self.actionOwner
    local wound=a.subject or M.find(M.state(a.patient or a.character),a.id)
    self.headingLines=M.wrapText(P.names[work.kind].." / "..(a.subjectLabel or M.partNames[wound.part+1]),self.width-86,UIFont.Medium)
end
function Game:createChildren()
    ISCollapsableWindow.createChildren(self)
    self:setWantKeyEvents(true); self.collapseButton:setVisible(false)
    local instructions=procedureInstructions(self.work)
    local rows=#M.wrapText(instructions[1],self.width-32)+#M.wrapText(instructions[2],self.width-32)
    if self.work.kind=="control" then
        rows=0
        for _,key in pairs(controlHelp) do rows=math.max(rows,#M.wrapText(getText(key),self.width-32)) end
        if self.actionOwner.key=="repair" then
            local repairInstructions=procedureInstructions({kind="repair"})
            rows=math.max(rows,#M.wrapText(repairInstructions[1],self.width-32)+#M.wrapText(repairInstructions[2],self.width-32))
        end
    end
    -- Share the header spacing with rendering so wrapped translations and
    -- larger fonts cannot collide with the field. Reclaim the retired footer.
    local a=self.actionOwner
    local w=a.subject or M.find(M.state(a.patient or a.character),a.id)
    local title=self.work.kind=="reduce" and getText("UI_SM_Reduce_"..self.work.joint) or P.names[self.work.kind]
    if self.work.kind=="clean" and w.kind=="burn" then title=getText("UI_SM_CleanBurn") end
    self.headingLines=M.wrapText(title.." / "..(a.subjectLabel or M.partNames[w.part+1]),self.width-86,UIFont.Medium)
    self.headingY=36
    self.headingLine=getTextManager():getFontHeight(UIFont.Medium)+6
    self.statusY=self.headingY+math.max(30,#self.headingLines*self.headingLine)+12
    self.instructionY=self.statusY+((a.subject or self.work.burnCut or self.work.tissueCut) and 0 or self.line+12)
    self.instructionGap=math.max(8,math.floor(self.line*.4))
    self.boardY=self.instructionY+self.line*rows+self.instructionGap+14
    -- Compute the original working-area dimensions before trimming the window.
    -- Trimming the footer must never rescale the anatomy or pointer space.
    self.footerY=self.height-56-self.line
    self.boardH=self.footerY-self.boardY-12
    -- Size the sidebar from its actual translated statistics, not a fixed
    -- narrow column that pushes the percentage onto a separate line.
    local measure=getTextManager()
    local stepWidth=0
    for _,phase in ipairs(procedurePhases[self.work.kind]) do
        local text=self.work.kind=="control" and stepText(self.work,self.work.total,phase)
            or getText("UI_SM_431")..self.work.total..getText("UI_SM_021")..self.work.total.." - "..phaseNames[phase]
        stepWidth=math.max(stepWidth,measure:MeasureStringX(UIFont.Small,text)+22)
    end
    local sidebar=math.min(math.floor(self.width*.4),math.max(240,stepWidth,
        measure:MeasureStringX(UIFont.Small,getText("UI_SM_317",100))+22,
        measure:MeasureStringX(UIFont.Small,getText("UI_SM_158",10))+22))
    local f=Field:new(16,self.boardY,self.width-sidebar-48,self.boardH)
    f.owner=self; f.background=false; f.borderColor={r=0,g=0,b=0,a=0}
    f:initialise(); self:addChild(f); self.field=f
    local info=Info:new(self.width-sidebar-16,self.boardY,sidebar,self.boardH)
    info.owner=self; info.line=self.line; info:initialise(); info:addScrollBars(); self:addChild(info); self.info=info
    -- The native title-bar close button and Escape already call Game.close.
    -- Keep only a small margin beneath the progress bar, not a second button row.
    self:setHeight(self.footerY+13)
    self:setY(math.floor((getCore():getScreenHeight()-self.height)/2))
    self:captureProcedureInput()
end
function Game:paused() return not isClient() and UIManager.getSpeedControls():getCurrentGameSpeed()==0 end
function Game:close()
    if self.work.kind=="clean" then self.logic.held=false;self.field:setCapture(false) end
    local a=self.actionOwner
    if a and not a.finished then
        -- Closing the result frame cannot cancel a physically completed step.
        if a.committed then a:forceComplete() else a:forceStop() end
    end
    self:removeFromUIManager()
end
function Game:onKeyPress(key)
    if key==Keyboard.KEY_ESCAPE then self:close();return true end
    if key==Keyboard.KEY_SPACE and self.inputGuardPlayer then
        self.inputGuardPlayer:setAuthorizedHandToHandAction(false)
    end
    if key==Keyboard.KEY_SPACE and P.timingKinds[self.work.kind] then
        if not self:paused() and not self.actionOwner.finished and not self:hasFinishAnimation() then self.logic:stopTension() end
        return true
    end
    if key==Keyboard.KEY_SPACE and self.work.kind=="clean" then
        self.irrigationSpaceDown=true
        self:updateIrrigationInput()
        return true
    end
    if key==Keyboard.KEY_SPACE and self.work.kind=="explore" then
        if not self:paused() and not self.actionOwner.finished and not self:hasFinishAnimation() then self.logic:stopExploration() end
        return true
    end
end
function Game:onKeyRelease(key)
    if key==Keyboard.KEY_SPACE and self.work.kind=="clean" then
        self.irrigationSpaceDown=false
        self:updateIrrigationInput();return true
    end
end
function Game:isKeyConsumed(key)
    return key==Keyboard.KEY_ESCAPE or (key==Keyboard.KEY_SPACE and (P.timingKinds[self.work.kind] or self.work.kind=="clean" or self.work.kind=="explore"))
end
function Game:updateIrrigationInput()
    local l=self.logic
    if self:paused() or self.actionOwner.finished or self:hasFinishAnimation() or l.done or l.blocked then
        self.irrigationSpaceDown=false;self.irrigationMouseDown=false
        l.held=false;self.field:setCapture(false);return
    end
    local held=self.irrigationSpaceDown or self.irrigationMouseDown
    if held and not l.held then l:press(l.mouse.x,l.mouse.y)
    elseif not held and l.held then l:release(l.mouse.x,l.mouse.y) end
end
-- Visual retraction follows the existing drag/inspection state. It never writes
-- to the procedure checkpoint, supplies, pointer state or inspection findings.
function Game:updateExploration(dt)
    if self.logic.phase=="retract" then
        local l=self.logic
        local target=l.held and M.clamp(l.opening or 0,0,1.1) or 0
        self.explorationOpening[2]=self.explorationOpening[2]+(target-self.explorationOpening[2])*(1-math.exp(-dt*9))
        return
    end
    if self.work.kind~="explore" then return end
    local l=self.logic
    local target=0
    if l.phase=="inspect" then target=M.clamp(l.opening or .65,0,1.1)
    elseif l.held then
        target=M.clamp((l.points[1].x-l.tip.x)/(l.points[1].x-l.points[2].x),0,1)
    end
    local blend=1-math.exp(-dt*9)
    for i=1,3 do
        local goal=i==l.unit and target or 0
        self.explorationOpening[i]=self.explorationOpening[i]+(goal-self.explorationOpening[i])*blend
    end
end
local function ease(value)
    local t=M.clamp(value,0,1)
    return t*t*(3-2*t)
end
function Game:hasFinishAnimation() return self.sutureFinish~=nil or self.reductionFinish~=nil or (self.qualityFinish or 0)>0 end
local function qualityRating(value)
    if value>=.85 then return getText("UI_SM_QualityExcellent"),{.4,.83,.55} end
    if value>=.65 then return getText("UI_SM_QualityGood"),{.55,.8,.85} end
    if value>=.4 then return getText("UI_SM_QualityFair"),{.94,.73,.34} end
    return getText("UI_SM_QualityPoor"),{.95,.43,.38}
end
function Game:recordQuality(unit)
    local saved=self.work.units[unit]
    if not saved then return end
    local final=#self.work.units==self.work.total
    local label,color=qualityRating(final and P.mean(self.work) or saved.quality)
    local key=final and (self.actionOwner.subject and "UI_SM_WorkQualityResult" or "UI_SM_QualityResult") or "UI_SM_StepQuality"
    self.qualityFeedback={text=getText(key,label),color=color,remaining=final and 2.6 or 2}
    if final then self.qualityFinish=2.6 end
end
function Game:removeFromUIManager()
    self:releaseProcedureInput()
    if (self.work.burnCut or self.work.tissueCut) and self.field then
        self.logic.held=false;self.field:setCapture(false)
    end
    if self.work.kind=="clean" then
        self.irrigationSpaceDown=false;self.irrigationMouseDown=false
        self.logic.held=false;self.field:setCapture(false)
    end
    if self.info then self.info:hidePreparationTip() end
    ISCollapsableWindow.removeFromUIManager(self)
end
function Game:startSutureFinish(unit)
    -- Pay/commit exactly once at release. The short finish is presentation only;
    -- interruption keeps the stitch, while resumed work starts already settled.
    local source=self.work.kind=="control" and self.logic.objects[unit]
    self.sutureFinish={unit=unit,elapsed=0,from=self.sutureClosure[unit],
        source=source and {x=source.x,y=source.y} or nil}
end
function Game:updateSuturing(dt)
    if self.work.kind~="suture" and self.work.kind~="control" and self.work.kind~="repair" then return end
    if self.work.kind=="control" or self.work.kind=="repair" then
        local closed=self.work.kind=="control" and self.logic.phase~="place"
            or self.work.kind=="repair" and self.logic.held
        local target=closed and 1.2 or 2.8
        self.clampGap=self.clampGap+(target-self.clampGap)*(1-math.exp(-dt*12))
    end
    local finish=self.sutureFinish
    if finish then finish.elapsed=finish.elapsed+dt end
    local blend=1-math.exp(-dt*10)
    for i=1,self.work.total do
        if finish and i==finish.unit then
            self.sutureClosure[i]=finish.from+(1-finish.from)*ease(finish.elapsed/.36)
        else
            local target=i<=#self.work.units and 1 or 0
            if self.work.kind=="control" and i==self.logic.unit and self.logic.phase=="tension" then target=M.clamp(self.logic.tension/.6,0,1) end
            self.sutureClosure[i]=self.sutureClosure[i]+(target-self.sutureClosure[i])*blend
        end
    end
    if finish and finish.elapsed>=.9 then
        self.sutureClosure[finish.unit]=1
        self.sutureFinish=nil
    end
end
function Game:updateReduction(dt)
    if self.reductionFinish then
        self.reductionFinish.elapsed=self.reductionFinish.elapsed+dt
        if self.reductionFinish.elapsed>=.75 then self.reductionFinish=nil end
    end
end
function Game:updateQuality(dt)
    self.qualityFinish=math.max(0,(self.qualityFinish or 0)-dt)
    if self.qualityFeedback then
        self.qualityFeedback.remaining=self.qualityFeedback.remaining-dt
        if self.qualityFeedback.remaining<=0 then self.qualityFeedback=nil end
    end
end
function Game:update()
    ISCollapsableWindow.update(self)
    local now=getTimestampMs()
    local elapsed=math.max(0,(now-self.last)/1000)
    local dt=math.min(.05,elapsed); self.last=now
    if self.work.kind=="clean" then
        -- Recover missed releases after focus changes, without cancelling the
        -- other input if the player is holding both mouse and Space.
        if self.irrigationSpaceDown and isKeyDown and not isKeyDown(Keyboard.KEY_SPACE) then self.irrigationSpaceDown=false end
        if self.irrigationMouseDown and isMouseButtonDown and not isMouseButtonDown(0) then self.irrigationMouseDown=false end
        self:updateIrrigationInput()
    end
    -- A mouse-up can arrive while paused. Drop the grip without evaluating a
    -- release/checkpoint, so resuming cannot move a tool the player let go of.
    if self:paused() then
        if self.work.kind=="extract" and self.logic.held and self.logic.phase~="retract" then self.logic:extractionResetAttempt("UI_SM_Extract_RetryHelp") end
        self.logic.held=false;self.field:setCapture(false)
        if self.work.kind=="control" and self.logic.phase=="ligate" then self.logic:resetTrace() end
    end
    if not self:paused() and not self.actionOwner.finished then
        if not self:hasFinishAnimation() then
            local timing=P.timingKinds[self.work.kind] and self.logic.phase=="tension"
            self.logic:update(timing and math.min(.25,elapsed) or dt)
            if self.logic.burn and self.logic.burn.finished then self.field:setCapture(false) end
        end
        self:updateExploration(dt)
        self:updateSuturing(dt)
        self:updateReduction(dt)
        self:updateQuality(dt)
    end
    -- A pending checkpoint blocks input while the server commits it; it is
    -- not a failed procedure and must retain its timed action and session.
    if self.logic.blocked and not self.logic.pending and not self.actionOwner.finished then self.actionOwner:forceStop() end
end
function Game:wrapped(text,x,y,width,r,g,b)
    for _,line in ipairs(M.wrapText(text,width)) do
        self:drawText(line,x,y,r,g,b,1,UIFont.Small);y=y+self.line
    end
    return y
end
function Game:prerender()
    ISCollapsableWindow.prerender(self)
    local a=self.actionOwner; local state=M.state(a.patient or a.character); local w=a.subject or M.find(state,a.id)
    if not w then return end
    local item=(self.work.kind=="extract" or self.work.kind=="control") and selectedInstrument(a)
    local icon=item and extractionIcons[item] or P.icons[self.work.kind]
    self:drawTextureScaled(getTexture(icon),16,self.headingY,30,30,1,1,1,1)
    for i,text in ipairs(self.headingLines) do
        self:drawText(text,54,self.headingY+(i-1)*self.headingLine,.95,.9,.81,1,UIFont.Medium)
    end
    if not a.subject and not self.work.burnCut and not self.work.tissueCut then
        self:drawText(M.bleedingText(a.character,w),16,self.statusY,.92,.7,.62,1,UIFont.Small)
    end
    local instructions=procedureInstructions(self.work)
    if self.logic.phase=="retract" then
        self:wrapped(getText("UI_SM_RetractHelp"),16,self.instructionY,self.width-32,.83,.88,.9)
    elseif self.work.kind~="control" and P.timingKinds[self.work.kind] and self.logic.phase=="tension" then
        self:wrapped(getText("UI_SM_ControlKnotHelp"),16,self.instructionY,self.width-32,.83,.88,.9)
    elseif self.work.kind=="control" then
        local phase=self.sutureFinish and "tension" or self.logic.phase
        local text=self.logic.done and not self.sutureFinish and getText("UI_SM_321") or getText(controlHelp[phase])
        self:wrapped(text,16,self.instructionY,self.width-32,.83,.88,.9)
    else
        local y=self:wrapped(instructions[1],16,self.instructionY,self.width-32,.83,.88,.9)
        self:wrapped(instructions[2],16,y+self.instructionGap,self.width-32,.65,.76,.8)
    end
    local footer=self.footerY
    self:drawRect(16,footer,self.width-32,5,1,.17,.23,.24)
    local progress=P.progress(self.work)
    if self.logic.burn and not self.logic.done then
        local removed=0;for _,piece in ipairs(self.logic.burn.pieces) do if piece.removed then removed=removed+1 end end
        progress=removed/#self.logic.burn.pieces
    end
    if self.sutureFinish then progress=(self.sutureFinish.unit-1+ease(self.sutureFinish.elapsed/.9))/self.work.total end
    self:drawRect(16,footer,(self.width-32)*progress,5,1,.3,.7,.58)
end
function Info:onMouseWheel(delta)
    self:hidePreparationTip()
    local minimum=math.min(0,self.height-self:getScrollHeight())
    self:setYScroll(M.clamp(self:getYScroll()-delta*self.line*3,minimum,0))
    return true
end
function Info:hidePreparationTip()
    if self.preparationTip then self.preparationTip:removeFromUIManager();self.preparationTip=nil end
end
function Info:preparationDescription()
    local bonus,rows=M.T.clothingPreparation(self.owner.actionOwner.character)
    local lines={getText("UI_SM_PreparationHelp"),
        "<RGB:0.65,0.82,0.9> "..getText("UI_SM_ClothingBonus",string.format("%g",bonus*100))}
    for _,row in ipairs(rows) do
        local text=row.status and getText(row.status=="torn" and "UI_SM_ClothingTorn" or "UI_SM_ClothingDirty")
            or "+"..string.format("%g",row.bonus*100).."%"
        lines[#lines+1]="<RGB:0.9,0.9,0.85> "..getItemName(row.item:getFullType())..": "
            ..(row.status and "<RGB:1,0.65,0.55> " or "<RGB:0.55,0.85,0.65> ")..text
    end
    return table.concat(lines," <LINE> ")
end
function Info:onMouseMove(dx,dy)
    local y=self:getMouseY()-self:getYScroll()
    if self.preparationTop and y>=self.preparationTop and y<self.preparationBottom then
        if not self.preparationTip then
            local tip=ISToolTip:new();tip:initialise();tip.owner=self
            tip.name=getText("UI_SM_PreparationTitle");tip.description=self:preparationDescription()
            tip.maxLineWidth=380;tip:setVisible(true);tip:setAlwaysOnTop(true);tip:addToUIManager()
            self.preparationTip=tip
        end
    else self:hidePreparationTip() end
    return true
end
function Info:onMouseMoveOutside(dx,dy) self:hidePreparationTip() end
function Info:prerender()
    local a=self.owner.actionOwner
    local work=self.owner.work
    self:drawRect(0,-self:getYScroll(),self.width,self.height,1,.055,.075,.085)
    self:setStencilRect(0,0,self.width-14,self.height)
    local x,y=0,0
    if work.burnCut or work.tissueCut then
        local burn=self.owner.logic.burn
        local removed=0;for _,piece in ipairs(burn.pieces) do if piece.removed then removed=removed+1 end end
        y=Game.wrapped(self,getText("UI_SM_BurnCutPieces",removed,#burn.pieces),x,y,self.width-22,.65,.83,.75)
        y=y+self.line
        self:drawTextureScaled(getTexture(P.actionIcons.debride),x,y,32,32,1,1,1,1)
        local toolBottom=Game.wrapped(self,getItemName("Base.Scalpel"),x+40,y+8,self.width-62,.84,.87,.84)
        y=math.max(y+42,toolBottom+8)
        local tw=math.min(self.width-24,150);local th=math.min(tw*.8,math.max(40,self.height-y-self.line*4))
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/MedicalTray.png"),x,y,tw,th,1,1,1,1)
        local texture=work.burnCut and getTexture("media/textures/ProcedureBurn/"..(burnRegionForPart[work.burnPart] or "arm").."_raw.png") or nil
        local slot=0
        for pieceIndex,piece in ipairs(burn.pieces) do
            if piece.removed then
                local left,right,top,bottom=1,0,1,0
                for _,v in ipairs(piece.vertices) do
                    left=math.min(left,v.x);right=math.max(right,v.x)
                    top=math.min(top,v.y);bottom=math.max(bottom,v.y)
                end
                local px=x+tw*(.12+(slot%3)*.26);local py=y+th*(.16+math.floor(slot/3)*.3)
                if work.tissueCut then
                    local asset=getTexture("media/textures/ProcedureTissue/margin_texture.png")
                    local bounds=P.debridementBounds(pieceIndex,work);local c=tissueTint(a)
                    -- Preserve each fragment's proportions in the tray; a
                    -- narrow wound margin must not stretch into a rectangle.
                    local aspect=(right-left)*self.owner.field.width/math.max(.001,(bottom-top)*self.owner.field.height)
                    local cellW,cellH=tw*.21,th*.24
                    local drawW=math.min(cellW,cellH*aspect)
                    local drawH=math.min(cellH,cellW/math.max(.001,aspect))
                    px=px+(cellW-drawW)/2;py=py+(cellH-drawH)/2
                    for _,strip in ipairs(piece.strips) do
                        if strip.row%3==0 then
                            local row=strip.row/128
                            local u1=M.clamp((strip.left-bounds.x)/bounds.w,0,1)
                            local u2=M.clamp((strip.right-bounds.x)/bounds.w,0,1)
                            local v=M.clamp((row-bounds.y)/bounds.h,0,1)
                            if u2>u1 and v<1 then
                                self:drawSubTexture(asset,u1*1254,v*1254,(u2-u1)*1254,math.min(3/128/bounds.h,1-v)*1254,
                                    px+(strip.left-left)/(right-left)*drawW,py+(row-top)/(bottom-top)*drawH,
                                    (strip.right-strip.left)/(right-left)*drawW,3/128/(bottom-top)*drawH+1,
                                    1,c[1],c[2],c[3])
                            end
                        end
                    end
                else for _,strip in ipairs(piece.strips) do
                    if strip.row%3==0 then
                        local row=strip.row/128
                        self:drawSubTexture(texture,strip.left*1774,row*887,(strip.right-strip.left)*1774,3*887/128,
                            px+(strip.left-left)/(right-left)*tw*.21,py+(row-top)/(bottom-top)*th*.24,
                            (strip.right-strip.left)/(right-left)*tw*.21,3/128/(bottom-top)*th*.24+1,1,1,1,1)
                    end
                end end
                slot=slot+1
            end
        end
        y=y+th+self.line
        y=Game.wrapped(self,getText("UI_SM_158",a.traits.skill),x,y,self.width-22,.75,.8,.84)
        self.preparationTop=y
        y=Game.wrapped(self,getText("UI_SM_317",string.format("%.0f",a.traits.preparation*100)),x,y,self.width-22,.75,.8,.84)
        self.preparationBottom=y
        local quality=self.owner.qualityFeedback
        if quality then
            local c=quality.color
            y=Game.wrapped(self,quality.text,x,y+self.line/2,self.width-22,c[1],c[2],c[3])
        end
        if self.owner.logic.feedback and self.owner.logic.feedback~=getText("UI_SM_334") then
            y=Game.wrapped(self,self.owner.logic.feedback,x,y+self.line/2,self.width-22,.9,.6,.5)
        end
        self:setScrollHeight(y+8);self:clearStencilRect();return
    end
    self:drawText(getText("UI_SM_299"),x,y,.55,.8,.78,1,UIFont.Small)
    local slot=(self.width-22)/work.total
    for i=1,work.total do
        local done=i<=#work.units
        self:drawRect((i-1)*slot,self.line+3,math.max(2,slot-4),4,1,done and .42 or .21,done and .77 or .31,done and .64 or .33)
    end
    y=y+self.line*1.8
    local finish=self.owner.sutureFinish
    local phase=(finish or (work.kind=="control" and self.owner.logic.done)) and "tension" or self.owner.logic.phase
    y=Game.wrapped(self,stepText(work,finish and finish.unit or self.owner.logic.unit,phase),x,y,self.width-22,.94,.86,.68)
    if work.kind=="control" then
        local unit=finish and finish.unit or self.owner.logic.unit
        local label=work.singleVessel and "UI_SM_ControlStitch" or "UI_SM_ControlVessel"
        y=Game.wrapped(self,getText(label).." "..math.min(work.total,unit)..getText("UI_SM_021")..work.total,x,y,self.width-22,.65,.76,.8)
    end
    local feedback=self.owner:paused() and getText("UI_SM_298") or self.owner.logic.feedback
    if work.kind=="control" and feedback==getText("UI_SM_334") then feedback=nil end
    if feedback then y=Game.wrapped(self,feedback,x,y+self.line/2,self.width-22,.8,.86,.88) end
    y=y+self.line/2
    y=Game.wrapped(self,getText("UI_SM_158",a.traits.skill),x,y,self.width-22,.75,.8,.84)
    self.preparationTop=y
    y=Game.wrapped(self,getText("UI_SM_317",string.format("%.0f",a.traits.preparation*100)),x,y,self.width-22,.75,.8,.84)
    self.preparationBottom=y
    local quality=self.owner.qualityFeedback
    if quality then
        local c=quality.color
        y=Game.wrapped(self,quality.text,x,y+self.line/2,self.width-22,c[1],c[2],c[3])
    end
    if work.findings then
        for _,finding in ipairs(work.findings) do
            if P.showFinding(finding) then y=Game.wrapped(self,finding,x,y+self.line/2,self.width-22,.9,.75,.55) end
        end
    end
    self:setScrollHeight(y+8)
    self:clearStencilRect()
end
function Field:input(x,y,method)
    if self.owner:paused() or self.owner.actionOwner.finished or self.owner:hasFinishAnimation() then
        if self.owner.work.kind=="extract" and self.owner.logic.held and self.owner.logic.phase~="retract" then self.owner.logic:extractionResetAttempt("UI_SM_Extract_RetryHelp") end
        self.owner.logic.held=false;self:setCapture(false)
        if self.owner:paused() and self.owner.work.kind=="control" and self.owner.logic.phase=="ligate" then self.owner.logic:resetTrace() end
        return true
    end
    local l=self.owner.logic;l.aspect=self.width/self.height
    local nx,ny=x/self.width,y/self.height
    local view=self:controlView()
    if view and l.phase~="tension" then nx,ny=(nx-.5)/view.scale+view.x,(ny-.43)/view.scale+view.y end
    l[method](l,M.clamp(nx,0,1),M.clamp(ny,0,1))
    return true
end
function Field:onMouseDown(x,y)
    if self.owner.work.kind=="clean" then
        self:input(x,y,"move")
        self.owner.irrigationMouseDown=true;self.owner:updateIrrigationInput()
        self:setCapture(self.owner.irrigationMouseDown==true)
        return true
    end
    self:setCapture(true);return self:input(x,y,"press")
end
function Field:onMouseMove(dx,dy)
    local l=self.owner.logic
    if l.work.kind=="clean" then return self:input(self:getMouseX(),self:getMouseY(),"move") end
    if self.rotation then
        if self.owner:paused() or self.owner.actionOwner.finished or self.owner:hasFinishAnimation() or self.owner.logic.done or self.owner.logic.blocked then
            self.rotation=nil;self:setCapture(false);return true
        end
        local dx,dy=self:getMouseX()-self.rotation.x,self:getMouseY()-self.rotation.y
        local length=math.sqrt(dx*dx+dy*dy)
        if length>12 then
            local heading=math.acos(M.clamp(dx/length,-1,1));if dy<0 then heading=-heading end
            local delta=heading-self.rotation.heading
            if delta>math.pi then delta=delta-math.pi*2 elseif delta< -math.pi then delta=delta+math.pi*2 end
            self.owner.logic:turnTool(delta);self.rotation.heading=heading
        end
        return true
    end
    return self:input(self:getMouseX(),self:getMouseY(),"move")
end
function Field:onMouseMoveOutside(dx,dy)
    if self.owner.logic.held or self.rotation then return self:onMouseMove(dx,dy) end
end
function Field:onMouseUp(x,y)
    if self.owner.work.kind=="clean" then
        self.owner.irrigationMouseDown=false;self.owner:updateIrrigationInput()
        self:setCapture(false);return true
    end
    self:setCapture(self.rotation~=nil);return self:input(x,y,"release")
end
function Field:onMouseUpOutside(x,y) return self:onMouseUp(self:getMouseX(),self:getMouseY()) end
function Field:onRightMouseDown(x,y)
    local l=self.owner.logic;local kind=l.work.kind
    if self.owner:paused() or self.owner.actionOwner.finished or self.owner:hasFinishAnimation() or l.done or l.blocked then return false end
    if kind~="reduce" and kind~="explore" then return false end
    local pivot=kind=="extract" and l.fragment or kind=="reduce" and l.reductionPoint or l.tip
    local px,py=pivot.x*self.width,pivot.y*self.height
    local dx,dy=x-px,y-py;local length=math.sqrt(dx*dx+dy*dy)
    if length<12 then return true end
    local heading=math.acos(M.clamp(dx/length,-1,1));if dy<0 then heading=-heading end
    self.rotation={x=px,y=py,heading=heading};self:setCapture(true)
    return true
end
function Field:onRightMouseUp(x,y) self.rotation=nil;self:setCapture(self.owner.logic.held);return true end
function Field:onRightMouseUpOutside(x,y) return self:onRightMouseUp(x,y) end
function Field:onMouseWheel(delta) return false end
function Field:controlView()
    local l=self.owner.logic
    if l.phase=="retract" then return nil end
    -- Scale only the interactive wound scene; the body background remains at
    -- full size. Input applies this same transform in reverse.
    local kind=l.work.kind
    if kind=="clean" and l.work.cleanBurnPart~=nil then return nil end
    if kind=="suture" then
        if self.owner.sutureFinish and self.sutureCamera then return self.sutureCamera end
        local points=l.points
        if points and points[1] and points[2] then
            -- Keep the wound compact on the body, then zoom
            -- both together around the active stitch. Mouse input uses the
            -- resulting wound transform through controlView().
            local x=(points[1].x+points[2].x)/2
            local y=(points[1].y+points[2].y)/2
            self.sutureCamera={scale=.6,x=x,y=y}
            self.sutureBodyCamera={scale=1.2,x=.5+(x-.5)*.5,y=.5+(y-.5)*.5}
        end
        return self.sutureCamera or {scale=.5,x=.5,y=.5-(.5-.43)/.5}
    end
    if kind=="clean" or kind=="drain" or (kind=="debride" and not l.work.burnCut) then
        return {scale=.75,x=.5,y=.5-(.5-.43)/.75}
    end
    if l.work.kind=="extract" then
        -- Show the cross-section as an inset over the wound, with the same
        -- transformation used for both drawing and mouse input.
        return {scale=1.7,x=.5,y=.10/1.7}
    end
    if (l.work.kind=="repair" or l.work.kind=="control") and l.work.siteDepthVersion==4 then
        return {scale=1.7,x=.5,y=.10/1.7}
    end
    if l.work.kind=="repair" then
        return {scale=.85,x=.5,y=.5-.25/.85}
    end
    if l.work.kind~="control" then return nil end
    local finish=self.owner.sutureFinish
    if finish and self.controlCamera then return self.controlCamera end
    local source=finish and finish.source or l.objects[math.min(l.unit,#l.objects)]
    if not source then return nil end
    -- Fit the vessel, needle pass and actual rotation target with a screen
    -- margin. A fixed source-centred crop can hide the lower vessel's handle.
    local points={source}
    -- Keep the skin surface visible above the internal treatment site.
    points[#points+1]={x=.5,y=.205}
    local entry,exit=P.ligaturePair(source);points[#points+1]=entry;points[#points+1]=exit
    l.aspect=self.width/self.height
    if not finish and not l.done then points[#points+1]=l:controlHandle(l:targetAngle()) end
    -- Include the full-sized instrument in the framing even when the
    -- interactive handle target must be clamped within the field.
    local toolLength=math.max(.375,(source.y-.205+.06)/(.94*l.aspect))
    points[#points+1]={x=source.x,y=source.y-.94*toolLength*l.aspect-30/self.height}
    local left,right,top,bottom=source.x,source.x,source.y,source.y
    for _,p in ipairs(points) do left=math.min(left,p.x);right=math.max(right,p.x);top=math.min(top,p.y);bottom=math.max(bottom,p.y) end
    local scale=math.min(.85,.84/math.max(.001,right-left),.84/math.max(.001,bottom-top))
    local view={scale=scale,
        x=M.clamp(source.x,right-.42/scale,left+.42/scale),
        y=M.clamp(source.y,bottom-.49/scale,top+.35/scale)-.12/scale}
    self.controlCamera=view
    return view
end
function Field:project(x,y)
    local v=self.view
    if not v then return x,y end
    return (x-v.x*self.width)*v.scale+self.width*.5,(y-v.y*self.height)*v.scale+self.height*.43
end
function Field:anatomyTexture(texture,r,g,b)
    local x,y=self:project(0,0);local scale=self.view and self.view.scale or 1
    self:drawTextureScaled(texture,x,y,self.width*scale,self.height*scale,1,r or 1,g or 1,b or 1)
end
function Field:bodyBackground()
    local body=patientBody(self.owner.actionOwner)
    self.body=body
    if not body then return false end
    local prefix="media/textures/ProcedureBody/"..body.region
    local base=getTexture(prefix..".png")
    local skin=getTexture(prefix.."_skin.png")
    if not base then self.body=nil;return false end
    local view=self.view
    self.view=self.owner.work.kind=="suture" and self.sutureBodyCamera or nil
    self:anatomyTexture(base)
    if skin then self:anatomyTexture(skin,body.tone[1],body.tone[2],body.tone[3]) end
    self.view=view
    return true
end
function Field:sceneRect(x,y,w,h)
    local px,py=self:project(x*self.width,y*self.height)
    local scale=self.view and self.view.scale or 1
    return px,py,w*self.width*scale,h*self.height*scale
end
-- Keep an instrument's screen size while anchoring its tip to the scaled
-- wound; only the body/wound view changes size.
function Field:atNativeToolScale(p,draw)
    local view=self.view
    if not view then return draw() end
    local x,y=self:project(p.x*self.width,p.y*self.height)
    self.view={scale=1,x=p.x-(x/self.width-.5),y=p.y-(y/self.height-.43)}
    draw()
    self.view=view
end
-- The legacy wound illustrations include a large rectangle of skin. Draw
-- only the wound opening, using the same geometry that drives hit testing.
-- This leaves the selected body part visible without changing tool targets.
function Field:woundSurface(variant,horizontal)
    local work=self.owner.work;local shape=P.shape(work)
    local suffix=horizontal and "_horizontal" or ""
    local texture=getTexture("media/textures/ProcedureWounds/"..work.profile.."_"..variant..suffix..".png")
    local scale=self.view and self.view.scale or 1
    for i,edge in ipairs(shape.edges) do
        if edge[2]>edge[1] then
            local a=math.max(0,edge[1]-.004);local b=math.min(1,edge[2]+.004)
            local t=(i-1)/128
            if horizontal then
                local x,y=self:project(t*self.width,a*self.height)
                self:drawSubTexture(texture,t*768,a*512,6,(b-a)*512,x,y,
                    self.width/128*scale+1,(b-a)*self.height*scale,1,1,1,1)
            else
                local x,y=self:project(a*self.width,t*self.height)
                self:drawSubTexture(texture,a*768,t*512,(b-a)*768,4,x,y,
                    (b-a)*self.width*scale,self.height/128*scale+1,1,1,1,1)
            end
        end
    end
end
function Field:stroke(a,b,c,width,alpha)
    -- Offset perpendicular to the segment. Y-only offsets collapse a vertical
    -- bone/tool into a one-pixel line and distort diagonal instrument widths.
    -- drawLine applies native panel offsets; drawLine2 renders raw screen quads.
    local ax,ay=self:project(a.x*self.width,a.y*self.height)
    local bx,by=self:project(b.x*self.width,b.y*self.height)
    local dx,dy=bx-ax,by-ay;local length=math.max(.001,math.sqrt(dx*dx+dy*dy))
    -- A subpixel-width Lua for-loop draws zero lines. Keep every visible
    -- stroke at least one pixel, including dirt under the reduced wound view.
    local nx,ny=-dy/length,dx/length;local thickness=math.max(1,(width or 1)*(self.view and self.view.scale or 1))
    for i=0,thickness-1 do
        local offset=i-(thickness-1)/2
        self:drawLine(nil,ax+nx*offset,ay+ny*offset,bx+nx*offset,by+ny*offset,1,alpha or 1,c[1],c[2],c[3])
    end
end
function Field:quad(texture,x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a)
    -- Native DrawTexture's four-corner overload is screen-relative. Unlike
    -- DrawLine/scaled textures it never applies the panel origin or scrolling.
    local x=self:getAbsoluteX()+self:getXScroll()
    local y=self:getAbsoluteY()+self:getYScroll()
    self:drawTextureAllPoint(texture,x1+x,y1+y,x2+x,y2+y,x3+x,y3+y,x4+x,y4+y,r,g,b,a)
end
function Field:oval(p,rx,ry,c,alpha)
    local scale=self.view and self.view.scale or 1
    local rw,rh=rx*self.width*scale,ry*self.height*scale
    local x,y=self:project(p.x*self.width,p.y*self.height)
    for row=-math.floor(rh),math.floor(rh) do
        local half=rw*math.sqrt(math.max(0,1-(row/rh)^2))
        self:drawRect(x-half,y+row,half*2,1,alpha or 1,c[1],c[2],c[3])
    end
end
function Field:ring(p,r,c)
    local previous
    for i=0,28 do
        local t=i*math.pi*2/28
        local q={x=p.x+r*math.cos(t),y=p.y+r*self.width/self.height*math.sin(t)}
        if previous then self:stroke(previous,q,c,1,.85) end
        previous=q
    end
end
function Field:greenX(p)
    local scale=self.view and self.view.scale or 1
    local dx,dy=10/self.width/scale,10/self.height/scale
    for _,sign in ipairs({-1,1}) do
        local a,b={x=p.x-dx,y=p.y-sign*dy},{x=p.x+dx,y=p.y+sign*dy}
        self:stroke(a,b,{.025,.035,.03},6/scale,1)
        self:stroke(a,b,C.target,3.5/scale,1)
    end
end
function Field:finishBox(p,radius,subtle)
    local scale=self.view and self.view.scale or 1
    local dx,dy=9/self.width/scale,9/self.height/scale
    if radius then dx,dy=radius/math.sqrt(2),radius/math.sqrt(2) end
    if subtle then
        -- An open centre and thin corner ticks leave the tiny repair visible.
        for _,sx in ipairs({-1,1}) do for _,sy in ipairs({-1,1}) do
            local corner={x=p.x+sx*dx,y=p.y+sy*dy}
            self:stroke(corner,{x=p.x+sx*dx*.45,y=corner.y},C.guide,1,.65)
            self:stroke(corner,{x=corner.x,y=p.y+sy*dy*.45},C.guide,1,.65)
        end end
        return
    end
    local corners={{x=p.x-dx,y=p.y-dy},{x=p.x+dx,y=p.y-dy},{x=p.x+dx,y=p.y+dy},{x=p.x-dx,y=p.y+dy}}
    for i=1,4 do
        local a,b=corners[i],corners[i%4+1]
        self:stroke(a,b,{.025,.035,.03},5/scale,1);self:stroke(a,b,C.target,2.5/scale,1)
    end
end
function Field:controlColor(l)
    local state=l:controlMarkerState()
    return state=="good" and C.good or state=="warn" and C.gold or C.blood
end
function Field:explorationArrow(p,from)
    from=from or {x=p.x,y=p.y-.05}
    local dx,dy=(p.x-from.x)*self.width,(p.y-from.y)*self.height
    local length=math.max(.001,math.sqrt(dx*dx+dy*dy));dx,dy=dx/length,dy/length
    local function point(along,across)
        return {x=p.x+(dx*along-dy*across)/self.width,y=p.y+(dy*along+dx*across)/self.height}
    end
    for _,width in ipairs({5,2}) do
        local color=width==5 and {.025,.035,.03} or C.tool
        self:stroke(point(-18,0),p,color,width)
        self:stroke(point(-7,-5),p,color,width)
        self:stroke(point(-7,5),p,color,width)
    end
end
function Field:explorationDetail(l,index)
    local p=l.points[index]
    local shape=P.shape(l.work)
    local region=P.woundAt(l.work,M.clamp((p.y-shape.top)/(shape.bottom-shape.top),0,1))
    local opening=.14+.86*(self.owner.explorationOpening[l.unit] or .68)
    local room=((region.right-region.left)*opening/2-math.abs(p.x-region.x))*self.width-2
    local size=math.min(11,math.max(3,room))
    local alpha=l.covered[index] and .35 or 1
    local function point(x,y) return {x=p.x+x*size/self.width,y=p.y+y*size/self.height} end
    local function polygon(vertices,color)
        local offsets={}
        for i,v in ipairs(vertices) do offsets[i]={v[1]*size/self.width,v[2]*size/self.height} end
        self:fragmentPolygon(p,0,offsets,color,alpha)
    end
    local kind=(index-3+math.floor(l.work.seed or 0))%3
    if kind==0 then
        -- Uneven bruised tissue, with folds rather than a circular UI target.
        polygon({{-1,-.25},{-.55,-.8},{.2,-.7},{.85,-.25},{.7,.55},{.05,.8},{-.7,.5}},{.28,.09,.15})
        polygon({{-.65,-.2},{-.2,-.55},{.55,-.15},{.3,.35},{-.35,.4}},{.54,.23,.25})
        self:stroke(point(-.6,.25),point(.45,-.2),{.22,.07,.11},1.5,alpha)
    elseif kind==1 then
        -- Frayed connective fibres around an irregular tissue split.
        polygon({{-.8,-.4},{-.2,-.65},{.75,-.25},{.55,.55},{-.3,.7},{-.8,.15}},{.29,.12,.12})
        for strand=1,4 do
            local y=-.5+strand*.23
            local a,b,c=point(-.85,y),point(-.1,y-.15),point(.65,y+.08)
            self:stroke(a,b,{.66,.49,.36},2,alpha)
            self:stroke(b,c,{.77,.64,.48},1.2,alpha)
        end
    else
        -- A small branching vessel irregularity embedded in the wound bed.
        local paths={{{-.8,-.65},{-.25,-.25},{.05,.15},{.55,.7}},{{-.25,-.25},{.5,-.55},{.9,-.45}}}
        for _,path in ipairs(paths) do
            for i=1,#path-1 do
                local a,b=point(path[i][1],path[i][2]),point(path[i+1][1],path[i+1][2])
                self:stroke(a,b,{.2,.06,.13},5,alpha)
                self:stroke(a,b,{.48,.16,.24},3,alpha)
            end
        end
        polygon({{-.2,-.2},{.25,-.12},{.4,.15},{.1,.4},{-.25,.2}},{.55,.13,.17})
    end
end
function Field:mark(p,label,filled,role,from)
    local c=filled and C.good or (role=="grip" or role=="active") and C.gold or C.guide
    local x,y=p.x*self.width,p.y*self.height
    local scale=self.view and self.view.scale or 1
    local function point(px,py) return {x=(x+px/scale)/self.width,y=(y+py/scale)/self.height} end
    -- Compact action cues leave the anatomy visible. Text lives outside the
    -- target; the scoring radius and pointer handling remain entirely in Logic.
    if filled then
        self:stroke(point(-6,0),point(-1,5),c,2)
        self:stroke(point(-1,5),point(8,-6),c,2)
    elseif role=="finish" and from then
        local dx,dy=(p.x-from.x)*self.width,(p.y-from.y)*self.height
        local length=math.max(.001,math.sqrt(dx*dx+dy*dy));dx,dy=dx/length,dy/length
        local function axis(along,across) return point(dx*along-dy*across,dy*along+dx*across) end
        self:stroke(axis(0,-12),axis(0,12),c,3)
        for _,side in ipairs({-1,1}) do self:stroke(axis(-4,side*12),axis(4,side*12),c,2) end
        self:stroke(axis(-18,0),axis(-4,0),c,2)
        self:stroke(axis(-10,-5),axis(-4,0),c,2)
        self:stroke(axis(-10,5),axis(-4,0),c,2)
    elseif role=="grip" then
        local corners={{0,-9},{9,0},{0,9},{-9,0},{0,-9}}
        for i=1,4 do self:stroke(point(corners[i][1],corners[i][2]),point(corners[i+1][1],corners[i+1][2]),c,2) end
        self:stroke(point(-3,0),point(3,0),c,2)
    else
        for _,sx in ipairs({-1,1}) do
            for _,sy in ipairs({-1,1}) do
                self:stroke(point(sx*11,sy*5),point(sx*11,sy*11),c,2)
                self:stroke(point(sx*5,sy*11),point(sx*11,sy*11),c,2)
            end
        end
    end
    if not label then return end
    -- Keep localised captions readable on both tissue and laboratory textures.
    local fontHeight=getTextManager():getFontHeight(UIFont.Small)
    local width=math.min(self.width-16,getTextManager():MeasureStringX(UIFont.Small,label)+12)
    local tx=M.clamp(x-width/2,8,self.width-width-8)
    local ty=y+18
    if ty+fontHeight+6>self.height-8 then ty=y-fontHeight-23 end
    self:drawRect(tx,ty,width,fontHeight+6,.86,.045,.07,.08)
    self:drawRect(tx,ty,2,fontHeight+6,1,c[1],c[2],c[3])
    self:drawTextCentre(label,tx+width/2,ty+3,c[1],c[2],c[3],1,UIFont.Small)
end
function Field:tension(l)
    local view=self.view;self.view=nil
    local band=l.tensionBand or {.48,.7}
    self:drawRect(.26*self.width,.84*self.height,.48*self.width,14,1,.2,.24,.25)
    self:drawRect((.26+.48*band[1])*self.width,.84*self.height,.48*(band[2]-band[1])*self.width,14,.95,.78,.61,.22)
    local green=l.tensionGreen or band
    self:drawRect((.26+.48*green[1])*self.width,.84*self.height,.48*(green[2]-green[1])*self.width,14,.95,.32,.72,.45)
    local x=(.26+.48*l.tension)*self.width
    self:drawRect(x-4,.84*self.height-5,8,24,1,.025,.035,.03)
    local color=self:controlColor(l)
    self:drawRect(x-2,.84*self.height-4,4,22,1,color[1],color[2],color[3])
    if l.work.kind=="test" then
        self:drawRect(.26*self.width,.9*self.height,14,7,1,.72,.69,.43)
        self:drawRect(.74*self.width-14,.9*self.height,14,7,1,.35,.53,.49)
    end
    self:drawTextCentre(getText("UI_SM_ControlStop"),self.width*.5,self.height*.9,.8,.86,.88,1,UIFont.Small)
    self.view=view
end
function Field:metal(a,b,width)
    self:stroke(a,b,{.19,.26,.29},(width or 5)+2)
    self:stroke(a,b,{.65,.75,.76},width or 5)
    self:stroke({x=a.x-.001,y=a.y-.004},{x=b.x-.001,y=b.y-.004},{.94,.96,.9},1)
end
function Field:burnScalpel(p)
    -- Filled quads keep the enlarged scalpel solid without drawing hundreds of
    -- scanlines. Coordinates start at the exact interactive cutting tip.
    local tx,ty=self:project(p.x*self.width,p.y*self.height)
    local dx,dy=.225*self.width,-.425*self.height
    local len=math.max(.001,math.sqrt(dx*dx+dy*dy));local nx,ny=-dy/len,dx/len
    local function pt(t,side) return {x=tx+dx*t+nx*side,y=ty+dy*t+ny*side} end
    local white=getTexture("media/white.png")
    local function section(start,finish,near,far,color)
        local a,b,c,d=pt(start,-near),pt(finish,-far),pt(finish,far),pt(start,near)
        self:quad(white,a.x,a.y,b.x,b.y,c.x,c.y,d.x,d.y,color[1],color[2],color[3],1)
    end
    section(0,.25,.5,6,{.16,.22,.23})
    section(.015,.24,.3,4,{.89,.93,.87})
    section(.22,1,7,8,{.16,.22,.23})
    section(.24,.98,5,6,{.58,.68,.67})
    section(.26,.96,.7,.7,{.83,.89,.84})
    for _,t in ipairs({.48,.55,.62,.69,.76}) do
        local a,b=pt(t,-5),pt(t,5)
        self:drawLine(nil,a.x,a.y,b.x,b.y,1,.7,.30,.39,.38)
    end
end
function Field:puncture(p)
    -- Small recessed holes, rather than scoring rings or large blood spots.
    -- Pixel dimensions keep needle entry points subtle at every window size.
    self:oval(p,7/self.width,5/self.height,{.45,.12,.11},.24)
    self:oval(p,4.5/self.width,3.2/self.height,{.42,.19,.16},.9)
    self:oval({x=p.x,y=p.y-1/self.height},2.5/self.width,1.8/self.height,{.12,.045,.04})
    self:stroke({x=p.x-2/self.width,y=p.y+2/self.height},
                {x=p.x+2/self.width,y=p.y+2/self.height},{.75,.43,.32},1,.7)
end
function Field:thread(a,b,slack,fraction)
    local dx,dy=(b.x-a.x)*self.width,(b.y-a.y)*self.height
    local length=math.max(.001,math.sqrt(dx*dx+dy*dy))
    local bow=slack or 7
    local control={x=(a.x+b.x)/2-dy/length*bow/self.width,
                   y=(a.y+b.y)/2+dx/length*bow/self.height}
    local previous=a
    local drawn=fraction or 1
    for i=1,math.ceil(20*drawn) do
        local t=math.min(i/20,drawn);local u=1-t
        local p={x=u*u*a.x+2*u*t*control.x+t*t*b.x,y=u*u*a.y+2*u*t*control.y+t*t*b.y}
        self:stroke({x=previous.x+1/self.width,y=previous.y+2/self.height},
                    {x=p.x+1/self.width,y=p.y+2/self.height},{.08,.055,.045},3,.35)
        self:stroke(previous,p,{.11,.23,.25},2)
        self:stroke({x=previous.x,y=previous.y-0.5/self.height},
                    {x=p.x,y=p.y-0.5/self.height},{.43,.61,.59},1,.8)
        previous=p
    end
end
function Field:stitch(a,b,slack,progress)
    self:puncture(a);self:puncture(b)
    self:thread(a,b,slack)
    self:knot(b,progress)
end
function Field:ligature(source,slack,progress)
    local a,b=P.ligaturePair(source)
    self:thread(a,b,slack)
    self:thread(b,a,math.max(2,slack*.6))
    self:knot(b,progress)
end
function Field:knot(b,progress)
    if progress>0 then
        -- The two throws form progressively, then shrink onto the exit margin.
        -- Trimmed tails settle last instead of the whole knot popping into view.
        local size=1+1.8*(1-progress)
        local knot={x=b.x-3/self.width,y=b.y-(2+6*(1-progress))/self.height}
        local left={x=knot.x-3*size/self.width,y=knot.y}
        local right={x=knot.x+3*size/self.width,y=knot.y}
        self:thread(left,right,5*size,M.clamp(progress*2,0,1))
        self:thread(left,right,-4*size,M.clamp(progress*2-1,0,1))
        local tails=M.clamp((progress-.4)/.6,0,1)
        self:thread(knot,{x=knot.x-8/self.width,y=knot.y+7/self.height},3,tails)
        self:thread(knot,{x=knot.x+8/self.width,y=knot.y+5/self.height},-2,tails)
    end
end
function Field:arc(p,rx,ry,first,last,c,width)
    local previous
    for i=0,18 do
        local t=first+(last-first)*i/18
        local q={x=p.x+rx*math.cos(t),y=p.y+ry*math.sin(t)}
        if previous then self:stroke(previous,q,c,width or 2) end
        previous=q
    end
end
function Field:clamp(p,secured,side,opening,rotation)
    -- One ring-handled forceps is reused at each source. Completed vessels
    -- display ligatures, so this instrument is never left behind in the wound.
    local kind=self.owner.work.kind
    local dx,dy=side==-1 and -.82 or .82,-.57
    if kind=="repair" or kind=="control" then dx,dy=0,-1 end
    if rotation then
        local c,s=math.cos(rotation),math.sin(rotation)
        dx,dy=dx*c-dy*s,dx*s+dy*c
    end
    local size=(kind=="repair" or kind=="control") and (self.owner.work.siteDepthVersion==4 and 1.3 or 2.5) or kind=="drain" and 1.3 or 1
    local length=self.width*.15*size
    if kind=="repair" or kind=="control" then
        -- Keep the grip above the skin even when working at the deepest site.
        local surface=self.owner.work.siteDepthVersion==4 and .16 or .205
        length=math.max(length,(p.y-surface+.06)*self.height/.94)
    end
    local function point(t,offset)
        return {x=p.x+(dx*length*t-dy*offset*size)/self.width,
                y=p.y+(dy*length*t+dx*offset*size)/self.height}
    end
    local gap=opening or (secured and 1.2 or 2.8)
    -- Both jaws and handles pivot around the same hinge as the grip opens.
    local handleSpread=10+2.2*gap
    local hingePosition=(kind=="repair" or kind=="control") and .55 or .43
    local jawMiddle=hingePosition*.65
    for _,s in ipairs({-1,1}) do
        self:metal(point(0,s*gap),point(jawMiddle,s*2),3*size)
        self:metal(point(jawMiddle,s*2),point(hingePosition,0),4*size)
        self:metal(point(hingePosition,0),point(.73,s*handleSpread*.64),4*size)
        self:metal(point(.73,s*handleSpread*.64),point(.9,s*handleSpread*.90),3*size)
        local ring=point(.94,s*handleSpread)
        self:arc(ring,8*size/self.width,10*size/self.height,0,math.pi*2,{.15,.22,.25},5*size)
        self:arc(ring,8*size/self.width,10*size/self.height,0,math.pi*2,C.tool,2*size)
        for j=1,4 do self:stroke(point(.035*j,s*gap-1),point(.035*j,s*gap+1),{.25,.36,.38},1) end
    end
    local hinge=point(hingePosition,0)
    self:oval(hinge,4*size/self.width,4*size/self.height,{.29,.4,.42})
    self:stroke(point(hingePosition-.02,-2),point(hingePosition+.02,2),C.tool,1)
    self:metal(point(.7,-handleSpread*.48),point(.7,handleSpread*.48),2)
    if secured then self:stroke(point(.68,-2),point(.72,2),C.gold,2) end
end
function Field:vessel(a,b,width,c,bow,cut)
    local previous=a;local segments={}
    for i=1,18 do
        local t=i/18
        local p={x=a.x+(b.x-a.x)*t,y=a.y+(b.y-a.y)*t+math.sin(t*math.pi)*(bow or .008)}
        -- Broad, tapered vessel walls with a soft tissue shadow and muted
        -- central volume. Fine bright edge strokes made these read as sutures.
        local w=math.max(2,width*(.35+.65*math.min(1,t*4))*(1-.10*t)+.55*math.sin(t*math.pi))
        segments[i]={a=previous,b=p,width=w}
        previous=p
    end
    -- Layer translucent, rounded walls before adding small, irregular surface
    -- highlights. Keep all shadows together to avoid segment-shaped banding.
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{.12,.035,.055},s.width+6,.22) end
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{c[1]*.53,c[2]*.52,c[3]*.58},s.width+2,.9) end
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{c[1]*.82,c[2]*.78,c[3]*.82},s.width,.95) end
    for i,s in ipairs(segments) do
        local variation=.91+.09*math.sin(i*1.7)
        self:stroke(s.a,s.b,{c[1]*variation,c[2]*variation,c[3]*variation},s.width*.7,.8)
    end
    for i,s in ipairs(segments) do
        if i%4==1 then
            local dx,dy=(s.b.x-s.a.x)*self.width,(s.b.y-s.a.y)*self.height
            local len=math.max(.001,math.sqrt(dx*dx+dy*dy))
            local ox,oy=-dy/len*s.width*.16/self.width,dx/len*s.width*.16/self.height
            self:stroke({x=s.a.x+ox,y=s.a.y+oy},{x=s.b.x+ox,y=s.b.y+oy},
                {math.min(1,c[1]+.12),math.min(1,c[2]+.065),math.min(1,c[3]+.06)},1,.38)
        end
    end
    if cut then
        local r=math.max(3,width*.38)
        self:oval(b,r/self.width,r*.70/self.height,{c[1]*.72,c[2]*.65,c[3]*.68})
        self:oval(b,r*.64/self.width,r*.43/self.height,{.16,.035,.055})
        self:oval({x=b.x-r*.12/self.width,y=b.y-r*.10/self.height},r*.28/self.width,r*.16/self.height,{.27,.075,.09},.75)
    end
end
function Field:buriedVessel(center,half,y)
    -- A softly tapered vessel disappears into the wound walls at both ends.
    -- Drawing the entire silhouette in layers avoids square clipping caps.
    local segments={}
    local count=36
    for i=1,count do
        local t0,t1=(i-1)/count,i/count
        local middle=(t0+t1)*.5
        local function point(t)
            return {x=center-half*.98+half*1.96*t,
                    y=y+.003*math.sin(t*math.pi)+.001*math.sin(t*math.pi*3)}
        end
        local fade=M.clamp(math.min(middle,1-middle)/.19,0,1)
        fade=fade*fade*(3-2*fade)
        local width=19*(.18+.82*math.sin(math.pi*middle)^.55)
        segments[i]={a=point(t0),b=point(t1),width=width,fade=fade,index=i}
    end
    for layer=1,4 do
        for _,s in ipairs(segments) do
            local light=.93+.07*math.sin(s.index*1.2)
            if layer==1 then self:stroke(s.a,s.b,{.16,.035,.055},s.width+5,.42*s.fade)
            elseif layer==2 then self:stroke(s.a,s.b,{.36,.07,.105},s.width,.90*s.fade)
            elseif layer==3 then self:stroke(s.a,s.b,{.56*light,.15*light,.19*light},s.width*.69,.82*s.fade)
            else self:stroke(s.a,s.b,{.69,.24,.26},s.width*.28,.32*s.fade) end
        end
    end
end
function Field:tweezers(l)
    -- Build the instrument in pixels so its steel arms keep their proportions
    -- at every field aspect ratio. Only the tips follow the scoring position.
    local p=l.toolTip or l.fragment
    local dx,dy=math.cos(l.gripAngle)*self.width,math.sin(l.gripAngle)*self.height
    local magnitude=math.sqrt(dx*dx+dy*dy)
    dx,dy=dx/magnitude,dy/magnitude
    -- The grip remains above the skin; only the working tips enter.
    local depth=math.max(0,(p.y-l.points[1].y)*self.height)
    local length=math.max(self.width*.18,(depth+14)/math.max(.35,dy))
    -- The closed jaws straddle the fragment instead of overlapping its centre.
    local grip=l.phase=="withdraw" and M.clamp(((l.time or 0)-(l.gripTime or 0))/.25,0,1) or 0
    local opening=8-(8-(l.work.material=="glass" and 6 or 5))*grip
    local function point(t,offset)
        return {x=p.x+(-dx*length*(1-t)-dy*offset)/self.width,
                y=p.y+(-dy*length*(1-t)+dx*offset)/self.height}
    end
    local function spread(t)
        return math.sin(math.pi*t)*8+opening*t
    end
    -- A joined spring heel, bowed gripping arms and fine opposed jaws make
    -- these tweezers distinct from the locking haemostat used for vessels.
    for _,side in ipairs({-1,1}) do
        for i=1,16 do
            local a,b=(i-1)/16,i/16
            local width=b>.8 and 2 or 4
            local pa,pb=point(a,side*spread(a)),point(b,side*spread(b))
            self:stroke(pa,pb,{.08,.13,.15},width+3,.9)
            self:stroke(pa,pb,{.53,.64,.68},width)
            self:stroke(point(a,side*spread(a)-.8),point(b,side*spread(b)-.8),{.9,.95,.94},1,.95)
        end
        for i=0,6 do
            local t=.28+i*.055
            local offset=side*spread(t)
            self:stroke(point(t,offset-1.8),point(t,offset+1.8),{.22,.32,.35},1,.9)
        end
    end
    self:stroke(point(0,-1),point(0,1),{.79,.87,.87},4)
end
function Field:extractionTool(l)
    local tool=selectedInstrument(self.owner.actionOwner)
    if not tool or tool=="Base.Tweezers" or tool=="Base.Tweezers_Forged" then self:tweezers(l);return end
    local p=l.toolTip or l.fragment
    local dx,dy=math.cos(l.gripAngle)*self.width,math.sin(l.gripAngle)*self.height
    local magnitude=math.sqrt(dx*dx+dy*dy);dx,dy=dx/magnitude,dy/magnitude
    local depth=math.max(0,(p.y-l.points[1].y)*self.height)
    local length=math.max(self.width*.18,(depth+25)/(.92*math.max(.35,dy)))
    local function point(t,offset)
        return {x=p.x+(-dx*length*(1-t)-dy*offset)/self.width,
                y=p.y+(-dy*length*(1-t)+dx*offset)/self.height}
    end
    local grip=l.phase=="withdraw" and M.clamp(((l.time or 0)-(l.gripTime or 0))/.25,0,1) or 0
    local opening=8-(8-(l.work.material=="glass" and 6 or 5))*grip
    for _,side in ipairs({-1,1}) do
        self:metal(point(.14,side*10),point(.55,0),4)
        self:metal(point(.55,0),point(.85,side*opening),3)
        self:metal(point(.85,side*opening),point(1,side*opening),2)
        local handle=point(.08,side*13)
        self:arc(handle,8/self.width,11/self.height,0,math.pi*2,{.16,.23,.25},5)
        self:arc(handle,8/self.width,11/self.height,0,math.pi*2,C.tool,2)
    end
    local hinge=point(.55,0)
    self:oval(hinge,4/self.width,4/self.height,{.24,.34,.37})
    self:stroke(point(.53,-2),point(.57,2),C.tool,1)
    if tool=="Base.SutureNeedleHolder" then
        self:metal(point(.27,-6),point(.27,6),2)
    end
end
function Field:extractionGate(l,segment)
    local p=l.points[segment+1]
    local before=l:extractionPoint(segment,.96)
    local dx,dy=(p.x-before.x)*self.width,(p.y-before.y)*self.height
    local length=math.sqrt(dx*dx+dy*dy);dx,dy=dx/length,dy/length
    local function point(along,across)
        return {x=p.x+(dx*along-dy*across)/self.width,y=p.y+(dy*along+dx*across)/self.height}
    end
    local final=segment==#l.points-1
    local color=segment<l.segment and C.good or C.guide
    if final then
        -- The crossbar is the actual endpoint, with an outward arrow beyond it.
        local ux,uy=p.x-before.x,p.y-before.y
        local norm=math.sqrt(ux*ux+uy*uy)
        local nx,ny=-uy/norm*l.lane,ux/norm*l.lane
        self:stroke({x=p.x-nx,y=p.y-ny},{x=p.x+nx,y=p.y+ny},color,3)
        for _,side in ipairs({-1,1}) do
            local cap={x=p.x+nx*side,y=p.y+ny*side}
            self:stroke({x=cap.x-dx*4/self.width,y=cap.y-dy*4/self.height},
                        {x=cap.x+dx*4/self.width,y=cap.y+dy*4/self.height},color,2)
        end
        self:stroke(point(7,0),point(22,0),color,2)
        self:stroke(point(15,-5),point(22,0),color,2)
        self:stroke(point(15,5),point(22,0),color,2)
    else
        self:arc(p,8/self.width,8/self.height,0,math.pi*2,C.gold,2)
    end
end
function Field:jointCapsule(head)
    -- Render whole translucent tissue sheets once. Overlapping thin strokes
    -- produce a mesh pattern and incorrectly resemble loose fibre cables.
    local seated=P.reductionPoint(self.owner.work,3,1)
    local gap=math.sqrt((head.x-seated.x)^2+(head.y-seated.y)^2)
    local settled=1-M.clamp(gap/.12,0,1)
    local bands={}
    for i,attachment in ipairs(P.reductionJoints[self.owner.work.joint].capsule) do
        local angle=head.angle;local c,s=math.cos(angle),math.sin(angle)
        local dx,dy=attachment[3]*self.width,attachment[4]*self.height
        bands[i]={{x=attachment[1],y=attachment[2]},
            {x=head.x+(dx*c-dy*s)/self.width,y=head.y+(dx*s+dy*c)/self.height},i==1 and -.018 or .018}
    end
    for _,band in ipairs(bands) do
        local a,b=band[1],band[2];local left,right={},{}
        local dx,dy=(b.x-a.x)*self.width,(b.y-a.y)*self.height
        local length=math.max(1,math.sqrt(dx*dx+dy*dy))
        local nx,ny=-dy/length,dx/length
        for i=0,32 do
            local t=i/32;local half=(6+6*math.sin(math.pi*t))*(1-.65*settled)
            local x=(a.x+(b.x-a.x)*t+math.sin(t*math.pi)*band[3])*self.width
            local y=(a.y+(b.y-a.y)*t)*self.height
            left[#left+1]={x=x+nx*half,y=y+ny*half}
            right[#right+1]={x=x-nx*half,y=y-ny*half}
        end
        local outline={};local top,bottom=self.height,0
        for _,p in ipairs(left) do outline[#outline+1]=p end
        for i=#right,1,-1 do outline[#outline+1]=right[i] end
        for _,p in ipairs(outline) do top=math.min(top,p.y);bottom=math.max(bottom,p.y) end
        for y=math.floor(top),math.ceil(bottom) do
            local intersections={};local scan=y+.5
            for i,p in ipairs(outline) do
                local q=outline[i%#outline+1]
                if (p.y<=scan and q.y>scan) or (q.y<=scan and p.y>scan) then
                    intersections[#intersections+1]=p.x+(q.x-p.x)*(scan-p.y)/(q.y-p.y)
                end
            end
            table.sort(intersections)
            for i=1,#intersections-1,2 do
                local x1,x2=intersections[i],intersections[i+1]
                for shade=0,7 do
                    local t=(shade+.5)/8;local light=.82+.18*math.sin(t*math.pi)
                    local x=x1+(x2-x1)*shade/8;local width=(x2-x1)/8+.2
                    local clearance=P.reductionJoints[self.owner.work.joint].clearance
                    local exposed=false
                    if clearance then
                        -- Bone-layer ordering cannot hide tissue inside an
                        -- open notch. Keep this exposed articular cutaway clear
                        -- even while its limb rotates during displacement.
                        local c,s=math.cos(head.angle),math.sin(head.angle)
                        local dx,dy=x+width/2-head.x*self.width,y+.5-head.y*self.height
                        local u=(dx*c+dy*s)/self.width+.5
                        local v=(-dx*s+dy*c)/self.height+.5
                        exposed=((u-clearance.x)/clearance.rx)^2+((v-clearance.y)/clearance.ry)^2<=1
                    end
                    if not exposed then
                        self:drawRect(x,y,width,1,.88*(1-.3*settled),.57*light,.36*light,.29*light)
                    end
                end
            end
        end
    end
end
function Field:repairPair(index)
    local _,right,left=P.repairSite(self.owner.work,index)
    local closure=M.clamp(self.owner.sutureClosure[index] or 0,0,1)
    local pull=.425*closure
    local dx,dy=(right.x-left.x)*pull,(right.y-left.y)*pull
    return {x=left.x+dx,y=left.y+dy},{x=right.x-dx,y=right.y-dy}
end
function Field:surgicalHalf(l,yy)
    local shape=P.shape(l.work)
    local top,bottom=.205,math.min(l.work.siteDepthVersion==3 and .62 or .84,shape.bottom+.09)
    if l.work.siteDepthVersion==4 then top,bottom=.16,.31 end
    local depth=M.clamp((yy-top)/(bottom-top),0,1)
    local location=P.woundAt(l.work,M.clamp((yy-shape.top)/(shape.bottom-shape.top),0,1))
    local profile=l.work.profile
    local half=.035+.035*math.sqrt(1-depth)
    if profile=="puncture" then
        half=half*(.72+.38*math.sin(depth*math.pi))
    elseif profile=="ragged" or profile=="bite" then
        half=half*(1.10+.10*math.sin(depth*math.pi*3+l.work.seed*.07))
    elseif profile=="curved" then
        half=half*(.92+.13*math.sin(depth*math.pi*1.5))
    elseif profile=="surface" then
        half=half*(1.18-.20*depth)
    end
    -- Both procedures use the same tapered wound silhouette.
    half=half*math.min(1,math.sqrt(math.max(0,1-depth)/.16))
    local closure=0
    local bottomClosure=0
    if l.work.kind=="repair" then
        for n=1,l.work.total do
            local region=P.repairRegion(l.work,n)
            local amount=self.owner.sutureClosure[n] or 0
            if n==l.unit and l.phase=="place" and l.held then
                local start,finish=P.repairSite(l.work,n)
                local span=math.max(.001,start.x-finish.x)
                amount=math.max(amount,M.clamp((start.x-l.tip.x)/span,0,1)*.35)
            end
            local distance=(yy-region.y)/.085
            closure=math.max(closure,amount*math.exp(-distance*distance))
            -- Closing the deepest stitch also draws the wound's tip shut.
            if (l.work.deepFirst~=false and n==1 or l.work.deepFirst==false and n==l.work.total)
                and yy>=region.y then bottomClosure=amount end
        end
    end
    return location.x,half*(1-.82*closure)*(1-bottomClosure)
end
function Field:surgicalCutaway(l)
    -- The same anatomy coordinate system drives targets, stitches and this
    -- cross-section, so changing the view cannot move any treatment hitboxes.
    self:drawRect(0,0,self.width,self.height,1,.055,.075,.085)
    local x,y=self:project(0,0)
    local scale=self.view and self.view.scale or 1
    local imageHeight=l.work.siteDepthVersion==4 and .75 or 1
    self:drawTextureScaled(getTexture("media/textures/ProcedureExtraction/TissueSoft.png"),
        x,y,self.width*scale,self.height*scale*imageHeight,1,1,1,1)
    local shape=P.shape(l.work)
    local top,bottom=.205,math.min(l.work.siteDepthVersion==3 and .62 or .84,shape.bottom+.09)
    if l.work.siteDepthVersion==4 then top,bottom=.16,.31 end
    local rows=96
    for i=0,rows do
        local depth=i/rows
        local yy=top+(bottom-top)*depth
        local center,half=self:surgicalHalf(l,yy)
        local seed=l.work.seed or 0
        local left=half*(1+.08*math.sin(i*.35+seed*.07)+.035*math.sin(i*.91+seed))
        local right=half*(1+.075*math.sin(i*.29+seed*.11+1)+.04*math.sin(i*.77+seed))
        local p={x=center-left,y=yy};local q={x=center+right,y=yy}
        local thickness=(bottom-top)*self.height/rows+1
        self:stroke(p,q,{.34,.115,.11},thickness,1)
        self:stroke({x=center-left*.78,y=yy},{x=center+right*.78,y=yy},{.19+.025*depth,.045,.05},thickness,1)
    end
end
function Field:repairTissue(root,tip,seed)
    -- A tapered, irregular tissue lip with folds, not a straight striped bar.
    local segments={};local previous=root
    for i=1,24 do
        local t=i/24
        local fold=math.sin(t*math.pi)
        local p={x=root.x+(tip.x-root.x)*t,
            y=root.y+(tip.y-root.y)*t+fold*(.006*math.sin(t*13+seed)+.004)}
        segments[i]={a=previous,b=p,w=3+9*math.sin(math.pi*(.12+.82*t))+.9*math.sin(i*2.3+seed)}
        previous=p
    end
    for layer=1,3 do
        for _,s in ipairs(segments) do
            if layer==1 then self:stroke(s.a,s.b,{.20,.065,.07},s.w+3,.8)
            elseif layer==2 then self:stroke(s.a,s.b,{.60,.30,.28},s.w)
            else
                self:stroke({x=s.a.x,y=s.a.y-1/self.height},{x=s.b.x,y=s.b.y-1/self.height},
                    {.77,.45,.38},math.max(1,s.w*.25),.7)
            end
        end
    end
end
local fractureSupports={
    ["Base.Splint"]="splint",["Base.Plank"]="plank",
    ["Base.TreeBranch2"]="branch",["Base.TreeBranch"]="branch",
    ["Base.WoodenStick2"]="stick",["Base.WoodenStick"]="stick",
}
function Field:fractureSupport()
    local action=self.owner.actionOwner
    -- Once the support checkpoint is paid, its saved item ID is authoritative:
    -- the consumed item no longer exists in the remaining material plan.
    local id=action.work.supportType
    if not id then
        for _,entry in ipairs(action.plan or {}) do
            if entry.group=="support" then id=entry.item:getFullType();break end
        end
    end
    return fractureSupports[id]
end
function Field:needle(tip,anchor,slack)
    local action=self.owner.actionOwner
    local method=action.work.sutureMethod or (action.plan and action.plan.sutureMethod)
    local straight=method=="needle"
    local factor=(action.work.kind=="control" or action.work.kind=="repair") and 2.1 or 1
    if action.work.kind=="suture" and self.view then factor=factor/self.view.scale end
    if action.work.kind=="repair" and action.work.siteDepthVersion==4 then factor=1.05 end
    if action.work.kind=="control" then factor=factor/(self.view and self.view.scale or 1) end
    local function point(t)
        local x,y
        if straight then x,y=34*t,-45*t
        else
            -- A solid tapered crescent, with its working point at the cursor.
            -- Keep attached thread outside the opening instead of drawing a chord.
            local u=1-t
            x=3*u*u*t*(-24)+3*u*t*t*(-12)+t*t*t*24
            y=3*u*u*t*(-18)+3*u*t*t*(-54)+t*t*t*(-36)
        end
        return {x=tip.x+x*factor/self.width,y=tip.y+y*factor/self.height}
    end
    local eye=point(1)
    if anchor then self:thread(anchor,eye,(slack or 7)*factor)
    else self:thread(eye,{x=eye.x+45*factor/self.width,y=eye.y-9*factor/self.height},-9*factor) end
    -- Pixel-space thickness preserves the pointed crescent at any field size.
    for layer=1,3 do
        for i=1,32 do
            local t=(i-.5)/32
            local width=straight and (.5+2.2*math.min(1,t*6)) or (.45+4*math.sin(math.pi*t)^.8)
            local a,b=point((i-1)/32),point(i/32)
            if layer==1 then self:stroke(a,b,{.10,.16,.18},(width+1.5)*factor)
            elseif layer==2 then self:stroke(a,b,{.66,.77,.80},width*factor)
            else
                self:stroke({x=a.x-.5*factor/self.width,y=a.y-.6*factor/self.height},
                    {x=b.x-.5*factor/self.width,y=b.y-.6*factor/self.height},{.96,.98,.95},math.max(.7,width*.28)*factor)
            end
        end
    end
    if straight then
        -- A normal sewing needle has an eye; the surgical needle is swaged.
        self:stroke(point(.87),point(.97),{.12,.20,.22},1.3*factor)
    end
end
function Field:instrument(l,k)
    if k=="control" and l.phase=="ligate" then k="suture" end
    local p=l.tip;local a={x=math.min(.94,p.x+.09),y=math.max(.06,p.y-.17)}
    if k=="repair" and l.phase~="secure" and l.phase~="tension" then
        self:clamp(l.held and p or l.points[1],l.held,1,self.owner.clampGap)
    elseif k=="suture" or k=="repair" then
        local anchor=l.threadFrom
        if not anchor and l.held and l.work then
            if l.work.kind=="suture" then anchor=l.points[1]
            elseif l.work.kind=="control" and l.phase=="ligate" then anchor=l.points[2]
            elseif l.work.kind=="repair" then anchor=l.points[3] end
        end
        self:needle(p,anchor,l.threadSlack or 18)
    elseif k=="extract" or k=="control" then
        if k=="control" then self:clamp(p,false)
        else
            self:extractionTool(l)
        end
    elseif k=="debride" then
        if l.work and (l.work.burnCut or l.work.tissueCut) then
            self:burnScalpel(p)
        else
            self:metal(a,{x=p.x+.02,y=p.y-.035},6)
            self:stroke({x=p.x+.02,y=p.y-.035},p,{.94,.95,.88},4)
            self:stroke({x=p.x+.013,y=p.y-.034},p,{.55,.72,.75},1)
        end
    elseif k=="clean" then
        local dx,dy=math.cos(l.toolAngle),math.sin(l.toolAngle)
        local scale=self.view and self.view.scale or 1
        local function point(along,across)
            return {x=p.x+(dx*along-dy*across)/(self.width*scale),
                    y=p.y+(dy*along+dx*across)/(self.height*scale)}
        end
        local function stroke(a,b,color,width,alpha)
            self:stroke(a,b,color,width/scale,alpha)
        end
        local function polygon(vertices,color,alpha)
            local offsets={}
            for i,v in ipairs(vertices) do local q=point(v[1],v[2]);offsets[i]={q.x-p.x,q.y-p.y} end
            self:fragmentPolygon(p,0,offsets,color,alpha)
        end
        -- Clear barrel, blunt nozzle, flange and plunger; the player's pointer
        -- stays anchored at the spray tip while the entire instrument rotates.
        polygon({{-82,-10},{-20,-10},{-16,-6},{-16,6},{-20,10},{-82,10}},{.20,.31,.32},1)
        polygon({{-79,-7},{-21,-7},{-19,-4},{-19,4},{-21,7},{-79,7}},{.72,.85,.83},.96)
        polygon({{-75,0},{-21,0},{-21,5},{-75,5}},{.37,.70,.74},.75)
        stroke(point(-78,-6),point(-22,-6),{.96,.98,.95},2,.9)
        for t=-68,-28,10 do stroke(point(t,-7),point(t,-3),{.22,.34,.34},1,.9) end
        stroke(point(-17,0),point(-4,0),{.68,.75,.72},5,1)
        stroke(point(-4,0),point(0,0),{.88,.92,.87},3,1)
        stroke(point(-83,-14),point(-83,14),{.82,.89,.85},4,1)
        stroke(point(-84,0),point(-103,0),{.55,.65,.63},5,1)
        stroke(point(-104,-9),point(-104,9),{.86,.92,.88},4,1)
        if l.held and (l.cleanPressure or 0)>.08 then
            local dirty=l.cleanRunoff or 1
            local flowColor={.52-dirty*.18,.85-dirty*.35,.93-dirty*.48}
            for i=1,4 do
                local t=(i+(l.time*5)%1)/5
                local q=point(18*t,math.sin(i*1.7+l.time*4)*1.3)
                self:oval(q,2/(self.width*scale),2/(self.height*scale),flowColor,l.cleanPressure*(1-t*.6))
            end
        end
    elseif k=="explore" then
        self:metal(a,p,4)

    end
end
-- Small filled silhouettes use the same local, offset-aware stroke bridge as
-- instruments. Crisp facets remain readable without a blurry texture overlay.
function Field:fragmentPolygon(origin,heading,vertices,color,alpha)
    local c,s=math.cos(heading),math.sin(heading);local points={}
    local low,high=math.huge,-math.huge
    for _,v in ipairs(vertices) do
        local x=(origin.x+v[1]*c-v[2]*s)*self.width
        local y=(origin.y+v[1]*s+v[2]*c)*self.height
        points[#points+1]={x=x,y=y};low=math.min(low,y);high=math.max(high,y)
    end
    for y=math.floor(low),math.ceil(high) do
        local intersections={};local scan=y+.5
        for i,a in ipairs(points) do
            local b=points[i%#points+1]
            if (a.y<=scan and b.y>scan) or (b.y<=scan and a.y>scan) then
                intersections[#intersections+1]=a.x+(scan-a.y)*(b.x-a.x)/(b.y-a.y)
            end
        end
        table.sort(intersections)
        for i=1,#intersections-1,2 do
            self:stroke({x=intersections[i]/self.width,y=scan/self.height},
                {x=intersections[i+1]/self.width,y=scan/self.height},color,1.2,alpha)
        end
    end
end
function Field:explorationTiming(l)
    local t=l.exploreTiming
    local color=(t.value<t.low or t.value>t.high) and C.blood or C.gold
    if t.value>=t.green[1] and t.value<=t.green[2] then color=C.good end
    self:drawRect(.26*self.width,.84*self.height,.48*self.width,14,1,.2,.24,.25)
    self:drawRect((.26+.48*t.low)*self.width,.84*self.height,.48*(t.high-t.low)*self.width,14,.95,.78,.61,.22)
    self:drawRect((.26+.48*t.green[1])*self.width,.84*self.height,.48*(t.green[2]-t.green[1])*self.width,14,.95,.32,.72,.45)
    local x=(.26+.48*t.value)*self.width
    self:drawRect(x-4,.84*self.height-5,8,24,1,.025,.035,.03)
    self:drawRect(x-2,.84*self.height-4,4,22,1,color[1],color[2],color[3])
    self:drawTextCentre(getText("UI_SM_ExploreStop"),self.width*.5,self.height*.9,.8,.86,.88,1,UIFont.Small)
end
function Field:dirtPiece(l,index)
    local p,d=l.points[index],l.cleanDebris[index]
    local dx,dy=math.cos(d.angle),math.sin(d.angle)
    local remaining=M.clamp(l.cleanLoads[index] or 0,0,1)
    local scale=self.view and self.view.scale or 1
    local size=d.size*2*(.45+.55*remaining)/scale
    local function point(x,y)
        return {x=p.x+(dx*x-dy*y)*size/self.width,y=p.y+(dy*x+dx*y)*size/self.height}
    end
    local function polygon(vertices,color)
        local offsets={}
        for i,v in ipairs(vertices) do local q=point(v[1],v[2]);offsets[i]={q.x-p.x,q.y-p.y} end
        self:fragmentPolygon(p,0,offsets,color,1)
    end
    -- Muted, uneven particles rather than outlined, glossy symbols. Each
    -- cluster has a broken silhouette, small grit and low-contrast mottling.
    local tone=d.tone*.055
    local earth={.255+tone,.195+tone*.7,.145+tone*.5}
    local dark={.145+tone*.6,.105+tone*.4,.075+tone*.3}
    local pale={.37+tone,.295+tone*.7,.215+tone*.5}
    if d.kind==1 then
        polygon({{-7,-1},{-6,-3},{-4,-3},{-3,-5},{-1,-4},{1,-5},{3,-3},{5,-3},{6,-1},{7,0},{5,2},{5,3},{2,3},{1,5},{-1,4},{-3,5},{-4,3},{-6,3},{-6,1}},earth)
        polygon({{-5,-1},{-3,-3},{-1,-2},{0,0},{-2,2},{-5,1}},dark)
        polygon({{1,-3},{3,-2},{4,0},{2,1},{0,-1}},pale)
        polygon({{-1,2},{1,1},{3,2},{2,3},{0,4},{-2,3}},dark)
        for _,v in ipairs({{-7,-3,1.1},{-5,4,.8},{-2,-6,.7},{3,4,.9},{7,2,.8},{6,-4,.6}}) do
            self:oval(point(v[1],v[2]),v[3]*size/self.width,v[3]*.7*size/self.height,earth,.85)
        end
    elseif d.kind==2 then
        -- Irregular tapered wood splinter with dark grain and a rough end.
        polygon({{-10,-.6},{-7,-2.2},{-4,-1.8},{1,-2.2},{5,-1.4},{10,.5},{5,.9},{2,2},{-3,1.7},{-7,2},{-8,.8}},
            {.31+tone,.225+tone*.7,.15+tone*.5})
        self:stroke(point(-8,-.3),point(7,.2),{.17,.115,.075},1,.8)
        self:stroke(point(-5,-1.1),point(3,-.8),{.43+tone,.325+tone*.6,.22},1,.7)
        self:stroke(point(-7,1.2),point(-10,2.1),dark,1,.8)
        self:oval(point(6,1.7),.8*size/self.width,.55*size/self.height,earth,.75)
    else
        -- Small tangled fibers embedded in gritty, dark residue.
        polygon({{-5,-1},{-4,-3},{-2,-2},{0,-4},{2,-2},{4,-2},{5,0},{4,2},{2,2},{0,4},{-2,2},{-4,3},{-5,1}},dark)
        for strand=-1,1 do
            local previous=point(-6,strand*.85)
            for step=1,7 do
                local q=point(-6+step*1.7,strand*.85+math.sin(step*.9+strand*1.7)*.9)
                self:stroke(previous,q,strand==0 and pale or earth,1,.8);previous=q
            end
        end
        for _,v in ipairs({{-6,-3},{-4,3},{0,-4},{3,3},{6,1}}) do
            self:oval(point(v[1],v[2]),.8*size/self.width,.6*size/self.height,earth,.8)
        end
    end
    -- Tiny washed-off flecks fan outward as the main piece breaks apart.
    local breakup=1-remaining
    if breakup>.08 then
        for i=1,4 do
            local q={x=p.x+d.dx*breakup*(.012+i*.004),
                y=p.y+d.dy*breakup*(.012+i*.004)+math.sin(i*2.4)*.006*breakup}
            self:oval(q,(1.4+i*.12)/(self.width*scale),(1.2+i*.12)/(self.height*scale),
                {.26+d.tone*.055,.19+d.tone*.04,.14},remaining*.7)
        end
    end
end
function Field:extraction(l)
    -- An illustrative cross-section, not a diagnostic image.
    -- The artwork is scaled vertically to align its surface and muscle with
    -- the interactive entry point and fragment depth. The field stencil crops
    -- the zoomed image at the panel edges.
    local x,y=self:project(0,0)
    local scale=self.view and self.view.scale or 1
    self:drawTextureScaled(getTexture("media/textures/ProcedureExtraction/TissueSoft.png"),
        x,y,self.width*scale,self.height*scale*.75,1,1,1,1)
    local opening=l.held and (.8+.2*math.min(1,(l.routeProgress or 0)*3)) or .8
    self:oval(l.points[1],.024*opening,.013*opening,{.38,.12,.11})
    self:oval(l.points[1],.018*opening,.009*opening,{.18,.035,.035})
    self:oval(l.points[1],.011*opening,.0055*opening,{.055,.012,.015})
    for i=1,24 do
        local a,b=l:extractionPoint(1,(i-1)/24),l:extractionPoint(1,i/24)
        -- Uneven tissue is visual only; scoring follows the smooth centreline.
        local da=.002*math.sin((i-1)*2.4)
        local db=.002*math.sin(i*2.4)
        self:stroke({x=a.x+da,y=a.y},{x=b.x+db,y=b.y},{.18,.045,.055},32+(i%3),.9)
        self:stroke(a,b,{.29,.075,.08},22,.9)
    end
    local p=l.fragment;local heading=l.fragmentAngle
    local dx,dy=math.cos(heading),math.sin(heading);local nx,ny=-dy,dx
    -- Warn around the fragment's own silhouette, preserving its material detail
    -- and the metal instrument. Regripping has no active withdrawal resistance.
    local resistance=(l.phase=="withdraw" and l.held) and l.resistance or 0
    local warning=resistance>.75 and {1,.32,.28} or resistance>.45 and C.gold or nil
    local alpha=resistance>.75 and (.45+.45*(1+math.sin(l.time*5))/2) or .8
    local function outline(a,b,width)
        if warning then
            self:stroke(a,b,warning,width+5,alpha*.16)
            self:stroke(a,b,warning,width,alpha)
        end
    end
    if l.work.material=="glass" then
        local vertices={{-.034,-.012},{-.012,-.019},{.036,-.006},{.022,.002},{.027,.011},{-.018,.018},{-.026,.005}}
        self:fragmentPolygon(p,heading,vertices,{.16,.29,.29},.8)
        self:fragmentPolygon(p,heading,{{-.029,-.01},{-.012,-.016},{.03,-.006},{-.009,.005}}, {.62,.78,.75},.84)
        self:fragmentPolygon(p,heading,{{-.009,.005},{.03,-.006},{.021,.002},{.024,.009},{-.017,.015}}, {.31,.53,.51},.9)
        for i,v in ipairs(vertices) do
            local b=vertices[i%#vertices+1]
            local a1={x=p.x+dx*v[1]+nx*v[2],y=p.y+dy*v[1]+ny*v[2]}
            local b1={x=p.x+dx*b[1]+nx*b[2],y=p.y+dy*b[1]+ny*b[2]}
            outline(a1,b1,3)
            self:stroke(a1,b1,i<4 and {.88,.95,.91} or {.36,.62,.59},1,.95)
        end
        self:stroke({x=p.x-dx*.019-nx*.008,y=p.y-dy*.019-ny*.008},
            {x=p.x+dx*.017-nx*.009,y=p.y+dy*.017-ny*.009},{.96,.98,.94},1,.8)
        self:stroke({x=p.x-dx*.021+nx*.01,y=p.y-dy*.021+ny*.01},
            {x=p.x-dx*.007+nx*.012,y=p.y-dy*.007+ny*.012},{.36,.10,.12},2,.65)
    else
        local a,b={x=p.x-dx*.025,y=p.y-dy*.025},{x=p.x+dx*.02,y=p.y+dy*.02}
        outline(a,b,14)
        -- A deformed projectile: a rounded copper jacket with an irregular
        -- exposed lead tip, distinct from an unfired brass cartridge.
        self:fragmentPolygon(p,heading,{{-.034,-.008},{-.032,-.012},{-.025,-.015},{-.006,-.014},{.005,-.017},{.016,-.020},{.024,-.016},{.030,-.010},{.031,-.002},{.028,.004},{.030,.011},{.022,.017},{.011,.019},{.002,.014},{-.023,.013},{-.032,.010}}, {.13,.105,.09})
        self:fragmentPolygon(p,heading,{{-.031,-.008},{-.026,-.011},{-.009,-.011},{.004,-.014},{.012,-.016},{.017,-.011},{.014,-.004},{.017,.005},{.010,.012},{-.024,.010},{-.031,.007}}, {.49,.255,.14})
        self:fragmentPolygon(p,heading,{{-.029,-.008},{-.018,-.009},{.002,-.011},{.008,-.009},{.004,-.005},{-.025,-.004}}, {.70,.42,.24},.85)
        self:fragmentPolygon(p,heading,{{-.029,.004},{-.002,.006},{.009,.004},{.008,.010},{-.024,.009}}, {.30,.15,.10},.7)
        self:fragmentPolygon(p,heading,{{.008,-.009},{.015,-.017},{.023,-.014},{.027,-.007},{.024,-.002},{.027,.007},{.020,.014},{.012,.015},{.008,.009},{.012,.002}}, {.38,.38,.34})
        self:fragmentPolygon(p,heading,{{.014,-.010},{.018,-.015},{.023,-.012},{.025,-.007},{.020,-.005},{.017,-.002}}, {.64,.62,.55})
        self:fragmentPolygon(p,heading,{{.014,.005},{.020,.003},{.024,.007},{.019,.012},{.013,.012}}, {.48,.46,.40})
        self:stroke({x=p.x-dx*.028-nx*.005,y=p.y-dy*.028-ny*.005},
            {x=p.x+dx*.004-nx*.007,y=p.y+dy*.004-ny*.007},{.82,.55,.32},2,.9)
        for _,t in ipairs({-.027,-.021}) do
            self:stroke({x=p.x+dx*t-nx*.009,y=p.y+dy*t-ny*.009},
                {x=p.x+dx*t+nx*.009,y=p.y+dy*t+ny*.009},{.27,.17,.12},1,.8)
        end
        self:stroke({x=p.x+dx*.013,y=p.y+dy*.013},
            {x=p.x+dx*.023+nx*.006,y=p.y+dy*.023+ny*.006},{.20,.22,.22},1)
    end

end
function Field:debridementPiece(index,variant,position,scale,alpha)
    local work=self.owner.work
    local bounds=P.debridementBounds(index,work)
    local center=position or {x=bounds.x+bounds.w/2,y=bounds.y+bounds.h/2}
    local size=scale or 1
    local action=self.owner.actionOwner
    local wound=action.subject or M.find(M.state(action.patient or action.character),action.id)
    if work.tissueCut and not position then
        local piece=self.owner.logic.burn.pieces[index]
        local texture=getTexture("media/textures/ProcedureTissue/margin_texture.png")
        local tint=tissueTint(action)
        for _,strip in ipairs(piece.strips) do
            local row=strip.row/128
            local u1=M.clamp((strip.left-bounds.x)/bounds.w,0,1)
            local u2=M.clamp((strip.right-bounds.x)/bounds.w,0,1)
            local v=M.clamp((row-bounds.y)/bounds.h,0,1)
            if u2>u1 and v<1 then
                local x,y,w,h=self:sceneRect(strip.left,row,strip.right-strip.left,1/128)
                self:drawSubTexture(texture,u1*1254,v*1254,(u2-u1)*1254,math.min(1/128/bounds.h,1-v)*1254,
                    x,y,w,h+1,alpha or 1,tint[1],tint[2],tint[3])
            end
        end
        return
    end
    -- Match the health panel's infection/inflammation thresholds. Use one tint
    -- for the whole wound, including lifted strips and pieces already in the tray.
    local tint={.78,.62,.46}
    if wound.infection>.25 or (wound.abscess or 0)>.1 then tint={.78,.68,.52}
    elseif wound.infection>.05 then tint={.78,.55,.48} end
    local x,y,w,h
    if position and size==.4 then
        -- Pieces already placed in the legacy tray use panel coordinates.
        x,y=(center.x-bounds.w*size/2)*self.width,(center.y-bounds.h*size/2)*self.height
        w,h=bounds.w*size*self.width,bounds.h*size*self.height
    else
        x,y,w,h=self:sceneRect(center.x-bounds.w*size/2,center.y-bounds.h*size/2,bounds.w*size,bounds.h*size)
    end
    self:drawTextureScaled(getTexture("media/textures/ProcedureTissue/"..work.profile.."_"..variant.."_"..index..".png"),
        x,y,w,h,alpha or 1,tint[1],tint[2],tint[3])
end
function Field:lab(l)
    local k=l.work.kind;local pts=l.points
    if k=="test" then
        for i,x in ipairs({.25,.5,.75}) do
            local reference=P.assayColor(l:assayReference(i))
            self:drawRect((x-.044)*self.width,.159*self.height,.088*self.width,.060*self.height,1,reference[1],reference[2],reference[3])
            local value=i<l.unit and l:assayReference(i) or i==l.unit and l.tension or .1
            local sample=P.assayColor(value)
            self:drawRect((x-.027)*self.width,.46*self.height,.054*self.width,.18*self.height,.88,sample[1],sample[2],sample[3])
            self:oval({x=x,y=.46},.027,.008,sample,.88)
            self:oval({x=x,y=.64},.027,.018,sample,.88)
            if i==l.unit then self:mark({x=x,y=.19},nil,false,"target")
            elseif i<l.unit then self:mark({x=x,y=.19},nil,true) end
        end
        -- Liquid belongs inside the glass, beneath the reflective tube rims.
        self:drawTextureScaled(getTexture("media/textures/ProcedureLab/assay_glass.png"),0,0,self.width,self.height,1,1,1,1)
        local y=.86*self.height
        self:drawRect(.26*self.width-5,y-12,.48*self.width+10,24,1,.17,.23,.23)
        for i=0,95 do
            local color=P.assayColor(i/95)
            self:drawRect((.26+.48*i/96)*self.width,y-7,.48*self.width/96+1,14,1,color[1],color[2],color[3])
        end
        local left=(.26+.48*l.tensionBand[1])*self.width
        local right=(.26+.48*l.tensionBand[2])*self.width
        self:drawRect(left,y-20,right-left,2,1,.78,.87,.77)
        self:drawRect(left,y-20,2,7,1,.78,.87,.77)
        self:drawRect(right-2,y-20,2,7,1,.78,.87,.77)
        local x=(.26+.48*l.tension)*self.width
        self:drawRect(x-5,y-11,10,22,1,.86,.88,.79)
        self:drawRect(x-1,y-8,2,16,1,.27,.36,.34)
        return
    end
    local center=l.work.colonyLayout.center
    for _,source in ipairs(l.objects) do
        self:drawTextureScaled(getTexture("media/textures/ProcedureLab/contaminant.png"),
            (source.x-source.rx)*self.width,(source.y-source.ry)*self.height,
            source.rx*2*self.width,source.ry*2*self.height,1,1,1,1)
    end
    local extracted=l.unit>=3 or (l.unit==2 and l.held and ((l.tip.x-center.x)^2+((l.tip.y-center.y)/1.7)^2)>.015^2)
    if extracted then
        self:oval(center,.037,.066,{.32,.35,.20})
        self:arc(center,.037,.066,0,math.pi*2,{.68,.66,.41},2)
    else
        self:drawTextureScaled(getTexture("media/textures/ProcedureLab/colony.png"),
            (center.x-.022)*self.width,(center.y-.038)*self.height,.044*self.width,.076*self.height,1,1,1,1)
    end
    local cut=l.unit==1 and l.cutSweep/(math.pi*2) or 1
    local direction=l.cutDirection or 1
    for i=1,math.floor(cut*64) do self:stroke(P.colonyCut(l.work,direction*(i-1)/64),P.colonyCut(l.work,direction*i/64),{.40,.34,.22},2) end
    if l.unit==1 then
        for i=0,31 do
            if i/32>cut then self:stroke(P.colonyCut(l.work,direction*i/32),P.colonyCut(l.work,direction*(i+.35)/32),C.guide,1,.45) end
        end
        local p=l.held and l.tip or l.cutTip or pts[1]
        self:metal({x=p.x+.075,y=p.y-.13},{x=p.x+.015,y=p.y-.025},7)
        self:stroke({x=p.x+.018,y=p.y-.03},p,{.87,.90,.85},4)
        self:mark(p,nil,false,"grip")
    else
        local p=l.held and l.tip or pts[1]
        -- A single colony stays on its cut agar plug. The donor hole and the
        -- transferred plug are complementary; no new colonies appear mid-task.
        if extracted or l.unit==3 then
            self:oval({x=p.x+.003,y=p.y+.015},.040,.064,{.05,.07,.05},.25)
            self:drawTextureScaled(getTexture("media/textures/ProcedureLab/plug.png"),
                (p.x-.037)*self.width,(p.y-.066)*self.height,.074*self.width,.132*self.height,1,1,1,1)
        end
        self:clamp({x=p.x+.005,y=p.y-.008},true,1)
        local target=pts[2]
        for i=0,14 do
            local t=i/15
            self:stroke({x=pts[1].x+(target.x-pts[1].x)*t,y=pts[1].y+(target.y-pts[1].y)*t},
                {x=pts[1].x+(target.x-pts[1].x)*(t+.025),y=pts[1].y+(target.y-pts[1].y)*(t+.025)},C.guide,1,.35)
        end
        self:mark(p,nil,false,"grip")
        self:mark(target,nil,false,"finish",pts[1])
    end
end
function Field:abscessContext(opened,variant)
    local action=self.owner.actionOwner
    local wound=M.find(M.state(action.patient or action.character),action.id)
    local closure=self:priorClosure()
    local work=self.owner.work
    local healing=M.clamp(wound.progress,0,1)
    local function map(p) return {x=.505+(p.x-.5)*.55,y=.485+(p.y-.5)*.72} end
    if not closure then
        -- An open bite/laceration supplies its real outline around the pocket.
        -- Healing reduces the exposed tissue while retaining its wound line.
        local texture=getTexture("media/textures/ProcedureAbscess/context_"..work.profile.."_"..variant..".png")
        if self.body then
            -- The old abscess context intentionally has a transparent center
            -- for a skin-colored swelling. Open wounds instead need their
            -- uninterrupted wound bed over that area.
            texture=getTexture("media/textures/ProcedureWounds/"..work.profile.."_"..variant..".png")
            for i,edge in ipairs(P.shape(work).edges) do
                if edge[2]>edge[1] then
                    local left=math.max(0,edge[1]-.004);local right=math.min(1,edge[2]+.004)
                    local row=(i-1)/128
                    local x,y,w,h=self:sceneRect(.23+.55*left,.125+.72*row,.55*(right-left),.72/128)
                    self:drawSubTexture(texture,left*768,row*512,(right-left)*768,4,
                        x,y,w,h+1,1-healing*.85,1,1,1)
                end
            end
        else
            self:drawTextureScaled(texture,.23*self.width,.125*self.height,.55*self.width,.72*self.height,1-healing*.85,1,1,1)
        end
    end
    if closure or healing>.35 then
        local last
        for i=0,40 do
            local p=map(P.woundAt(work,i/40))
            if last then
                local fade=closure and .78 or .4
                self:stroke(last,p,{.52,.22,.20},closure and 3 or 2,fade)
                self:stroke({x=last.x+.002,y=last.y},{x=p.x+.002,y=p.y},{.77,.43,.36},1,fade*.65)
            end
            last=p
        end
    end
    if closure then
        for i=1,#closure.units do
            local a,b=P.suturePair(closure,i,0,nil,true)
            a,b=map(a),map(b)
            local y=(a.y+b.y)/2;local x=(a.x+b.x)/2
            local crossing=math.abs(y-.49)<.045 and x>.43 and x<.58
            -- Opening the infected section cuts its crossing thread; distant
            -- stitches remain. This is presentation of the existing procedure,
            -- not a new closure state or additional supply/checkpoint charge.
            local reached=opened>0 and x<.443+.13*opened+.015
            if not (crossing and reached) then self:stitch(a,b,1.2,1) end
        end
    end
end
function Field:abscess(l,variant)
    local path=P.abscessPath(l.unit)
    local progress=0
    if l.unit==2 and l.phase=="drain" then progress=l.drainProgress or 0
    elseif l.held then
        local a,b=path[1],path[2];local dx,dy=b.x-a.x,b.y-a.y
        progress=M.clamp(((l.tip.x-a.x)*dx+(l.tip.y-a.y)*dy)/(dx*dx+dy*dy),0,1)
    end
    local opened=l.unit>1 and 1 or progress
    local drained=l.unit>2 and 1 or l.unit==2 and progress or 0
    local prefix="media/textures/ProcedureAbscess/"..variant.."_"
    local hasBody=self:bodyBackground()
    if hasBody then
        -- A translucent inflammation wash follows the patient's existing
        -- skin texture instead of painting a mismatched skin-colored oval.
        local tone=self.body.tone
        local x,y,w,h=self:sceneRect(.32,.23,.37,.52)
        self:drawTextureScaled(getTexture("media/textures/ProcedureAbscess/inflammation.png"),
            x,y,w,h,
            .36*(1-drained*.55),tone[1],tone[2],tone[3])
    else
        self:drawTextureScaled(getTexture(prefix.."swollen.png"),0,0,self.width,self.height,1,1,1,1)
        if drained>0 then self:drawTextureScaled(getTexture(prefix.."drained.png"),0,0,self.width,self.height,drained,1,1,1) end
    end
    self:abscessContext(opened,variant)
    if opened>0 then
        -- Reveal only the incision actually traversed by the scalpel. The
        -- cavity remains open after evacuation; no closure art is introduced.
        local x,y,w,h=self:sceneRect(0,0,.443+.13*opened,1)
        self:drawSubTexture(getTexture(prefix.."incision.png"),0,0,(.443+.13*opened)*768,512,
            x,y,w,h,1,1,1,1)
        local px,py,pw,ph=self:sceneRect(.39,.67,.24,.13)
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/DressingPad.png"),
            px,py,pw,ph,1,1,1,1)
    end
    if l.unit>=2 then
        local fluid=math.sin(math.pi*M.clamp(drained,.02,.98))
        if l.unit==2 and progress>0 then
            local last={x=.505,y=.50}
            for i=1,18 do
                local t=i/18;local q={x=.505+.009*math.sin(t*6),y=.50+.21*t}
                self:stroke(last,q,{.60,.48,.33},3+4*fluid,.68)
                self:stroke(last,q,{.77,.68,.48},1+2*fluid,.9)
                last=q
            end
        end
        -- Damp exudate sinks into the catch gauze; it is not an opaque yellow
        -- circle replacing the wound anatomy.
        self:oval({x=.51,y=.715},.018+.025*drained,.010+.014*drained,{.55,.44,.31},.18+.25*drained)
        self:oval({x=.51,y=.712},.012+.018*drained,.008+.010*drained,{.72,.62,.43},.30)
    end
    if l.unit==1 then
        local p=l.held and l.tip or path[1]
        self:atNativeToolScale(p,function()
            local handle={x=p.x+.0975,y=p.y-.1495}
            self:metal(handle,{x=p.x+.0234,y=p.y-.039},9.1)
            self:stroke({x=p.x+.0234,y=p.y-.039},p,{.89,.91,.86},5.2)
            self:stroke({x=p.x+.0156,y=p.y-.0325},p,{.51,.62,.64},1.3)
        end)
    elseif l.unit==2 then
        local p=l.held and l.tip or l.phase=="drain" and path[2] or path[1]
        self:atNativeToolScale(p,function() self:clamp(p,false,1,1.2+3.5*progress,.62*progress) end)
    else
        local p=l.held and l.tip or path[1]
        -- The final step seats a narrow gauze wick; it is not a pad pushed
        -- into the cavity. Draw the woven free tail above the skin.
        self:atNativeToolScale(p,function()
            local last=p
            for i=1,20 do
                local t=i/20;local q={x=p.x+.11*t,y=p.y-.09*t+.018*math.sin(t*math.pi)}
                self:stroke(last,q,{.38,.36,.29},9,.7)
                self:stroke(last,q,{.83,.82,.71},6)
                self:stroke({x=last.x,y=last.y-.002},{x=q.x,y=q.y-.002},{.95,.94,.84},1)
                if i%2==0 then self:stroke({x=q.x-.004,y=q.y-.006},{x=q.x+.004,y=q.y+.006},{.61,.62,.52},1,.8) end
                last=q
            end
        end)
    end
    self:mark(l.held and l.tip or path[1],nil,false,"grip")
    self:mark(path[2],nil,false,"finish",path[1])
end
function Field:priorClosure()
    local action=self.owner.actionOwner
    local wound=M.find(M.state(action.patient or action.character),action.id)
    if not wound or wound.reopened or wound.cavityOpen then return nil end
    local saved=wound.procedures and wound.procedures.close
    local count=saved and #saved.units or 0
    local total=saved and saved.total or P.count(wound,"suture")
    if wound.stages.close then count=total end
    if count==0 then return nil end
    -- Quick closure records the completed wound stage without requiring a
    -- Careful work record. Derive a read-only view; drawing never creates work.
    local view={profile=self.owner.work.profile,seed=self.owner.work.seed,total=total,units={}}
    for i=1,count do view.units[i]=true end
    return view
end
function Field:woundSkin(variant,horizontal,active,closure)
    local work=self.owner.work;local shape=P.shape(work)
    if self.body and horizontal then
        -- Extend a narrow sample of the patient's own skin over the wound as
        -- each stitch tightens; keep the rest of the body view stationary.
        local tex=getTexture("media/textures/ProcedureBody/"..self.body.region.."_skin.png")
        if not tex then return end
        local c=self.body.tone
        for i,edge in ipairs(shape.edges) do
            if edge[2]>edge[1] then
                local t=(i-.5)/128;local center=(edge[1]+edge[2])/2
                local amount=P.sutureOpening(work,t,active,self.owner.sutureClosure)
                local left=center-(center-edge[1])*amount
                local right=center+(edge[2]-center)*amount
                local margin=.014;local x=(i-1)/128
                local top=math.max(0,edge[1]-margin)
                local bottom=math.min(1,edge[2]+margin)
                local px,py,pw,ph=self:sceneRect(x,top,1/128,left-top)
                self:drawSubTexture(tex,(i-1)*1774/128,top*887,1774/128,(edge[1]-top)*887,
                    px,py,pw+1,ph,1,c[1],c[2],c[3])
                px,py,pw,ph=self:sceneRect(x,right,1/128,bottom-right)
                self:drawSubTexture(tex,(i-1)*1774/128,edge[2]*887,1774/128,(bottom-edge[2])*887,
                    px,py,pw+1,ph,1,c[1],c[2],c[3])
            end
        end
        return
    end
    local suffix=horizontal and "_horizontal" or ""
    local texture=getTexture("media/textures/ProcedureWounds/"..work.profile.."_"..variant..suffix.."_skin.png")
    -- Move opaque lips over the fixed shared tissue bed. Source centerlines
    -- come from the same profile, so curved margins cannot expose wrong skin.
    for i,edge in ipairs(shape.edges) do
        local sourceY=(i-1)*4;local y=(sourceY+2)/512
        local center=(edge[1]+edge[2])/2
        local amount=1
        if horizontal then amount=P.sutureOpening(work,y,active,self.owner.sutureClosure)
        elseif closure then amount=P.sutureOpening(closure,y,0)
        else
            local opening=0;local span=shape.bottom-shape.top
            for region,strength in ipairs(self.owner.explorationOpening) do
                local distance=(y-P.region(work,region).y)/(span*.265)
                opening=math.max(opening,strength*math.exp(-distance^4))
            end
            amount=.14+.86*opening
        end
        local left=center-(center-edge[1])*amount
        local right=center+(edge[2]-center)*amount
        if horizontal then
            local width=4/512*self.width+1
            local topHeight=center*left/edge[1]*self.height
            local bottomHeight=(1-center)*(1-right)/(1-edge[2])*self.height
            self:drawSubTexture(texture,sourceY/512*768,0,6,center*512,y*self.width-2/512*self.width,0,width,topHeight,1,1,1,1)
            self:drawSubTexture(texture,sourceY/512*768,center*512,6,(1-center)*512,y*self.width-2/512*self.width,self.height-bottomHeight,width,bottomHeight,1,1,1,1)
        else
            local leftWidth=center*left/edge[1]*self.width
            local rightWidth=(1-center)*(1-right)/(1-edge[2])*self.width
            local top=sourceY/512*self.height;local height=4/512*self.height+1
            self:drawSubTexture(texture,0,sourceY,center*768,4,0,top,leftWidth,height,1,1,1,1)
            self:drawSubTexture(texture,center*768,sourceY,(1-center)*768,4,self.width-rightWidth,top,rightWidth,height,1,1,1,1)
        end
    end
end
function Field:challengeOverlay(l)
    local k=l.work.kind
    if k=="extract" and l.phase~="retract" then return end
    if k=="suture" then
        if l.phase=="tension" or self.owner:hasFinishAnimation() or not l.points or not l.points[1] or not l.points[2] then return end
        local start,finish=l:route(0),l:route(1)
        local scale=self.view and self.view.scale or 1
        local dark={.035,.035,.03};local pale={.92,.91,.78}
        if not l.held then
            -- Short dashed guide identifies the current pass without covering the wound.
            for i=0,11 do
                local a,b=l:route(i/12),l:route((i+.45)/12)
                self:stroke(a,b,dark,3/scale,.75);self:stroke(a,b,pale,1/scale,.8)
            end
            local dx,dy=5/self.width/scale,5/self.height/scale
            for _,sign in ipairs({-1,1}) do
                local a,b={x=start.x-dx,y=start.y-sign*dy},{x=start.x+dx,y=start.y+sign*dy}
                self:stroke(a,b,dark,4/scale,1);self:stroke(a,b,pale,2/scale,1)
            end
        end
        local color=pale
        if (l.faultLock or 0)>0 then color=C.blood
        elseif l.held and l.traceTip then
            local dx=(l.traceTip.x-finish.x)*self.width;local dy=(l.traceTip.y-finish.y)*self.height
            if dx*dx+dy*dy<=(l.hitRadius*self.width)^2 then color=C.good end
        end
        local radius=8/self.width/scale
        local previous
        for i=0,24 do
            local t=i*math.pi*2/24
            local q={x=finish.x+radius*math.cos(t),y=finish.y+radius*self.width/self.height*math.sin(t)}
            if previous then self:stroke(previous,q,dark,4/scale,1);self:stroke(previous,q,color,2/scale,1) end
            previous=q
        end
        return
    end
    if k=="debride" and l.work.tissueCut then return end
    if k=="control" then
        if self.owner:hasFinishAnimation() then return end
        if l.phase=="place" then
            self:greenX(l:controlHandle(l:targetAngle()))
            self:ring(l.tip,.009,self:controlColor(l))
        elseif l.phase=="ligate" then
            for i=1,48 do
                local a,b=l:route((i-1)/48),l:route(i/48)
                self:stroke(a,b,{.025,.035,.03},2.5,.9)
                self:stroke(a,b,C.target,1.5,i/48<=l.traceProgress and .4 or 1)
            end
            local mid,before=l:route(.6),l:route(.5)
            local dx,dy=(mid.x-before.x)*self.width,(mid.y-before.y)*self.height
            local length=math.max(.001,math.sqrt(dx*dx+dy*dy));dx,dy=dx/length,dy/length
            local scale=self.view and self.view.scale or 1
            for _,side in ipairs({-1,1}) do
                local tail={x=mid.x+(-dx*6-dy*side*4)/self.width/scale,y=mid.y+(-dy*6+dx*side*4)/self.height/scale}
                self:stroke(tail,mid,{.025,.035,.03},5/scale,1);self:stroke(tail,mid,C.target,2.5/scale,1)
            end
            self:finishBox(l:route(1))
            if l.held then
                self:ring(l.tip,.009,self:controlColor(l))
                self:oval(l.tip,1.5/self.width/scale,1.5/self.height/scale,C.tool,1)
            else
                self:greenX(l:route(0))
                self:ring(l.tip,.009,l.faultLock>0 and C.blood or self:controlColor(l))
                self:oval(l.tip,1.5/self.width/scale,1.5/self.height/scale,C.tool,1)
            end
        end
        return
    end
    local trace=(k=="suture" or k=="repair" and l.phase=="secure"
        or k=="debride" and l.phase~="lift"
        or k=="drain" and l.phase~="drain" or k=="isolate" and l.unit>1)
    if trace and l.phase~="tension" then
        for i=1,32 do
            local a,b=l:route((i-1)/32),l:route(i/32)
            self:stroke(a,b,i/32<l.traceProgress and C.good or C.guide,1,k=="repair" and .25 or .65)
        end
        if k~="repair" then
            self:ring(l.traceTip or l:route(0),l.hitRadius,C.guide)
            self:ring(l:route(1),l.hitRadius,C.guide)
        end
    end
    if k=="isolate" and l.unit==3 then
        local heading=l:colonyEntryAngle()
        self:arc(l.points[2],.065,.065,heading+.48,heading+math.pi*2-.48,C.tool,3)
    end
    local rotate=k=="reduce"
    if rotate then
        local center=k=="reduce" and l.reductionPoint or l.tip
        if k=="fracture" and not l.held then center=l.points[1] end
        local wanted=l:targetAngle();local radius=.065
        self:arc(center,radius,radius,wanted-.13,wanted+.13,C.good,3)
        local finish={x=center.x+radius*math.cos(l.toolAngle),y=center.y+radius*math.sin(l.toolAngle)}
        self:stroke(center,finish,C.gold,2,.9)
        self:mark(finish,nil,false,"finish",center)
    end
    local pressure=k=="reduce" or k=="drain" and l.phase=="drain" or k=="explore" or l.phase=="retract"
    if pressure then
        local retract=k=="explore" or l.phase=="retract"
        local value=retract and l.opening or l.force
        local low=retract and .50 or k=="reduce" and .32 or .30
        local high=retract and .85 or k=="reduce" and .78 or .70
        local x,y,w,h=.93*self.width,.22*self.height,9,.34*self.height
        self:drawRect(x,y,w,h,.8,.16,.2,.21)
        self:drawRect(x,y+h*(1-high),w,h*(high-low),.85,.32,.72,.45)
        self:drawRect(x-3,y+h*(1-M.clamp(value,0,1))-2,w+6,4,1,.91,.93,.86)
    end
    if l.phase=="tension" and l.held and not P.timingKinds[k] then
        local view=self.view;self.view=nil
        local target=k=="test" and .5 or .25
        self:arc({x=.18+.64*l.tension,y=.86},.025,.047,-math.pi*.5,-math.pi*.5+math.pi*2*M.clamp(l.stable/target,0,1),C.good,2)
        self.view=view
    end
    if k=="explore" and l.phase=="inspect" and l.exploreTiming then self:explorationTiming(l) end
    if k~="explore" and (l.resistance or 0)>.5 then
        local center=k=="reduce" and l.reductionPoint or l.tip
        self:ring(center,.045,l.resistance>.8 and C.blood or C.gold)
    end
end
function Field:burnScene(l)
    local region=burnRegionForPart[l.work.burnPart] or "arm"
    local prefix="media/textures/ProcedureBurn/"..region
    local clean=getTexture(prefix.."_clean.png")
    local raw=getTexture(prefix.."_raw.png")
    local hasBody=self:bodyBackground()
    local tone=hasBody and self.body.tone or {1,1,1}
    if hasBody then
        -- The treated surface follows the actual removable polygons. This
        -- avoids an unrelated oval of old skin over the new body artwork.
        for _,piece in ipairs(l.burn.pieces) do
            for _,strip in ipairs(piece.strips) do
                self:drawSubTexture(clean,strip.left*1774,strip.row*887/128,(strip.right-strip.left)*1774,887/128,
                    strip.left*self.width,strip.row*self.height/128,(strip.right-strip.left)*self.width,self.height/128+1,
                    1,tone[1],tone[2],tone[3])
            end
        end
    else self:drawTextureScaled(clean,0,0,self.width,self.height,1,1,1,1) end
    -- Render each removable polygon from the matching illustration. Horizontal
    -- slices share the same source coordinates, so texture and hit testing stay
    -- aligned without relying on raw screen coordinates or a giant sprite atlas.
    local bands=128
    for _,piece in ipairs(l.burn.pieces) do
        local alpha=piece.removed and math.max(0,1-(l.time-(piece.removedAt or l.time))/.55) or 1
        local lift=piece.removed and (1-alpha)*.025 or 0
        if alpha>0 then
            for _,strip in ipairs(piece.strips) do
                local x1,x2,row=strip.left,strip.right,strip.row
                self:drawSubTexture(raw,x1*1774,row*887/bands,(x2-x1)*1774,887/bands,
                    x1*self.width,(row/bands-lift)*self.height,(x2-x1)*self.width,self.height/bands+1,
                    alpha,tone[1],tone[2],tone[3])
            end
        end
        if not piece.removed then
            for i,station in ipairs(piece.stations) do
                if i%2==1 then
                    local cut=piece.cut[i]
                    local a=cut and .9 or (l.traits.skill>=4 and .8 or .42)
                    local c=cut and C.good or C.guide
                    self:drawRect(station.x*self.width-1,station.y*self.height-1,2,2,a,c[1],c[2],c[3])
                end
            end
        end
    end
    if not l.done and not l.burn.finished then self:instrument(l,"debride") end
    if l.faultLock>0 then
        self:drawRect(0,0,self.width,3,l.faultLock/.65*.65,.9,.32,.23)
        self:drawRect(0,self.height-3,self.width,3,l.faultLock/.65*.65,.9,.32,.23)
    end
end
function Field:cleanBurnBackground(l)
        local region=burnRegionForPart[l.work.cleanBurnPart] or "arm"
        local raw=getTexture("media/textures/ProcedureBurn/"..region.."_raw.png")
        local hasBody=self:bodyBackground()
        local fullArt=hasBody and (region~="head" and region~="torso" and region~="abdomen"
            or self.body.region==region.."_male")
        if fullArt then
            -- These burn illustrations use the same body framing as the
            -- corresponding base. Drawing them whole avoids a visible oval
            -- seam where a cropped patch would cover the surrounding skin.
            local tone=self.body.tone
            self:drawTextureScaled(raw,0,0,self.width,self.height,1,tone[1],tone[2],tone[3])
        elseif hasBody then
            local tone=self.body.tone
            local spans,firstRow,lastRow={},128,0
            for _,piece in ipairs(l.cleanBurn.pieces) do
                for _,strip in ipairs(piece.strips) do
                    local span=spans[strip.row] or {left=1,right=0};spans[strip.row]=span
                    span.left=math.min(span.left,strip.left);span.right=math.max(span.right,strip.right)
                    firstRow=math.min(firstRow,strip.row);lastRow=math.max(lastRow,strip.row)
                end
            end
            for _,piece in ipairs(l.cleanBurn.pieces) do
                for _,strip in ipairs(piece.strips) do
                    -- Blend into gender-specific artwork without leaving an
                    -- obvious oval edge around the older burn illustration.
                    local span=spans[strip.row];local width=(strip.right-strip.left)/4
                    for n=0,3 do
                        local left=strip.left+n*width;local center=left+width/2
                        local fade=M.clamp(math.min((center-span.left)/.035,(span.right-center)/.035,
                            (strip.row-firstRow)/6,(lastRow-strip.row)/6),0,1)
                        if fade>0 then
                            self:drawSubTexture(raw,left*1774,strip.row*887/128,width*1774,887/128,
                                left*self.width,strip.row*self.height/128,width*self.width+1,self.height/128+1,
                                fade,tone[1],tone[2],tone[3])
                        end
                    end
                end
            end
        else self:drawTextureScaled(raw,0,0,self.width,self.height,1,1,1,1) end

end
function Field:prerender()
    ISPanel.prerender(self)
    local l=self.owner.logic; local pts=l.points; local k=l.work.kind
    l.aspect=self.width/self.height
    self.view=self:controlView();self.body=nil
    -- Static original illustrations are cached textures, not thousands of
    -- per-frame skin pixels. Targets and instruments remain exact logic data.
    self:setStencilRect(0,0,self.width,self.height)
    if l.burn and l.work.burnCut then self:burnScene(l);self.view=nil;self:clearStencilRect();return end
    local variant=1+math.floor(l.work.seed)%3
    local activeClosure=k=="suture" and l.phase=="tension" and M.clamp(l.tension/.6,0,1) or 0
    if k=="clean" and l.cleanBurn then
        self:cleanBurnBackground(l)
    elseif k=="repair" or k=="control" then
        self:surgicalCutaway(l)
    elseif P.bodyKinds[k] and k~="extract" then
        local suffix=k=="suture" and "_horizontal" or ""
        local useBody=(k=="suture" or k=="clean" or k=="debride") and self:bodyBackground()
        if useBody then self:woundSurface(variant,k=="suture")
        else self:anatomyTexture(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant..suffix..".png")) end
        if k=="explore" or l.phase=="retract" then self:woundSkin(variant,false)
        elseif k=="suture" then self:woundSkin(variant,true,activeClosure)

        end
    elseif k=="reduce" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureJoints/"..l.work.joint.."_"..variant.."_fixed_tissue.png"),0,0,self.width,self.height,1,1,1,1)
    elseif k~="fracture" and k~="drain" and k~="extract" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureScenes/"..k.."_"..variant..".png"),0,0,self.width,self.height,1,1,1,1)
    end
    -- Quality feedback may keep the window visible after logic has cleared its
    -- active targets. Only the two explicit anatomy finish animations can draw
    -- those final states; a feedback timer alone must not dereference targets.
    if l.done and not self.owner.sutureFinish and not self.owner.reductionFinish then
        self:drawTextCentre(getText("UI_SM_321"),self.width/2,self.height/2,.5,.9,.65,1,UIFont.Medium)
        self.view=nil;self:clearStencilRect();return
    end
    if l.phase=="retract" then
        local a,b=l.retractPoints[1],l.retractPoints[2]
        local edge=P.shape(l.work).edges[math.floor(a.y*512/4)+1]
        local amount=.14+.86*self.owner.explorationOpening[2]
        local center=(edge[1]+edge[2])/2
        local lip={x=center-(center-edge[1])*amount,y=a.y}
        local handle=l.held and l.tip or a
        self:metal(lip,handle,6);self:ring(handle,7/self.width,C.tool)
        self:explorationArrow({x=a.x+(b.x-a.x)*.675,y=a.y},a)
    elseif k=="isolate" or k=="test" then
        self:lab(l)
    elseif k=="drain" then
        self:abscess(l,variant)
    elseif k=="suture" then
        local finish=self.owner.sutureFinish
        for i=1,#l.work.units do
            local entry,exit=P.suturePair(l.work,i,0,self.owner.sutureClosure)
            if finish and i==finish.unit then
                local pull=ease(finish.elapsed/.36)
                local slack=(3+14*(1-finish.from))*(1-pull)+1.2*pull
                self:stitch(entry,exit,slack,ease((finish.elapsed-.3)/.34))
            else self:stitch(entry,exit,1.2,1) end
        end
        if not finish then
            if l.phase=="tension" then
                local entry,exit=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure)
                self:stitch(entry,exit,3+14*(1-self.owner.sutureClosure[l.unit]),0)
            elseif l.held then self:puncture(pts[1]) end
        end
    elseif k=="extract" then
        self:extraction(l)
    elseif k=="control" then
        if l.work.singleVessel and #l.objects>=2 then
            local first,last=l.objects[1],l.objects[2]
            local center,half=self:surgicalHalf(l,first.y)
            self:buriedVessel(center,half,(first.y+last.y)*.5)
        else for i,p in ipairs(l.objects) do
            -- The exposed ends stop at the wound walls, rather than being
            -- painted across the surrounding tissue.
            local center,half=self:surgicalHalf(l,p.y)
            local left=math.min(p.x-.015,center-half*.92)
            local right=math.max(p.x+.015,center+half*.92)
            self:vessel({x=left,y=p.y-.004},{x=p.x-.009,y=p.y},9,{.42,.105,.14},.006,true)
            self:vessel({x=right,y=p.y+.004},{x=p.x+.009,y=p.y},9,{.42,.105,.14},-.006,true)
        end end
        -- Depth order: wound bed, live vessels, then opaque skin/cut edges.
        -- Instruments and interaction cues stay above the skin, so their visible
        -- positions still match the existing pointer targets.
        local finish=self.owner.sutureFinish
        for i,p in ipairs(l.objects) do
            if finish and i==finish.unit then
                local pull=ease(finish.elapsed/.36)
                self:ligature(p,(3+14*(1-finish.from))*(1-pull)+1.2*pull,ease((finish.elapsed-.3)/.34))
                if finish.elapsed<.64 then self:clamp(p,true,1,self.owner.clampGap) end
            elseif i<l.unit then
                self:ligature(p,1.2,1)
            elseif not finish and i==l.unit and l.phase~="place" then
                if l.phase=="tension" then
                    self:ligature(p,3+14*(1-self.owner.sutureClosure[i]),0)
                end
                self:clamp(p,true,1,self.owner.clampGap,l.toolAngle)
            else
                local pulse=(1+math.sin(l.time*5+i))/2
                self:oval(p,.012+.004*pulse,.016+.005*pulse,{.33,.035,.055},.8)
                self:oval(p,.004+.003*pulse,.007+.003*pulse,C.blood)
                self:stroke(p,{x=p.x+.003,y=p.y+.014+.012*pulse},C.blood,2,.8)
                if not finish and i==l.unit then self:clamp(p,false,1,self.owner.clampGap,l.toolAngle) end
            end
        end
    elseif k=="explore" then
        local edge=P.shape(l.work).edges[math.floor(pts[1].y*512/4)+1]
        local amount=.14+.86*self.owner.explorationOpening[l.unit]
        local center=(edge[1]+edge[2])/2
        local lip={x=center-(center-edge[1])*amount,y=pts[1].y}
        local handle=l.phase=="inspect" and {x=pts[1].x+(pts[2].x-pts[1].x)*(l.opening or .65),y=pts[1].y} or (l.held and l.tip or pts[1])
        self:metal(lip,handle,6)
        self:ring(handle,7/self.width,C.tool)
        if l.phase=="place" then
            local safe={x=pts[1].x+(pts[2].x-pts[1].x)*.675,y=pts[1].y}
            self:explorationArrow(safe,pts[1])
        else
            for i=3,5 do self:explorationDetail(l,i) end
        end
    elseif k=="debride" then
        -- Necrotic tissue overhangs the healthy cut lip. Keep that skin margin
        -- underneath the removable strips so lifting one visibly reveals it.
        if not self.body then self:drawTextureScaled(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant.."_skin.png"),0,0,self.width,self.height,1,1,1,1) end
        if l.work.tissueCut then
            for i,piece in ipairs(l.burn.pieces) do
                local alpha=piece.removed and math.max(0,1-(l.time-(piece.removedAt or l.time))/.55) or 1
                if alpha>0 then self:debridementPiece(i,variant,nil,nil,alpha) end
                if not piece.removed then
                    for j,station in ipairs(piece.stations) do
                        if j%4==1 then
                            local c=piece.cut[j] and C.good or C.guide
                            local x,y=self:project(station.x*self.width,station.y*self.height)
                            self:drawRect(x-1,y-1,2,2,.28,c[1],c[2],c[3])
                        end
                    end
                end
            end
            if not l.done and not l.burn.finished then self:instrument(l,"debride") end
        else
        for i=#l.work.units+1,l.work.total do
            if not (i==l.unit and l.phase=="lift" and l.held) then self:debridementPiece(i,variant) end
        end
        for i=1,24 do self:stroke(P.debridementCutPoint(l.unit,(i-1)/24,l.work),P.debridementCutPoint(l.unit,i/24,l.work),C.guide,1) end
        self:mark(l.phase=="lift" and pts[3] or l.traceTip or pts[1],l.phase=="lift" and getText("UI_SM_229") or nil,false,"grip")
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/MedicalTray.png"),.80*self.width,.11*self.height,.18*self.width,.73*self.height,1,1,1,1)
        for i=1,#l.work.units do
            self:debridementPiece(i,variant,{x=.84+((i-1)%2)*.10,y=.23+math.floor((i-1)/2)*.20},.4)
        end
        if l.phase=="lift" and l.held then self:debridementPiece(l.unit,variant,l.tip,.8) end
        self:mark(pts[4])
        end
    elseif k=="repair" then
        for i=1,l.work.total do
            local displaced=P.repairSite(l.work,i)
            local stitch,aligned=self:repairPair(i)
            local region=P.repairRegion(l.work,i)
            local center,half=self:surgicalHalf(l,region.y)
            local tip=displaced
            if i<l.unit or (i==l.unit and (l.phase=="secure" or l.phase=="tension")) then tip=aligned
            elseif i==l.unit and l.held then tip=l.tip end
            self:repairTissue({x=center-half*.92,y=region.y-.012},stitch,i)
            self:repairTissue({x=center+half*.92,y=region.y+.012},tip,i+7)
        end
        for i=1,#l.work.units do
            local displaced=P.repairSite(l.work,i)
            local stitch,aligned=self:repairPair(i)
            self:stitch(stitch,aligned,10-9*(self.owner.sutureClosure[i] or 0),1)
        end
        if not self.owner.sutureFinish and (l.phase=="secure" or l.phase=="tension") then self:stitch(pts[3],pts[2],10,0) end
        if not l.done and not self.owner.sutureFinish and l.phase=="place" then
            self:mark(l.held and l.tip or pts[1],nil,false,"grip")
            self:finishBox(pts[2])
        elseif not self.owner.sutureFinish and l.phase=="secure" then
            if not l.held then self:mark(pts[3],nil,false,"grip") end
            self:finishBox(pts[2],l:needleDropRadius(),true)
        end
    elseif k=="reduce" then
        local head=l.reductionPoint
        -- The same shaped bone translates throughout all three connected motions.
        -- Art is anchored at the actual scored head, not at a reset waypoint.
        local c,s=math.cos(head.angle),math.sin(head.angle)
        local function corner(x,y)
            local dx,dy=(x-.5)*self.width,(y-.5)*self.height
            return head.x*self.width+dx*c-dy*s,head.y*self.height+dx*s+dy*c
        end
        local x1,y1=corner(0,0);local x2,y2=corner(1,0)
        local x3,y3=corner(1,1);local x4,y4=corner(0,1)
        local prefix="media/textures/ProcedureJoints/"..l.work.joint.."_"..variant
        -- All muscle and capsule layers precede BOTH bone layers. A moving
        -- tissue sleeve must never cover the fixed bone when the joint seats.
        self:quad(getTexture(prefix.."_moving_tissue.png"),
            x1,y1,x2,y2,x3,y3,x4,y4,1,1,1,1)
        self:jointCapsule(head)
        self:drawTextureScaled(getTexture(prefix.."_fixed.png"),0,0,self.width,self.height,1,1,1,1)
        self:quad(getTexture(prefix.."_moving.png"),
            x1,y1,x2,y2,x3,y3,x4,y4,1,1,1,1)
        -- The textured bony lip stays in front of the head at seating. Its
        -- thin matte cartilage lining must never read as a bright metal hoop.
        self:drawTextureScaled(getTexture("media/textures/ProcedureJoints/"..l.work.joint.."_"..variant.."_front.png"),
            0,0,self.width,self.height,1,1,1,1)
        if not l.done then
            for i=1,32 do
                self:stroke(P.reductionPoint(l.work,l.unit,(i-1)/32),P.reductionPoint(l.work,l.unit,i/32),C.guide,2,.65)
            end
            self:mark(head,nil,false,"grip")
            self:mark(pts[4],nil,false,"finish",P.reductionPoint(l.work,l.unit,.9))
        end
        if (l.resistance or 0)>.5 then
            local c=l.resistance>.8 and {.9,.29,.22} or {.92,.68,.31}
            self:ring(head,.075,c)
        end
    elseif k=="fracture" then
        -- Move the two actual matching fragments, never an extra floating rod.
        -- Completed sections retain their aligned pose throughout splinting.
        local upper={x=.5,y=.35};local lower={x=.8,y=.65}
        if l.unit==1 then upper=l.held and l.tip or pts[1]
        elseif l.unit==2 then lower=l.held and l.tip or pts[1]
        else lower={x=.5,y=.65} end
        local prefix="media/textures/ProcedureFracture/"..variant.."_"
        local function layer(name,p,anchor,rotation,tint,opacity)
            local c,s=math.cos(rotation or 0),math.sin(rotation or 0)
            local function corner(x,y)
                local dx,dy=(x-anchor.x)*self.width,(y-anchor.y)*self.height
                return p.x*self.width+dx*c-dy*s,p.y*self.height+dx*s+dy*c
            end
            local x1,y1=corner(0,0);local x2,y2=corner(1,0);local x3,y3=corner(1,1);local x4,y4=corner(0,1)
            tint=tint or {1,1,1}
            self:quad(getTexture(prefix..name..".png"),x1,y1,x2,y2,x3,y3,x4,y4,tint[1],tint[2],tint[3],opacity or 1)
        end
        -- Muscle envelopes stay behind both fragments and the padded support.
        local upperAngle=l.unit==1 and l.toolAngle or 0
        local lowerAngle=l.unit==2 and l.toolAngle or 0
        layer("upper_tissue",upper,{x=.5,y=.35},upperAngle)
        layer("lower_tissue",lower,{x=.5,y=.65},lowerAngle)
        local support={x=.91,y=.5}
        if l.unit==3 then support=l.held and l.tip or pts[1]
        elseif l.unit>3 then support={x=.6,y=.5} end
        local supportArt=self:fractureSupport()
        -- A translucent silhouette shows the exact final pose. It becomes
        -- green in the release zone; completed pieces remain at that pose.
        if l.unit<=3 then
            local near=l.held and math.sqrt((l.tip.x-pts[2].x)^2+(l.tip.y-pts[2].y)^2)<=l.fractureDropRadius
            local ghost=near and {.40,1,.55} or {.72,.86,.79}
            if l.unit==1 then layer("upper",pts[2],{x=.5,y=.35},0,ghost,.40)
            elseif l.unit==2 then layer("lower",pts[2],{x=.5,y=.65},0,ghost,.40)
            elseif supportArt then layer(supportArt,pts[2],{x=.5,y=.5},0,ghost,.40) end
        end
        if supportArt then layer(supportArt,support,{x=.5,y=.5},l.unit==3 and l.toolAngle or 0) end
        layer("upper",upper,{x=.5,y=.35},upperAngle)
        layer("lower",lower,{x=.5,y=.65},lowerAngle)
        if l.unit<=3 then
            self:mark(l.held and l.tip or pts[1],nil,false,"grip")
        else
            -- Broad cloth ties secure the support above and below the break;
            -- the active tension control tightens them without hiding the seam.
            local tight=M.clamp((l.tension or 0)/.6,0,1)
            for _,y in ipairs({.27,.74}) do
                local sag=.025*(1-tight)
                for i=0,7 do
                    local yy=y+(i-3.5)*.004
                    self:stroke({x=.445,y=yy+sag},{x=.638,y=yy},{.78,.76,.66},2,.95)
                end
                self:stroke({x=.445,y=y-.016+sag},{x=.638,y=y-.016},{.91,.88,.76},1)
                self:stroke({x=.445,y=y+.016+sag},{x=.638,y=y+.016},{.54,.52,.44},1)
            end
        end
    elseif k=="clean" then
        for i,p in ipairs(pts) do
            local load=l.cleanLoads[i]
            if load<1 then self:oval(p,.014,.026,{.42,.73,.78},(1-load)*.15) end
        end
        -- Pressure has a broad skill-dependent green band; no numeric target.
        local x,y,w,h=.82*self.width,.29*self.height,10,.36*self.height
        self:drawRect(x,y,w,h,.8,.16,.2,.21)
        self:drawRect(x,y+h*(1-l.cleanBand[2]),w,h*(l.cleanBand[2]-l.cleanBand[1]),.8,.32,.72,.45)
        self:drawRect(x-3,y+h*(1-l.cleanPressure)-2,w+6,4,1,.91,.93,.86)
        self:drawTextCentre(getText("UI_SM_IrrigationGauge"),x+w/2,y+h+8,.75,.82,.82,1,UIFont.Small)

    end
    if l.phase=="tension" and k~="test" then self:tension(l) end
    local finish=self.owner.sutureFinish
    if finish then
        local exit
        if finish.source then local a,b=P.ligaturePair(finish.source);exit=b
        elseif k=="repair" then local a,b=self:repairPair(finish.unit);exit=b
        else local a,b=P.suturePair(l.work,finish.unit,0,self.owner.sutureClosure);exit=b end
        local time=finish.elapsed
        local tip
        if time<=.36 then
            local pull=ease(time/.36)
            tip={x=exit.x+.01+.035*pull,y=exit.y-.02-.055*pull}
        elseif time<=.64 then
            local tie=ease((time-.36)/.28)
            tip={x=exit.x+.045*(1-tie)-.004*tie,y=exit.y-.075*(1-tie)-.006*tie}
        else
            local transfer=ease((time-.64)/.26)
            local target=l.done and {x=exit.x+.1,y=exit.y-.12} or l.points[1]
            tip={x=(exit.x-.004)*(1-transfer)+target.x*transfer,
                 y=(exit.y-.006)*(1-transfer)+target.y*transfer-.08*math.sin(math.pi*transfer)}
        end
        if finish.source and time>=.64 then
            local transfer=ease((time-.64)/.26)
            local target=l.done and {x=finish.source.x+.18,y=finish.source.y-.12} or l.points[1]
            local clamp={x=finish.source.x+(target.x-finish.source.x)*transfer,
                         y=finish.source.y+(target.y-finish.source.y)*transfer-.08*math.sin(math.pi*transfer)}
            self:clamp(clamp,false,1)
        else self:instrument({tip=tip,threadFrom=time<.64 and exit or nil,threadSlack=5*(1-ease(time/.64))},"suture") end
    else
        if l.phase~="retract" and k~="extract" and k~="reduce" and k~="control" and k~="clean" and k~="explore" then self:ring(l.tip,.009,C.tool) end
        if (k=="suture" or k=="control" or k=="repair") and l.phase=="tension" then
            local exit
            if k=="control" then local a,b=P.ligaturePair(l.objects[l.unit]);exit=b
            elseif k=="repair" then exit=l.points[2]
            else local a,b=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure);exit=b end
            local closure=self.owner.sutureClosure[l.unit]
            local tip={x=exit.x+.01+.035*closure,y=exit.y-.02-.055*closure}
            self:instrument({tip=tip,threadFrom=exit,threadSlack=8*(1-closure)},"suture")
        elseif l.phase~="retract" and k~="reduce" and l.phase~="tension" and not l.done and not (k=="explore" and l.phase=="place")
            and not (k=="control" and (l.phase=="place" or (l.phase=="ligate" and not l.held))) then self:instrument(l,k) end
    end
    -- The large nozzle can cover a remaining piece completely. Draw the
    -- debris last so the player can always see what still needs rinsing.
    if k=="clean" and not l.done then
        for i in ipairs(l.points) do if l.cleanLoads[i]>0 then self:dirtPiece(l,i) end end
    end
    if not l.done then self:challengeOverlay(l) end
    if l.faultLock>0 then
        local alpha=l.faultLock/.65*.65
        self:drawRect(0,0,self.width,3,alpha,.9,.32,.23)
        self:drawRect(0,self.height-3,self.width,3,alpha,.9,.32,.23)
    end
    self.view=nil
    self:clearStencilRect()
end
return M
