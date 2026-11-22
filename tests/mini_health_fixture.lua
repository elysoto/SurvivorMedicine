-- Add native UI boundaries to the existing detached draw-call adapter.
local M=SurvivorMedicine
function ISPanel:setWidth(w) self.width=w end
function ISPanel:setX(x) self.x=x end
function ISPanel:setY(y) self.y=y end
function ISPanel:getMouseY() return self.my or 0 end
function ISPanel:getAbsoluteX() return self.x end
function ISPanel:getAbsoluteY() return self.y end
function ISPanel:bringToTop() self.raised=true end
function ISPanel:getIsVisible() return self.visible~=false end
SM_MINI_WINDOW=nil
function getPlayerInfoPanel(index) return SM_MINI_WINDOW end
xpSystemText={health='Health'}
local function menu()
    local c={options={},submenus={}}
    function c:addOption(label,target,callback,...)
        local o={name=label,target=target,callback=callback,args={...}}
        self.options[#self.options+1]=o; return o
    end
    function c:addSubMenu(option,sub) option.subMenu=sub; self.submenus[#self.submenus+1]=sub end
    return c
end
ISContextMenu={get=function() SM_MINI_MENU=menu(); return SM_MINI_MENU end,getNew=function() return menu() end}
function SM_MENU_LEAVES(context)
    local rows={}
    local function collect(menu)
        for _,option in ipairs(menu.options) do
            if option.subMenu then collect(option.subMenu)
            elseif option.callback then rows[#rows+1]=option end
        end
    end
    collect(context);return rows
end
local function player(kind)
    local p,w=SM_UI_PLAYER(kind)
    function p:isLocalPlayer() return true end
    local body=p:getBodyDamage();local original=body.getBodyParts
    p.getBodyDamage=function() return body end
    function body:getBodyParts()
        local list=original(self);local get=list.get
        function list:get(index)
            local part=get(self,index)
            if not part.getStiffness then part.getStiffness=function() return 0 end end
            return part
        end
        return list
    end
    return p,w
end
local function center(panel,part)
    for _,node in ipairs(M.bodyRegions) do
        if node[1]==part then
            local x,y,w,h=panel:regionRect(node); return x+w/2,y+h/2
        end
    end
end

function SM_MINI_CHECKS()
    local results={}
    local function test(name,fn)
        local ok,error=pcall(fn)
        results[#results+1]={name=name,passed=ok,error=not ok and tostring(error) or nil}
    end
    test('stabilization wraps use local coordinates and scale with the mini figure',function()
        local p=player('cut');local panel=M.MiniHealth:new(p)
        panel.bodyX=17;panel.bodyY=21;panel.scale=2;panel.drawAlpha=.5
        local drawn={}
        panel.drawRect=function(self,x,y,w,h,a) drawn[#drawn+1]={x=x,y=y,w=w,h=h,a=a} end
        panel:makeFigure()
        local bp=panel.figure.bps[1]
        M.Anatomy.stabilizationWrap(panel.figure,bp,.8,false)
        assert(#drawn>7)
        local first=drawn[1]
        assert(first.x>=panel.bodyX and first.y>=panel.bodyY and first.h==2)
        assert(math.abs(drawn[1].a-.4)<.001)
        panel.bodyX=27;panel.bodyY=31;drawn={}
        M.Anatomy.stabilizationWrap(panel.figure,bp,.8,false)
        assert(drawn[1].x==first.x+10 and drawn[1].y==first.y+10)
    end)
    test('mini draw computes each region once and refreshes statuses on the next draw',function()
        local p,w=player('cut');local panel=M.MiniHealth:new(p);local original=panel.regionStatus
        local calls,last={},{}
        function panel:regionStatus(index,state)
            calls[index]=(calls[index] or 0)+1;local status=original(self,index,state);last[index]=status;return status
        end
        SM_UI_COMMANDS={};panel:prerender()
        for _,bp in ipairs(panel.figure.bps) do assert(calls[bp.bodyPart:getIndex()]==1) end
        assert(not last[w.part].infection)
        w.infection=.9;M.state(p).examined[w.id]=M.now()
        SM_UI_COMMANDS={};panel:prerender()
        for _,bp in ipairs(panel.figure.bps) do assert(calls[bp.bodyPart:getIndex()]==2) end
        assert(last[w.part].infection)
    end)
    test('native muscle strain highlights a region even without a custom wound',function()
        local p=player();M.state(p).injuries={}
        local parts=p:getBodyDamage():getBodyParts();local get=parts.get
        local part=get(parts,4);part.getStiffness=function() return 25 end
        function parts:get(index) if index==4 then return part end return get(self,index) end
        p.getBodyDamage=function() return {getBodyParts=function() return parts end} end
        local panel=M.MiniHealth:new(p);local status=panel:regionStatus(4,M.state(p))
        assert(status.injured and status.strain and not status.minorStrain and not status.critical)
        panel.hoverPart=4
        assert(string.find(table.concat(panel:infoLines(),' '),getText('IGUI_health_Stiffness'),1,true))
    end)
    test('mini health retains independent bleeding, examined infection and orthopedic markers',function()
        local p,w=player('gunshot'); local state=M.state(p); w.infection=.9
        local panel=M.MiniHealth:new(p)
        local status=panel:regionStatus(w.part,state)
        assert(status.bleeding and not status.infection)
        state.examined[w.id]=0
        M.add(state,'fracture',w.part,1,0)
        status=panel:regionStatus(w.part,state)
        assert(status.bleeding and status.infection and status.bone)
    end)
    test('mini map and priority warnings do not diagnose unexplored internal injuries',function()
        local p,w=player('internal'); local state=M.state(p); local panel=M.MiniHealth:new(p)
        assert(not panel:regionStatus(w.part,state).injured)
        assert(M.urgent(state,true)==nil)
        state.examined[w.id]=1
        assert(panel:regionStatus(w.part,state).injured and M.urgent(state,true))
    end)
    test('all seventeen anatomical regions target the same native indices at every size',function()
        local p=player();p:getModData().SM_MiniHealthUI={size='small'}
        local panel=M.MiniHealth:new(p)
        assert(panel.settings.size=='large' and panel.bodyH==260)
        assert(M.sizeName('tiny')==getText('UI_SM_SizeTiny'))
        for _,size in ipairs({'tiny','small','medium','large','xl','xxl','xxxl'}) do
            panel:setPreference('size',size)
            for _,node in ipairs(M.bodyRegions) do
                local x,y=center(panel,node[1]); assert(panel:partAt(x,y)==node[1],node[1])
            end
        end
    end)
    test('mini health preferences survive recreation and real Kahlua serialization',function()
        local p=player();local panel=M.MiniHealth:new(p)
        panel:setPreference('size','xxxl'); panel:setPreference('opacity',.4)
        panel:setPreference('locked',true)
        panel:setX(200); panel:setY(100); panel:keepOnScreen()
        local reopened=M.MiniHealth:new(p)
        assert(reopened.x==200 and reopened.y==100 and reopened.settings.size=='xxxl')
        assert(reopened.settings.opacity==.4 and reopened.settings.locked)
        SM_MINI_SAVED=reopened.settings
    end)
    test('background opacity menu marks selection and changes the body backdrop without hiding the figure',function()
        local p,w=player('gunshot');local panel=M.MiniHealth:new(p)
        local other=M.add(M.state(p),'fracture',w.part,1,0);other.supported=true;other.supportType='SurvivorMedicine.StabilizationWrap'
        panel.hovering=true;panel.hoverPart=w.part;panel.my=3;panel.mx=3
        local oldPulse=M.Anatomy.pulse;M.Anatomy.pulse=function() return 1 end
        local ok,err=pcall(function()
            local context=menu();panel:settingsMenu(context);local selected;local initialMarked=false
            for _,entry in ipairs(context.options) do if entry.name==getText('UI_SM_BackgroundOpacity')..' (60%)' then initialMarked=true end end
            assert(initialMarked)
            for _,entry in ipairs(SM_MENU_LEAVES(context)) do if entry.name=='40%' then selected=entry;break end end
            assert(selected);selected.callback(selected.target,unpack(selected.args));assert(panel.settings.opacity==.4)
            context=menu();panel:settingsMenu(context);local marked=false
            for _,entry in ipairs(SM_MENU_LEAVES(context)) do if entry.name=='40%'..getText('UI_SM_006') then marked=true end end
            assert(marked)
            panel:setPreference('opacity',.4)
            SM_UI_COMMANDS={};panel:prerender();local dim=SM_UI_COMMANDS
            panel:setPreference('opacity',1);SM_UI_COMMANDS={};panel:prerender();local full=SM_UI_COMMANDS
            assert(#dim==#full and #dim>20)
            assert(dim[1].kind=='rect' and dim[1].w==panel.width and dim[1].y==panel.header and dim[1].h==panel.height-panel.header)
            assert(math.abs(dim[1].a-.4)<.0001 and full[1].a==1)
            for i=2,#full do
                if full[i].a then assert(math.abs(dim[i].a-full[i].a)<.0001,'foreground changed '..i) end
            end
            panel:setPreference('opacity',0);SM_UI_COMMANDS={};panel:prerender()
            for _,cmd in ipairs(SM_UI_COMMANDS) do assert(not (cmd.kind=='rect' and cmd.w==panel.width and cmd.h==panel.height)) end
        end)
        M.Anatomy.pulse=oldPulse;assert(ok,err)
    end)
    test('position lock prevents header dragging and dragging saves coordinates',function()
        local p=player(); local panel=M.MiniHealth:new(p);panel:keepOnScreen()
        local before=panel.x
        panel:setPreference('locked',true); panel:onMouseDown(panel.width/2,10);panel:onMouseMove(20,0)
        assert(panel.x==before and not panel.dragging)
        panel:setPreference('locked',false);panel:onMouseDown(panel.width/2,10);panel:onMouseMove(20,0);panel:onMouseUp(panel.width/2,10)
        assert(panel.x==before+20 and panel.settings.x==panel.x and not panel.captured)
    end)
    test('header stays transparent until hover and the native close icon appears locally',function()
        local panel=M.MiniHealth:new(player())
        panel:setX(200);panel:setY(100);panel.owner=panel;panel.hovering=false;SM_UI_COMMANDS={};panel:prerender()
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            assert(not (cmd.kind=='rect' and cmd.x==panel.x and cmd.y==panel.y and cmd.w==panel.width and cmd.h==panel.header))
            assert(not (cmd.kind=='image' and string.find(cmd.source,'Button_Close',1,true)))
        end
        panel.hovering=true;SM_UI_COMMANDS={};panel:prerender();local close,header=false,false
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            if cmd.kind=='image' and string.find(cmd.source,'Button_Close',1,true) then
                close=cmd.x>=panel.x and cmd.x+cmd.w<=panel.x+panel.width and cmd.y>=panel.y and cmd.y+cmd.h<=panel.y+panel.header
            end
            if cmd.kind=='rect' and cmd.x==panel.x and cmd.y==panel.y and cmd.w==panel.width and cmd.h==panel.header then header=true end
        end
        assert(close and header)
    end)
    test('settings gear is hover-only and opens settings without dragging, even when locked',function()
        local panel=M.MiniHealth:new(player())
        local function gears()
            SM_UI_COMMANDS={};panel:prerender();local count=0
            for _,cmd in ipairs(SM_UI_COMMANDS) do
                if cmd.kind=='image' and string.find(cmd.source,'Button_Gear',1,true) then count=count+1 end
            end
            return count
        end
        assert(gears()==0)
        panel.hovering=true;panel.mx=8;panel.my=8
        assert(gears()==1)
        local before=panel.x;panel:setPreference('locked',true)
        panel:onMouseDown(8,8);assert(panel.settingsPressed and not panel.dragging)
        panel:onMouseUp(8,8)
        assert(not panel.settingsPressed and not panel.dragging and panel.x==before)
        assert(SM_MINI_MENU and #SM_MINI_MENU.options==4)
        assert(#SM_MINI_MENU.options[2].subMenu.options==7)
        panel:onMouseMoveOutside(0,0);assert(gears()==0)
    end)
    test('releasing the settings click outside cancels it without moving the panel',function()
        local panel=M.MiniHealth:new(player());panel.hovering=true
        local before=panel.x;SM_MINI_MENU=nil
        panel:onMouseDown(8,8);panel:onMouseUpOutside(-10,-10)
        assert(not panel.settingsPressed and not panel.dragging and panel.x==before and SM_MINI_MENU==nil)
    end)
    test('right end of header drags without collapsing or hiding anatomy',function()
        local p=player();local panel=M.MiniHealth:new(p);local full=panel.height
        panel:onMouseDown(panel.width-15,10);panel:onMouseMove(5,0);panel:onMouseUp(panel.width-15,10)
        assert(panel.height==full and not panel.dragging)
        assert(panel:partAt(panel.bodyX+panel.bodyW/2,panel.bodyY+panel.bodyH/2)~=nil)
    end)
    test('double-click opens the full health panel focused on the chosen region',function()
        local p=player(); local panel=M.MiniHealth:new(p)
        local target={focusRegion=function(self,part) self.part=part end}
        SM_MINI_WINDOW={healthView=target,panel={activateView=function(self,v) self.active=v end},
            setVisible=function(self,v) self.visible=v end,bringToTop=function(self) self.raised=true end}
        panel:onMouseDoubleClick(center(panel,13))
        assert(target.part==13 and SM_MINI_WINDOW.panel.active=='Health' and SM_MINI_WINDOW.visible and SM_MINI_WINDOW.raised)
    end)
    test('left and right anatomy clicks open treatment choices without any display settings',function()
        for _,rightClick in ipairs({false,true}) do
        local p,w=player('cut');local panel=M.MiniHealth:new(p)
        local x,y=center(panel,w.part);SM_MINI_MENU=nil
        if rightClick then panel:onRightMouseUp(x,y)
        else panel:onMouseDown(x,y);assert(not panel.dragging);panel:onMouseUp(x,y) end
        assert(SM_MINI_MENU and #SM_MINI_MENU.options>0)
        local direct=false
        for _,option in ipairs(SM_MENU_LEAVES(SM_MINI_MENU)) do if option.args[2]=='direct' then direct=true end end
        assert(direct)
        for _,option in ipairs(SM_MINI_MENU.options) do
            assert(option.name~=getText('UI_SM_305') and option.name~=getText('UI_SM_BackgroundOpacity'))
            assert(option.name~=getText('UI_SM_234') and option.name~=getText('UI_SM_491'))
        end
        SM_MINI_MENU=nil;panel:onMouseDown(x,y);panel:onMouseUpOutside(-1,-1)
        assert(SM_MINI_MENU==nil and panel.treatmentPressed==nil)
        end
    end)
    test('mini treatment menu dispatches the same Quick action and includes Careful options',function()
        local p,w=player('cut');local panel=M.MiniHealth:new(p)
        panel:onRightMouseUp(center(panel,w.part))
        local sub=SM_MINI_MENU.options[1].subMenu
        local direct,careful
        for _,o in ipairs(SM_MENU_LEAVES(sub)) do
            if o.args[2]=='direct' and not o.args[3] then direct=o end
            if o.args[3] then careful=o end
        end
        assert(direct and careful)
        direct.callback(direct.target,unpack(direct.args))
        assert(SM_UI_QUEUED.id==w.id and SM_UI_QUEUED.key=='direct' and not SM_UI_QUEUED.careful)
    end)
    test('mini panel lifecycle removes dead/disabled/old-character UI without duplicating instances',function()
        local p=player(); M.MiniHealth.instances={};M.enabled=true
        M.MiniHealth.sync(p);local first=M.MiniHealth.instances[0];assert(first)
        M.MiniHealth.sync(p);assert(M.MiniHealth.instances[0]==first)
        function p:isDead() return true end
        M.MiniHealth.sync(p);assert(first.removed and not M.MiniHealth.instances[0])
        local other=player();M.MiniHealth.sync(other)
        local fresh=M.MiniHealth.instances[0];assert(fresh and fresh.character==other)
        SandboxVars={SurvivorMedicine={MiniHealth=false}};M.MiniHealth.sync(other)
        assert(fresh.removed and not M.MiniHealth.instances[0]);SandboxVars=nil
    end)
    test('screen clamping keeps saved panel coordinates reachable after a resolution change',function()
        local p=player();local panel=M.MiniHealth:new(p)
        panel:setX(9999);panel:setY(9999);panel:keepOnScreen()
        assert(panel.x+panel.width<=SM_UI_SCREEN_W and panel.y+panel.height<=SM_UI_SCREEN_H)
        assert(panel.settings.x==panel.x and panel.settings.y==panel.y)
    end)
    test('transparent mini has no resting text or panel background and uses native shaped anatomy',function()
        local p=player('cut');local panel=M.MiniHealth:new(p)
        panel:setPreference('opacity',0)
        SM_UI_COMMANDS={};panel:prerender();local mask=false
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            assert(cmd.kind~='text')
            assert(not (cmd.kind=='rect' and cmd.w==panel.width and cmd.h==panel.height))
            if cmd.kind=='image' and string.find(cmd.source,'bps_male_left%-hand') then mask=true end
        end
        assert(mask and panel.width<160 and panel.height<300)
    end)
    test('critical pulse changes alpha over wall time while pressure can end the critical state',function()
        local p,w=player('gunshot');local panel=M.MiniHealth:new(p)
        assert(panel:regionStatus(w.part,M.state(p)).critical)
        local ms=SM_UI_MS;SM_UI_MS=325;local peak=panel:pulse();SM_UI_MS=975;local low=panel:pulse()
        assert(peak>.99 and low>=.34 and low<.36)
        M.runtimeFor(p).pressure=w.id
        assert(panel:regionStatus(w.part,M.state(p)).critical)
        w.dressing.kind='packing'
        assert(not panel:regionStatus(w.part,M.state(p)).critical)
        SM_UI_MS=ms
    end)
    test('hover details preserve diagnostic privacy and disappear on exit or character cleanup',function()
        local p,w=player('internal');local panel=M.MiniHealth:new(p);panel.hovering=true;panel.hoverPart=w.part
        panel:updateInfo();assert(panel.info and not string.find(panel.info.description,'Internal injury'))
        M.state(p).examined[w.id]=0;panel:updateInfo()
        assert(string.find(panel.info.description,M.catalog.internal.label,1,true))
        local tip=panel.info;panel:onMouseMoveOutside(0,0);assert(panel.info==nil and tip.removed)
        panel.hovering=true;panel:updateInfo();assert(panel.info and panel.info~=tip)
        M.MiniHealth.instances[0]=panel;function p:isDead() return true end
        local tip=panel.info;M.MiniHealth.sync(p);assert(tip.removed and not M.MiniHealth.instances[0])
    end)
    test('male and female native masks target all seventeen body parts at every size',function()
        for _,female in ipairs({false,true}) do
            local p=player();function p:isFemale() return female end
            local panel=M.MiniHealth:new(p)
            for _,size in ipairs({'tiny','small','medium','large','xl','xxl','xxxl'}) do
                panel:setPreference('size',size)
                for _,node in ipairs(M.bodyRegions) do
                    local x,y=center(panel,node[1]);assert(panel:partAt(x,y)==node[1])
                end
            end
        end
    end)
    return results
end

function SM_MINI_SNAPSHOT(size,font,scenario)
    SM_UI_FONT=font;SM_UI_SCREEN_W=1280;SM_UI_SCREEN_H=800
    local p,w=player('gunshot');local state=M.state(p)
    w.infection=.8;state.examined[w.id]=1;state.blood=64;state.cells=49
    M.add(state,'fracture',13,1,0)
    local panel=M.MiniHealth:new(p);panel:setPreference('size',size);panel.selected=w.part
    if scenario=='hover' then
        panel.hovering=true;panel.hoverPart=w.part
    elseif scenario=='infection' then w.bleed=0
    elseif scenario=='female' then
        function p:isFemale() return true end;panel:makeFigure()
    elseif scenario=='critical' then state.blood=19
    elseif scenario=='careful' then
        M.runtimeFor(p).action={key='explore',careful=true,work={units={{}},total=3},action={}}
    elseif scenario=='quick' then
        M.runtimeFor(p).action={key='pressure',careful=false,action={getJobDelta=function() return .37 end}}
    elseif scenario=='saved' then
        local work=M.P.work(w,'close');work.units[1]={quality=.8}
    end
    SM_UI_COMMANDS={};panel:prerender()
    if scenario=='hover' then
        local rows=panel:infoRows()
        local contentWidth=0
        for _,row in ipairs(rows) do
            contentWidth=math.max(contentWidth,row.indent+getTextManager():MeasureStringX(UIFont.Small,row.text))
            if row.label then contentWidth=math.max(contentWidth,getTextManager():MeasureStringX(UIFont.Small,row.label)) end
        end
        local tipWidth=math.ceil(contentWidth)+20
        local tip=ISPanel:new(panel.width+12,0,tipWidth,#rows*(font+4)+24);tip.owner=panel
        tip:prerender()
        for i,row in ipairs(rows) do
            if row.label then tip:drawText(row.label,10,10+(i-1)*(font+4),row.labelColor[1],row.labelColor[2],row.labelColor[3],1,UIFont.Small) end
            tip:drawText(row.text,10+row.indent,10+(i-1)*(font+4),row.color[1],row.color[2],row.color[3],1,UIFont.Small)
        end
        return {commands=SM_UI_COMMANDS,width=panel.width+12+tipWidth,height=math.max(panel.height,tip.height)}
    end
    return {commands=SM_UI_COMMANDS,width=panel.width,height=panel.height}
end
