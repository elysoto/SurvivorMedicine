require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISToolTip"
local M=require "SurvivorMedicine/ProcedureLogic"
local P=M.P
local Game=ISCollapsableWindow:derive("SMProcedureGame")
local Field=ISPanel:derive("SMProcedureField")
local Info=ISPanel:derive("SMProcedureInfo")
M.ProcedureGame=Game
local C={skin={.51,.33,.25},dark={.16,.07,.065},blood={.72,.13,.14},guide={.4,.85,.75},
    tool={.85,.9,.92},good={.4,.83,.55},gold={.94,.73,.34}}
local extractionIcons={['Base.Tweezers']="Item_Tweezers",['Base.Tweezers_Forged']="Item_Tweezers_Forged",['Base.Forceps_Forged']="Item_Forceps_Forged",
    ['Base.SutureNeedleHolder']="Item_SutureNeedleHolder"}
local function selectedInstrument(action)
    for _,entry in ipairs(action.plan or {}) do
        if entry.group=="forceps" or entry.group=="clamp" then return entry.item:getFullType() end
    end
end
local reductionPhases={"traction","alignment","seating"}
local phaseNames={traction=getText("UI_SM_ReduceTraction"),alignment=getText("UI_SM_ReduceAlign"),seating=getText("UI_SM_ReduceSeat"),place=getText("UI_SM_Place"),inspect=getText("UI_SM_135"),lift=getText("UI_SM_229"),
    secure=getText("UI_SM_412"),ligate=getText("UI_SM_Ligate"),tension=getText("UI_SM_Tension"),align=getText("UI_SM_Extract_align"),
    rotate=getText("UI_SM_Extract_rotate"),withdraw=getText("UI_SM_Extract_withdraw"),drain=getText("UI_SM_ChallengeDrain")}
local procedurePhases={suture={"place","tension"},extract={"align","rotate","withdraw"},
    control={"place","ligate","tension"},explore={"place","inspect"},debride={"place","lift"},
    repair={"place","secure","tension"},reduce=reductionPhases,fracture={"place","tension"},
    clean={"place"},dress={"place","tension"},drain={"place","drain"},isolate={"place"},
    test={"place","tension"}}
local function stepText(work,unit,phase)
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
    if work.kind=="control" then label=getText(({place="UI_SM_ClampVessel",ligate="UI_SM_PassThread",tension="UI_SM_TightenKnot"})[phase]) end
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
    o.sutureClosure={}
    for i=1,action.work.total do o.sutureClosure[i]=i<=#action.work.units and 1 or 0 end
    o.title=""; o.resizable=false; o.pin=true; o.last=getTimestampMs()
    o.backgroundColor={r=.055,g=.075,b=.085,a=.98}
    o.logic=P.Logic.new(action.work,action.traits,function(score)
        local unit=o.logic.unit
        local ok=action:checkpoint(score)
        if ok then o:recordQuality(unit) end
        if ok and (action.work.kind=="suture" or action.work.kind=="control") then o:startSutureFinish(unit) end
        if ok and action.work.kind=="reduce" and #action.work.units==action.work.total then
            -- Briefly show the seated head. Work is already paid and must not
            -- be recommitted if the player closes this final visual feedback.
            o.reductionFinish={elapsed=0}
        end
        return ok
    end,function(amount) action:mistake(amount) end)
    return o
end
function Game:createChildren()
    ISCollapsableWindow.createChildren(self)
    self:setWantKeyEvents(true); self.collapseButton:setVisible(false)
    local instructions=P.instructions[self.work.kind]
    local rows=#M.wrapText(instructions[1],self.width-32)+#M.wrapText(instructions[2],self.width-32)
    -- Share the header spacing with rendering so wrapped translations and
    -- larger fonts cannot collide with the field. Reclaim the retired footer.
    local a=self.actionOwner
    local w=a.subject or M.find(M.state(a.patient or a.character),a.id)
    local title=self.work.kind=="reduce" and getText("UI_SM_Reduce_"..self.work.joint) or P.names[self.work.kind]
    self.headingLines=M.wrapText(title.." / "..(a.subjectLabel or M.partNames[w.part+1]),self.width-86,UIFont.Medium)
    self.headingY=36
    self.headingLine=getTextManager():getFontHeight(UIFont.Medium)+6
    self.statusY=self.headingY+math.max(30,#self.headingLines*self.headingLine)+12
    self.instructionY=self.statusY+(a.subject and 0 or self.line+12)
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
        local name=phaseNames[phase]
        local text=getText("UI_SM_431")..self.work.total..getText("UI_SM_021")..self.work.total.." - "..name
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
end
function Game:paused() return not isClient() and UIManager.getSpeedControls():getCurrentGameSpeed()==0 end
function Game:close()
    local a=self.actionOwner
    if a and not a.finished then
        -- Closing the result frame cannot cancel a physically completed step.
        if a.committed then a:forceComplete() else a:forceStop() end
    end
    self:removeFromUIManager()
end
function Game:onKeyPress(key) if key==Keyboard.KEY_ESCAPE then self:close(); return true end end
function Game:isKeyConsumed(key) return key==Keyboard.KEY_ESCAPE end
-- Visual retraction follows the existing drag/inspection state. It never writes
-- to the procedure checkpoint, supplies, pointer state or inspection findings.
function Game:updateExploration(dt)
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
    if self.work.kind~="suture" and self.work.kind~="control" then return end
    local finish=self.sutureFinish
    if finish then finish.elapsed=finish.elapsed+dt end
    local blend=1-math.exp(-dt*10)
    for i=1,self.work.total do
        if finish and i==finish.unit then
            self.sutureClosure[i]=finish.from+(1-finish.from)*ease(finish.elapsed/.36)
        else
            local target=i<=#self.work.units and 1 or 0
            if i==self.logic.unit and self.logic.phase=="tension" then target=M.clamp(self.logic.tension/.6,0,1) end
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
    local dt=math.min(.05,math.max(0,(now-self.last)/1000)); self.last=now
    -- A mouse-up can arrive while paused. Drop the grip without evaluating a
    -- release/checkpoint, so resuming cannot move a tool the player let go of.
    if self:paused() then self.logic.held=false;self.field:setCapture(false) end
    if not self:paused() and not self.actionOwner.finished then
        if not self:hasFinishAnimation() then self.logic:update(dt) end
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
    if not a.subject then self:drawText(M.bleedingText(a.character,w),16,self.statusY,.92,.7,.62,1,UIFont.Small) end
    local instructions=P.instructions[self.work.kind]
    local y=self:wrapped(instructions[1],16,self.instructionY,self.width-32,.83,.88,.9)
    self:wrapped(instructions[2],16,y+self.instructionGap,self.width-32,.65,.76,.8)
    local footer=self.footerY
    self:drawRect(16,footer,self.width-32,5,1,.17,.23,.24)
    local progress=P.progress(self.work)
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
    self:drawText(getText("UI_SM_299"),x,y,.55,.8,.78,1,UIFont.Small)
    local slot=(self.width-22)/work.total
    for i=1,work.total do
        local done=i<=#work.units
        self:drawRect((i-1)*slot,self.line+3,math.max(2,slot-4),4,1,done and .42 or .21,done and .77 or .31,done and .64 or .33)
    end
    y=y+self.line*1.8
    local finish=self.owner.sutureFinish
    y=Game.wrapped(self,stepText(work,finish and finish.unit or self.owner.logic.unit,finish and "tension" or self.owner.logic.phase),x,y,self.width-22,.94,.86,.68)
    local feedback=self.owner:paused() and getText("UI_SM_298") or self.owner.logic.feedback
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
        for _,finding in ipairs(work.findings) do y=Game.wrapped(self,finding,x,y+self.line/2,self.width-22,.9,.75,.55) end
    end
    self:setScrollHeight(y+8)
    self:clearStencilRect()
end
function Field:input(x,y,method)
    if self.owner:paused() or self.owner.actionOwner.finished or self.owner:hasFinishAnimation() then
        self.owner.logic.held=false;self:setCapture(false)
        return true
    end
    local l=self.owner.logic;l.aspect=self.width/self.height
    local nx,ny=x/self.width,y/self.height
    local view=self:controlView()
    if view and l.phase~="tension" then nx,ny=(nx-.5)/view.scale+view.x,(ny-.43)/view.scale+view.y end
    l[method](l,M.clamp(nx,0,1),M.clamp(ny,0,1))
    return true
end
function Field:onMouseDown(x,y) self:setCapture(true); return self:input(x,y,"press") end
function Field:onMouseMove(dx,dy)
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
function Field:onMouseMoveOutside(dx,dy) if self.owner.logic.held or self.rotation then return self:onMouseMove(dx,dy) end end
function Field:onMouseUp(x,y) self:setCapture(false); return self:input(x,y,"release") end
function Field:onMouseUpOutside(x,y) return self:onMouseUp(self:getMouseX(),self:getMouseY()) end
function Field:onRightMouseDown(x,y)
    local l=self.owner.logic;local kind=l.work.kind
    if self.owner:paused() or self.owner.actionOwner.finished or self.owner:hasFinishAnimation() or l.done then return false end
    if kind~="extract" and kind~="reduce" and kind~="fracture" and kind~="clean" and kind~="explore" then return false end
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
    if l.work.kind~="control" then return nil end
    local finish=self.owner.sutureFinish
    local source=finish and finish.source or l.objects[math.min(l.unit,#l.objects)]
    return source and {x=source.x,y=source.y,scale=2.4} or nil
end
function Field:project(x,y)
    local v=self.view
    if not v then return x,y end
    return (x-v.x*self.width)*v.scale+self.width*.5,(y-v.y*self.height)*v.scale+self.height*.43
end
function Field:anatomyTexture(texture)
    local x,y=self:project(0,0);local scale=self.view and self.view.scale or 1
    self:drawTextureScaled(texture,x,y,self.width*scale,self.height*scale,1,1,1,1)
end
function Field:stroke(a,b,c,width,alpha)
    -- Offset perpendicular to the segment. Y-only offsets collapse a vertical
    -- bone/tool into a one-pixel line and distort diagonal instrument widths.
    -- drawLine applies native panel offsets; drawLine2 renders raw screen quads.
    local ax,ay=self:project(a.x*self.width,a.y*self.height)
    local bx,by=self:project(b.x*self.width,b.y*self.height)
    local dx,dy=bx-ax,by-ay;local length=math.max(.001,math.sqrt(dx*dx+dy*dy))
    local nx,ny=-dy/length,dx/length;local thickness=(width or 1)*(self.view and self.view.scale or 1)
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
    self:drawRect(.18*self.width,.84*self.height,.64*self.width,14,1,.2,.24,.25)
    self:drawRect((.18+.64*band[1])*self.width,.84*self.height,.64*(band[2]-band[1])*self.width,14,.9,.32,.72,.45)
    self:oval({x=.18+.64*l.tension,y=.86},.013,.035,C.tool)
    if l.work.kind=="test" then
        self:drawRect(.18*self.width,.9*self.height,14,7,1,.72,.69,.43)
        self:drawRect(.82*self.width-14,.9*self.height,14,7,1,.35,.53,.49)
    else
        self:drawText(getText("UI_SM_235"),.18*self.width,.9*self.height,.7,.75,.8,1,UIFont.Small)
        self:drawTextRight(getText("UI_SM_469"),.82*self.width,.9*self.height,.7,.75,.8,1,UIFont.Small)
    end
    self.view=view
end
function Field:metal(a,b,width)
    self:stroke(a,b,{.19,.26,.29},(width or 5)+2)
    self:stroke(a,b,{.65,.75,.76},width or 5)
    self:stroke({x=a.x-.001,y=a.y-.004},{x=b.x-.001,y=b.y-.004},{.94,.96,.9},1)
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
    local dx,dy=side==-1 and -.82 or .82,-.57
    if rotation then
        local c,s=math.cos(rotation),math.sin(rotation)
        dx,dy=dx*c-dy*s,dx*s+dy*c
    end
    local length=self.width*.15
    local function point(t,offset)
        return {x=p.x+(dx*length*t-dy*offset)/self.width,
                y=p.y+(dy*length*t+dx*offset)/self.height}
    end
    local gap=opening or (secured and 1.2 or 2.8)
    for _,s in ipairs({-1,1}) do
        self:metal(point(0,s*gap),point(.28,s*2),3)
        self:metal(point(.28,s*2),point(.43,0),4)
        self:metal(point(.43,0),point(.73,s*9),4)
        self:metal(point(.73,s*9),point(.9,s*12),3)
        local ring=point(.94,s*14)
        self:arc(ring,8/self.width,10/self.height,0,math.pi*2,{.15,.22,.25},5)
        self:arc(ring,8/self.width,10/self.height,0,math.pi*2,C.tool,2)
        for j=1,4 do self:stroke(point(.035*j,s*gap-1),point(.035*j,s*gap+1),{.25,.36,.38},1) end
    end
    local hinge=point(.43,0)
    self:oval(hinge,4/self.width,4/self.height,{.29,.4,.42})
    self:stroke(point(.41,-2),point(.45,2),C.tool,1)
    self:metal(point(.7,-7),point(.7,7),2)
    if secured then self:stroke(point(.68,-2),point(.72,2),C.gold,2) end
end
function Field:vessel(a,b,width,c,bow,cut)
    local previous=a;local segments={}
    for i=1,18 do
        local t=i/18
        local p={x=a.x+(b.x-a.x)*t+math.sin(t*math.pi)*(bow or .008),y=a.y+(b.y-a.y)*t}
        -- Broad, tapered vessel walls with a soft tissue shadow and muted
        -- central volume. Fine bright edge strokes made these read as sutures.
        local w=math.max(3,math.floor(width*(1-.32*t)+math.sin(t*math.pi)))
        segments[i]={a=previous,b=p,width=w}
        previous=p
    end
    -- Complete each shading layer before the next one. Segment-by-segment
    -- shadows overpaint neighbouring vessel walls and create a wire-like hatch.
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{.12,.025,.05},s.width+5,.28) end
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{c[1]*.65,c[2]*.65,c[3]*.7},s.width+2) end
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,c,s.width) end
    for _,s in ipairs(segments) do self:stroke(s.a,s.b,{c[1]+.055,c[2]+.035,c[3]+.04},math.max(2,math.floor(s.width*.45)),.65) end
    if cut then
        local r=math.max(3,width*.38)
        self:oval(b,r/self.width,r*.65/self.height,{c[1]+.08,c[2]+.02,c[3]+.025})
        self:oval(b,r*.55/self.width,r*.35/self.height,{.12,.025,.045})
    end
end
function Field:tweezers(l)
    -- Build the instrument in pixels so its steel arms keep their proportions
    -- at every field aspect ratio. Only the tips follow the scoring position.
    local p=l.fragment
    local dx,dy=math.cos(l.gripAngle)*self.width,math.sin(l.gripAngle)*self.height
    local magnitude=math.sqrt(dx*dx+dy*dy)
    dx,dy=dx/magnitude,dy/magnitude
    local length=self.width*.14
    local opening=l.phase=="align" and 3.5 or 1.2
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
    local p=l.fragment
    local dx,dy=math.cos(l.gripAngle)*self.width,math.sin(l.gripAngle)*self.height
    local magnitude=math.sqrt(dx*dx+dy*dy);dx,dy=dx/magnitude,dy/magnitude
    local length=self.width*.15
    local function point(t,offset)
        return {x=p.x+(-dx*length*(1-t)-dy*offset)/self.width,
                y=p.y+(-dy*length*(1-t)+dx*offset)/self.height}
    end
    local opening=l.phase=="align" and 4 or 1.5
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
        return {x=tip.x+x/self.width,y=tip.y+y/self.height}
    end
    local eye=point(1)
    if anchor then self:thread(anchor,eye,slack)
    else self:thread(eye,{x=eye.x+45/self.width,y=eye.y-9/self.height},-9) end
    -- Pixel-space thickness preserves the pointed crescent at any field size.
    for layer=1,3 do
        for i=1,32 do
            local t=(i-.5)/32
            local width=straight and (.5+2.2*math.min(1,t*6)) or (.45+4*math.sin(math.pi*t)^.8)
            local a,b=point((i-1)/32),point(i/32)
            if layer==1 then self:stroke(a,b,{.10,.16,.18},width+1.5)
            elseif layer==2 then self:stroke(a,b,{.66,.77,.80},width)
            else
                self:stroke({x=a.x-.5/self.width,y=a.y-.6/self.height},
                    {x=b.x-.5/self.width,y=b.y-.6/self.height},{.96,.98,.95},math.max(.7,width*.28))
            end
        end
    end
    if straight then
        -- A normal sewing needle has an eye; the surgical needle is swaged.
        self:stroke(point(.87),point(.97),{.12,.20,.22},1.3)
    end
end
function Field:instrument(l,k)
    if k=="control" and l.phase=="ligate" then k="suture" end
    local p=l.tip;local a={x=math.min(.94,p.x+.09),y=math.max(.06,p.y-.17)}
    if k=="repair" and l.phase~="secure" and l.phase~="tension" then
        self:clamp(l.held and p or l.points[1],l.held,1)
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
        self:metal(a,{x=p.x+.02,y=p.y-.035},6)
        self:stroke({x=p.x+.02,y=p.y-.035},p,{.94,.95,.88},4)
        self:stroke({x=p.x+.013,y=p.y-.034},p,{.55,.72,.75},1)
    elseif k=="clean" then
        local dx,dy=math.cos(l.toolAngle),math.sin(l.toolAngle)
        local rear={x=p.x-dx*.16,y=p.y-dy*.16};local neck={x=p.x-dx*.045,y=p.y-dy*.045}
        self:stroke(rear,neck,{.42,.61,.64},12)
        self:stroke(rear,neck,{.82,.9,.85},8)
        self:stroke(rear,neck,{.3,.69,.8},3)
        self:metal(neck,p,2)
        if (l.cleanPressure or 0)>.08 then
            local dirty=l.cleanRunoff or 1
            local flowColor={.52-dirty*.18,.85-dirty*.35,.93-dirty*.48}
            for i=1,5 do
                local t=(i+(l.time*5)%1)/6
                self:oval({x=p.x+dx*.08*t,y=p.y+dy*.08*t},.003,.004,flowColor,l.cleanPressure*(1-t))
            end
        end
    elseif k=="explore" then
        self:metal(a,p,4);self:arc(p,.018,.025,0,math.pi,C.tool,3)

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
function Field:extraction(l)
    for i=1,#l.points-1 do
        local color=i<l.segment and C.good or C.guide
        local alpha=i==l.segment and .5 or .2
        for j=1,48 do
            local a,b=l:extractionPoint(i,(j-1)/48),l:extractionPoint(i,j/48)
            local dx,dy=b.x-a.x,b.y-a.y;local length=math.sqrt(dx*dx+dy*dy)
            local nx,ny=-dy/length*l.lane,dx/length*l.lane
            if (j-1)%4<2 then
                self:stroke({x=a.x+nx,y=a.y+ny},{x=b.x+nx,y=b.y+ny},color,1,alpha)
                self:stroke({x=a.x-nx,y=a.y-ny},{x=b.x-nx,y=b.y-ny},color,1,alpha)
            end
        end
        self:extractionGate(l,i)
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
        -- A spent projectile, not a cartridge: flattened exposed lead nose,
        -- crumpled copper jacket and a flat base, with no brass case or primer.
        self:fragmentPolygon(p,heading,{{-.033,-.012},{.003,-.014},{.014,-.021},{.026,-.018},{.031,-.007},{.027,.006},{.031,.014},{.016,.02},{.005,.013},{-.033,.011}}, {.12,.14,.14})
        self:fragmentPolygon(p,heading,{{-.031,-.01},{.005,-.012},{.013,-.017},{.021,-.015},{.014,-.005},{.019,.008},{.006,.012},{-.031,.009}}, {.57,.32,.18})
        self:fragmentPolygon(p,heading,{{.004,-.008},{.015,-.019},{.025,-.016},{.028,-.006},{.023,.003},{.028,.012},{.016,.017},{.007,.01},{.012,0}}, {.43,.46,.44})
        self:fragmentPolygon(p,heading,{{.012,-.009},{.017,-.016},{.024,-.013},{.024,-.006},{.017,-.002}}, {.66,.68,.63})
        self:stroke({x=p.x-dx*.028-nx*.005,y=p.y-dy*.028-ny*.005},
            {x=p.x+dx*.004-nx*.007,y=p.y+dy*.004-ny*.007},{.82,.55,.32},2,.9)
        for _,t in ipairs({-.026,-.019}) do
            self:stroke({x=p.x+dx*t-nx*.009,y=p.y+dy*t-ny*.009},
                {x=p.x+dx*t+nx*.009,y=p.y+dy*t+ny*.009},{.27,.17,.12},1,.8)
        end
        self:stroke({x=p.x+dx*.013,y=p.y+dy*.013},
            {x=p.x+dx*.023+nx*.006,y=p.y+dy*.023+ny*.006},{.20,.22,.22},1)
    end
    if l.phase=="align" or l.phase=="rotate" then
        local target=l:extractionAngle()
        for dash=0,23 do
            local start=-math.pi+dash*math.pi/12
            self:arc(p,.115,.115,start,start+math.pi/24,{.47,.61,.61},1)
        end
        self:arc(p,.115,.115,target-l.angleTolerance,target+l.angleTolerance,C.good,4)
        local handle=l:gripHandle()
        self:stroke(p,handle,C.gold,1)
        self:oval(handle,.015,.015,C.gold)
        self:arc(handle,.024,.024,-math.pi,math.pi,C.tool,1)
    else self:ring(p,l.radius,C.guide) end
end
function Field:debridementPiece(index,variant,position,scale)
    local work=self.owner.work
    local bounds=P.debridementBounds(index,work)
    local center=position or {x=bounds.x+bounds.w/2,y=bounds.y+bounds.h/2}
    local size=scale or 1
    local action=self.owner.actionOwner
    local wound=action.subject or M.find(M.state(action.patient or action.character),action.id)
    -- Match the health panel's infection/inflammation thresholds. Use one tint
    -- for the whole wound, including lifted strips and pieces already in the tray.
    local tint={.78,.62,.46}
    if wound.infection>.25 or (wound.abscess or 0)>.1 then tint={.78,.68,.52}
    elseif wound.infection>.05 then tint={.78,.55,.48} end
    self:drawTextureScaled(getTexture("media/textures/ProcedureTissue/"..work.profile.."_"..variant.."_"..index..".png"),
        (center.x-bounds.w*size/2)*self.width,(center.y-bounds.h*size/2)*self.height,
        bounds.w*size*self.width,bounds.h*size*self.height,1,tint[1],tint[2],tint[3])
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
        self:drawRect(.18*self.width-5,y-12,.64*self.width+10,24,1,.17,.23,.23)
        for i=0,95 do
            local color=P.assayColor(i/95)
            self:drawRect((.18+.64*i/96)*self.width,y-7,.64*self.width/96+1,14,1,color[1],color[2],color[3])
        end
        local left=(.18+.64*l.tensionBand[1])*self.width
        local right=(.18+.64*l.tensionBand[2])*self.width
        self:drawRect(left,y-20,right-left,2,1,.78,.87,.77)
        self:drawRect(left,y-20,2,7,1,.78,.87,.77)
        self:drawRect(right-2,y-20,2,7,1,.78,.87,.77)
        local x=(.18+.64*l.tension)*self.width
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
        self:drawTextureScaled(getTexture("media/textures/ProcedureAbscess/context_"..work.profile.."_"..variant..".png"),
            .23*self.width,.125*self.height,.55*self.width,.72*self.height,1-healing*.85,1,1,1)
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
    self:drawTextureScaled(getTexture(prefix.."swollen.png"),0,0,self.width,self.height,1,1,1,1)
    if drained>0 then self:drawTextureScaled(getTexture(prefix.."drained.png"),0,0,self.width,self.height,drained,1,1,1) end
    self:abscessContext(opened,variant)
    if opened>0 then
        -- Reveal only the incision actually traversed by the scalpel. The
        -- cavity remains open after evacuation; no closure art is introduced.
        self:drawSubTexture(getTexture(prefix.."incision.png"),0,0,(.443+.13*opened)*768,512,
            0,0,(.443+.13*opened)*self.width,self.height,1,1,1,1)
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/DressingPad.png"),
            .39*self.width,.67*self.height,.24*self.width,.13*self.height,1,1,1,1)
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
        local handle={x=p.x+.075,y=p.y-.115}
        self:metal(handle,{x=p.x+.018,y=p.y-.030},7)
        self:stroke({x=p.x+.018,y=p.y-.03},p,{.89,.91,.86},4)
        self:stroke({x=p.x+.012,y=p.y-.025},p,{.51,.62,.64},1)
    elseif l.unit==2 then
        local p=l.held and l.tip or l.phase=="drain" and path[2] or path[1]
        self:clamp(p,false,1,1.2+3.5*progress,.62*progress)
    else
        local p=l.held and l.tip or path[1]
        -- The final step seats a narrow gauze wick; it is not a pad pushed
        -- into the cavity. Draw the woven free tail above the skin.
        local last=p
        for i=1,20 do
            local t=i/20;local q={x=p.x+.11*t,y=p.y-.09*t+.018*math.sin(t*math.pi)}
            self:stroke(last,q,{.38,.36,.29},9,.7)
            self:stroke(last,q,{.83,.82,.71},6)
            self:stroke({x=last.x,y=last.y-.002},{x=q.x,y=q.y-.002},{.95,.94,.84},1)
            if i%2==0 then self:stroke({x=q.x-.004,y=q.y-.006},{x=q.x+.004,y=q.y+.006},{.61,.62,.52},1,.8) end
            last=q
        end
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
    if k=="extract" then return end
    local trace=(k=="suture" or k=="control" and l.phase=="ligate" or k=="repair" and l.phase=="secure"
        or k=="debride" and l.phase~="lift" or k=="dress" and l.unit>1 and l.unit<5
        or k=="drain" and l.phase~="drain" or k=="isolate" and l.unit>1)
    if trace and l.phase~="tension" then
        for i=1,32 do
            local a,b=l:route((i-1)/32),l:route(i/32)
            if k=="control" then self:stroke(a,b,{.04,.025,.03},2.4,.9) end
            self:stroke(a,b,i/32<l.traceProgress and C.good or C.guide,k=="control" and 1.1 or 1,k=="control" and 1 or .65)
        end
        if k~="control" then
            self:ring(l.traceTip or l:route(0),l.hitRadius,C.guide)
            self:ring(l:route(1),l.hitRadius,C.guide)
        end
    end
    if k=="isolate" and l.unit==3 then
        local heading=l:colonyEntryAngle()
        self:arc(l.points[2],.065,.065,heading+.48,heading+math.pi*2-.48,C.tool,3)
    end
    if k=="control" and l.phase=="place" then
        local wanted=l:controlHandle(l:targetAngle())
        self:ring(wanted,.012,C.good)
        self:mark(wanted,nil,false,"finish",l.points[1])
    end
    local rotate=k=="reduce" or k=="fracture" and l.unit<4 or k=="clean"
    if rotate then
        local center=k=="control" and l.points[1] or k=="reduce" and l.reductionPoint or l.tip
        if k=="fracture" and not l.held then center=l.points[1] end
        local offset=k=="control" and math.atan(-.57/.82) or 0
        local wanted=l:targetAngle()+offset;local radius=.065
        self:arc(center,radius,radius,wanted-.13,wanted+.13,C.good,3)
        local finish={x=center.x+radius*math.cos(l.toolAngle+offset),y=center.y+radius*math.sin(l.toolAngle+offset)}
        self:stroke(center,finish,C.gold,2,.9)
        self:mark(finish,nil,false,"finish",center)
    end
    local pressure=k=="reduce" or k=="drain" and l.phase=="drain" or k=="explore"
    if pressure then
        local value=k=="explore" and l.opening or l.force
        local low=k=="explore" and .50 or k=="reduce" and .32 or .30
        local high=k=="explore" and .85 or k=="reduce" and .78 or .70
        local x,y,w,h=.93*self.width,.22*self.height,9,.34*self.height
        self:drawRect(x,y,w,h,.8,.16,.2,.21)
        self:drawRect(x,y+h*(1-high),w,h*(high-low),.85,.32,.72,.45)
        self:drawRect(x-3,y+h*(1-M.clamp(value,0,1))-2,w+6,4,1,.91,.93,.86)
    end
    if l.phase=="tension" and l.held then
        local view=self.view;self.view=nil
        local target=k=="test" and .5 or .25
        self:arc({x=.18+.64*l.tension,y=.86},.025,.047,-math.pi*.5,-math.pi*.5+math.pi*2*M.clamp(l.stable/target,0,1),C.good,2)
        self.view=view
    end
    if k=="explore" and l.phase=="inspect" then
        for i=3,5 do
            self:arc(l.points[i],l.inspectionRadius,l.inspectionRadius,-math.pi*.5,
                -math.pi*.5+math.pi*2*M.clamp((l.observed[i] or 0)/.30,0,1),C.good,2)
        end
    end
    if (l.resistance or 0)>.5 then
        local center=k=="control" and l.points[1] or k=="reduce" and l.reductionPoint or l.tip
        self:ring(center,.045,l.resistance>.8 and C.blood or C.gold)
    end
end
function Field:prerender()
    ISPanel.prerender(self)
    local l=self.owner.logic; local pts=l.points; local k=l.work.kind
    l.aspect=self.width/self.height
    self.view=self:controlView()
    -- Static original illustrations are cached textures, not thousands of
    -- per-frame skin pixels. Targets and instruments remain exact logic data.
    self:setStencilRect(0,0,self.width,self.height)
    local variant=1+math.floor(l.work.seed)%3
    local activeClosure=k=="suture" and l.phase=="tension" and M.clamp(l.tension/.6,0,1) or 0
    if P.bodyKinds[k] then
        local suffix=k=="suture" and "_horizontal" or ""
        self:anatomyTexture(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant..suffix..".png"))
        if k=="explore" then self:woundSkin(variant,false)
        elseif k=="suture" then self:woundSkin(variant,true,activeClosure)
        elseif k=="dress" and l.unit==1 then
            -- Once placed, the opaque pad covers the entire closure. Avoid
            -- drawing hundreds of hidden skin strips and thread segments.
            local closure=self:priorClosure()
            if closure then
                self:woundSkin(variant,false,nil,closure)
                for i=1,#closure.units do
                    local entry,exit=P.suturePair(closure,i,0,nil,true)
                    self:stitch(entry,exit,1.2,1)
                end
            end
        end
    elseif k=="reduce" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureJoints/"..l.work.joint.."_"..variant.."_fixed_tissue.png"),0,0,self.width,self.height,1,1,1,1)
    elseif k~="fracture" and k~="drain" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureScenes/"..k.."_"..variant..".png"),0,0,self.width,self.height,1,1,1,1)
    end
    -- Quality feedback may keep the window visible after logic has cleared its
    -- active targets. Only the two explicit anatomy finish animations can draw
    -- those final states; a feedback timer alone must not dereference targets.
    if l.done and not self.owner.sutureFinish and not self.owner.reductionFinish then
        self:drawTextCentre(getText("UI_SM_321"),self.width/2,self.height/2,.5,.9,.65,1,UIFont.Medium)
        self.view=nil;self:clearStencilRect();return
    end
    if k=="isolate" or k=="test" then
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
            if l.phase~="tension" then
                self:mark(pts[1],nil,false,"grip"); self:mark(pts[2],nil,false,"finish",pts[1])
            end
            if l.phase=="tension" then
                local entry,exit=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure)
                self:stitch(entry,exit,3+14*(1-self.owner.sutureClosure[l.unit]),0)
            elseif l.held then self:puncture(pts[1]) end
        end
    elseif k=="extract" then
        self:extraction(l)
    elseif k=="control" then
        for segment=1,6 do
            self:vessel(P.woundAt(l.work,.05+.9*(segment-1)/6),P.woundAt(l.work,.05+.9*segment/6),10,{.36,.105,.19},-.002)
        end
        for i,p in ipairs(l.objects) do
            local side=i%2==0 and -1 or 1
            local shape=P.shape(l.work);local span=shape.bottom-shape.top
            local root=P.woundAt(l.work,(p.y-shape.top)/span-.12)
            self:vessel(root,{x=p.x,y=p.y-.012},8,{.55,.15,.21},side*.012,true)
            self:vessel({x=.5+side*.10,y=p.y+.035},{x=p.x,y=p.y+.014},7,{.28,.14,.29},side*.004,true)
        end
        -- Depth order: wound bed, live vessels, then opaque skin/cut edges.
        -- Instruments and interaction cues stay above the skin, so their visible
        -- positions still match the existing pointer targets.
        self:anatomyTexture(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant.."_skin.png"))
        local finish=self.owner.sutureFinish
        for i,p in ipairs(l.objects) do
            if finish and i==finish.unit then
                local pull=ease(finish.elapsed/.36)
                self:ligature(p,(3+14*(1-finish.from))*(1-pull)+1.2*pull,ease((finish.elapsed-.3)/.34))
                if finish.elapsed<.64 then self:clamp(p,true,1) end
            elseif i<l.unit then
                self:ligature(p,1.2,1)
            elseif not finish and i==l.unit and l.phase~="place" then
                if l.phase=="tension" then
                    self:ligature(p,3+14*(1-self.owner.sutureClosure[i]),0)
                else
                    self:mark(pts[2],nil,false,"grip");self:mark(pts[3],nil,false,"finish",pts[2])
                end
                self:clamp(p,true,1,nil,l.toolAngle)
            else
                local pulse=(1+math.sin(l.time*5+i))/2
                self:oval(p,.012+.004*pulse,.016+.005*pulse,{.33,.035,.055},.8)
                self:oval(p,.004+.003*pulse,.007+.003*pulse,C.blood)
                self:stroke(p,{x=p.x+.003,y=p.y+.014+.012*pulse},C.blood,2,.8)
                if not finish and i==l.unit then self:mark(p,nil,false,"active");self:clamp(p,false,1,5,l.toolAngle) end
            end
        end
    elseif k=="explore" then
        local edge=P.shape(l.work).edges[math.floor(pts[1].y*512/4)+1]
        local amount=.14+.86*self.owner.explorationOpening[l.unit]
        local center=(edge[1]+edge[2])/2
        local lip={x=center-(center-edge[1])*amount,y=pts[1].y}
        local handle=l.phase=="inspect" and {x=pts[1].x+(pts[2].x-pts[1].x)*(l.opening or .65),y=pts[1].y} or (l.held and l.tip or pts[1])
        self:metal(lip,handle,6)
        self:arc(lip,.012,.025,math.pi*.5,math.pi*1.5,C.tool,3)
        self:ring(handle,.018,C.tool)
        if l.phase=="place" then
            local safe={x=pts[1].x+(pts[2].x-pts[1].x)*.675,y=pts[1].y}
            self:mark(pts[1],nil,false,"grip");self:mark(safe,nil,false,"finish",pts[1])
        else
            for i=3,5 do self:mark(pts[i],nil,l.covered[i]) end
            self:oval(l.tip,.09,.13,{.8,.75,.4},.12)
        end
    elseif k=="debride" then
        -- Necrotic tissue overhangs the healthy cut lip. Keep that skin margin
        -- underneath the removable strips so lifting one visibly reveals it.
        self:drawTextureScaled(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant.."_skin.png"),0,0,self.width,self.height,1,1,1,1)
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
    elseif k=="repair" then
        for i=1,l.work.total do
            local displaced,aligned,stitch=P.repairSite(l.work,i)
            local region=P.region(l.work,i)
            local span=region.right-region.left
            local tip=displaced
            if i<l.unit or (i==l.unit and (l.phase=="secure" or l.phase=="tension")) then tip=aligned
            elseif i==l.unit and l.held then tip=l.tip end
            self:repairTissue({x=region.left+span*.03,y=region.y-.012},stitch,i)
            self:repairTissue({x=region.right-span*.03,y=region.y+.012},tip,i+7)
        end
        -- Tissue belongs beneath the cut skin margins. Mask before drawing the
        -- instruments/cues, so dragging a lip cannot paint across healthy skin.
        self:drawTextureScaled(getTexture("media/textures/ProcedureWounds/"..l.work.profile.."_"..variant.."_skin.png"),0,0,self.width,self.height,1,1,1,1)
        for i=1,#l.work.units do
            local displaced,aligned,stitch=P.repairSite(l.work,i)
            self:stitch(stitch,aligned,3,1)
        end
        if l.phase=="secure" or l.phase=="tension" then self:stitch(pts[3],pts[2],10*(1-(l.tension or 0)),0) end
        self:mark(l.phase=="secure" and pts[3] or pts[1],nil,false,l.phase=="secure" and "target" or "grip")
        if l.phase~="secure" then self:arc(pts[2],5/self.width,5/self.height,0,math.pi*2,C.guide,1) end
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
        local function layer(name,p,anchor,rotation)
            local c,s=math.cos(rotation or 0),math.sin(rotation or 0)
            local function corner(x,y)
                local dx,dy=(x-anchor.x)*self.width,(y-anchor.y)*self.height
                return p.x*self.width+dx*c-dy*s,p.y*self.height+dx*s+dy*c
            end
            local x1,y1=corner(0,0);local x2,y2=corner(1,0);local x3,y3=corner(1,1);local x4,y4=corner(0,1)
            self:quad(getTexture(prefix..name..".png"),x1,y1,x2,y2,x3,y3,x4,y4,1,1,1,1)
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
        if supportArt then layer(supportArt,support,{x=.5,y=.5},l.unit==3 and l.toolAngle or 0) end
        layer("upper",upper,{x=.5,y=.35},upperAngle)
        layer("lower",lower,{x=.5,y=.65},lowerAngle)
        if l.unit<=3 then
            self:mark(l.held and l.tip or pts[1],nil,false,"grip")
            self:mark(pts[2],nil,false,"finish",pts[1])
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
            for j=1,6 do
                local edge=P.woundAt(l.work,M.clamp((p.y-P.shape(l.work).top)/(P.shape(l.work).bottom-P.shape(l.work).top)+.018*math.cos(j*2),0,1))
                local x=M.clamp(p.x+.009*math.sin(j*3),edge.left+.001,edge.right-.001)
                self:oval({x=x,y=edge.y},.0035,.006,{.34,.32,.19},load*.85)
            end
            if load<1 then self:oval(p,.014,.026,{.42,.73,.78},(1-load)*.15) end
        end
        -- Pressure has a broad skill-dependent green band; no numeric target.
        local x,y,w,h=.82*self.width,.29*self.height,10,.36*self.height
        self:drawRect(x,y,w,h,.8,.16,.2,.21)
        self:drawRect(x,y+h*(1-l.cleanBand[2]),w,h*(l.cleanBand[2]-l.cleanBand[1]),.8,.32,.72,.45)
        self:drawRect(x-3,y+h*(1-l.cleanPressure)-2,w+6,4,1,.91,.93,.86)
        self:drawTextCentre(getText("UI_SM_IrrigationGauge"),x+w/2,y+h+8,.75,.82,.82,1,UIFont.Small)
    elseif k=="dress" then
        local pad=P.dressingBounds(l.work)
        local tight=l.phase=="tension" and M.clamp(l.tension/.6,0,1) or 0
        local center=l.unit==1 and (l.held and l.tip or pts[1]) or pad
        local width,height=pad.right-pad.left,pad.bottom-pad.top
        -- Opaque gauze extends beyond every wound edge, even on curved bites.
        -- Increasing pressure flattens the raised pad without exposing tissue.
        local lift=l.unit>1 and .012*(1-tight) or 0
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/DressingPad.png"),
            (center.x-width/2)*self.width,(center.y-height/2-lift)*self.height,
            width*self.width,(height+lift)*self.height,1,1,1,1)
        if l.unit==1 then
            self:mark(l.held and l.tip or pts[1],nil,false,"grip")
            self:mark(pts[2],nil,false,"finish",pts[1])
        else
            for wrap=1,3 do
                local path=P.dressingWrap(l.work,wrap)
                local progress=wrap<l.unit-1 and 1 or 0
                if l.unit==wrap+1 and l.held then
                    progress=M.clamp((l.tip.x-path[1].x)/(path[3].x-path[1].x),0,1)
                end
                local last=path[1]
                for step=1,math.floor(progress*32) do
                    local t=step/32
                    local q={x=path[1].x+(path[3].x-path[1].x)*t,
                        y=path[1].y+.035*math.sin(math.pi*t)*(1-.75*tight)}
                    local band=self.height*.047*(1-.10*tight)
                    self:stroke({x=last.x,y=last.y+.006},{x=q.x,y=q.y+.006},{.20,.16,.12},band+3,.24)
                    self:stroke(last,q,{.83,.81,.71},band)
                    for fiber=-2,2 do
                        local offset=fiber*band/5/self.height
                        self:stroke({x=last.x,y=last.y+offset},{x=q.x,y=q.y+offset},
                            fiber%2==0 and {.91,.89,.79} or {.73,.71,.62},1,.65)
                    end
                    last=q
                end
            end
            if l.unit<5 then
                for i,p in ipairs(pts) do self:mark(p,nil,l.covered[i]) end
            else
                -- A small fastening replaces the floating hand/tool blob.
                self:stroke({x=pad.x-.025,y=pad.y-.01},{x=pad.x+.025,y=pad.y+.01},{.53,.58,.56},5)
                self:stroke({x=pad.x-.025,y=pad.y-.01},{x=pad.x+.025,y=pad.y+.01},{.84,.86,.79},2)
                if l.phase~="tension" then self:mark(pts[1],nil,false,"grip") end
            end
        end
    end
    if l.phase=="tension" and k~="test" then self:tension(l) end
    local finish=self.owner.sutureFinish
    if finish then
        local exit
        if finish.source then local a,b=P.ligaturePair(finish.source);exit=b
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
        if k~="reduce" then self:ring(l.tip,.009,C.tool) end
        if (k=="suture" or k=="control" or k=="repair") and l.phase=="tension" then
            local exit
            if k=="control" then local a,b=P.ligaturePair(l.objects[l.unit]);exit=b
            elseif k=="repair" then exit=l.points[2]
            else local a,b=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure);exit=b end
            local closure=self.owner.sutureClosure[l.unit]
            local tip={x=exit.x+.01+.035*closure,y=exit.y-.02-.055*closure}
            self:instrument({tip=tip,threadFrom=exit,threadSlack=8*(1-closure)},"suture")
        elseif k~="reduce" and l.phase~="tension" and not l.done and not (k=="explore" and l.phase=="place") and not (k=="control" and l.phase=="place") then self:instrument(l,k) end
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
