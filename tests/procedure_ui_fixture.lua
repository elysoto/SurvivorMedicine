-- Detached UI adapter: run shipping UI/input/action Lua without launching a save.
-- Draw calls are captured for layout inspection; native window chrome is mocked.
local M=SurvivorMedicine
SM_UI_COMMANDS={}; SM_UI_SPEED=1; SM_UI_MS=1000; SM_UI_FONT=16; SM_UI_SCREEN_W=1280; SM_UI_SCREEN_H=720
local function record(self,kind,data)
    data.kind=kind
    local x,y=0,0
    if self.owner then
        local node=self
        while node do x=x+(node.x or 0);y=y+(node.y or 0);node=node.parent end
    end
    if not data.screenSpace then
        data.x=data.x+x;data.y=data.y+y
        if data.x2 then data.x2=data.x2+x;data.y2=data.y2+y end
        local scroll=self.scrollY or 0
        data.y=data.y+scroll
        if data.y2 then data.y2=data.y2+scroll end
    end
    if self.stencil then
        data.clip={x+self.stencil[1],y+self.stencil[2],self.stencil[3],self.stencil[4]}
    end
    SM_UI_COMMANDS[#SM_UI_COMMANDS+1]=data
end
ISPanel=ISBaseObject:derive('SMFixturePanel')
function ISPanel:new(x,y,w,h)
    local o={x=x,y=y,width=w,height=h}; setmetatable(o,self); self.__index=self; return o
end
function getTexture(path) return path end
function ISPanel:drawTextureScaled(texture,x,y,w,h,a,r,g,b) record(self,'image',{source=texture,x=x,y=y,w=w,h=h,a=a,r=r,g=g,b=b}) end
function ISPanel:drawTextureAllPoint(texture,x1,y1,x2,y2,x3,y3,x4,y4,r,g,b,a)
    local dx,dy=x2-x1,y2-y1;local width=math.sqrt(dx*dx+dy*dy)
    local height=math.sqrt((x4-x1)^2+(y4-y1)^2)
    local angle=math.acos(SurvivorMedicine.clamp(dx/width,-1,1))*(dy<0 and -1 or 1)
    local cx,cy=(x1+x2+x3+x4)/4,(y1+y2+y3+y4)/4
    record(self,'image',{source=texture,x=cx-width/2,y=cy-height/2,w=width,h=height,angle=angle,a=a,r=r,g=g,b=b,screenSpace=true,
        qx1=x1,qy1=y1,qx2=x2,qy2=y2,qx3=x3,qy3=y3,qx4=x4,qy4=y4})
end
function ISPanel:drawSubTexture(texture,sx,sy,sw,sh,x,y,w,h,a,r,g,b)
    record(self,'image',{source=texture,sx=sx,sy=sy,sw=sw,sh=sh,x=x,y=y,w=w,h=h,a=a,r=r,g=g,b=b})
end
function ISPanel:setX(x) self.x=x end
function ISPanel:setY(y) self.y=y end
function ISPanel:setWidth(w) self.width=w end
function ISPanel:setHeight(h) self.height=h end
function ISPanel:initialise() end
function ISPanel:createChildren() end
function ISPanel:addChild(c) self.children=self.children or {}; self.children[#self.children+1]=c; c.parent=self end
function ISPanel:setWantKeyEvents() end
function ISPanel:setWantMouseEvents(want) self.wantMouseEvents=want end
function ISPanel:setVisible(visible) self.visible=visible end
function ISPanel:removeFromUIManager() self.removed=true end
function ISPanel:addToUIManager() self:createChildren() end
function ISPanel:addScrollBars() end
function ISPanel:getScrollHeight() return self.scrollHeight or 0 end
function ISPanel:setScrollHeight(h) self.scrollHeight=h end
function ISPanel:getAbsoluteX() return self.x+(self.parent and self.parent:getAbsoluteX() or 0) end
function ISPanel:getAbsoluteY() return self.y+(self.parent and self.parent:getAbsoluteY() or 0) end
function ISPanel:getXScroll() return self.scrollX or 0 end
function ISPanel:getYScroll() return self.scrollY or 0 end
function ISPanel:setYScroll(y) self.scrollY=y end
function ISPanel:setStencilRect(x,y,w,h) self.stencil={x,y,w,h} end
function ISPanel:clearStencilRect() self.stencil=nil end
function ISPanel:setCapture(c) self.captured=c end
function ISPanel:getMouseX() return self.mx or 0 end
function ISPanel:getMouseY() return self.my or 0 end
function ISPanel:update() end
function ISPanel:drawRect(x,y,w,h,a,r,g,b) record(self,'rect',{x=x,y=y,w=w,h=h,a=a,r=r,g=g,b=b}) end
function ISPanel:drawLine2(x,y,x2,y2,a,r,g,b) record(self,'line',{x=x,y=y,x2=x2,y2=y2,a=a,r=r,g=g,b=b}) end
function ISPanel:drawLine(texture,x,y,x2,y2,thickness,a,r,g,b) record(self,'line',{x=x,y=y,x2=x2,y2=y2,a=a,r=r,g=g,b=b,thickness=thickness}) end
function ISPanel:drawText(t,x,y,r,g,b,a,f) record(self,'text',{text=tostring(t),x=x,y=y,r=r,g=g,b=b,a=a,font=tostring(f),align='left'}) end
function ISPanel:drawTextCentre(t,x,y,r,g,b,a,f) record(self,'text',{text=tostring(t),x=x,y=y,r=r,g=g,b=b,a=a,font=tostring(f),align='centre'}) end
function ISPanel:drawTextRight(t,x,y,r,g,b,a,f) record(self,'text',{text=tostring(t),x=x,y=y,r=r,g=g,b=b,a=a,font=tostring(f),align='right'}) end
function ISPanel:prerender()
    if self.background==false then return end
    local c=self.backgroundColor or {r=.07,g=.08,b=.09,a=1}
    self:drawRect(0,0,self.width,self.height,c.a,c.r,c.g,c.b)
end
ISCollapsableWindow=ISPanel:derive('SMFixtureWindow')
function ISCollapsableWindow:createChildren() self.collapseButton={setVisible=function() end} end
ISButton=ISPanel:derive('SMFixtureButton')
function ISButton:new(x,y,w,h,title,target,callback)
    local o=ISPanel.new(self,x,y,w,h); o.title=title; o.target=target; o.callback=callback
    o.backgroundColor={r=0,g=0,b=0,a=1};o.borderColor={r=.7,g=.7,b=.7,a=1}
    return o
end
function ISButton:setTitle(title) self.title=title end
function ISButton:prerender()
    ISPanel.prerender(self)
    if self.borderColor then
        local c=self.borderColor
        self:drawRect(0,0,self.width,1,c.a,c.r,c.g,c.b)
        self:drawRect(0,self.height-1,self.width,1,c.a,c.r,c.g,c.b)
        self:drawRect(0,0,1,self.height,c.a,c.r,c.g,c.b)
        self:drawRect(self.width-1,0,1,self.height,c.a,c.r,c.g,c.b)
    end
    self:drawTextCentre(self.title or "",self.width/2,(self.height-getTextManager():getFontHeight(UIFont.Small))/2,.9,.92,.9,1,UIFont.Small)
end
ISPanelJoypad=ISPanel:derive('SMFixtureJoypadPanel')
ISScrollingListBox=ISPanel:derive('SMFixtureList')
function ISScrollingListBox:new(x,y,w,h)
    local o=ISPanel.new(self,x,y,w,h); o.items={}; o.selected=1; return o
end
function ISScrollingListBox:clear() self.items={} end
function ISScrollingListBox:addItem(text,item)
    local row={text=text,item=item,itemindex=#self.items+1}; self.items[#self.items+1]=row; return row
end
function ISPanel:setWidthAndParentWidth(w) self.width=w end
function ISPanel:setHeightAndParentHeight(h) self.height=h end
UIManager={getSpeedControls=function() return {getCurrentGameSpeed=function() return SM_UI_SPEED end} end}
function setGameSpeed(n) SM_UI_SPEED=n end
function getTimestampMs() return SM_UI_MS end
function getCore() return {getScreenWidth=function() return SM_UI_SCREEN_W end,getScreenHeight=function() return SM_UI_SCREEN_H end} end
function getTextManager() return {getFontHeight=function() return SM_UI_FONT end,
    MeasureStringX=function(self,font,s) return #s*SM_UI_FONT*.53 end} end
Keyboard={KEY_ESCAPE=1,KEY_SPACE=57}; CharacterActionAnims={Bandage='Bandage'}
ISHealthPanel={getBandageType=function() return 'Hand' end}
ISTimedActionQueue={getTimedActionQueue=function(player) return {character=player,queue={},resetQueue=function() end,onCompleted=function() end,indexOf=function() return -1 end,removeFromQueue=function() end} end,add=function(a) SM_UI_QUEUED=a end}
ISLogSystem={logAction=function() end}
function SM_UI_PLAYER(kind,supportId)
    local list={}; local container={}
    local ids={'Base.Scalpel','Base.Tweezers','Base.SutureNeedleHolder','Base.SutureNeedle','Base.SutureNeedle',
        'Base.Disinfectant','Base.Bandage','Base.Bandage','Base.Bandage','Base.Bandage',supportId or 'Base.Splint','Base.Needle','Base.Thread','Base.Screwdriver'}
    function container:getContainingItem() return nil end
    function container:getItems() return {size=function() return #list end,get=function(self,i) return list[i+1] end} end
    function container:contains(item) for _,v in ipairs(list) do if v==item then return true end end return false end
    function container:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i); return end end end
    for _,id in ipairs(ids) do
        list[#list+1]={getModData=function(self) self.data=self.data or {}; return self.data end,getFullType=function() return id end,getTex=function() return "texture:"..id end,getDisplayName=function() return id end,getType=function() return string.sub(id,6) end,isEquipped=function() return false end,
            getFluidContainer=function(self)
                if self:getFullType()~='Base.Disinfectant' then return nil end
                self.fluid=self.fluid or {amount=.5,contains=function() return true end,getAmount=function(f) return f.amount end,adjustAmount=function(f,a) f.amount=a end}
                return self.fluid
            end,getContainer=function() return container end,UseAndSync=function(self) container:Remove(self) end}
    end
    local data={}
    SM_UI_DESCRIPTOR=(SM_UI_DESCRIPTOR or 0)+1;local descriptor=SM_UI_DESCRIPTOR
    local p={getDescriptor=function() return {getID=function() return descriptor end} end,getModData=function() return data end,getPlayerNum=function() return 0 end,
        getInventory=function() return container end,getPerkLevel=function() return 4 end,isDead=function() return false end,
        getX=function() return 0 end,getY=function() return 0 end,getZ=function() return 0 end,
        getCurrentSquare=function() return {getLightLevel=function() return .8 end} end,
        getStats=function() return {get=function() return .1 end} end,isEquippedClothing=function() return false end,
        isSitOnGround=function() return false end,reportEvent=function() end,setMetabolicTarget=function() end,setIsFarming=function() end,
        isLocalPlayer=function() return true end,isFemale=function() return false end,
        getEmitter=function() return {playSound=function() return 1 end,setVolume=function() end} end,
        Say=function() end}
 function p:getTimedActionToRetrigger() return self.retrigger end
 function p:setTimedActionToRetrigger(action) self.retrigger=action end
 function p:isAuthorizedHandToHandAction() return self.handToHandAuthorized~=false end
 function p:setAuthorizedHandToHandAction(value) self.handToHandAuthorized=value end
    function p:getCharacterActions() return {isEmpty=function() return true end,size=function() return 0 end,contains=function() return false end} end
    function p:getBodyDamage() return {getPainReduction=function() return 0 end,getHealth=function() return 100 end,
        getBodyParts=function() return {get=function(self,i) return {getIndex=function() return i end,getType=function() return BodyPartType.FromIndex(i) end,setBandaged=function() end} end} end} end
    M.runtime[0]=nil
    local w=M.add(M.state(p),kind or 'cut',0,1,0,{retained=true})
    return p,w
end
function SM_UI_ACTION(player,w,key)
    local a=M.Action:new(player,w.id,key)
    a.action={setActionAnim=function() end,setOverrideHandModelsObject=function() end,setAnimVariable=function() end,
        setJobDelta=function() end,forceStop=function() a:stop() end,
        forceComplete=function() a:complete(); a:perform() end}
    a:start()
    return a
end
-- Advance the action's playback clock just far enough for its next automatic
-- milestone, then let the action commit it exactly as it does in game.
function SM_UI_MILESTONE(a)
    local target=(a.autoCompleted+1)/a.autoPlan.total
    SM_UI_MS=SM_UI_MS+math.ceil(math.max(0,target*a.autoDuration-a.autoElapsed)*1000)+1
    local before=a.autoCompleted;a:update()
    return a.autoCompleted>before
end
function SM_UI_SNAPSHOT(key,kind,font,width,height,phase)
    SM_UI_FONT=font; SM_UI_SCREEN_W=width; SM_UI_SCREEN_H=height; SM_UI_SPEED=1
    local player,w=SM_UI_PLAYER(kind)
    if key=='debride' and kind=='burn' then
        w.deadTissue=.4
        if phase and string.sub(phase,1,5)=='part-' then
            w.part=tonumber(string.sub(phase,6)) or 0
        end
    end
    if key=='reduce' and phase and string.sub(phase,1,6)=='joint-' then
        w.part=({shoulder=4,elbow=2,wrist=0,hip=11,knee=13,ankle=15})[string.sub(phase,7)]
    end
    if phase=='glass' or phase=='glass-turn' or phase=='glass-last' or phase=='glass-red' then w.debris=true end
    if phase and string.sub(phase,1,6)=='shape-' then
        if phase=='shape-linear' then w.id=3 end
        if phase=='shape-curved' then w.id=1 end
        if phase=='shape-ragged' then w.id=2 end
        if kind=='bite' and key=='close' then
            w.part=8;w.retained=false;w.contamination=0;w.created=M.now();M.state(player).examined[w.id]=M.now()
        end
        if key=='debride' then w.deadTissue=.4 end
    end
    if key=='clean' then w.contamination=.8 end
    if key=='drain' then w.abscess=.5 end
    if key=='debride' and phase=='infected' then w.infection=.6 end
    if key=='debride' and phase=='inflamed' then w.infection=.15 end
    if key=='repair' or key=='close' then w.stages.control=true; w.stages.explore=true end
    if key=='close' then w.stages.repair=true end
    if key=='explore' then w.stages.control=true end
    SM_UI_ACTIVE=SM_UI_ACTION(player,w,key)
    local g=SM_UI_ACTIVE.game
    if key=='debride' and kind=='burn' and (phase=='burn-partial' or phase=='burn-finished') then
        local count=phase=='burn-finished' and #g.logic.burn.pieces or 3
        for i=1,count do g.logic.burn.pieces[i].removed=true;g.logic.burn.pieces[i].removedAt=-1 end
        if phase=='burn-finished' then g.logic.burn.finished=true end
    end
    if phase=='forged-forceps' or phase=='needle-holder' then
        local id=phase=='forged-forceps' and 'Base.Forceps_Forged' or 'Base.SutureNeedleHolder'
        SM_UI_ACTIVE.plan={{group='forceps',item={getFullType=function() return id end}}}
    end
    if phase=='straight-needle' then
        -- Select the real needle/thread supply route before drawing or payment.
        local items=player:getInventory():getItems()
        for i=items:size()-1,0,-1 do
            local item=items:get(i)
            if item:getFullType()=='Base.SutureNeedle' then player:getInventory():Remove(item) end
        end
        SM_UI_ACTIVE.plan=SurvivorMedicine.T.plan(player,key,g.work)
        assert(SM_UI_ACTIVE.plan and SM_UI_ACTIVE.plan.sutureMethod=='needle')
    end
    -- Review images use window-local coordinates, not the desktop placement.
    g:setX(0);g:setY(0)
    if phase=='last' or phase=='glass-last' then
        for i=1,g.work.total-1 do g.work.units[i]={quality=.8} end
        g.logic:reset()
    elseif phase=='midway' then
        -- Pose the first unit halfway through its illustration.
        SM_UI_ACTIVE.autoProgress=.5/SM_UI_ACTIVE.autoPlan.total
        g:update()
    elseif phase=='bullet-short' or phase=='bullet-long' then
        for seed=1,100 do
            g.work.seed=seed;g.logic:reset()
            local a,b=g.logic.points[1],g.logic.points[2]
            local length=math.sqrt((b.x-a.x)^2+(b.y-a.y)^2)
            if (phase=='bullet-short' and length<.34) or (phase=='bullet-long' and length>.39) then break end
        end
    elseif phase=='variant' then g.work.seed=g.work.seed+1;g.logic:reset()
    end
    SM_UI_COMMANDS={}; g:prerender(); g.field:prerender(); g.stats:prerender()
    return {width=g.width,height=g.height,commands=SM_UI_COMMANDS}
end
function SM_UI_CHECKS()
    local rows={}
    local function test(name,fn)
        local ok,err=pcall(fn); rows[#rows+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
    end
    test('tissue repair window switches from vessel control to tissue repair at its milestone',function()
        local p,w=SM_UI_PLAYER('gunshot')
        local a=SM_UI_ACTION(p,w,'repair');local g=a.game
        assert(g and g.work.kind=='control' and g.logic.work==g.work)
        while a.work.kind=='control' do assert(SM_UI_MILESTONE(a)) end
        assert(g.work.kind=='repair' and g.logic.work==g.work and not g.logic.done)
        assert(w.stages.control and not w.stages.repair and not a.committed)
        g:prerender();g.field:prerender();g.stats:prerender()
        a:forceStop()
    end)
    test('irrigation draws every dirt shape even in the scaled view',function()
        local p,w=SM_UI_PLAYER('deep');w.contamination=.8
        local a=SM_UI_ACTION(p,w,'clean');local l=a.game.logic;local f=a.game.field
        f.view={scale=.75,x=.5,y=.5}
        for kind=1,3 do
            l.cleanDebris[1].kind=kind;SM_UI_COMMANDS={};f:dirtPiece(l,1)
            local lines=0;for _,cmd in ipairs(SM_UI_COMMANDS) do if cmd.kind=='line' then lines=lines+1 end end
            assert(lines>5,'dirt shape '..kind..' must draw its filled silhouette')
        end
        a:forceStop()
    end)
    test('burn cleaning uses the selected arm burn footprint rather than an oval wound',function()
        local p,w=SM_UI_PLAYER('burn');w.part=2;w.contamination=.8
        local a=SM_UI_ACTION(p,w,'clean');local l=a.game.logic;local f=a.game.field
        assert(l.cleanBurn and l.work.cleanBurnPart==2 and not f:controlView())
        for _,point in ipairs(l.points) do assert(M.BurnCutting.contains(l.cleanBurn,point)) end
        SM_UI_COMMANDS={};f:prerender();local raw,oval=false,false
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            if cmd.kind=='image' and string.find(tostring(cmd.source),'ProcedureBurn/arm_raw.png',1,true) then raw=true end
            if cmd.kind=='image' and string.find(tostring(cmd.source),'ProcedureWounds/surface_',1,true) then oval=true end
        end
        assert(raw and not oval,'burn cleaning must draw the arm burn artwork')
        a:forceStop()
    end)
    test('other wounds use cut-strip debridement and existing work keeps its checkpoints',function()
        local p,w=SM_UI_PLAYER('deep');w.deadTissue=.4
        local a=SM_UI_ACTION(p,w,'debride')
        assert(a.game and not a.work.burnCut and a.work.tissueCut and a.game.logic.burn and a.work.total==1)
        a:forceStop()
        local old={kind='debride',total=6,units={.8},paid={cloth=1},faults={},seed=8}
        w.procedures.debride=old
        assert(M.P.work(w,'debride')==old and not old.tissueCut and #old.units==1 and old.paid.cloth==1)
    end)
    test('burn scalpel scales from the cutting tip without changing ordinary debridement',function()
        local p,w=SM_UI_PLAYER('burn');w.deadTissue=.4
        local a=SM_UI_ACTION(p,w,'debride');local f=a.game.field
        local function extent(work)
            SM_UI_COMMANDS={};f:instrument({tip={x=.5,y=.5},work=work},'debride')
            local minX,maxX,minY,maxY=math.huge,-math.huge,math.huge,-math.huge
            for _,cmd in ipairs(SM_UI_COMMANDS) do
                if cmd.kind=='line' then
                    minX=math.min(minX,cmd.x,cmd.x2);maxX=math.max(maxX,cmd.x,cmd.x2)
                    minY=math.min(minY,cmd.y,cmd.y2);maxY=math.max(maxY,cmd.y,cmd.y2)
                elseif cmd.kind=='rect' then
                    minX=math.min(minX,cmd.x);maxX=math.max(maxX,cmd.x+cmd.w)
                    minY=math.min(minY,cmd.y);maxY=math.max(maxY,cmd.y+cmd.h)
                elseif cmd.kind=='image' then
                    local cx,cy=cmd.x+cmd.w/2,cmd.y+cmd.h/2
                    local c,s=math.abs(math.cos(cmd.angle or 0)),math.abs(math.sin(cmd.angle or 0))
                    local ex,ey=(cmd.w*c+cmd.h*s)/2,(cmd.w*s+cmd.h*c)/2
                    minX=math.min(minX,cx-ex);maxX=math.max(maxX,cx+ex)
                    minY=math.min(minY,cy-ey);maxY=math.max(maxY,cy+ey)
                end
            end
            return math.sqrt((maxX-minX)^2+(maxY-minY)^2)
        end
        local ordinary=extent({});local burn=extent({burnCut=true})
        assert(burn>ordinary*2.2 and burn<ordinary*2.8,'burn scalpel should be about 2.5 times larger')
        a:forceStop()
    end)
    test('stitch zoom keeps the wound registered to the body artwork',function()
        local p,w=SM_UI_PLAYER('cut');local a=SM_UI_ACTION(p,w,'close')
        local f=a.game.field;local wound=f:controlView();local body=f.sutureBodyCamera
        assert(body and wound and body.scale>1)
        for _,q in ipairs(a.game.logic.points) do
            local bodyX=(.5+(q.x-.5)*.5-body.x)*body.scale+.5
            local bodyY=(.5+(q.y-.5)*.5-body.y)*body.scale+.43
            local woundX=(q.x-wound.x)*wound.scale+.5
            local woundY=(q.y-wound.y)*wound.scale+.43
            assert(math.abs(bodyX-woundX)<.00001 and math.abs(bodyY-woundY)<.00001)
        end
        a:forceStop()
    end)
    test('forged tweezers support extraction packing and hygiene without substituting for vessel forceps',function()
        local p,w=SM_UI_PLAYER('gunshot','Base.Tweezers_Forged')
        local c=p:getInventory();local items=c:getItems();local forged
        for i=items:size()-1,0,-1 do
            local item=items:get(i);local id=item:getFullType()
            if id=='Base.Tweezers' or id=='Base.SutureNeedleHolder' then c:Remove(item)
            elseif id=='Base.Tweezers_Forged' then forged=item end
        end
        local plan=M.T.plan(p,'extract')
        assert(plan,'forged tweezers rejected for extraction')
        assert(M.T.plan(p,'packing') and not M.T.plan(p,'control'))
        assert(not M.S.preparable(forged))
        assert(M.T.consume(plan,'forged-test') and forged:getContainer()==c)
        local a=SM_UI_ACTION(p,w,'extract')
        local g=a.game;local drewTweezers=false
        g.field.tweezers=function() drewTweezers=true end
        g.field:extractionTool(g.logic)
        SM_UI_COMMANDS={};g:prerender()
        local correctIcon=false
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            if cmd.source=='Item_Tweezers_Forged' then correctIcon=true end
        end
        a:forceStop()
        assert(drewTweezers and correctIcon,'forged tweezers drawn as another instrument')
    end)
    test('fracture support art follows selected and consumed item across all supported IDs',function()
        local kinds={['Base.Splint']='splint',['Base.Plank']='plank',
            ['Base.TreeBranch2']='branch',['Base.TreeBranch']='branch',
            ['Base.WoodenStick2']='stick',['Base.WoodenStick']='stick'}
        for id,kind in pairs(kinds) do
            local p,w=SM_UI_PLAYER('fracture',id)
            local a=SM_UI_ACTION(p,w,'support')
            assert(a.game.field:fractureSupport()==kind)
            for i=1,3 do assert(SM_UI_MILESTONE(a)) end
            assert(a.work.supportType==id and a.game.field:fractureSupport()==kind)
            for _,entry in ipairs(a.plan) do assert(entry.group~='support') end
            a:forceStop()
            local resumed=SM_UI_ACTION(p,w,'support')
            assert(resumed.game.field:fractureSupport()==kind)
            resumed:forceStop()
        end
    end)
    test('abscess stages use a local incision and drainage route with no generic open wound background',function()
        assert(not M.P.bodyKinds.drain)
        local cut=M.P.abscessPath(1);local drain=M.P.abscessPath(2)
        assert(cut[1].x<.505 and cut[2].x>.505 and math.abs(cut[2].y-.49)<.001)
        assert(drain[1].x>cut[2].x and drain[1].y<cut[1].y and drain[2].y>drain[1].y)
        local p,w=SM_UI_PLAYER('deep');w.abscess=.5
        local a=SM_UI_ACTION(p,w,'drain')
        for unit=1,3 do
            local expected=M.P.abscessPath(unit)
            assert(a.game.logic.points[1].x==expected[1].x and a.game.logic.points[2].y==expected[2].y)
            assert(SM_UI_MILESTONE(a))
        end
        a:forceStop()
    end)
    test('abscess opening removes crossing stitch art while retaining distant sutures and treatment data',function()
        local p,w=SM_UI_PLAYER('deep');w.abscess=.5;w.stages.close=true
        local a=SM_UI_ACTION(p,w,'drain');local field=a.game.field
        local points={}
        field.stitch=function(self,left,right) points[#points+1]={x=(left.x+right.x)/2,y=(left.y+right.y)/2} end
        field:abscessContext(0,1);local before=#points
        points={};field:abscessContext(1,1)
        assert(#points>0 and #points<before)
        for _,point in ipairs(points) do assert(math.abs(point.y-.49)>=.045 or point.x<=.43 or point.x>=.58) end
        assert(w.stages.close and w.abscess==.5 and #a.work.units==0 and not w.procedures.close)
        w.reopened=true;points={};field:abscessContext(0,1);assert(#points==0)
        a:forceStop()
    end)
    test('interruption closes the UI and preserves paid work on resume',function()
        local p,w=SM_UI_PLAYER('cut'); local a=SM_UI_ACTION(p,w,'close')
        assert(SM_UI_MILESTONE(a)); local work=a.work; local remaining=p:getInventory():getItems():size()
        local game=a.game;a:forceStop(); assert(a.finished and game.removed and #work.units==1)
        local nextAction=SM_UI_ACTION(p,w,'close')
        assert(nextAction.work==work and nextAction.game.logic.unit==2)
        assert(p:getInventory():getItems():size()==remaining)
        nextAction:forceStop()
    end)
    test('last milestone completes exactly once with no additional action timer',function()
        local p,w=SM_UI_PLAYER('cut'); local a=SM_UI_ACTION(p,w,'close');local game=a.game
        while not a.committed do assert(SM_UI_MILESTONE(a)) end
        local remaining=p:getInventory():getItems():size()
        assert(a.finished and a.committed and w.stages.close and game.removed)
        assert(a:complete() and p:getInventory():getItems():size()==remaining)
    end)
    test('closing the illustration after the last milestone preserves completion',function()
        local p,w=SM_UI_PLAYER('cut'); local a=SM_UI_ACTION(p,w,'close');local game=a.game
        while not a.committed do assert(SM_UI_MILESTONE(a)) end
        game:close(); assert(a.finished and a.committed and w.stages.close)
    end)
    test('emergency treatments are timed actions, not procedure illustrations',function()
        local p,w=SM_UI_PLAYER('cut')
        for _,key in ipairs({'ordinary','pressure','packing','tourniquet','direct'}) do
            local a=M.Action:new(p,w.id,key)
            assert(not a.automatic and ((key=="direct" and a.maxTime==-1) or (key~="direct" and a.maxTime>0)),key)
        end
    end)
    test('procedure playback forces fast-forward back to 1x',function()
        local p,w=SM_UI_PLAYER('cut'); local a=SM_UI_ACTION(p,w,'close')
        SM_UI_SPEED=3; a:update(); assert(SM_UI_SPEED==1); a:forceStop()
    end)
    test('statistics sit under the title and the field spans the window at larger font sizes',function()
        SM_UI_FONT=22
        local p,w=SM_UI_PLAYER('cut')
        local a=SM_UI_ACTION(p,w,'close');local g=a.game;local field,stats=g.field,g.stats
        assert(math.abs(field.width-(g.width-32))<.001 and g.info==nil)
        assert(stats.y>=g.headingY+30 and stats.y+stats.height<=field.y)
        a:forceStop(); SM_UI_FONT=16
    end)
    test('thick instruments and bones retain width in every direction',function()
        local p,w=SM_UI_PLAYER('cut');local a=SM_UI_ACTION(p,w,'close');local f=a.game.field
        SM_UI_COMMANDS={};f:stroke({x=.5,y=.2},{x=.5,y=.8},{1,1,1},12)
        assert(#SM_UI_COMMANDS==12)
        local min,max=100000,-100000
        for _,cmd in ipairs(SM_UI_COMMANDS) do min=math.min(min,cmd.x);max=math.max(max,cmd.x) end
        assert(max-min>=11)
        local units,phase,x,y=#a.work.units,a.game.logic.phase,a.game.logic.tip.x,a.game.logic.tip.y
        f:prerender();f:prerender()
        assert(#a.work.units==units and a.game.logic.phase==phase and a.game.logic.tip.x==x and a.game.logic.tip.y==y)
        assert(f.stencil==nil);a:forceStop()
    end)
    test('elbow capsule keeps the exposed notch clear through displacement and seating',function()
        local player,w=SM_UI_PLAYER('dislocation');w.part=2
        local action=SM_UI_ACTION(player,w,'reduce');local g=action.game
        g:setX(0);g:setY(0)
        local clearance=M.P.reductionJoints.elbow.clearance
        for unit=1,3 do
            for _,t in ipairs({0,.5,1}) do
                local head=M.P.reductionPoint(g.work,unit,t)
                SM_UI_COMMANDS={};g.field:jointCapsule(head)
                for _,cmd in ipairs(SM_UI_COMMANDS) do
                    if cmd.kind=='rect' then
                        local dx=cmd.x+cmd.w/2-g.field.x-head.x*g.field.width
                        local dy=cmd.y+.5-g.field.y-head.y*g.field.height
                        local c,s=math.cos(head.angle),math.sin(head.angle)
                        local u=(dx*c+dy*s)/g.field.width+.5
                        local v=(-dx*s+dy*c)/g.field.height+.5
                        assert(((u-clearance.x)/clearance.rx)^2+((v-clearance.y)/clearance.ry)^2>1-1e-8)
                    end
                end
            end
        end
        action:forceStop()
    end)
    test('Preparation hover explains baseline quality separately from sterility and cleans up its tooltip',function()
        local p,w=SM_UI_PLAYER('cut');local a=SM_UI_ACTION(p,w,'close');local g=a.game;local info=g.stats
        info:prerender();local previous=ISToolTip
        ISToolTip={new=function() return {initialise=function() end,setVisible=function() end,setAlwaysOnTop=function() end,
            addToUIManager=function(self) self.added=true end,removeFromUIManager=function(self) self.removed=true end} end}
        info.getMouseX=function() return info.prepX+1 end
        info.getMouseY=function() return info.prepY+1 end
        info:onMouseMove(0,0);local tip=info.preparationTip
        assert(tip and tip.added and tip.description==info:preparationDescription() and string.find(tip.description,getText('UI_SM_ClothingBonus','0'),1,true))
        info:onMouseMoveOutside(0,0);assert(tip.removed and not info.preparationTip)
        info:onMouseMove(0,0);tip=info.preparationTip;g:removeFromUIManager()
        assert(tip.removed and not info.preparationTip)
        ISToolTip=previous;a:forceStop()
    end)
    test('Quick care advances the queue once in either completion order and ignores duplicate perform callbacks',function()
        local saved=ISTimedActionQueue.getTimedActionQueue
        for _,order in ipairs({'complete-first','perform-first'}) do
            local p,w=SM_UI_PLAYER('cut');local a=SM_UI_ACTION(p,w,'ordinary');local advanced=0
            ISTimedActionQueue.getTimedActionQueue=function() return {onCompleted=function() advanced=advanced+1 end} end
            if order=='complete-first' then assert(a:complete());a:perform()
            else a:perform();assert(a:complete()) end
            a:perform();assert(advanced==1 and a.committed)
        end
        ISTimedActionQueue.getTimedActionQueue=saved
    end)
    test('every procedure illustration draws through panel-relative strokes and joint quads include the moved window origin',function()
        local cases={{'close','cut'},{'extract','gunshot'},{'control','gunshot'},
            {'debride','necrosis'},{'repair','gunshot'},{'reduce','dislocation'},{'support','fracture'},
            {'clean','deep'},{'drain','deep'}}
        for _,joint in ipairs({'shoulder','hip','elbow','knee','wrist','ankle'}) do cases[#cases+1]={'reduce','dislocation','joint-'..joint} end
        for _,case in ipairs(cases) do
            SM_UI_SNAPSHOT(case[1],case[2],16,1280,720,case[3])
            local a=SM_UI_ACTIVE;local g=a.game;local f=g.field;local calls,quads=0,0
            g:setX(137);g:setY(91)
            local line,quad=f.drawLine,f.drawTextureAllPoint
            f.drawLine2=function() error('raw screen lines in '..case[1]) end
            f.drawLine=function(self,...) calls=calls+1;return line(self,...) end
            f.drawTextureAllPoint=function(self,texture,x1,y1,x2,y2,x3,y3,x4,y4,...)
                if case[1]~='reduce' then return quad(self,texture,x1,y1,x2,y2,x3,y3,x4,y4,...) end
                local head=g.logic.reductionPoint
                local expectedX,expectedY=f:getAbsoluteX()+head.x*f.width,f:getAbsoluteY()+head.y*f.height
                assert(math.abs((x1+x2+x3+x4)/4-expectedX)<.001)
                assert(math.abs((y1+y2+y3+y4)/4-expectedY)<.001)
                quads=quads+1;return quad(self,texture,x1,y1,x2,y2,x3,y3,x4,y4,...)
            end
            local steps=#a.work.units;f:prerender()
            -- Joints and fractures draw textured quads only; every other scene strokes.
            assert((calls>0 or case[1]=='support' or case[1]=='reduce') and #a.work.units==steps,case[1])
            if case[1]=='reduce' then assert(quads==2,case[3] or 'default joint') end
            a:forceStop()
        end
    end)
    return rows
end
