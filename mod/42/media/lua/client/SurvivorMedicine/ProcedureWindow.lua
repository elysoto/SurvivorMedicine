require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISToolTip"
require "ISUI/ISButton"
local M=require "SurvivorMedicine/ProcedureLogic"
require "SurvivorMedicine/ProcedurePlayback"
local P=M.P
-- The procedure window only illustrates automatic treatment: the action (or
-- the server) commits each milestone and this window poses the scene to match.
-- It never takes input, scores anything or commits care.
local Game=ISCollapsableWindow:derive("SMProcedureGame")
local Field=ISPanel:derive("SMProcedureField")
local Stats=ISPanel:derive("SMProcedureStats")
M.ProcedureGame=Game
-- Procedure windows draw the field at 75% of the original layout's size.
local FIELD_SCALE=.75
-- The original layout's statistics column, which fixed the field's width. Its
-- 240 px minimum keeps the field's size and aspect ratio (anatomy textures
-- stretch to the field) now that the statistics sit under the title.
local ORIGINAL_SIDEBAR=240
-- Space between First Aid and Preparation on the header's stats line.
local STATS_GAP=18
-- Resting clamp jaw gap, drawn open at its natural spacing.
local CLAMP_GAP=2.8
local C={blood={.72,.13,.14},tool={.85,.9,.92},gold={.94,.73,.34}}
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
function Game:new(action)
    local sw,sh=getCore():getScreenWidth(),getCore():getScreenHeight()
    local line=getTextManager():getFontHeight(UIFont.Small)+4
    local width=math.min(980,sw-32)
    local height=math.min(sh-40,math.max(660,line*10+420))
    local o=ISCollapsableWindow.new(self,math.floor((sw-width)/2),math.floor((sh-height)/2),width,height)
    o.actionOwner=action; o.work=action.work; o.line=line
    o.sutureClosure={}
    for i=1,action.work.total do o.sutureClosure[i]=i<=#action.work.units and 1 or 0 end
    o.title=""; o.resizable=false; o.pin=true
    o.backgroundColor={r=.055,g=.075,b=.085,a=.98}
    o.logic=P.Logic.new(action.work,action.traits)
    return o
end
function Game:switchWork(work)
    self.work=work;self.logic.work=work
    self.sutureClosure={}
    for i=1,work.total do self.sutureClosure[i]=i<=#work.units and 1 or 0 end
    self.controlCamera=nil
    local a=self.actionOwner
    local wound=a.subject or M.find(M.state(a.patient or a.character),a.id)
    self.headingLines=M.wrapText(P.names[work.kind].." / "..(a.subjectLabel or M.partNames[wound.part+1]),self.width-86,UIFont.Medium)
end
-- Lay out the heading for a window width and return where the playing field
-- starts. Rendering reads the same positions, so wrapped translations and
-- larger fonts cannot collide with the field.
function Game:layoutHeader(width)
    local a=self.actionOwner
    local w=a.subject or M.find(M.state(a.patient or a.character),a.id)
    local title=self.work.kind=="reduce" and getText("UI_SM_Reduce_"..self.work.joint) or P.names[self.work.kind]
    if self.work.kind=="clean" and w.kind=="burn" then title=getText("UI_SM_CleanBurn") end
    self.headingLines=M.wrapText(title.." / "..(a.subjectLabel or M.partNames[w.part+1]),width-86,UIFont.Medium)
    -- Clear the title-bar close and Cancel buttons (which end at y=26).
    self.headingY=30
    self.headingLine=getTextManager():getFontHeight(UIFont.Medium)+6
    -- First Aid and Preparation share one line under the title, or two when
    -- a translation is too wide. Keep every gap small: the field is the point.
    local measure=getTextManager()
    local skill=measure:MeasureStringX(UIFont.Small,getText("UI_SM_158",10))
    local prep=measure:MeasureStringX(UIFont.Small,getText("UI_SM_317",100))
    self.statsTwoRows=skill+STATS_GAP+prep>width-32
    self.statsY=self.headingY+math.max(30,#self.headingLines*self.headingLine)+2
    return self.statsY+self.line*(self.statsTwoRows and 2 or 1)+2+6
end
function Game:createChildren()
    ISCollapsableWindow.createChildren(self)
    self.collapseButton:setVisible(false)
    -- Size the field as the original full-size layout did (980 wide with a
    -- statistics column), then scale it by FIELD_SCALE in BOTH directions.
    -- Anatomy textures stretch to the field, so its aspect ratio must not
    -- change. Every scene coordinate is a fraction of the field, so the whole
    -- picture shrinks with it; only instruments keep their pixel size.
    local measure=getTextManager()
    local sidebar=math.min(math.floor(self.width*.4),math.max(ORIGINAL_SIDEBAR,
        measure:MeasureStringX(UIFont.Small,getText("UI_SM_317",100))+22,
        measure:MeasureStringX(UIFont.Small,getText("UI_SM_158",10))+22))
    local fullBoardY=self:layoutHeader(self.width)
    local fullFooterY=self.height-56-self.line
    local fieldW=math.floor((self.width-sidebar-48)*FIELD_SCALE)
    local fieldH=math.floor((fullFooterY-fullBoardY-12)*FIELD_SCALE)
    self:setWidth(fieldW+32)
    self.boardY=self:layoutHeader(self.width)
    self.boardH=fieldH
    self.footerY=self.boardY+fieldH+12
    local f=Field:new(16,self.boardY,fieldW,fieldH)
    f.owner=self; f.background=false; f.borderColor={r=0,g=0,b=0,a=0}
    f:initialise(); self:addChild(f); self.field=f
    local stats=Stats:new(16,self.statsY,self.width-32,self.line*(self.statsTwoRows and 2 or 1))
    stats.owner=self; stats.line=self.line; stats.background=false; stats.borderColor={r=0,g=0,b=0,a=0}
    stats:initialise(); self:addChild(stats); self.stats=stats
    -- The native title-bar close button and Escape already call Game.close.
    -- Keep only a small margin beneath the progress bar, not a second button row.
    self:setHeight(self.footerY+13)
    self:setX(math.floor((getCore():getScreenWidth()-self.width)/2))
    self:setY(math.floor((getCore():getScreenHeight()-self.height)/2))
    local label=getText("UI_SM_CancelTreatment")
    local buttonWidth=math.min(self.width-80,math.max(126,getTextManager():MeasureStringX(UIFont.Small,label)+20))
    local cancel=ISButton:new(self.width-buttonWidth-42,4,buttonWidth,22,label,self,function(window)
        if window.actionOwner and not window.actionOwner.finished then window.actionOwner:forceStop() end
    end)
    cancel:initialise();self:addChild(cancel);self.cancelTreatment=cancel
end
-- Closing only hides the illustration; the treatment continues. Cancel
-- treatment is the explicit stop.
function Game:close()
    if self.actionOwner then self.actionOwner.game=nil end
    self:removeFromUIManager()
end
function Game:removeFromUIManager()
    if self.stats then self.stats:hidePreparationTip() end
    ISCollapsableWindow.removeFromUIManager(self)
end
function Game:update()
    ISCollapsableWindow.update(self)
    local a=self.actionOwner
    local position=P.playbackPosition(a.autoPlan,a.autoProgress or 0,a.autoCompleted or 0)
    if position and P.playbackPose(self.logic,position) and self.sutureClosure[position.unit] then
        self.sutureClosure[position.unit]=M.clamp((position.unitProgress-2/3)*3,0,1)
    end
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
    local footer=self.footerY
    self:drawRect(16,footer,self.width-32,5,1,.17,.23,.24)
    self:drawRect(16,footer,(self.width-32)*M.clamp(a.autoProgress or 0,0,1),5,1,.3,.7,.58)
end
function Stats:prerender()
    local a=self.owner.actionOwner
    local skill,prep=getText("UI_SM_158",a.traits.skill),getText("UI_SM_317",string.format("%.0f",a.traits.preparation*100))
    self:drawText(skill,0,0,.75,.8,.84,1,UIFont.Small)
    if self.owner.statsTwoRows then self.prepX,self.prepY=0,self.line
    else self.prepX,self.prepY=getTextManager():MeasureStringX(UIFont.Small,skill)+STATS_GAP,0 end
    self:drawText(prep,self.prepX,self.prepY,.75,.8,.84,1,UIFont.Small)
end
function Stats:hidePreparationTip()
    if self.preparationTip then self.preparationTip:removeFromUIManager();self.preparationTip=nil end
end
function Stats:preparationDescription()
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
function Stats:onMouseMove(dx,dy)
    local x,y=self:getMouseX(),self:getMouseY()
    if self.prepX and x>=self.prepX and y>=self.prepY and y<self.prepY+self.line then
        if not self.preparationTip then
            local tip=ISToolTip:new();tip:initialise();tip.owner=self
            tip.name=getText("UI_SM_PreparationTitle");tip.description=self:preparationDescription()
            tip.maxLineWidth=380;tip:setVisible(true);tip:setAlwaysOnTop(true);tip:addToUIManager()
            self.preparationTip=tip
        end
    else self:hidePreparationTip() end
    return true
end
function Stats:onMouseMoveOutside(dx,dy) self:hidePreparationTip() end
function Field:controlView()
    local l=self.owner.logic
    -- Scale only the wound scene; the body background remains at full size.
    local kind=l.work.kind
    if kind=="clean" and l.work.cleanBurnPart~=nil then return nil end
    if kind=="suture" then
        local points=l.points
        if points and points[1] and points[2] then
            -- Keep the wound compact on the body, then zoom
            -- both together around the active stitch.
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
        -- Show the cross-section as an inset over the wound.
        return {scale=1.7,x=.5,y=.10/1.7}
    end
    if (l.work.kind=="repair" or l.work.kind=="control") and l.work.siteDepthVersion==4 then
        return {scale=1.7,x=.5,y=.10/1.7}
    end
    if l.work.kind=="repair" then
        return {scale=.85,x=.5,y=.5-.25/.85}
    end
    if l.work.kind~="control" then return nil end
    local source=l.objects[math.min(l.unit,#l.objects)]
    if not source then return nil end
    -- Fit the vessel, needle pass and actual rotation target with a screen
    -- margin. A fixed source-centred crop can hide the lower vessel's handle.
    local points={source}
    -- Keep the skin surface visible above the internal treatment site.
    points[#points+1]={x=.5,y=.205}
    local entry,exit=P.ligaturePair(source);points[#points+1]=entry;points[#points+1]=exit
    l.aspect=self.width/self.height
    if not l.done then points[#points+1]=l:controlHandle(l:targetAngle()) end
    -- Include the full-sized instrument in the framing even when its handle
    -- target must be clamped within the field.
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
function Field:explorationDetail(l,index)
    local p=l.points[index]
    local shape=P.shape(l.work)
    local region=P.woundAt(l.work,M.clamp((p.y-shape.top)/(shape.bottom-shape.top),0,1))
    local opening=.14+.86*.68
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
        self:clamp(l.held and p or l.points[1],l.held,1,CLAMP_GAP)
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
    if l.work.material=="glass" then
        local vertices={{-.034,-.012},{-.012,-.019},{.036,-.006},{.022,.002},{.027,.011},{-.018,.018},{-.026,.005}}
        self:fragmentPolygon(p,heading,vertices,{.16,.29,.29},.8)
        self:fragmentPolygon(p,heading,{{-.029,-.01},{-.012,-.016},{.03,-.006},{-.009,.005}}, {.62,.78,.75},.84)
        self:fragmentPolygon(p,heading,{{-.009,.005},{.03,-.006},{.021,.002},{.024,.009},{-.017,.015}}, {.31,.53,.51},.9)
        for i,v in ipairs(vertices) do
            local b=vertices[i%#vertices+1]
            local a1={x=p.x+dx*v[1]+nx*v[2],y=p.y+dy*v[1]+ny*v[2]}
            local b1={x=p.x+dx*b[1]+nx*b[2],y=p.y+dy*b[1]+ny*b[2]}
            self:stroke(a1,b1,i<4 and {.88,.95,.91} or {.36,.62,.59},1,.95)
        end
        self:stroke({x=p.x-dx*.019-nx*.008,y=p.y-dy*.019-ny*.008},
            {x=p.x+dx*.017-nx*.009,y=p.y+dy*.017-ny*.009},{.96,.98,.94},1,.8)
        self:stroke({x=p.x-dx*.021+nx*.01,y=p.y-dy*.021+ny*.01},
            {x=p.x-dx*.007+nx*.012,y=p.y-dy*.007+ny*.012},{.36,.10,.12},2,.65)
    else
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
        end
        -- Liquid belongs inside the glass, beneath the reflective tube rims.
        self:drawTextureScaled(getTexture("media/textures/ProcedureLab/assay_glass.png"),0,0,self.width,self.height,1,1,1,1)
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
        local p=l.held and l.tip or pts[1]
        self:metal({x=p.x+.075,y=p.y-.13},{x=p.x+.015,y=p.y-.025},7)
        self:stroke({x=p.x+.018,y=p.y-.03},p,{.87,.90,.85},4)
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
    -- Native or quick closure records the completed wound stage without a
    -- procedure work record. Derive a read-only view; drawing never creates work.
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
            for region,strength in ipairs({0,0,0}) do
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
    end
    if not l.done then self:instrument(l,"debride") end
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
        if k=="explore" then self:woundSkin(variant,false)
        elseif k=="suture" then self:woundSkin(variant,true,activeClosure)

        end
    elseif k=="reduce" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureJoints/"..l.work.joint.."_"..variant.."_fixed_tissue.png"),0,0,self.width,self.height,1,1,1,1)
    elseif k~="fracture" and k~="drain" and k~="extract" then
        self:drawTextureScaled(getTexture("media/textures/ProcedureScenes/"..k.."_"..variant..".png"),0,0,self.width,self.height,1,1,1,1)
    end
    -- Finished work has no active targets to draw.
    if l.done then
        self:drawTextCentre(getText("UI_SM_321"),self.width/2,self.height/2,.5,.9,.65,1,UIFont.Medium)
        self.view=nil;self:clearStencilRect();return
    end
    if k=="isolate" or k=="test" then
        self:lab(l)
    elseif k=="drain" then
        self:abscess(l,variant)
    elseif k=="suture" then
        for i=1,#l.work.units do
            local entry,exit=P.suturePair(l.work,i,0,self.owner.sutureClosure)
            self:stitch(entry,exit,1.2,1)
        end
        if l.phase=="tension" then
            local entry,exit=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure)
            self:stitch(entry,exit,3+14*(1-self.owner.sutureClosure[l.unit]),0)
        elseif l.held then self:puncture(pts[1]) end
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
        -- Instruments stay above the skin.
        for i,p in ipairs(l.objects) do
            if i<l.unit then
                self:ligature(p,1.2,1)
            elseif i==l.unit and l.phase~="place" then
                if l.phase=="tension" then
                    self:ligature(p,3+14*(1-self.owner.sutureClosure[i]),0)
                end
                self:clamp(p,true,1,CLAMP_GAP,l.toolAngle)
            else
                local pulse=(1+math.sin(l.time*5+i))/2
                self:oval(p,.012+.004*pulse,.016+.005*pulse,{.33,.035,.055},.8)
                self:oval(p,.004+.003*pulse,.007+.003*pulse,C.blood)
                self:stroke(p,{x=p.x+.003,y=p.y+.014+.012*pulse},C.blood,2,.8)
                if i==l.unit then self:clamp(p,false,1,CLAMP_GAP,l.toolAngle) end
            end
        end
    elseif k=="explore" then
        local edge=P.shape(l.work).edges[math.floor(pts[1].y*512/4)+1]
        local amount=.14
        local center=(edge[1]+edge[2])/2
        local lip={x=center-(center-edge[1])*amount,y=pts[1].y}
        local handle=l.phase=="inspect" and {x=pts[1].x+(pts[2].x-pts[1].x)*(l.opening or .65),y=pts[1].y} or (l.held and l.tip or pts[1])
        self:metal(lip,handle,6)
        self:ring(handle,7/self.width,C.tool)
        if l.phase~="place" then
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
            end
            if not l.done then self:instrument(l,"debride") end
        else
        for i=#l.work.units+1,l.work.total do self:debridementPiece(i,variant) end
        self:drawTextureScaled(getTexture("media/textures/ProcedureTools/MedicalTray.png"),.80*self.width,.11*self.height,.18*self.width,.73*self.height,1,1,1,1)
        for i=1,#l.work.units do
            self:debridementPiece(i,variant,{x=.84+((i-1)%2)*.10,y=.23+math.floor((i-1)/2)*.20},.4)
        end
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
        if l.phase=="secure" or l.phase=="tension" then self:stitch(pts[3],pts[2],10,0) end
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
    elseif k=="fracture" then
        local a=self.owner.actionOwner
        local wound=a.subject or M.find(M.state(a.patient or a.character),a.id)
        local part=wound and wound.part or 2
        local region=part<=1 and "hand" or part<=3 and "forearm" or part<=5 and "upperarm"
            or part<=12 and "thigh" or part<=14 and "lowerleg" or "foot"
        local progress=M.clamp(l.fractureAnimation or 0,0,1)
        local alignment=math.min(1,progress/.5)
        local y=self.height*.035
        local h=self.height*.93
        local aspect=region=="lowerleg" and (1/3) or region=="forearm" and .5 or (2/3)
        local w=h*aspect
        local x=(self.width-w)/2+self.width*.012*(1-alignment)
        self:drawTextureScaled(getTexture("media/textures/ProcedureFracture/xray_"..region..".png"),x,y,w,h,1,1,1,1)
        local appear=M.clamp((progress-.5)/.24,0,1)
        local support=self:fractureSupport()
        if appear>0 and support then
            local start=(region=="hand" or region=="foot") and .43 or .12
            local height=(region=="hand" or region=="foot") and .52 or .78
            local wrapping=M.clamp((progress-.74)/.26,0,1)
            local offset=.045*(1-appear)
            if support=="splint" then
                local sh=self.height*height;local sw=sh*.5
                self:drawTextureScaled(getTexture("media/textures/ProcedureFracture/padded_rigid_splint.png"),
                    (self.width-sw)/2+self.width*offset,self.height*start,sw,sh,.65*appear,1,1,1)
            else
                local thickness=support=="plank" and 16 or support=="branch" and 11 or 8
                local xx=.57+offset
                self:stroke({x=xx,y=start},{x=xx,y=start+height},{.76,.73,.64},thickness+7,.45*appear)
                self:stroke({x=xx,y=start},{x=xx,y=start+height},{.47,.33,.22},thickness,.85*appear)
                self:stroke({x=xx-.004,y=start},{x=xx-.004,y=start+height},{.68,.52,.36},2,.7*appear)
            end
            if wrapping>0 and support~="splint" then
                for _,along in ipairs({.25,.75}) do
                    local yy=start+height*along
                    self:stroke({x=.39,y=yy},{x=.39+.23*wrapping,y=yy},{.78,.76,.68},9,.85)
                    self:stroke({x=.39,y=yy-.009},{x=.39+.23*wrapping,y=yy-.009},{.93,.90,.82},1,.8)
                end
            end
        end
        self.view=nil;self:clearStencilRect();return
    elseif k=="clean" then
        for i,p in ipairs(pts) do
            local load=l.cleanLoads[i]
            if load<1 then self:oval(p,.014,.026,{.42,.73,.78},(1-load)*.15) end
        end
    end
    if (k=="suture" or k=="control" or k=="repair") and l.phase=="tension" then
        local exit
        if k=="control" then local a,b=P.ligaturePair(l.objects[l.unit]);exit=b
        elseif k=="repair" then exit=l.points[2]
        else local a,b=P.suturePair(l.work,l.unit,0,self.owner.sutureClosure);exit=b end
        local closure=self.owner.sutureClosure[l.unit]
        local tip={x=exit.x+.01+.035*closure,y=exit.y-.02-.055*closure}
        self:instrument({tip=tip,threadFrom=exit,threadSlack=8*(1-closure)},"suture")
    elseif k~="reduce" and l.phase~="tension" and not l.done and not (k=="explore" and l.phase=="place")
        and not (k=="control" and (l.phase=="place" or (l.phase=="ligate" and not l.held))) then self:instrument(l,k) end
    -- The large nozzle can cover a remaining piece completely. Draw the
    -- debris last so what still needs rinsing stays visible.
    if k=="clean" and not l.done then
        for i in ipairs(l.points) do if l.cleanLoads[i]>0 then self:dirtPiece(l,i) end end
    end
    self.view=nil
    self:clearStencilRect()
end
return M
