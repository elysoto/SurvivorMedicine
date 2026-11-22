require "ISUI/ISPanel"
require "ISUI/ISContextMenu"
require "ISUI/ISToolTip"
local M=require "SurvivorMedicine/Anatomy"
local Art=require "SurvivorMedicine/MiniHealthArt"
local Mini=ISPanel:derive("SMMiniHealth")
M.MiniHealth=Mini
Mini.instances={}
Mini.sizes={tiny={body=140},small={body=180},medium={body=220},large={body=260},xl={body=320},xxl={body=400},xxxl={body=480}}
local colours={blood={1,.18,.18},infection={1,.86,.12},bone={.2,.8,1},normal={.78,.86,.80}}
-- Native masks share their atlas origin with the Health tab. Use their actual
-- bounds for targeting; the previous rectangular illustration map did not fit.
M.bodyRegions={{0,"left-hand"},{1,"right-hand"},{2,"lower-left-arm"},{3,"lower-right-arm"},
    {4,"upper-left-arm"},{5,"upper-right-arm"},{6,"chest"},{7,"abdomen"},{8,"head"},{9,"neck"},
    {10,"groin"},{11,"left-thigh"},{12,"right-thigh"},{13,"left-calf"},{14,"right-calf"},{15,"left-foot"},{16,"right-foot"}}
function Mini:pulse()
    -- Wall-clock time keeps the animation smooth and independent of frame rate
    -- or game speed. The nonzero floor keeps a critical limb visible throughout.
    return M.Anatomy.pulse()
end
local function artwork(name)
    local bounds=Art[name]
    return {texture=getTexture("media/ui/SurvivorMedicine/MiniHealth/SM_Mini_"..name..".png"),
        x=bounds.x,y=bounds.y,w=bounds.w,h=bounds.h}
end
function Mini:drawArtwork(art,x,y,alpha,r,g,b)
    self:drawTextureScaled(art.texture,self.bodyX+(x+art.x)*self.scale,self.bodyY+(y+art.y)*self.scale,
        art.w*self.scale,art.h*self.scale,alpha,r,g,b)
end
function Mini:getPatient() return self.character end
function Mini:makeFigure()
    local panel=self;local sex=self.character:isFemale() and "female" or "male"
    local figure={parent=self,bps={},drawsNativeStrain=true}
    self.hiresTextures={}
    local art="bps_"..sex.."_"
    self.outline=getTexture("media/ui/BodyParts/bps_"..sex.."_outlines")
    self.outlineHiRes=artwork(art.."outlines")
    self.hiresTextures[self.outline]=self.outlineHiRes
    for _,node in ipairs(M.bodyRegions) do
        local texture=getTexture("media/ui/BodyParts/bps_"..sex.."_"..node[2])
        local hires=artwork(art..node[2])
        self.hiresTextures[texture]=hires
        figure.bps[#figure.bps+1]={texture=texture,hires=hires,bodyPart=self.character:getBodyDamage():getBodyParts():get(node[1]),
            centerX=texture:getOffsetX()+texture:getWidth()/2,centerY=texture:getOffsetY()+texture:getHeight()/2}
    end
    function figure:drawTexture(texture,x,y,alpha,r,g,b)
        local hires=panel.hiresTextures[texture]
        if hires then
            -- Cropped 4x artwork retains native logical coordinates.
            panel:drawArtwork(hires,x,y,alpha*panel.drawAlpha,r,g,b)
        else
            panel:drawTextureScaledUniform(texture,panel.bodyX+x*panel.scale,panel.bodyY+y*panel.scale,panel.scale,alpha*panel.drawAlpha,r,g,b)
        end
    end
    function figure:drawLine2(x,y,x2,y2,alpha,r,g,b)
        panel:drawLine2(panel.bodyX+x*panel.scale,panel.bodyY+y*panel.scale,
            panel.bodyX+x2*panel.scale,panel.bodyY+y2*panel.scale,alpha*panel.drawAlpha,r,g,b)
    end
    function figure:drawRect(x,y,w,h,alpha,r,g,b)
        panel:drawRect(panel.bodyX+x*panel.scale,panel.bodyY+y*panel.scale,
            w*panel.scale,h*panel.scale,alpha*panel.drawAlpha,r,g,b)
    end
    self.figure=figure
end
function Mini:new(player)
    local data=player:getModData()
    if not data.SM_MiniHealthPreferences then
        data.SM_MiniHealthPreferences={size="large",opacity=.6,locked=false}
    end
    local o=ISPanel.new(self,0,0,230,100)
    o.character=player; o.playerNum=player:getPlayerNum(); o.settings=data.SM_MiniHealthPreferences
    o:makeFigure()
    o.background=false; o.selected=nil; o.hoverPart=nil
    o:layout()
    o.x=o.settings.x or 20
    o.y=o.settings.y or math.max(20,getCore():getScreenHeight()-o.height-24)
    return o
end

function Mini:layout()
    local font=getTextManager():getFontHeight(UIFont.Small)
    self.line=font+4;self.header=font+8;self.bodyH=Mini.sizes[self.settings.size].body
    self.scale=self.bodyH/302;self.bodyW=123*self.scale
    self.bodyX=16;self.bodyY=self.header
    self:setWidth(math.ceil(self.bodyW+48))
    self:setHeight(self.header+self.bodyH+5)
end

function Mini:keepOnScreen()
    local x=M.clamp(self.x,0,math.max(0,getCore():getScreenWidth()-self.width))
    local y=M.clamp(self.y,0,math.max(0,getCore():getScreenHeight()-self.height))
    if x~=self.x then self:setX(x) end
    if y~=self.y then self:setY(y) end
    self.settings.x=self.x; self.settings.y=self.y
end

function Mini:setPreference(key,value)
    self.settings[key]=value
    self:layout(); self:keepOnScreen()
end

function Mini:regionRect(node)
    local texture=self.figure.bps[node[1]+1].texture
    return self.bodyX+texture:getOffsetX()*self.scale,self.bodyY+texture:getOffsetY()*self.scale,
        texture:getWidth()*self.scale,texture:getHeight()*self.scale
end
function Mini:partAt(x,y)
    -- Small regions take priority over chest/groin bounding-box overlaps.
    local part,area
    for _,node in ipairs(M.bodyRegions) do
        local xx,yy,w,h=self:regionRect(node)
        if x>=xx and x<=xx+w and y>=yy and y<=yy+h and (not area or w*h<area) then part=node[1];area=w*h end
    end
    return part
end

function Mini:regionStatus(part,state)
    local stiffness=self.character:getBodyDamage():getBodyParts():get(part):getStiffness()
    local status={injured=stiffness>=5,strain=stiffness>=5,minorStrain=stiffness<20,
        bleeding=false,infection=false,bone=false,critical=false,dressed=false}
    for _,w in ipairs(M.onPart(state,part)) do
        local known=state.examined[w.id]~=nil
        -- An unexplored internal injury must not turn into a diagnostic body
        -- marker just because its exact position is available in simulation.
        if not M.catalog[w.kind].internal or known then
            status.injured=true
            local rate=M.bleedRate(w,M.runtimeFor(self.character).pressure==w.id,state)
            status.bleeding=status.bleeding or (not M.catalog[w.kind].internal and rate>.01)
            status.critical=status.critical or M.Anatomy.critical(self.character,state,w)
            status.dressed=status.dressed or w.dressing.kind~="none"
            status.infection=status.infection or (known and (w.infection>.25 or (w.abscess or 0)>.1))
            status.bone=status.bone or M.catalog[w.kind].orthopedic==true
        end
    end
    return status
end

function Mini:openHealth(part)
    local window=getPlayerInfoPanel(self.playerNum)
    -- The character window may predate our hooks. Use its native tab reference
    -- directly rather than a second reference populated only during creation.
    if not window or not window.healthView then return false end
    if part~=nil then window.healthView:focusRegion(part) end
    window.panel:activateView(xpSystemText.health)
    window:setVisible(true); window:bringToTop()
    return true
end

function Mini:settingsMenu(context)
    context:addOption(self.settings.locked and getText("UI_SM_491") or getText("UI_SM_234"),self,
        function(panel) panel:setPreference("locked",not panel.settings.locked) end)
    local sizeOption=context:addOption(getText("UI_SM_305"))
    local sizes=ISContextMenu:getNew(context); context:addSubMenu(sizeOption,sizes)
    for _,key in ipairs({"tiny","small","medium","large","xl","xxl","xxxl"}) do
        sizes:addOption(M.sizeName(key)..(self.settings.size==key and getText("UI_SM_006") or ""),self,Mini.setPreference,"size",key)
    end
    local selectedOpacity=M.clamp(tonumber(self.settings.opacity) or .6,0,1)
    local opacityOption=context:addOption(getText("UI_SM_BackgroundOpacity")..string.format(" (%.0f%%)",selectedOpacity*100))
    local opacity=ISContextMenu:getNew(context); context:addSubMenu(opacityOption,opacity)
    for _,value in ipairs({0,.20,.40,.60,.80,1}) do
        local current=math.abs(selectedOpacity-value)<.001
        opacity:addOption(string.format("%.0f%%",value*100)..(current and getText("UI_SM_006") or ""),self,Mini.setPreference,"opacity",value)
    end
    context:addOption(getText("UI_SM_292"),self,Mini.openHealth,self.selected)
end

function Mini:settingsRect()
    return 2,2,self.header-4,self.header-4
end
function Mini:overSettings(x,y)
    local gx,gy,w,h=self:settingsRect()
    return self.hovering and not self.dragging and x>=gx and x<gx+w and y>=gy and y<gy+h
end
function Mini:closeRect()
    return self.width-self.header+2,2,self.header-4,self.header-4
end
function Mini:overClose(x,y)
    local gx,gy,w,h=self:closeRect()
    return self.hovering and not self.dragging and x>=gx and x<gx+w and y>=gy and y<gy+h
end
function Mini:openSettings()
    self:hideInfo()
    local context=ISContextMenu.get(self.playerNum,self:getAbsoluteX()+2,self:getAbsoluteY()+self.header)
    self:settingsMenu(context)
end

function Mini:openTreatmentMenu(x,y)
    self:hideInfo()
    local context=ISContextMenu.get(self.playerNum,self:getAbsoluteX()+x,self:getAbsoluteY()+y)
    local part=self:partAt(x,y)
    if part~=nil then
        self.selected=part
        local state=M.state(self.character)
        M.Clinic.addColdPackOption(context,self.character,self.character,part)
        for _,w in ipairs(M.onPart(state,part)) do
            local known=state.examined[w.id]~=nil
            local label=(M.catalog[w.kind].internal and not known) and getText("UI_SM_138") or M.woundLabel(state,w)
            if not known or M.hasMenuTreatments(self.character,w) then
                local option=context:addOption(label)
                option.iconTexture=getTexture(M.catalog[w.kind].internal and not known and M.P.actionIcons.examine or M.P.injuryIcons[w.kind])
                local sub=ISContextMenu:getNew(context); context:addSubMenu(option,sub)
                if M.catalog[w.kind].internal and not known then
                    sub:addOption(getText("UI_SM_135"),self.character,M.queue,w.id,"examine",false).iconTexture=getTexture(M.P.actionIcons.examine)
                else M.addTreatmentMenus(sub,self.character,w) end
            end
        end
    end
    context:addOption(getText("UI_SM_292"),self,Mini.openHealth,part)
    return true
end
function Mini:onRightMouseUp(x,y) return self:openTreatmentMenu(x,y) end
function Mini:onRightMouseDown(x,y) return true end

function Mini:onMouseDown(x,y)
    self.treatmentPressed=nil
    if self:overClose(x,y) then
        self.closePressed=true;self:hideInfo();return true
    end
    -- Handle the gear before header dragging, including when position-locked.
    if self:overSettings(x,y) then
        self.settingsPressed=true;self:hideInfo();return true
    end
    if y<=self.header then
        if not self.settings.locked then
            self.dragging=true; self:setCapture(true); self:bringToTop()
        end
    elseif y>=self.bodyY and y<=self.bodyY+self.bodyH then
        self.selected=self:partAt(x,y);self.treatmentPressed=self.selected
    end
    return true
end

function Mini:onMouseMove(dx,dy)
    if self.dragging then
        self:setX(self.x+dx); self:setY(self.y+dy); self:keepOnScreen()
    else self.hovering=true;self.hoverPart=self:partAt(self:getMouseX(),self:getMouseY()) end
    return true
end
function Mini:onMouseMoveOutside(dx,dy)
    self.hoverPart=nil;self.hovering=false;self:hideInfo()
    if self.dragging then self:onMouseMove(dx,dy); return true end
    return false
end
function Mini:onMouseUp(x,y)
    if self.closePressed then
        self.closePressed=nil
        if self:overClose(x,y) then self.settings.hidden=true;Mini.sync(self.character) end
        return true
    end
    if self.settingsPressed then
        self.settingsPressed=nil
        if self:overSettings(x,y) then self:openSettings() end
        return true
    end
    if self.dragging then self.dragging=false; self:setCapture(false); self:keepOnScreen() end
    if self.treatmentPressed~=nil then
        local part=self.treatmentPressed;self.treatmentPressed=nil
        if self:partAt(x,y)==part then self:openTreatmentMenu(x,y) end
    end
    return true
end
function Mini:onMouseUpOutside(x,y)
    if self.closePressed then self.closePressed=nil;return true end
    if self.settingsPressed then self.settingsPressed=nil;return true end
    if self.treatmentPressed~=nil then self.treatmentPressed=nil;return true end
    if not self.dragging then return false end
    self.dragging=false; self:setCapture(false); self:keepOnScreen()
    return true
end
function Mini:onMouseDoubleClick(x,y)
    local part=self:partAt(x,y)
    if part~=nil then self.selected=part; self:openHealth(part) end
    return true
end

function Mini:hideInfo()
    if self.info then self.info:removeFromUIManager();self.info=nil end
end
function Mini:infoLines()
    local state=M.state(self.character);local lines,styles={},{};local part=self.hoverPart
    if part~=nil then
        lines[#lines+1]=M.partNames[part+1]
        local wounds=M.onPart(state,part)
        if wounds[1] and M.tourniquet(state,wounds[1]) then lines[#lines+1]=getText("UI_SM_474") end
        local stiffness=self.character:getBodyDamage():getBodyParts():get(part):getStiffness()
        if stiffness>=5 then lines[#lines+1]=getText(stiffness<20 and "IGUI_health_MinorStiffness" or "IGUI_health_Stiffness") end
        for _,w in ipairs(M.Anatomy.wounds(state,part)) do
            lines[#lines+1]=""
            lines[#lines+1]=M.WoundSummary.title(w,state)
            local _,color=M.WoundSummary.dressingStatus(w);styles[#lines]=color
            for _,text in ipairs(M.WoundSummary.consolidated(self.character,state,w)) do lines[#lines+1]=text end
        end
    else
        for _,entry in ipairs({{getText("UI_SM_Health"),M.Native.health(self.character:getBodyDamage())},
            {getText("UI_SM_Blood"),state.blood},{getText("UI_SM_337"),state.cells}}) do
            lines[#lines+1]=string.format("%s: %.0f%%",entry[1],entry[2])
        end
        if M.WoundSummary.antibioticActive(state) then
            lines[#lines+1]=getText("UI_SM_036")
        end
        local warning=M.urgent(state,true)
        if warning then lines[#lines+1]="";lines[#lines+1]=warning end
    end
    local action=M.runtimeFor(self.character).action
    local target=action and M.find(state,action.id)
    if action and (part==nil or (target and target.part==part)) then
        lines[#lines+1]="";lines[#lines+1]=M.treatmentLabel(action.key,target)
    end
    return lines,styles
end
function Mini:infoRows()
    local rows={}
    local lines,styles=self:infoLines()
    for index,text in ipairs(lines) do
        if text=="" then rows[#rows+1]={text="",color=M.WoundSummary.labelColor,indent=0,gap=0}
        else
            for _,row in ipairs(M.WoundSummary.display(text,380,styles[index])) do rows[#rows+1]=row end
        end
    end
    return rows
end
function Mini:updateInfo()
    if not self.hovering or self.dragging or self:overSettings(self:getMouseX(),self:getMouseY()) then self:hideInfo();return end
    if not self.info then
        self.info=ISToolTip:new();self.info:initialise();self.info.owner=self
        self.info.maxLineWidth=400
        self.info:setVisible(true);self.info:setAlwaysOnTop(true);self.info:addToUIManager()
    end
    local lines={}
    for _,row in ipairs(self:infoRows()) do
        local c=row.color
        local label=""
        if row.label then
            local lc=row.labelColor
            label=string.format("<RGB:%.2f,%.2f,%.2f> ",lc[1],lc[2],lc[3])..row.label
        end
        lines[#lines+1]=label..string.format("<RGB:%.2f,%.2f,%.2f> ",c[1],c[2],c[3])..(not row.label and row.indent>0 and "  " or "")..row.text
    end
    self.info.description=table.concat(lines," <LINE> ")
end
function Mini:update()
    ISPanel.update(self)
    if not M.enabled or not M.option("MiniHealth") or self.character:isDead() then self:hideInfo();self:setVisible(false);return end
    self:keepOnScreen();self:updateInfo()
end

function Mini:symbol(kind,x,y,a)
    local c=colours[kind]
    if kind=="infection" then
        self:drawRect(x-4,y-1,8,2,a,c[1],c[2],c[3]); self:drawRect(x-1,y-4,2,8,a,c[1],c[2],c[3])
    else
        self:drawLine2(x-4,y-3,x+4,y+3,a,c[1],c[2],c[3]); self:drawLine2(x-4,y+3,x+4,y-3,a,c[1],c[2],c[3])
    end
end
function Mini:bar(value,x,c,critical)
    local a=self.drawAlpha*(critical and self:pulse() or 1)
    local y=self.bodyY+5;local height=self.bodyH-10
    self:drawRect(x,y,5,height,.18*self.drawAlpha,.1,.1,.1)
    local fill=height*M.clamp(value/100,0,1)
    self:drawRect(x,y+height-fill,5,fill,a,c[1],c[2],c[3])
end
function Mini:prerender()
    local state=M.state(self.character)
    local backgroundAlpha=M.clamp(tonumber(self.settings.opacity) or .6,0,1)
    -- Background opacity is independent of the figure and warning indicators:
    -- 0% preserves a clear background without making injuries invisible.
    self.drawAlpha=1
    local a=self.drawAlpha
    if backgroundAlpha>0 then self:drawRect(0,self.header,self.width,self.height-self.header,backgroundAlpha,.04,.05,.05) end
    if self.hovering or self.dragging then
        self:drawRect(0,0,self.width,self.header,.16*a,.04,.05,.05)
    end
    if self.hovering and not self.dragging then
        local cx,cy,cw,ch=self:closeRect()
        if self:overClose(self:getMouseX(),self:getMouseY()) then self:drawRect(cx,cy,cw,ch,.35*a,.22,.30,.29) end
        self:drawTextureScaled(getTexture("media/ui/inventoryPanes/Button_Close.png"),cx+2,cy+2,cw-4,ch-4,
            a,.9,.94,.92)
        local gx,gy,w,h=self:settingsRect()
        if self:overSettings(self:getMouseX(),self:getMouseY()) then
            self:drawRect(gx,gy,w,h,.35*a,.22,.30,.29)
        end
        self:drawTextureScaled(getTexture("media/ui/inventoryPanes/Button_Gear.png"),gx+3,gy+3,w-6,h-6,
            a,.9,.94,.92)
    end
    local health=M.Native.health(self.character:getBodyDamage())
    self:bar(health,4,health<30 and colours.blood or {.55,.9,.62},health<30)
    self:bar(state.blood,self.width-22,colours.blood,state.blood<35)
    self:bar(state.cells,self.width-10,{.95,.56,.26},state.cells<30)
    self:drawArtwork(self.outlineHiRes,0,0,a,.8,.86,.83)
    local statuses={} -- Reused within this draw only; the next draw reads fresh state.
    for _,bp in ipairs(self.figure.bps) do
        local part=bp.bodyPart:getIndex();local status=self:regionStatus(part,state)
        statuses[part]=status
        if status.injured or part==self.hoverPart then
            local c=status.critical and colours.blood or (status.infection and colours.infection or (status.bone and colours.bone or (status.bleeding and colours.blood or (status.strain and (status.minorStrain and {1,.58,0} or {.89,.28,.28}) or colours.normal))))
            local alpha=status.critical and a*self:pulse() or a*.55
            if part==self.hoverPart then alpha=math.max(alpha,a*.65) end
            self:drawArtwork(bp.hires,0,0,alpha,c[1],c[2],c[3])
        end
    end
    M.Anatomy.overlays(self.figure)
    M.Anatomy.drawCounts(self,state,self.figure,self.bodyX,self.bodyY,self.scale,a)
    -- Preserve the infection indicator when a critical red mask takes priority.
    -- Fractures already have their blue body-part tint; drawing a second X
    -- obscures the wrap and can appear detached from the figure.
    for _,bp in ipairs(self.figure.bps) do
        local status=statuses[bp.bodyPart:getIndex()]
        local x=self.bodyX+bp.centerX*self.scale;local y=self.bodyY+bp.centerY*self.scale
        if status.infection then self:symbol("infection",x-4,y,a) end
    end
end

function Mini.toggle(player)
    if not player or not player:isLocalPlayer() or not M.option("MiniHealth") then return end
    local data=player:getModData()
    data.SM_MiniHealthPreferences=data.SM_MiniHealthPreferences or {size="large",opacity=.6,locked=false}
    local settings=data.SM_MiniHealthPreferences
    settings.hidden=not settings.hidden
    Mini.sync(player)
end

function Mini.sync(player)
    if not player:isLocalPlayer() then return end
    local index=player:getPlayerNum(); local panel=Mini.instances[index]
    local preferences=player:getModData().SM_MiniHealthPreferences
    local wanted=M.enabled and M.option("MiniHealth") and not player:isDead() and not (preferences and preferences.hidden)
    if panel and (not wanted or panel.character~=player) then
        panel:hideInfo();panel:removeFromUIManager(); Mini.instances[index]=nil; panel=nil
    end
    if wanted and not panel then
        panel=Mini:new(player); panel:initialise(); panel:addToUIManager(); panel:keepOnScreen()
        Mini.instances[index]=panel
    end
end
return M
