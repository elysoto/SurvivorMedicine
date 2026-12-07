"""Exercise actual native Health panel boundaries with shipping enhancement hooks."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path
import json

def verify(J,Manager,run,root,mod):
    game=game_dir()
    data=json.loads(__import__('json').dumps(atlas_metadata(game_dir())))
    lua='SM_HEALTH_TEXTURES={'
    for name,v in data.items():lua+='['+json.dumps(name)+']={'+','.join(k+'='+str(n) for k,n in v.items())+'},'
    run(lua+'}','native UI atlas metadata')
    run((root/'tests/health_ui_fixture.lua').read_text(encoding='utf-8'),'health UI detached surface adapter')
    for path in ['ISUI/ISResizeWidget.lua','ISUI/BodyParts/ISBodyPartPanel.lua','XpSystem/ISUI/ISHealthPanel.lua']:
        source=(game/'media/lua/client'/path).read_text(encoding='utf-8-sig')
        run('\n'.join(line for line in source.splitlines() if not line.startswith('require ')),'actual vanilla '+path)
    run("""
        function ISNewHealthPanel:instantiate() self.javaObject={getDamageStatusString=function() return getText('IGUI_health_ok') end} end
        SM_HEALTH_NATIVE_FITNESS=ISNewHealthPanel.onClick
        SM_HEALTH_NATIVE_DROP=ISHealthPanel.dropItemsOnBodyPart
        SM_HEALTH_FITNESS_CLASS=ISPanel:derive('TTFExercisesUI')
        function SM_HEALTH_FITNESS_CLASS:new(x,y,w,h,player)
            SM_HEALTH_FITNESS_ACTOR=player
            return ISPanel.new(self,x,y,w,h)
        end
        ISFitnessUI=SM_HEALTH_FITNESS_CLASS
    """,'isolate native Fitness window construction')
    run("""
        local setHeight=ISHealthPanel.setHeightAndParentHeight
        function ISHealthPanel:setHeightAndParentHeight(height)
            self.smAppliedHeights=self.smAppliedHeights or {}
            self.smAppliedHeights[#self.smAppliedHeights+1]=height
            return setHeight(self,height)
        end
    """,'record applied native geometry rather than only final frame size')
    clinic=(mod/'42/media/lua/client/SurvivorMedicine/Clinic.lua').read_text(encoding='utf-8')
    run('\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in clinic.splitlines() if not line.startswith('require ')),'shipping clinic menu actions')
    source=(mod/'42/media/lua/client/SurvivorMedicine/HealthUI.lua').read_text(encoding='utf-8')
    source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require '))
    run(source,'shipping enhanced native Health tab')
    run('SM_HEALTH_ORIGINAL_CREATE=ISCharacterInfoWindow.createChildren','retain native character window creation')
    run('SurvivorMedicine.enabled=true;SurvivorMedicine.HealthUI.install()','install native UI hooks')
    checks=[]
    def check(name,text):
        run(text,name);checks.append({'name':name,'passed':True})
    check('shared character title buttons follow actual window width across tabs',"""
        local function button(x)
            return {x=x,getX=function(self) return self.x end,getWidth=function() return 16 end,
                setX=function(self,x) self.x=x;self.moves=(self.moves or 0)+1 end}
        end
        local info={width=520,pinButton=button(200),collapseButton=button(200),
            getWidth=function(self) return self.width end}
        ISCharacterInfoWindow.render(info)
        assert(info.smBaseRendered and info.pinButton.x==503 and info.collapseButton.x==503)
        ISCharacterInfoWindow.render(info);assert(info.pinButton.moves==1)
        info.width=630;ISCharacterInfoWindow.render(info)
        assert(info.pinButton.x==613 and info.collapseButton.x==613)
        SurvivorMedicine.enabled=false;info.width=700;ISCharacterInfoWindow.render(info)
        assert(info.pinButton.x==613);SurvivorMedicine.enabled=true
    """)
    check('native Health instance remains the character window tab and Fitness callback remains unchanged',"""
        local panel,p,w=SM_HEALTH_PANEL()
        local info={healthView=panel};ISCharacterInfoWindow.createChildren(info)
        assert(info.smBaseCreated and info.healthView==panel)
        assert(ISCharacterInfoWindow.createChildren==SM_HEALTH_ORIGINAL_CREATE)
        assert(panel.fitness.callback==SM_HEALTH_NATIVE_FITNESS)
        assert(ISNewHealthPanel.onClick==SM_HEALTH_NATIVE_FITNESS and ISFitnessUI==SM_HEALTH_FITNESS_CLASS)
        panel.fitness.callback(panel,panel.fitness)
        assert(SM_HEALTH_FITNESS_ACTOR==p)
        assert(ISHealthPanel.dropItemsOnBodyPart==SM_HEALTH_NATIVE_DROP)
        SM_HEALTH_TEST_PANEL=panel;SM_HEALTH_TEST_PLAYER=p;SM_HEALTH_TEST_WOUND=w
    """)
    check('healed splint remains available beside unrelated wounds without exposing active support',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        local part=p:getBodyDamage():getBodyParts():get(w.part)
        part.isSplint=function() return true end;part.getFractureTime=function() return 0 end
        local read=M.Native.read
        M.Native.read=function(bp,name,...)
            if bp==part and name=='isSplint' then return true end
            if bp==part and name=='getFractureTime' then return 0 end
            return read(bp,name,...)
        end
        local ok,err=pcall(function()
            assert(M.HealthUI.canRemoveHealedSplint(part,{w}))
            panel.smSettings.expanded[w.part]=true
            local found=false;for _,row in ipairs(M.HealthUI.content(panel,w.part,300)) do if row.text==getText('IGUI_health_Splinted') then found=true end end
            assert(found)
            local supported=M.add(M.state(p),'sprain',w.part,1,0);supported.supported=true
            assert(not M.HealthUI.canRemoveHealedSplint(part,{w,supported}))
        end)
        M.Native.read=read;assert(ok,err)
    """)
    check('enhanced Health menu exposes native healed-splint removal alongside another wound',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        local part=p:getBodyDamage():getBodyParts():get(w.part)
        part.isSplint=function() return true end;part.getFractureTime=function() return 0 end
        local read,has,available,addCold,menu,only=M.Native.read,M.hasMenuTreatments,M.Cold.available,M.Clinic.addColdPackOption,ISContextMenu.get,M.OnlyCure
        local context={}
        function context:addOption(label,target,callback,patient,bp)
            self.option={label=label,target=target,callback=callback,patient=patient,part=bp};return self.option
        end
        M.Native.read=function(bp,name,...)
            if bp==part and name=='isSplint' then return true end
            if bp==part and name=='getFractureTime' then return 0 end
            return read(bp,name,...)
        end
        M.hasMenuTreatments=function() return false end;M.Cold.available=function() return false end
        M.Clinic.addColdPackOption=function() end;ISContextMenu.get=function() return context end;M.OnlyCure=nil
        local ok,err=pcall(function()
            assert(panel:doBodyPartContextMenu(part,0,0)==context)
            local option=context.option
            assert(option and option.label==getText('ContextMenu_Remove_Splint') and option.target==p
                and option.patient==p and option.part==part and option.callback==M.HealthUI.removeHealedSplint
                and option.iconTexture and option.toolTip)
        end)
        M.Native.read=read;M.hasMenuTreatments=has;M.Cold.available=available
        M.Clinic.addColdPackOption=addCold;ISContextMenu.get=menu;M.OnlyCure=only
        assert(ok,err)
    """)
    check('healed itemless stabilization has a safe removal menu',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        local part=p:getBodyDamage():getBodyParts():get(w.part);M.state(p).injuries={}
        local item=nil;part.isSplint=function() return true end;part.getFractureTime=function() return 0 end;part.getSplintItem=function() return item end
        local menu,addCold,available,only=ISContextMenu.get,M.Clinic.addColdPackOption,M.Cold.available,M.OnlyCure
        local context={}
        function context:addOption(label,target,callback,patient,bp)
            self.option={label=label,target=target,callback=callback,patient=patient,part=bp};return self.option
        end
        ISContextMenu.get=function() return context end;M.Clinic.addColdPackOption=function() end
        M.Cold.available=function() return false end;M.OnlyCure=nil
        local ok,err=pcall(function()
            assert(panel:doBodyPartContextMenu(part,0,0)==context and context.option)
            assert(context.option.callback==M.HealthUI.removeHealedSplint and context.option.toolTip)
            item='';assert(panel:doBodyPartContextMenu(part,0,0)==context and context.option.callback==M.HealthUI.removeHealedSplint)
        end)
        ISContextMenu.get=menu;M.Clinic.addColdPackOption=addCold;M.Cold.available=available;M.OnlyCure=only
        assert(ok,err)
    """)
    check('Mini Health opens an existing native tab without a creation-time alias',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        local info={healthView=panel,panel={activateView=function(self) self.activated=true end},
            setVisible=function(self,v) self.visible=v end,bringToTop=function(self) self.raised=true end}
        local old=getPlayerInfoPanel;getPlayerInfoPanel=function() return info end
        local mini={character=p,playerNum=0}
        local opened=M.MiniHealth.openHealth(mini,0)
        local selected=panel.smSelected
        local unselected=M.MiniHealth.openHealth(mini,nil)
        local selectionKept=panel.smSelected==selected
        getPlayerInfoPanel=old
        assert(opened and selected==0 and panel.smSettings.expanded[0])
        assert(unselected and selectionKept and info.visible and info.raised and info.panel.activated)
    """)
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0]
    players[0]=Manager.env.rawget('SM_N_PLAYER')
    try:
        check('native healing refresh uses the existing native list method before UI enhancement installs',"""
            local refreshed=0
            local info={healthView={listbox={},updateBodyPartList=function() refreshed=refreshed+1 end}}
            local old=getPlayerInfoPanel;getPlayerInfoPanel=function() return info end
            SM_N_BODY:RestoreToFullHealth()
            getPlayerInfoPanel=old
            assert(refreshed==1)
        """)
    finally:
        players[0]=previous
    check('fracture warning follows the support state',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        local fracture=M.add(s,'fracture',w.part,1,0)
        local function text() return table.concat(M.WoundSummary.compact(p,s,fracture),' ') end
        assert(string.find(text(),getText('UI_SM_AvoidMovingFracture'),1,true))
        fracture.supported=true;fracture.supportType='SurvivorMedicine.StabilizationWrap'
        assert(not string.find(text(),getText('UI_SM_AvoidMovingFracture'),1,true))
        assert(string.find(text(),getText('UI_SM_162'),1,true))
        fracture.supportType='SurvivorMedicine.CastKit'
        assert(not string.find(text(),getText('UI_SM_AvoidMovingFracture'),1,true))
        assert(not string.find(text(),getText('UI_SM_162'),1,true))
    """)
    check('covered surgical work stays visible and recommends the procedure with queued exposure',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.clot=1;w.dressing.kind='pressure'
        assert(M.WoundSummary.next(p,s,w)=='close' and M.menuAvailable(s,w,'close'))
        assert(not M.T.eligible(s,w,'close'))
        panel.smSettings.expanded[w.part]=true
        local closure=false
        for _,row in ipairs(M.HealthUI.content(panel,w.part,400)) do
            if row.next=='close' then closure=row.text~=nil
            elseif row.buttons then for _,button in ipairs(row.buttons) do if button.next=='close' then closure=button.label~=nil end end end
        end
        assert(closure)
        local cast=M.add(s,'fracture',w.part,1,0);cast.supported=true;cast.supportType='SurvivorMedicine.CastKit'
        assert(M.menuAvailable(s,w,'close') and M.menuAvailable(s,cast,'uncast'))
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w)
        local choices=0
        for _,option in ipairs(SM_MENU_LEAVES(menu)) do
            if option.args[2]=='close' then
                choices=choices+1;assert(not option.notAvailable)
                assert(string.find(option.toolTip.description,getText('UI_SM_TipCastSpent'),1,true))
            end
        end
        assert(choices==1)
        local steps=M.T.accessSteps(s,w,'close')
        assert(#steps==2 and steps[1].id==cast.id and steps[1].key=='uncast' and steps[2].id==w.id and steps[2].key=='remove')
        local text=table.concat(M.WoundSummary.more(p,s,w),' ')
        assert(not string.find(text,getText('UI_SM_RemoveCastFirst'),1,true))
    """)
    check('packed cavity offers irrigation with automatic removal but never cleans through a closure',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.clot=1;w.cavityOpen=true;w.dressing.kind='packing'
        assert(not M.T.eligible(s,w,'clean') and M.menuAvailable(s,w,'clean'))
        assert(M.WoundSummary.next(p,s,w)=='clean')
        w.dressing.kind='none';assert(M.T.eligible(s,w,'clean'))
        w.cavityOpen=nil;w.stages.close=true;w.contamination=.3
        assert(not M.T.eligible(s,w,'clean') and M.WoundSummary.next(p,s,w)~='clean')
    """)
    check('injury disclosure expansion is distinct from selection, retains scroll and respects examination',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel=SM_HEALTH_TEST_PANEL;local p=SM_HEALTH_TEST_PLAYER
        local s=M.state(p);local w=SM_HEALTH_TEST_WOUND;w.retained=true;w.infection=.7;w.dressing.kind='pressure'
        local hidden=M.add(s,'internal',7,1,0)
        panel:updateBodyPartList()
        panel.smSettings.expanded[0]=true;panel.smSettings.expanded[7]=true
        local lines=H.lines(panel,0);local text=table.concat(lines,' ')
        assert(not string.find(text,'Bullet') and not string.find(text,'infection'))
        local secret=H.lines(panel,7)
        assert(not string.find(table.concat(secret,' '),'Internal'))
        assert(#H.wounds(s,7)==0)
        panel.smSettings.expanded[0]=false;H.measure(panel)
        H.select(panel,0);panel.listbox:setYScroll(-20)
        local row
        for i,item in ipairs(panel.listbox.items) do if item.item.bodyPart:getIndex()==0 then row=i end end
        local y=0;for i=1,row-1 do y=y+(panel.listbox.items[i].height or panel.listbox.itemheight) end
        panel.listbox:onMouseUp(8,y+2)
        assert(panel.smSettings.expanded[0] and panel.smSelected==0)
        panel:updateBodyPartList();assert(panel.listbox:getYScroll()==-20)
        s.examined[w.id]=M.now();lines=H.lines(panel,0);text=table.concat(lines,' ')
        assert(string.find(text,getText('UI_SM_SummaryForeign'),1,true) and string.find(text,M.infectionStage(w),1,true))
        local obstacle=table.concat(M.recoveryAdvice(s,w),' ');assert(string.find(obstacle,'retained material'))
    """)
    check('scaled anatomy uses native hit testing and right-click treatment entry',"""
        local panel=SM_HEALTH_TEST_PANEL;local fig=panel.bodyPartPanel
        for _,bp in ipairs(fig.bps) do
            local s=fig.smScale;local hit=fig:getPartForCoordinate(bp.centerX*s,bp.centerY*s)
            fig.smScale=1;local baseline=fig:getPartForCoordinate(bp.centerX,bp.centerY);fig.smScale=s
            assert(hit==baseline)
        end
        local bp=fig.bps[1]
        fig:onRightMouseUp(bp.centerX*fig.smScale,bp.centerY*fig.smScale)
        assert(panel.smSelected==bp.bodyPart:getIndex() and #SM_MINI_MENU.options>0)
    """)
    check('hidden internal injuries do not draw anatomy overlays and covered wounds hide retained objects',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};M.add(s,'internal',7,1,0)
        SM_UI_COMMANDS={};M.HealthUI.overlays(panel.bodyPartPanel);assert(#SM_UI_COMMANDS==0)
        local b=M.add(s,'gunshot',0,1,0,{retained=true});s.examined[b.id]=0;b.dressing.kind='pressure'
        SM_UI_COMMANDS={};M.HealthUI.overlays(panel.bodyPartPanel)
        local bandage=false
        for _,cmd in ipairs(SM_UI_COMMANDS) do
            assert(not string.find(cmd.source or '','bullet'))
            if string.find(cmd.source or '','bandage') then bandage=true end
        end
        assert(bandage)
    """)
    check('disabling enhancement restores native anatomy and hides custom controls',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_TEST_PANEL
        M.enabled=false;M.HealthUI.restore(panel)
        assert(panel.healthPanel.visible and not panel.smMedicines.visible and panel.bodyPartPanel.smScale==1)
        M.enabled=true;M.HealthUI.attach(panel);M.HealthUI.layout(panel)
        assert(panel.smMedicines.visible and not panel.healthPanel.visible)
    """)
    check('health, blood and red cell bars sit beside the body without overlapping the injury list',"""
        local M=SurvivorMedicine;local panel,p=SM_HEALTH_PANEL();local H=M.HealthUI
        H.layout(panel);local bars=H.bars(panel);local figure=panel.bodyPartPanel
        assert(#bars==3 and bars[1].key=='health' and bars[2].key=='blood' and bars[3].key=='cells')
        assert(bars[1].x+bars[1].w<figure:getX())
        assert(bars[2].x>figure:getRight() and bars[3].x>bars[2].x+bars[2].w)
        assert(bars[3].x+bars[3].w<panel.listbox:getX())
        local state=M.state(p);state.blood=50;state.cells=25
        SM_UI_COMMANDS={};H.drawBars(panel)
        assert(#SM_UI_COMMANDS==6 and bars[1].h>0)
        panel.isMouseOver=function() return true end
        local labels={getText('UI_SM_Health')..': 100%',getText('UI_SM_Blood')..': 50%',getText('UI_SM_337')..': 25%'}
        for i,bar in ipairs(bars) do
            panel.mx=bar.x+1;panel.my=bar.y+1;H.statusHover(panel,{})
            assert(panel.smStatusTooltip and panel.smStatusTooltip.description==labels[i])
        end
        H.hideStatusTooltip(panel)
    """)
    check('two-column Health uses a single nested list and opens focused anatomy regions',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        assert(panel.smCare==nil and M.Panel==nil and panel.smDetails==nil)
        panel:focusRegion(w.part)
        assert(panel.smSettings.expanded[w.part] and panel.smSelected==w.part)
        assert(panel.listbox:getRight()==panel.width-12)
        local text=table.concat(M.HealthUI.lines(panel,w.part),' ')
        assert(string.find(text,M.catalog[w.kind].label,1,true))
        M.state(p).injuries={};panel:updateBodyPartList()
        assert(#panel.listbox.items==0 and panel.smSize==nil)
        M.HealthUI.layout(panel)
        local native=panel.smBaseLayout
        assert(panel.bodyPartPanel.x==native.x+10 and panel.bodyPartPanel.y==native.y)
        assert(panel.bodyPartPanel.width==native.w and panel.bodyPartPanel.height==native.h)
        assert(panel.bodyPartPanel.smScale==1 and panel.smSound==nil)
        assert(panel.fitness.y==panel.healthPanel.y and panel.smMedicines.x>panel.fitness:getRight())
        assert(panel.height==math.max(panel.smBaseHeight,panel.healthPanel:getBottom()+getTextManager():getFontHeight(UIFont.Small)+20))
        local header=M.HealthUI.header(panel,panel.width)
        assert(header[1].text==getText('IGUI_health_Overall_Body_Status'))
        assert(header[2].text==panel.healthPanel.javaObject:getDamageStatusString())
    """)
    check('nested injury menu resumes disclosed work without resetting checkpoints and hides unknown treatment',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=M.now();w.bleed=0
        local work=M.P.work(w,'close');work.units[1]={quality=.8}
        panel:focusRegion(w.part)
        local menu=panel.listbox:onRightMouseUp(60,getTextManager():getFontHeight(UIFont.Small)+10);local resume
        for _,option in ipairs(menu.options) do
            if option.subMenu then
                for _,entry in ipairs(option.subMenu.options) do
                    if entry.callback==M.queue and entry.args[2]=='close' then resume=entry end
                end
            end
        end
        assert(resume and string.find(resume.name,getText('UI_SM_ResumeTreatment'),1,true))
        assert(resume.target==p and resume.args[1]==w.id and resume.args[3]==p)
        assert(w.procedures.close==work and #work.units==1 and work.units[1].quality==.8)
        s.injuries={};local hidden=M.add(s,'internal',7,1,M.now())
        panel:updateBodyPartList();panel:focusRegion(7)
        local undisclosed=panel.listbox:onRightMouseUp(60,getTextManager():getFontHeight(UIFont.Small)+10)
        assert(#undisclosed.options==1 and undisclosed.options[1].args[2]=='examine')
    """)
    check('fresh wounds omit healing and the Next button targets the correct injury without a disclosure',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.bleed=0;w.contamination=0;panel:focusRegion(w.part)
        local text=table.concat(H.lines(panel,w.part),' ')
        assert(not string.find(text,getText('UI_SM_176'),1,true))
        w.progress=.4
        assert(string.find(table.concat(H.lines(panel,w.part),' '),getText('UI_SM_176')..getText('UI_SM_Improving'),1,true))
        assert(getText('UI_SM_Improving')=='In progress' and getText('UI_SM_SummaryHealingWell')=='Healing: Advanced')
        w.progress=.8
        assert(string.find(table.concat(H.lines(panel,w.part),' '),getText('UI_SM_SummaryHealingWell'),1,true))
        local advanced=M.WoundSummary.display(getText('UI_SM_SummaryHealingWell'),300)[1]
        assert(advanced.label==getText('UI_SM_176') and advanced.text=='Advanced')
        w.progress=.4
        w.progress=0
        assert(not string.find(text,getText('UI_SM_SummaryMore'),1,true))
        local second=M.add(s,'cut',w.part,1,0);s.examined[second.id]=0;second.bleed=0;second.contamination=0
        panel:updateBodyPartList();panel:focusRegion(w.part)
        local offset=getTextManager():getFontHeight(UIFont.Small)+6;local button,position
        for _,row in ipairs(H.content(panel,w.part,panel.listbox.width)) do
            assert(not row.detail)
            if row.id==second.id then
                if row.next=='close' then button=row;position=offset+2
                elseif row.buttons then
                    for _,choice in ipairs(row.buttons) do if choice.next=='close' then button=choice;position=offset+2 end end
                end
            end
            offset=offset+H.rowHeight(row)
        end
        assert(button and button.next=='close')
        local queue=M.queue;local queued
        M.queue=function(player,id,key,patient) queued={player,id,key,patient} end
        panel.listbox:onMouseUp((button.x or button.indent)+3,position);M.queue=queue
        assert(queued and queued[1]==p and queued[2]==second.id and queued[3]=='close' and queued[4]==p)
        local hidden=M.add(s,'internal',7,1,0)
        panel:updateBodyPartList();panel:focusRegion(7)
        for _,row in ipairs(H.content(panel,7,150)) do if row.next then assert(row.next=='examine') end end
    """)
    check('pressure starts directly and the separate Bandage button offers dressing choices for its own injury',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.bleed=.3;s.examined[w.id]=0;panel:focusRegion(w.part)
        local y=getTextManager():getFontHeight(UIFont.Small)+6;local emergency,position
        for _,row in ipairs(H.content(panel,w.part,panel.listbox.width)) do
            if row.buttons then emergency=row;position=y+2;break end
            y=y+H.rowHeight(row)
        end
        assert(emergency and #emergency.buttons==2)
        local pressure=emergency.buttons[1];local bandage=emergency.buttons[2]
        assert(pressure.key=='direct' and bandage.key=='bandage' and pressure.x+pressure.width<bandage.x)
        local original=M.queue;local queued
        M.queue=function(player,id,key,patient) queued={player,id,key,patient} end
        panel.listbox:onMouseUp(pressure.x+3,position);M.queue=original
        assert(queued and queued[1]==p and queued[2]==w.id and queued[3]=='direct' and queued[4]==p)
        local menu=panel.listbox:onMouseUp(bandage.x+3,position);local ordinary,pressureDressing=false,false
        local function inspect(menu)
            for _,option in ipairs(menu.options) do
                if option.callback==M.queue then
                    assert(option.args[1]==w.id and option.args[2]~='direct')
                    ordinary=ordinary or option.args[2]=='ordinary';pressureDressing=pressureDressing or option.args[2]=='pressure'
                end
                if option.subMenu then inspect(option.subMenu) end
            end
        end
        inspect(menu)
        assert(ordinary and pressureDressing)
        local hidden=M.add(s,'internal',7,1,0);panel:updateBodyPartList();panel:focusRegion(7)
        for _,row in ipairs(H.content(panel,7,panel.listbox.width)) do assert(not row.buttons) end
    """)
    check('scrolled health action buttons and context menus anchor at the mouse without changing the injury target',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.part=16;w.dressing.kind='ordinary';w.dressing.clean=.2;state.examined[w.id]=0
        for part=0,15 do
            for n=1,3 do local injury=M.add(state,'deep',part,1,0);state.examined[injury.id]=0 end
        end
        panel:updateBodyPartList()
        for part=0,16 do panel.smSettings.expanded[part]=true end
        H.measure(panel)
        local height=panel.height;local list=panel.listbox;local top=0
        for _,item in ipairs(list.items) do
            if item.item.bodyPart:getIndex()==16 then break end
            top=top+(item.height or list.itemheight)
        end
        assert(top>1000)
        list:setYScroll(-top+20)
        local rowY=top+getTextManager():getFontHeight(UIFont.Small)+6;local clickX,clickY
        for _,row in ipairs(H.content(panel,16,H.listWidth(list))) do
            if row.id==w.id and row.buttons then
                for _,button in ipairs(row.buttons) do if button.key=='bandage' then clickX=button.x+3;clickY=rowY+2 end end
                if clickX then break end
            end
            rowY=rowY+H.rowHeight(row)
        end
        assert(clickX and clickY>1000)
        local mouseX,mouseY,original=getMouseX,getMouseY,ISContextMenu.get
        getMouseX=function() return 321 end;getMouseY=function() return 245 end
        ISContextMenu.get=function(player,x,y) local menu=original(player,x,y);menu.smAnchorX=x;menu.smAnchorY=y;return menu end
        local function verify(menu)
            assert(menu and menu.smAnchorX==321 and menu.smAnchorY==245)
            local target=false
            for _,option in ipairs(SM_MENU_LEAVES(menu)) do
                if option.callback==M.queue then assert(option.args[1]==w.id);target=true end
            end
            assert(target and panel.height==height)
        end
        verify(list:onMouseUp(clickX,clickY))
        verify(list:onRightMouseUp(clickX,clickY))
        verify(panel:doBodyPartContextMenu(p:getBodyDamage():getBodyParts():get(16),20,clickY))
        getMouseX=mouseX;getMouseY=mouseY;ISContextMenu.get=original
    """)
    check('dressing material choices stay explicit in menus, queued actions and live replanning',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        state.examined[w.id]=0;w.bleed=.3
        local items=M.T.inventory(p:getInventory());local bandage
        for _,item in ipairs(items) do if item:getFullType()=='Base.Bandage' then bandage=item;break end end
        assert(bandage)
        local ok,_,plan=M.T.preview(p,state,w,'pressure',nil,'Base.Bandage')
        assert(ok and #plan==2)
        for _,entry in ipairs(plan) do assert(entry.item:getFullType()=='Base.Bandage') end
        assert(not M.T.preview(p,state,w,'pressure',nil,'Base.RippedSheets'))
        assert(not M.T.preview(p,state,w,'pressure',nil,'Base.Bandaid'))
        assert(not M.T.preview(p,state,w,'pressure',nil,{}))
        assert(not M.T.preview(p,state,w,'examine',nil,'Base.Bandage'))
        -- A chosen material must fail rather than substitute other stock.
        assert(M.T.plan(p,'ordinary',nil,nil,{bandage},'Base.Bandage'))
        assert(not M.T.plan(p,'pressure',nil,nil,{bandage},'Base.Bandage'))
        assert(not M.T.plan(p,'ordinary',nil,nil,{bandage},'Base.RippedSheets'))
        local menu=ISContextMenu.get(0,0,0);M.addDressingOptions(menu,p,w,p)
        local basic,pressure,packing
        for _,option in ipairs(menu.options) do
            if option.name==getText('UI_SM_MenuOrdinary') then basic=option.subMenu end
            if option.name==getText('UI_SM_320') then pressure=option.subMenu end
            if option.name==getText('UI_SM_301') then packing=option.subMenu end
            assert(not (option.callback==M.queue and option.args[2]=='adhesive'))
        end
        assert(basic and pressure and not packing)
        local adhesive,selected=false,false
        for _,option in ipairs(basic.options) do
            if option.callback==M.queue then
                adhesive=adhesive or option.args[2]=='adhesive'
                if option.args[2]=='ordinary' then
                    assert(option.args[4]=='Base.Bandage')
                    assert(string.find(option.name,'x1',1,true))
                    assert(string.find(option.toolTip.description,'Base.Bandage',1,true))
                    selected=true
                end
            end
        end
        assert(adhesive and selected)
        local action=M.Action:new(p,w.id,'pressure',p,'Base.Bandage')
        assert(action.material=='Base.Bandage' and action:isValid())
        action.material='Base.RippedSheets';assert(not action:isValid())
        -- Paid procedure units do not charge a different material again.
        local work={paid={dressing=1}}
        local partial=M.T.plan(p,'pressure',work,nil,{bandage},'Base.Bandage')
        assert(partial and #partial==1 and partial[1].item==bandage)
        -- Named material leaves use the inventory item's texture in both modes.
        local changed=0
        for _,item in ipairs(items) do
            if item:getFullType()=='Base.Bandage' and changed<2 then
                item.getFullType=function() return 'Base.RippedSheets' end
                item.getTex=function() return 'rag-texture-sentinel' end
                changed=changed+1
            end
        end
        local deep=M.add(state,'gunshot',0,1,0);state.examined[deep.id]=0
        menu=ISContextMenu.get();M.addDressingOptions(menu,p,deep,p)
        local ordinaryRag,pressureRag,packingRag=false,false,false
        for _,option in ipairs(SM_MENU_LEAVES(menu)) do
            if option.args[4]=='Base.RippedSheets' then
                assert(option.iconTexture=='rag-texture-sentinel')
                ordinaryRag=ordinaryRag or option.args[2]=='ordinary'
                pressureRag=pressureRag or option.args[2]=='pressure'
                packingRag=packingRag or option.args[2]=='packing'
            end
        end
        assert(ordinaryRag and pressureRag and packingRag)
        for _,option in ipairs(menu.options) do
            if option.name==getText('UI_SM_320') then assert(option.iconTexture==getTexture(M.P.actionIcons.pressure)) end
        end

    """)
    check('bandaged summaries distinguish dressing condition from infection and avoid redundant Bandage buttons',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.bleed=0;w.contamination=0;w.dressing.kind='pressure';s.examined[w.id]=0
        panel:focusRegion(w.part)
        assert(M.HealthUI.emergencyButtons(p,s,w,480)==nil)
        local status,color=M.WoundSummary.dressingStatus(w)
        assert(status==getText('UI_SM_Bandaged') and color[1]==.65)
        local title=M.WoundSummary.title(w,s)
        assert(string.sub(title,1,#M.catalog[w.kind].label)==M.catalog[w.kind].label and string.find(title,getText('UI_SM_Bandaged'),1,true))
        local close=false
        for _,row in ipairs(M.HealthUI.content(panel,w.part,480)) do
            if row.next=='close' then assert(row.text==M.buttonLabels.close);close=true end
            assert(row.next~='remove')
        end
        assert(close)
        w.infection=.4
        local _,cleanColor=M.WoundSummary.dressingStatus(w);assert(cleanColor[1]==.65)
        assert(string.find(table.concat(M.WoundSummary.consolidated(p,s,w),' '),M.infectionStage(w),1,true))
        w.dressing.saturation=.95
        local button=M.HealthUI.emergencyButtons(p,s,w,480).buttons[1]
        assert(button.key=='bandage' and button.label==getText('UI_SM_Button_change'))
        local dirty,dirtyColor=M.WoundSummary.dressingStatus(w)
        assert(dirty==getText('UI_SM_Bandaged') and dirtyColor[1]==1)
        local menu=ISContextMenu.get(0,0,0);M.addTreatmentMenus(menu,p,w)
        -- Dressing condition is shown in the list/hover; a notAvailable info row
        -- here would render red like an error.
        for _,option in ipairs(menu.options) do assert(not (option.notAvailable and string.find(option.name,getText('UI_SM_076'),1,true))) end
        w.dressing.kind='none';w.bleed=.3
        local buttons=M.HealthUI.emergencyButtons(p,s,w,480).buttons
        assert(buttons[2].label==getText('UI_SM_Bandage'))
    """)
    check('every treatment has an explicit animation, and only Hold Pressure chooses by body part',"""
        local M=SurvivorMedicine
        for key in pairs(M.T.defs) do
            local name=M.treatmentAnim[key]
            assert(name~=nil,'unmapped treatment animation: '..key)
            assert((key=='direct')==(name=='SMPress'),'only direct may choose its animation by body part: '..key)
        end
    """)
    check('each wound shows dressing condition directly below its clinical status',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.dressing.kind='pressure';w.dressing.clean=.2;w.dressing.saturation=.95;w.dressing.security=.3;w.sterileUntil=M.now()+360
        s.examined[w.id]=0;panel:focusRegion(w.part)
        local second=M.add(s,'scratch',w.part,1,0);s.examined[second.id]=0
        local lines=table.concat(H.lines(panel,w.part),' ')
        assert(string.find(lines,getText('UI_SM_108'),1,true) and string.find(lines,getText('UI_SM_Saturated'),1,true))
        assert(string.find(lines,getText('UI_SM_235'),1,true) and string.find(lines,getText('UI_SM_037'),1,true))
        local title,protection,dressing,nextTitle
        for i,row in ipairs(H.content(panel,w.part,400)) do
            if row.id==w.id and row.text==M.woundLabel(s,w) then title=i;assert(not row.bullet and row.indent==28) end
            if row.id==w.id and row.text==getText('UI_SM_037') then protection=i;assert(row.bullet and row.indent==56) end
            if row.id==w.id and row.dressingInfo then dressing=i;assert(row.bullet and row.indent==56) end
            if row.id==second.id and row.text==M.woundLabel(s,second) then nextTitle=i end
        end
        assert(title and protection and dressing and nextTitle and title<protection and protection<dressing and dressing<nextTitle)
        local tip=H.tooltip(panel,w.part);assert(string.find(tip,M.dressingName('pressure'),1,true))
    """)
    check('inflammation and infection stay with the clinical statuses, never under the dressing',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.dressing.kind='ordinary';w.infection=.1;s.examined[w.id]=0;panel:focusRegion(w.part)
        local function text() return table.concat(M.HealthUI.lines(panel,w.part),' ') end
        assert(string.find(text(),getText('UI_SM_198'),1,true))
        for _,detail in ipairs(M.WoundSummary.dressingDetails(w,s)) do assert(detail.text~=getText('UI_SM_198')) end
        w.infection=.4
        assert(string.find(text(),M.infectionStage(w),1,true))
        w.infection=.1;w.dressing.kind='none'
        assert(string.find(text(),getText('UI_SM_198'),1,true))
        w.dressing.kind='ordinary';s.examined[w.id]=nil
        assert(not string.find(text(),getText('UI_SM_198'),1,true))
        assert(M.P.actionIcons.ordinary=='Item_Bandage' and M.P.actionIcons.close=='Item_SutureNeedle')
    """)
    check('pressure buttons and menus toggle holding off and cancel a pending return',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        local rt=M.runtimeFor(p)
        local function first() return M.HealthUI.emergencyButtons(p,s,w,480).buttons[1] end
        assert(first().label==M.buttonLabels.direct and not first().disabled)
        local active=setmetatable({character=p,patient=p,id=w.id,key='direct'},{__index=M.Action})
        M.bindTreatmentAction(active,true)
        assert(first().label==getText('UI_SM_Button_releasePressure') and not first().disabled)
        local menu=ISContextMenu.get(0,0,0);M.addTreatmentMenus(menu,p,w)
        local count=0
        for _,o in ipairs(menu.options) do
            if o.name==getText('UI_SM_ReleasePressure') then count=count+1;assert(not o.notAvailable and o.callback==M.queue) end
        end
        assert(count==1)
        local clear,queue=ISTimedActionQueue.clear,ISTimedActionQueue.add;local added=false
        ISTimedActionQueue.clear=function() rt.pressureReturn=nil;rt.pressure=nil end
        ISTimedActionQueue.add=function() added=true end
        M.queue(p,w.id,'direct')
        assert(not added and active.finished and rt.pressure==nil)
        rt.pressureReturn={patient=p,id=w.id}
        assert(first().label==getText('UI_SM_Button_cancelPressure') and not first().disabled)
        M.queue(p,w.id,'direct');assert(not rt.pressureReturn and not added)
        ISTimedActionQueue.add=queue;ISTimedActionQueue.clear=clear
        assert(first().label==M.buttonLabels.direct and not first().disabled)
        w.bleed=0;assert(not M.T.eligible(s,w,'direct'))
    """)
    check('short button labels expose full action tooltips on their exact hit targets',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.bleed=.3;panel:focusRegion(w.part)
        local list=panel.listbox;local cursor=getTextManager():getFontHeight(UIFont.Small)+6;local choice,y
        for _,row in ipairs(H.content(panel,w.part,list.width)) do
            if row.buttons and not choice then choice=row.buttons[1];y=cursor+2 end
            cursor=cursor+H.rowHeight(row)
        end
        assert(choice.label==M.buttonLabels.direct and #choice.lines==1)
        assert(string.find(choice.tooltip,M.treatmentLabels.direct,1,true))
        local over,mx,my=list.isMouseOver,list.getMouseX,list.getMouseY
        list.isMouseOver=function() return true end
        list.getMouseX=function() return choice.x+3 end;list.getMouseY=function() return y end
        H.drawRow(list,0,list.items[1],false)
        assert(list.items[1].tooltip==choice.tooltip)
        local active=setmetatable({character=p,patient=p,id=w.id,key='direct'},{__index=M.Action})
        M.bindTreatmentAction(active,true)
        H.drawRow(list,0,list.items[1],false)
        assert(list.items[1].tooltip==getText('UI_SM_Help_releasePressure'))
        local queue=M.queue;local toggled=false
        M.queue=function(actor,id,key,patient) assert(actor==p and id==w.id and key=='direct' and patient==p);toggled=true end
        list:onMouseUp(choice.x+3,y);M.queue=queue;M.releaseTreatmentAction(active)
        assert(toggled)
        list.isMouseOver=over;list.getMouseX=mx;list.getMouseY=my
        w.bleed=0;w.contamination=0
        local found=false
        for _,row in ipairs(H.content(panel,w.part,list.width)) do
            if row.next=='close' then
                assert(row.text==M.buttonLabels.close and #row.buttonLines==1)
                assert(row.tooltip==M.treatmentLabels.close..' <LINE> '..getText('UI_SM_Action_close'));found=true
            elseif row.buttons then
                for _,button in ipairs(row.buttons) do
                    if button.next=='close' then
                        assert(button.label==M.buttonLabels.close and #button.lines==1)
                        assert(button.tooltip==M.treatmentLabels.close..' <LINE> '..getText('UI_SM_Action_close'));found=true
                    end
                end
            end
        end
        assert(found)
    """)
    check('single and paired action buttons share fixed half-column slots',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.clot=0;w.dressing.kind='none';w.bleed=.3
        local paired=H.emergencyButtons(p,state,w,300);assert(#paired.buttons==2)
        local width=paired.buttons[1].width
        assert(width==H.buttonWidth(300) and paired.buttons[2].width==width)
        assert(paired.buttons[2].x+width<=300-18)
        w.bleed=0
        local single=H.emergencyButtons(p,state,w,300)
        assert(#single.buttons==1 and single.buttons[1].width==width)
        for _,row in ipairs(H.content(panel,w.part,300)) do
            if row.next then assert(row.width==width) end
        end
    """)
    check('action slots respect the containing window when the list retains a stale larger width',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL()
        panel.parent=ISPanel:new(0,0,400,600)
        panel.listbox:setX(160);panel.listbox:setWidth(600)
        local available=H.listWidth(panel.listbox)
        assert(available==228)
        w.bleed=.3;w.clot=0;w.dressing.kind='none'
        local row=H.emergencyButtons(p,M.state(p),w,available)
        for _,button in ipairs(row.buttons) do assert(button.x+button.width<=available-18) end
    """)
    check('body-region disclosure caret follows collapsed summary and expanded name',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local list=panel.listbox
        local item
        for _,entry in ipairs(list.items) do if entry.item.bodyPart:getIndex()==w.part then item=entry end end
        assert(item)
        for _,expanded in ipairs({false,true}) do
            panel.smSettings.expanded[w.part]=expanded;SM_UI_COMMANDS={}
            H.drawRow(list,0,item,false)
            local expected=M.fitText(M.partNames[w.part+1],H.listWidth(list)-40)..(expanded and ' v' or '')
            local found,headingX,caretX=false,nil,nil
            for _,cmd in ipairs(SM_UI_COMMANDS) do
                if cmd.kind=='text' and cmd.text==expected then found=true;headingX=cmd.x end
                if cmd.kind=='text' and cmd.text==' >' then caretX=cmd.x end
            end
            assert(found)
            if not expanded then
                assert(caretX and caretX>headingX)
                for _,cmd in ipairs(SM_UI_COMMANDS) do
                    if cmd.kind=='text' and cmd.y==4 and cmd.text~=' >' then assert(cmd.x<caretX) end
                end
            end
        end
    """)
    check('region strain stays separate from wound headings and nested status',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        local part=p:getBodyDamage():getBodyParts():get(w.part);part.getStiffness=function() return 25 end
        w.bleed=.08;w.clot=0;w.dressing.kind='ordinary';state.examined[w.id]=0;panel:focusRegion(w.part)
        local title,strain,bleed,dressing
        for i,row in ipairs(H.content(panel,w.part,400)) do
            if row.text==M.catalog[w.kind].label then title=i;assert(not row.bullet and row.indent==28) end
            if row.text==getText('IGUI_health_Stiffness') then strain=i;assert(row.bullet and row.indent==42) end
            if row.text==M.bleedingText(p,w) then bleed=i;assert(row.bullet and row.indent==56) end
            if row.dressingInfo then dressing=i;assert(row.bullet and row.indent==56) end
        end
        assert(strain and title and bleed and dressing and strain<title and title<bleed and bleed<dressing)
    """)
    check('muscle strain retains native thresholds and appears only with body-part details open',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL()
        local part=p:getBodyDamage():getBodyParts():get(w.part)
        for _,level in ipairs({4,5,19,20}) do
            part.getStiffness=function() return level end
            for _,expanded in ipairs({false,true}) do
                panel.smSettings.expanded[w.part]=expanded
                local found=false
                for _,row in ipairs(H.content(panel,w.part,H.listWidth(panel.listbox))) do
                    if row.text==getText('IGUI_health_MinorStiffness') or row.text==getText('IGUI_health_Stiffness') then
                        found=true;assert(row.bullet and row.indent==42)
                        assert(row.text==getText(level<20 and 'IGUI_health_MinorStiffness' or 'IGUI_health_Stiffness'))
                        assert(row.color[1]==(level<20 and 1 or .89))
                    end
                end
                assert(found==(expanded and level>=5))
            end
        end
    """)
    check('collapsed body parts keep expanded injury and strain rows hidden',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        p:getBodyDamage():getBodyParts():get(w.part).getStiffness=function() return 25 end
        w.bleed=.1;w.clot=0;w.dressing.kind='none'
        panel.smSettings.expanded[w.part]=false
        assert(#H.content(panel,w.part,400)==0)
        local color=H.headingColor(panel,w.part);assert(color[1]==1 and color[2]<1)
        panel.smSettings.expanded[w.part]=true
        local text=table.concat(H.lines(panel,w.part),' ')
        assert(string.find(text,M.catalog[w.kind].label,1,true) and string.find(text,getText('IGUI_health_Stiffness'),1,true))
        assert(string.find(text,M.bleedingText(p,w),1,true))
        state.injuries={};panel.smSettings.expanded[w.part]=false
        assert(H.managed(panel,w.part) and #H.content(panel,w.part,400)==0)
        color=H.headingColor(panel,w.part);assert(color[1]==1 and color[2]==1 and color[3]==1)
    """)
    check('collapsed summary selects urgent known injury, support and short bleeding status within available width',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.kind='gunshot';w.bleed=.1;w.clot=0;w.progress=0;w.stages={};w.dressing.kind='none'
        local a=H.compactSummary(panel,w.part,500)
        assert(#a==2 and a[1].text==M.catalog.gunshot.label and string.find(a[2].text,getText('UI_SM_CompactBleeding_moderate'),1,true))
        local fracture=M.add(state,'fracture',w.part,1,0);fracture.supported=true;fracture.supportType='SurvivorMedicine.StabilizationWrap'
        a=H.compactSummary(panel,w.part,500);assert(#a==3 and a[3].text==' +1')
        state.injuries={fracture};a=H.compactSummary(panel,w.part,500)
        assert(#a==2 and string.find(a[2].text,getText('UI_SM_CompactSupportNeeded'),1,true))
        w.bleed=0;w.clot=1;w.dressing.kind='ordinary';w.contamination=.9;state.examined[w.id]=true
        state.injuries={w};a=H.compactSummary(panel,w.part,500)
        assert(string.find(a[2].text,getText('UI_SM_DirtyWound'),1,true))
        local warning=H.compactSummary(panel,w.part,80)
        assert(#warning>0 and warning[1].text~=M.woundLabel(state,w))
        state.injuries={fracture}
        fracture.supportType='SurvivorMedicine.CastKit';a=H.compactSummary(panel,w.part,500)
        assert(string.find(a[2].text,getText('UI_SM_074'),1,true))
        state.injuries={};local hidden=M.add(state,'internal',w.part,1,0)
        assert(#H.compactSummary(panel,w.part,500)==0)
        state.injuries={w};local narrow=H.compactSummary(panel,w.part,45)
        local width=0;for _,segment in ipairs(narrow) do width=width+getTextManager():MeasureStringX(UIFont.Small,segment.text) end
        assert(width<=45)
    """)
    check('stabilized non-limb fracture shows stabilization without rigid support warning',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p=SM_HEALTH_PANEL();local state=M.state(p)
        for _,index in ipairs({6,7,8,9,10}) do
            state.injuries={};local w=M.add(state,'fracture',index,1,0)
            w.supported=true;w.supportType='SurvivorMedicine.StabilizationWrap';state.examined[w.id]=M.now()
            local summary=H.compactSummary(panel,index,500);local text=''
            for _,segment in ipairs(summary) do text=text..segment.text end
            assert(not string.find(text,getText('UI_SM_CompactSupportNeeded'),1,true))
            assert(string.find(text,getText('UI_SM_CompactStable'),1,true))
            for _,row in ipairs(M.WoundSummary.compact(p,state,w)) do assert(not string.find(type(row)=='table' and row.text or row,getText('UI_SM_162'),1,true)) end
        end
    """)
    check('heading tint follows effective bleeding severity without exposing unknown internal injury locations',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.clot=0;w.progress=0;w.stages={};w.dressing.kind='none';w.trauma=0;w.controlProgress=0
        for _,case in ipairs({{0,1},{.01,.65},{.10,.48},{.25,.30},{.50,.10}}) do
            w.bleed=case[1]/(M.location(w.part)*M.option('Bleeding'))
            local color=H.headingColor(panel,w.part)
            assert(color[1]==1 and color[2]==case[2] and color[3]==case[2])
        end
        state.injuries={};local hidden=M.add(state,'internal',w.part,1,0);hidden.bleed=5
        local color=H.headingColor(panel,w.part);assert(color[2]==1 and color[3]==1)
    """)
    check('vertical grip changes only manual height and reset restores the original height',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_PANEL();local H=M.HealthUI
        H.layout(panel);local width,height=panel.width,panel.height
        assert(panel.smResize.yonly and panel.smResize.target==panel)
        panel.smResize:resize(0,100)
        assert(panel.width==width and panel.height==height+100 and panel.smSettings.height==height+100)
        H.layout(panel);assert(panel.height==height+100)
        panel.smResetSize.callback(panel)
        assert(panel.height==height and panel.smSettings.height==nil)
        assert(panel.smResetSize:getRight()<panel.smResize:getX())
    """)
    check('screen-space resize stays stable despite moving grip coordinates and stale cached height',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_PANEL();local H=M.HealthUI
        H.layout(panel);local height=panel.height;local grip=panel.smResize
        local cursor=grip:getAbsoluteY()+4
        local originalMouseY=getMouseY
        getMouseY=function() return cursor end
        function grip:getMouseY() error('drag must not depend on moving widget coordinates') end
        function grip:setCapture(value) self.captured=value end
        local ok,err=pcall(function()
            assert(not grip.anchorBottom and grip.anchorTop)
            grip:onMouseDown(4,4);assert(grip.resizing and grip.captured)
            for step=1,5 do
                cursor=cursor+10;panel.height=height+900
                grip:onMouseMove(0,10)
                assert(panel.height==height+step*10)
                panel.smAppliedHeights={};panel:update()
                assert(panel.height==height+step*10 and #panel.smAppliedHeights==1)
                assert(panel.smAppliedHeights[1]==panel.height)
                for still=1,4 do
                    panel.height=height+700
                    grip:onMouseMoveOutside(0,0);panel:update()
                    assert(panel.height==height+step*10)
                end
            end
            cursor=cursor-25;grip:onMouseMoveOutside(0,-25)
            assert(panel.height==height+25)
            grip:onMouseUpOutside(4,4);assert(not grip.resizing and not grip.captured)
            cursor=cursor+100;grip:onMouseMove(0,100)
            assert(panel.height==height+25)
        end)
        getMouseY=originalMouseY;assert(ok,tostring(err))
    """)
    check('different wound types have individual controls and repeated types merge',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};s.dressings={};local a=M.add(s,'gunshot',0,1,0);local b=M.add(s,'scratch',0,1,0)
        assert(M.add(s,'gunshot',0,1,1)==a and a.severity==2)
        M.add(s,'internal',0,1,0)
        s.examined[a.id]=0;s.examined[b.id]=0
        panel.smSettings.expanded[0]=true;panel:updateBodyPartList()
        local titles={};local actions={}
        for _,row in ipairs(H.content(panel,0,H.listWidth(panel.listbox))) do
            if not row.bullet and (row.text==M.woundLabel(s,a) or row.text==M.woundLabel(s,b)) then titles[row.id]=row.text end
            if row.buttons then actions[row.id]=row end
        end
        assert(titles[a.id]~=titles[b.id] and actions[a.id] and actions[b.id])
        assert(actions[a.id].id==a.id and actions[b.id].id==b.id)
        SM_UI_COMMANDS={};M.Anatomy.drawCounts(panel.bodyPartPanel,s,panel.bodyPartPanel,0,0,1)
        local markers=0
        for _,call in ipairs(SM_UI_COMMANDS) do
            if call.text==getText('UI_SM_WoundCount','2') then markers=markers+1 end
            assert(call.text~=getText('UI_SM_WoundCount','3'))
        end
        assert(markers==1)
        a.dressing.kind='ordinary';b.dressing.kind='ordinary';assert(a.dressing~=b.dressing)
        local mini=M.MiniHealth:new(p);mini.hoverPart=0
        local styled=0
        for _,row in ipairs(mini:infoRows()) do
            if row.label and (string.find(row.label,M.woundLabel(s,a),1,true) or string.find(row.label,M.woundLabel(s,b),1,true)) then
                styled=styled+1;assert(row.color[1]==.65 and row.color[2]==.85)
            end
        end
        assert(styled==2)
        SM_UI_COMMANDS={};mini:prerender();local miniMarkers=0
        for _,call in ipairs(SM_UI_COMMANDS) do if call.text==getText('UI_SM_WoundCount','2') then miniMarkers=miniMarkers+1 end end
        assert(miniMarkers==1)
    """)
    check('existing regional tourniquet data is initialized once without inventing wound dressings',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        local other=M.add(s,'gunshot',w.part,1,0)
        s.tourniquets=nil
        w.dressing={kind='tourniquet',applied=12,security=.9,clean=1,saturation=0}
        other.dressing={kind='tourniquet',applied=12,security=.8,clean=1,saturation=0}
        M.state(p)
        assert(s.tourniquets[w.part].applied==12 and s.tourniquets[w.part].security==.8)
        assert(w.dressing.kind=='none' and other.dressing.kind=='none')
        local device=s.tourniquets[w.part];M.state(p);assert(s.tourniquets[w.part]==device)
    """)
    check('collapsed injury and strain tooltips retain clinical information without expanding or adding controls',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local H=M.HealthUI
        M.state(p).examined[w.id]=0;panel.smSettings.expanded[w.part]=false
        local bp=p:getBodyDamage():getBodyParts():get(w.part)
        bp.getStiffness=function() return 24 end
        panel:updateBodyPartList();local item
        for _,entry in ipairs(panel.listbox.items) do if entry.item.bodyPart:getIndex()==w.part then item=entry end end
        assert(#H.content(panel,w.part,H.listWidth(panel.listbox))==0)
        H.drawRow(panel.listbox,0,item,false)
        assert(string.find(item.tooltip,M.catalog[w.kind].label,1,true))
        assert(string.find(item.tooltip,getText('IGUI_health_Stiffness'),1,true))
        local headingEnd=string.find(item.tooltip,M.partNames[w.part+1],1,true)
        assert(headingEnd and string.find(item.tooltip,' <LINE>  <LINE> ',1,true))
        assert(not panel.smSettings.expanded[w.part])
        local closed=item.tooltip;panel.smSettings.expanded[w.part]=true
        assert(H.tooltip(panel,w.part)==closed)
        M.state(p).injuries={};panel.smSettings.expanded[w.part]=false
        assert(string.find(H.tooltip(panel,w.part),getText('IGUI_health_Stiffness'),1,true))
    """)
    check('hover colors match expanded statuses and bleeding has no extra gap before foreign material',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local H=M.HealthUI
        M.state(p).examined[w.id]=0;w.retained=true;w.dressing.kind='none';w.bleed=.01;w.clot=0
        p:getBodyDamage():getBodyParts():get(w.part).getStiffness=function() return 10 end
        panel.smSettings.expanded[w.part]=true
        local rows=H.content(panel,w.part,H.listWidth(panel.listbox));local bleed,foreign
        for i,row in ipairs(rows) do
            if row.text==M.bleedingText(p,w) then bleed=i end
            if row.text==getText('UI_SM_SummaryForeign') then foreign=i end
        end
        assert(bleed and foreign==bleed+1 and rows[bleed].gap==0)
        assert(H.rowHeight(rows[bleed])==getTextManager():getFontHeight(UIFont.Small)+1)
        panel.smSettings.expanded[w.part]=false
        local text=H.tooltip(panel,w.part)
        for _,row in ipairs(rows) do
            if not row.buttons and not row.next then
                local c=row.color or M.WoundSummary.labelColor
                local expected=string.format('<RGB:%.2f,%.2f,%.2f> ',c[1],c[2],c[3])..row.text
                assert(string.find(text,expected,1,true))
            end
        end
        assert(not panel.smSettings.expanded[w.part])
    """)
    check('Change and Examine share one two-slot row and both dispatch to their own actions',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.kind='burn';w.bleed=0;w.dressing.kind='ordinary';w.dressing.clean=.2;state.examined[w.id]=nil
        panel:focusRegion(w.part);H.layout(panel)
        local offset=getTextManager():getFontHeight(UIFont.Small)+6;local button,y
        for _,row in ipairs(H.content(panel,w.part,H.listWidth(panel.listbox))) do
            assert(row.next~='examine')
            if row.buttons then
                assert(#row.buttons==2 and row.buttons[1].key=='bandage' and row.buttons[2].next=='examine')
                button=row.buttons[2];y=offset+2
            end
            offset=offset+H.rowHeight(row)
        end
        assert(button)
        local queue=M.queue;local called
        M.queue=function(actor,id,key,patient) called={actor,id,key,patient} end
        panel.listbox:onMouseUp(button.x+3,y);M.queue=queue
        assert(called and called[1]==p and called[2]==w.id and called[3]=='examine' and called[4]==p)
    """)
    check('health window stays at native height as injuries and disclosures grow; only content scrolls',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        H.layout(panel);local height=panel.height
        for part=0,16 do
            M.add(state,'cut',part,1,0);panel.smSettings.expanded[part]=true
        end
        panel:updateBodyPartList();H.layout(panel)
        assert(panel.height==height and panel.listbox:getScrollHeight()>panel.listbox:getHeight())
        for part=0,16 do panel.smSettings.expanded[part]=false end
        H.layout(panel);assert(panel.height==height)
        assert(H.rowHeight({text='condition'})==getTextManager():getFontHeight(UIFont.Small)+1)
    """)
    check('only the interactive body is visible and native status geometry and scrollbar remain available',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local H=M.HealthUI
        panel.listbox.vscroll.x=9999;H.layout(panel)
        assert(not panel.healthPanel:getIsVisible() and panel.width>=panel.smBaseWidth and panel.height>=panel.smBaseHeight)
        panel:prerender();assert(panel.bodyPartPanel:getIsVisible())
        assert(panel.healthPanel.javaObject:getDamageStatusString())
        local bar=panel.listbox.vscroll
        assert(bar.x==panel.listbox:getWidth()-bar.width+1 and bar.y==0)
        assert(bar.height==panel.listbox:getHeight() and bar.visible)
    """)
    check('male and female healthy and injured bodies render only one visible outline',"""
        local M=SurvivorMedicine;local H=M.HealthUI
        for _,female in ipairs({false,true}) do
            for _,injured in ipairs({false,true}) do
                local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
                if not injured then s.injuries={} end
                p.isFemale=function() return female end
                local b=panel.smBaseLayout
                local figure=ISHealthBodyPartPanel:new(p,b.x,b.y);figure:initialise();panel:addChild(figure)
                panel.bodyPartPanel=figure;H.layout(panel);panel:prerender()
                SM_UI_COMMANDS={};figure:render();local outlines=0
                for _,call in ipairs(SM_UI_COMMANDS) do
                    if string.find(call.source or '','_outlines',1,true) and (call.a or 0)>0 then outlines=outlines+1 end
                end
                assert(outlines==1 and not panel.healthPanel:getIsVisible())
            end
        end
    """)
    check('overall status help follows warning text and is removed when leaving or hiding the health view',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        local rows=H.header(panel,panel.width);local activity
        for _,row in ipairs(rows) do if row.help=='activity' then activity=row end end
        assert(activity)
        panel.isMouseOver=function() return true end;panel.mx=activity.x+2;panel.my=activity.y+1
        H.statusHover(panel,rows);local tip=panel.smStatusTooltip
        assert(tip and tip.description==getText('UI_SM_StatusHelp_activity'))
        panel.mx=0;panel.my=0;H.statusHover(panel,rows)
        assert(tip.removed and not panel.smStatusTooltip)
        panel.mx=activity.x+2;panel.my=activity.y+1;H.statusHover(panel,rows)
        tip=panel.smStatusTooltip;panel.isReallyVisible=function() return false end;panel:update()
        assert(tip.removed and not panel.smStatusTooltip)
        panel.isReallyVisible=nil;s.examined[w.id]=0
        for _,kind in ipairs({'blood','anemia','sepsis','infection','internal','tourniquet','antibiotics'}) do
            s.blood=100;s.cells=100;s.sepsis=0;w.kind='cut';w.infection=0;w.dressing.kind='none';s.doses={};s.tourniquets={}
            if kind=='blood' then s.blood=20
            elseif kind=='anemia' then s.cells=40
            elseif kind=='sepsis' then s.sepsis=.5
            elseif kind=='infection' then w.infection=.8
            elseif kind=='internal' then w.kind='internal'
            elseif kind=='tourniquet' then s.tourniquets={[w.part]={applied=M.now()-100,security=1}}
            elseif kind=='antibiotics' then M.doseAntibiotic(s,M.now(),1) end
            local found=false
            for _,row in ipairs(H.header(panel,panel.width)) do if row.help==kind then found=true end end
            assert(found,'missing overall-status help: '..kind)
        end
    """)
    check('Antibodies retains its own eligibility visibility while display controls avoid overlap',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_PANEL()
        local btn=ISButton:new(0,0,100,24,'Antibodies',panel,function() end);panel._antibodiesBtn=btn
        btn:setVisible(false);M.HealthUI.layout(panel)
        assert(not btn:getIsVisible() and panel.smMedicines:getX()==panel.fitness:getRight()+10)
        btn:setVisible(true);M.HealthUI.layout(panel)
        assert(btn:getIsVisible() and btn:getX()==panel.fitness:getRight()+10 and panel.smMedicines:getX()>btn:getRight())
    """)
    check('any other queued action releases only pressure; rejected requests and pressure itself do not',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local rt=M.runtimeFor(p)
        local clear,add,tell=ISTimedActionQueue.clear,ISTimedActionQueue.add,M.tell
        M.tell=function() end
        ISTimedActionQueue.clear=function() error('handoff must not clear unrelated queued work') end
        local released=0
        local function hold()
            local action=setmetatable({key='direct',character=p,patient=p,id=w.id},{__index=M.Action})
            action.cleanup=function(self) released=released+1;M.Action.cleanup(self) end
            M.bindTreatmentAction(action,true);return action
        end
        local active=hold()
        M.releasePressureFor({character=p});assert(released==1 and not rt.pressure and active.finished)
        released=0;active=hold()
        M.releasePressureFor({key='direct',character=p});assert(released==0 and rt.pressure==w.id)
        active:cleanup();released=0;rt.pressureReturn=nil
        M.releasePressureFor({key='examine',character=p});assert(released==0)
        active=hold()
        ISTimedActionQueue.add=function() error('invalid treatment must not be queued') end
        M.queue(p,999999,'examine');assert(rt.pressure==w.id and released==0)
        active:cleanup();rt.pressureReturn=nil
        ISTimedActionQueue.clear=clear;ISTimedActionQueue.add=add;M.tell=tell
    """)
    check('cooperative SP pressure targets the patient even when both characters share wound IDs',"""
        local M=SurvivorMedicine
        local doctor,dw=SM_HEALTH_PLAYER();local patient,pw=SM_HEALTH_PLAYER()
        patient.getPlayerNum=function() return 1 end
        M.runtime[0]=nil;M.runtime[1]=nil
        local action=setmetatable({character=doctor,patient=patient,id=pw.id,key='direct'},{__index=M.Action})
        action.forceStop=function() error('unexpected rejection') end
        action.setActionAnim=function() end;action.setOverrideHandModels=function() end;action.setAnimVariable=function() end
        M.Action.start(action)
        local dr,pr=M.runtimeFor(doctor),M.runtimeFor(patient)
        assert(dw.id==pw.id and dr.pressure==nil and pr.pressure==pw.id and pr.pressureOwner==action)
        assert(dr.treatmentAction==action and pr.action==action and dr.action==nil)
        assert(M.bleedRate(dw,dr.pressure==dw.id,M.state(doctor))==dw.bleed*M.location(dw.part))
        assert(M.bleedRate(pw,pr.pressure==pw.id,M.state(patient))==0)
        M.Action.cleanup(action)
        assert(dr.treatmentAction==nil and pr.action==nil and pr.pressure==nil and pr.pressureOwner==nil)
        M.runtime[0]=nil;M.runtime[1]=nil
    """)
    check('SP cooperative care rejects dead distant or moved patients before spending supplies',"""
        local M=SurvivorMedicine
        local doctor=SM_HEALTH_PLAYER();local patient,w=SM_HEALTH_PLAYER()
        patient.getPlayerNum=function() return 1 end
        local x,z,dead=0,0,false
        doctor.getX=function() return 0 end;doctor.getY=function() return 0 end;doctor.getZ=function() return 0 end
        patient.getX=function() return x end;patient.getY=function() return 0 end;patient.getZ=function() return z end
        patient.isDead=function() return dead end
        local function action()
            local a=M.Action:new(doctor,w.id,'ordinary',patient)
            a.setActionAnim=function() end;a.setOverrideHandModels=function() end;a.setAnimVariable=function() end
            a.forceStop=function(self) self.stopped=true;self:cleanup() end
            return a
        end
        M.runtime[0]=nil;M.runtime[1]=nil
        local a=action();assert(a:isValid())
        x=20;assert(not a:isValid())
        z=1;x=0;assert(not a:isValid())
        z=0;dead=true;assert(not a:isValid())
        dead=false;local before=#M.T.inventory(doctor:getInventory())
        a=action();a:start();x=.2
        assert(not a:isValid() and not a:complete())
        assert(#M.T.inventory(doctor:getInventory())==before and w.dressing.kind=='none')
        assert(not M.runtimeFor(doctor).treatmentAction and not M.runtimeFor(patient).action)
        x=0;a=action();a:start();dead=true
        assert(not a:complete() and #M.T.inventory(doctor:getInventory())==before and w.dressing.kind=='none')
        dead=false
        x=20;a=action();a:start()
        assert(a.stopped and not M.runtimeFor(doctor).treatmentAction and w.dressing.kind=='none')
        M.runtime[0]=nil;M.runtime[1]=nil
    """)
    check('cooperative held pressure is released when its patient moves',"""
        local M=SurvivorMedicine;local doctor=SM_HEALTH_PLAYER();local patient,w=SM_HEALTH_PLAYER()
        patient.getPlayerNum=function() return 1 end
        local x=0
        doctor.getX=function() return 0 end;doctor.getY=function() return 0 end;doctor.getZ=function() return 0 end
        patient.getX=function() return x end;patient.getY=function() return 0 end;patient.getZ=function() return 0 end
        M.runtime[0]=nil;M.runtime[1]=nil
        local a=M.Action:new(doctor,w.id,'direct',patient)
        a.setActionAnim=function() end;a.setOverrideHandModels=function() end;a.setAnimVariable=function() end
        a:start();assert(M.runtimeFor(patient).pressure==w.id)
        x=.2;assert(not a:isValid());a:cleanup()
        assert(not M.runtimeFor(patient).pressure and not M.runtimeFor(patient).pressureOwner)
        M.runtime[0]=nil;M.runtime[1]=nil
    """)
    check('Quick wound care survives perform-before-complete but cannot commit after cancellation',"""
        local M=SurvivorMedicine;local p,w=SM_HEALTH_PLAYER()
        local function action()
            local a=M.Action:new(p,w.id,'ordinary',p)
            a.setActionAnim=function() end;a.setOverrideHandModels=function() end;a.setAnimVariable=function() end
            a:start();return a
        end
        local before=#M.T.inventory(p:getInventory());local a=action()
        local log,xp=ISLogSystem,addXp;ISLogSystem={logAction=function() end};addXp=function() end
        local ok,err=pcall(function()
            local nextAction=M.Action:new(p,w.id,'ordinary',p)
            a:perform();assert(nextAction:waitToStart())
            assert(a:complete() and w.dressing.kind=='ordinary')
            assert(not nextAction:waitToStart())
            assert(#M.T.inventory(p:getInventory())==before-1 and a:complete())
            local cancelled=action();cancelled:stop()
            assert(not cancelled:complete() and #M.T.inventory(p:getInventory())==before-1)
        end)
        ISLogSystem=log;addXp=xp;assert(ok,err)
    """)
    check('queued fracture stabilizations wait for the first supply commit',"""
        local M=SurvivorMedicine;local p=SM_HEALTH_PLAYER();local state=M.state(p)
        local first=M.add(state,'fracture',0,1,0);local second=M.add(state,'fracture',1,1,0)
        local a=M.Action:new(p,first.id,'stabilize',p)
        local b=M.Action:new(p,second.id,'stabilize',p)
        for _,action in ipairs({a,b}) do
            action.setActionAnim=function() end;action.setOverrideHandModels=function() end;action.setAnimVariable=function() end
        end
        local log,xp=ISLogSystem,addXp;ISLogSystem={logAction=function() end};addXp=function() end
        local ok,err=pcall(function()
            a:start();local firstCloth=a.plan[1].item
            a:perform();assert(b:waitToStart() and not first.supported)
            assert(a:complete() and first.supported and not b:waitToStart())
            b:start();assert(b.plan[1].item~=firstCloth)
            b:perform();assert(b:complete() and second.supported)
        end)
        ISLogSystem=log;addXp=xp;assert(ok,err)
    """)
    check('ownership cleanup preserves incoming care and newer pressure while retiring its own action',"""
        local M=SurvivorMedicine
        local doctor=SM_HEALTH_PLAYER();local patient=SM_HEALTH_PLAYER();local other=SM_HEALTH_PLAYER()
        patient.getPlayerNum=function() return 1 end;other.getPlayerNum=function() return 2 end
        M.runtime[0]=nil;M.runtime[1]=nil;M.runtime[2]=nil
        local incoming={character=other,patient=doctor,key='direct',id=1}
        local outgoing={character=doctor,patient=patient,key='direct',id=1}
        M.bindTreatmentAction(incoming,true);M.bindTreatmentAction(outgoing,true)
        local dr,pr=M.runtimeFor(doctor),M.runtimeFor(patient)
        assert(dr.action==incoming and dr.treatmentAction==outgoing and dr.pressureOwner==incoming)
        M.releaseTreatmentAction(outgoing)
        assert(dr.action==incoming and dr.pressureOwner==incoming and dr.pressure==1 and dr.treatmentAction==nil)
        M.bindTreatmentAction(outgoing,true)
        local newer={character=doctor,patient=patient,key='direct',id=2}
        M.bindTreatmentAction(newer,true);M.releaseTreatmentAction(outgoing)
        assert(dr.treatmentAction==newer and pr.action==newer and pr.pressure==2 and pr.pressureOwner==newer)
        M.releaseTreatmentAction(newer);M.releaseTreatmentAction(incoming)
        assert(pr.pressure==nil and dr.pressure==nil)
        M.runtime[0]=nil;M.runtime[1]=nil;M.runtime[2]=nil
    """)
    check('queueing an action does not cancel another healer holding pressure on this character',"""
        local M=SurvivorMedicine;local p=SM_HEALTH_PLAYER();local rt=M.runtimeFor(p)
        local clear=ISTimedActionQueue.clear
        ISTimedActionQueue.clear=function() error('incoming treatment was mistaken for outgoing pressure') end
        local incoming={key='direct'};rt.action=incoming;rt.pressure=1;rt.pressureOwner=incoming
        local previous=rt.treatmentAction;rt.treatmentAction=nil
        local ok,err=pcall(function() M.releasePressureFor({character=p,key='examine'}) end)
        ISTimedActionQueue.clear=clear;rt.action=nil;rt.pressure=nil;rt.pressureOwner=nil;rt.treatmentAction=previous
        assert(ok,err)
    """)
    check('native strain is explicitly tinted on every affected main-body region without requiring a custom wound or selection',"""
        local M=SurvivorMedicine;local panel,p=SM_HEALTH_PANEL();M.state(p).injuries={}
        local parts=p:getBodyDamage():getBodyParts()
        parts:get(2).getStiffness=function() return 25 end
        parts:get(14).getStiffness=function() return 10 end
        local figure=panel.bodyPartPanel;figure.selectedBp=false
        local calls={};local draw=figure.drawTexture
        figure.drawTexture=function(self,texture,x,y,alpha,r,g,b)
            calls[#calls+1]={texture=texture,alpha=alpha,r=r,g=g,b=b}
        end
        M.Anatomy.overlays(figure);assert(#calls==2)
        assert(calls[1].texture==figure.bps[3].texture and calls[1].r==.89 and calls[1].alpha>.3)
        assert(calls[2].texture==figure.bps[15].texture and calls[2].r==1 and calls[2].g==.58)
        figure.drawsNativeStrain=true;calls={};M.Anatomy.overlays(figure);assert(#calls==0)
        figure.drawTexture=draw
    """)
    check('ordinary anatomy clicks select safely without a dragged-item table',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local figure=panel.bodyPartPanel
        local drag=ISMouseDrag.dragging;ISMouseDrag.dragging=nil
        local bp=figure.bps[w.part+1]
        assert(figure:onMouseUp(bp.centerX,bp.centerY))
        assert(panel.smSelected==w.part and panel.smSettings.expanded[w.part])
        ISMouseDrag.dragging=drag
    """)
    check('direct pressure is not a prerequisite for bandaging or closing an ordinary open wound',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.bleed=.3;w.clot=0;w.dressing.kind='none'
        assert(M.T.eligible(s,w,'ordinary') and M.T.eligible(s,w,'pressure') and M.T.eligible(s,w,'close'))
        assert(not M.runtimeFor(p).pressure and not w.stages.control)
    """)
    check('antibodies button and callback remain intact beside native Fitness',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_TEST_PANEL
        local fn=function() end
        local btn=ISButton:new(panel.fitness:getRight()+12,panel.fitness:getY(),100,25,'Antibodies',panel,fn)
        panel._antibodiesBtn=btn
        M.HealthUI.layout(panel)
        assert(btn:getX()==panel.fitness:getRight()+10 and btn:getY()==panel.fitness:getY() and btn.callback==fn)
        assert(panel.smMedicines:getX()>btn:getRight())
        panel._antibodiesBtn=nil
    """)
    check('treatment menus hide undiscovered interventions',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local state=M.state(p)
        w.retained=true;w.abscess=.6
        assert(not M.treatmentKnown(state,w,'extract') and not M.treatmentKnown(state,w,'drain'))
        assert(M.treatmentKnown(state,w,'pressure') and M.treatmentKnown(state,w,'examine'))
        state.examined[w.id]=M.now()
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w)
        local found={}
        for _,opt in ipairs(SM_MENU_LEAVES(menu)) do
            if opt.callback==M.queue then found[opt.args[2]]=true end
        end
        assert(found.extract and found.drain)
    """)
    check('joint damage offers support, while joint adjustment is for dislocation',"""
        local M=SurvivorMedicine;local panel,p=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};local joint=M.add(s,'joint',0,1,0);s.examined[joint.id]=0
        assert(M.menuAvailable(s,joint,'support') and not M.menuAvailable(s,joint,'reduce'))
        assert(not M.menuAvailable(s,joint,'repair') and not M.menuAvailable(s,joint,'close'))
        local dislocated=M.add(s,'dislocation',0,1,0);s.examined[dislocated.id]=0
        assert(M.menuAvailable(s,dislocated,'reduce'))
        local gunshot=M.add(s,'gunshot',0,1,0);s.examined[gunshot.id]=0
        assert(M.menuAvailable(s,gunshot,'repair') and M.menuAvailable(s,gunshot,'close'))
    """)
    check('surgical menu actions follow stage prerequisites and empty groups are omitted',"""
        local M=SurvivorMedicine;local panel,p=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};local w=M.add(s,'gunshot',0,1,0);s.examined[w.id]=0
        local function available()
            local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w);local keys={}
            for _,option in ipairs(SM_MENU_LEAVES(menu)) do
                if option.callback==M.queue then
                    keys[option.args[2]]=true;assert(M.menuAvailable(s,w,option.args[2]))
                end
            end
            return keys
        end
        local keys=available();assert(not keys.control and not keys.explore and keys.repair and keys.close and not keys.dress)
        w.stages.control={};keys=available();assert(not keys.explore and keys.repair and keys.close)
        w.stages.repair={};keys=available();assert(keys.close and not keys.dress)
        w.stages.close={};keys=available();assert(not keys.dress and not keys.close)
        local bruise=M.add(s,'bruise',3,1,0);s.examined[bruise.id]=0
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,bruise)
        for _,option in ipairs(menu.options) do assert(not option.subMenu) end
    """)
    check('examined infected gunshots retain emergency stitches with a warning',"""
        local M=SurvivorMedicine;local panel,p=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};local w=M.add(s,'gunshot',6,1,0);w.infection=.297
        assert(M.menuAvailable(s,w,'close'))
        local warning=getText('UI_SM_EmergencyStitchInfectionWarning')
        assert(not string.find(M.treatmentTooltip(p,w,'close',true,nil,p),warning,1,true))
        s.examined[w.id]=0;assert(M.menuAvailable(s,w,'close'))
        assert(string.find(M.treatmentTooltip(p,w,'close',true,nil,p),warning,1,true))
    """)
    check('completed examinations disappear and topical washing dressing groups preserve their action routes',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.contamination=.6
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w);local examine=false
        for _,option in ipairs(SM_MENU_LEAVES(menu)) do if option.args[2]=='examine' then examine=true end end
        assert(examine)
        s.examined[w.id]=0;menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w)
        local groups={}
        for _,option in ipairs(menu.options) do if option.subMenu then groups[option.name]=option.subMenu end end
        assert(groups[getText('UI_SM_124')] and groups[getText('UI_SM_MenuClean')] and groups[getText('UI_SM_MenuPoultice')])
        local topical={}
        for _,option in ipairs(groups[getText('UI_SM_MenuPoultice')].options) do
            topical[option.args[2]]=true;assert(option.target==p and option.args[1]==w.id and option.args[3]==p)
        end
        assert(not topical.disinfect and not topical.iodine and topical.plantain and topical.garlic)
        local disinfect={}
        for _,option in ipairs(SM_MENU_LEAVES(groups[getText('UI_SM_MenuClean')])) do disinfect[option.args[2]]=true end
        assert(disinfect.disinfect and disinfect.iodine and disinfect.wash and not disinfect.clean)
        for _,option in ipairs(SM_MENU_LEAVES(menu)) do assert(option.args[2]~='examine') end
        w.abscess=.6;assert(not M.menuAvailable(s,w,'close'))
        w.abscess=0;w.infection=.4;assert(not M.menuAvailable(s,w,'close'))
        w.infection=0;w.deadTissue=.2;assert(not M.menuAvailable(s,w,'close'))
        w.deadTissue=0;w.contamination=0;assert(M.menuAvailable(s,w,'close'))
        s.injuries={};local bruise=M.add(s,'bruise',3,1,0);s.examined[bruise.id]=0
        assert(not M.hasMenuTreatments(p,bruise))
        panel:updateBodyPartList();assert(panel:doBodyPartContextMenu(p:getBodyDamage():getBodyParts():get(3),0,0)==nil)
    """)
    check('independent dressing appears only under its wound',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};s.dressings={};local deep=M.add(s,'deep',2,1,0);local burn=M.add(s,'burn',2,1,0)
        s.examined[deep.id]=0;s.examined[burn.id]=0;panel.smSettings.expanded[2]=true
        deep.dressing={kind='ordinary',clean=1,saturation=0,security=1}
        local visible={}
        for _,row in ipairs(H.content(panel,2,400)) do if row.dressingInfo then visible[row.id]=true end end
        assert(visible[deep.id] and not visible[burn.id] and deep.dressing~=burn.dressing)
    """)
    check('irrigation sits in the cleaning group and requires exposed access',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p);s.examined[w.id]=0
        w.kind='deep';w.contamination=.6;w.stages.control=true;w.stages.explore=true;w.stages.repair=true
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w);local groups={}
        for _,option in ipairs(menu.options) do
            if option.subMenu then groups[option.name]=option.subMenu end
        end
        local clean=groups[getText('UI_SM_MenuClean')].options
        assert(#clean==2 and clean[1].subMenu and clean[2].args[2]=='clean')
        assert(M.menuAvailable(s,w,'close'),'dirty wounds can be closed with increased risk')
        w.dressing.kind='pressure';assert(M.menuAvailable(s,w,'clean') and not M.T.eligible(s,w,'clean'))
        w.dressing.kind='none';w.stages.close={};assert(not M.menuAvailable(s,w,'clean'))
        local dressing=ISContextMenu.get();M.addDressingOptions(dressing,p,w)
        for _,option in ipairs(SM_MENU_LEAVES(dressing)) do assert(not option.args or option.args[2]~='dress') end
        for _,option in ipairs(dressing.options) do
            if option.subMenu then assert(option.name==getText("UI_SM_MenuOrdinary") or option.name==getText("UI_SM_320") or option.name==getText("UI_SM_301") or option.name==getText("UI_SM_474")) end
        end
    """)
    check('clean shortcut remains available alongside emergency actions after dressing removal',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.kind='cut';w.bleed=.3;w.clot=0;w.contamination=.6;w.stages={}
        w.dressing.kind='none';panel:focusRegion(w.part)
        local clean,pressure,bandage=0,false,false
        for _,row in ipairs(H.content(panel,w.part,300)) do
            if row.next=='cleanMenu' or row.next=='wash' then clean=clean+1 end
            for _,button in ipairs(row.buttons or {}) do
                pressure=pressure or button.key=='direct';bandage=bandage or button.key=='bandage'
                if button.next=='wash' then clean=clean+1 end
            end
        end
        assert(clean==1, 'clean shortcut must remain visible')
        assert(bandage, 'bandage shortcut must remain visible')
        w.bleed=0;w.contamination=0;w.sterileUntil=0
        local shortcut=false
        for _,row in ipairs(H.content(panel,w.part,300)) do if row.next=='disinfectMenu' and row.text==getText('UI_SM_112') then shortcut=true end end
        assert(shortcut and M.menuAvailable(s,w,'disinfect'))
        local menu=H.quickTreatment(panel,w.id,'disinfectMenu');assert(menu)
        local found={};for _,option in ipairs(SM_MENU_LEAVES(menu)) do found[option.args[2]]=true end
        assert(found.disinfect and found.iodine and not found.wash and not found.clean)
    """)
    check('clean button opens applicable disinfection and irrigation or washing choices',"""
        local M=SurvivorMedicine;local H=M.HealthUI;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.examined[w.id]=0;w.bleed=0;w.contamination=.6;w.sterileUntil=0;w.stages={}
        local oldX,oldY=getMouseX,getMouseY;getMouseX=function() return 100 end;getMouseY=function() return 120 end
        for _,case in ipairs({{'deep','clean'},{'cut','wash'}}) do
            w.kind=case[1]
            local menu=H.quickTreatment(panel,w.id,case[2]);assert(menu)
            local found={}
            for _,option in ipairs(SM_MENU_LEAVES(menu)) do found[option.args[2]]=true end
            assert(found[case[2]] and found.disinfect and found.iodine)
            assert(not found.ordinary and not found.close)
        end
        getMouseX,getMouseY=oldX,oldY
    """)
    check('TOC hides custom tourniquet menu choices while existing custom devices retain release',"""
        local original=getActivatedMods
        local ok,err=pcall(function()
            getActivatedMods=function() return {contains=function(_,id) return id=='TheOnlyCurePlus' end} end
            local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p);s.examined[w.id]=0
            local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w)
            for _,option in ipairs(SM_MENU_LEAVES(menu)) do assert(option.args[2]~='tourniquet') end
            s.tourniquets[w.part]={applied=M.now(),security=1}
            menu=ISContextMenu.get();M.addDressingOptions(menu,p,w)
            local release=false
            for _,option in ipairs(SM_MENU_LEAVES(menu)) do
                assert(option.args[2]~='tourniquet');if option.args[2]=='release' then release=true end
            end
            assert(release)
        end)
        getActivatedMods=original;assert(ok,err)
    """)
    check('all treatment menu leaves explain their purpose and supplied or missing requirements',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p);s.examined[w.id]=0
        local menu=ISContextMenu.get();M.addTreatmentMenus(menu,p,w)
        for _,option in ipairs(SM_MENU_LEAVES(menu)) do
            local key=option.args[2];assert(option.toolTip and option.toolTip.name)
            local text=option.toolTip.description
            assert(string.find(text,getText('UI_SM_Help_'..key),1,true))
            if option.notAvailable then assert(string.find(text,'<RGB:1,0.65,0.55>',1,true)) end
        end
        local dressing=ISContextMenu.get();M.addDressingOptions(dressing,p,w)
        for _,option in ipairs(SM_MENU_LEAVES(dressing)) do assert(option.toolTip and option.toolTip.description) end
    """)
    check('tooltip supply preview matches actual reservations without consuming or preparing items',"""
        local M=SurvivorMedicine;local p,w=SM_UI_PLAYER('cut');local inventory=p:getInventory()
        local before=M.T.inventory(inventory);local bottle
        for _,item in ipairs(before) do if item:getFullType()=='Base.Disinfectant' then bottle=item end end
        local amount=bottle:getFluidContainer():getAmount()
        local text=M.treatmentTooltip(p,w,'disinfect',true)
        assert(string.find(text,bottle:getDisplayName(),1,true))
        assert(string.find(text,getText('UI_SM_TipLitres','0.05'),1,true))
        assert(bottle:getFluidContainer():getAmount()==amount and #M.T.inventory(inventory)==#before)
        local pressure=M.treatmentTooltip(p,w,'pressure',true)
        assert(string.find(pressure,getText('UI_SM_TipItems','2'),1,true))
        w.procedures={pressure={units={},total=2,paid={dressing=1}}}
        pressure=M.treatmentTooltip(p,w,'pressure',true)
        assert(string.find(pressure,getText('UI_SM_TipItems','1'),1,true))
        assert(not string.find(pressure,getText('UI_SM_TipItems','2'),1,true))
        local extraction=M.treatmentTooltip(p,w,'extract',true)
        assert(string.find(extraction,getText('UI_SM_TipKept','1'),1,true))
        local none=M.treatmentTooltip(p,w,'direct',true)
        assert(string.find(none,getText('UI_SM_TipNoSupplies'),1,true))
    """)
    check('anatomy remains visible without dragging and hidden Health does not resize other tabs',"""
        local M=SurvivorMedicine;local panel=SM_HEALTH_TEST_PANEL
        M.HealthUI.select(panel,0);panel.bodyPartPanel:setVisible(false)
        panel:prerender()
        assert(panel.bodyPartPanel:getIsVisible() and panel.smSelected==0)
        panel.width=321;panel.height=456
        panel.isReallyVisible=function() return false end
        panel:update()
        assert(panel.width==321 and panel.height==456)
        panel.isReallyVisible=nil;M.HealthUI.layout(panel)
    """)
    # Preserve UI settings using PZ's real ModData serializer.
    check('critical overlays pulse on effective bleeding and known sepsis sources without revealing unknown sources',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.bleed=.5;w.clot=0;w.progress=0;w.dressing.kind='none'
        assert(M.Anatomy.critical(p,s,w))
        local ms=SM_UI_MS;SM_UI_MS=325;SM_UI_COMMANDS={};M.Anatomy.overlays(panel.bodyPartPanel)
        local peak
        for _,cmd in ipairs(SM_UI_COMMANDS) do if string.find(cmd.source or '','scratch') then peak=cmd.a end end
        SM_UI_MS=975;SM_UI_COMMANDS={};M.Anatomy.overlays(panel.bodyPartPanel)
        local low
        for _,cmd in ipairs(SM_UI_COMMANDS) do if string.find(cmd.source or '','scratch') then low=cmd.a end end
        assert(peak and low and peak>low and low>0)
        w.bleed=0;w.infection=.4;s.sepsis=.5
        assert(not M.Anatomy.critical(p,s,w))
        s.examined[w.id]=0;assert(M.Anatomy.critical(p,s,w))
        w.infection=0;assert(not M.Anatomy.critical(p,s,w))
        local secret=M.add(s,'internal',7,1,0)
        assert(not M.Anatomy.critical(p,s,secret))
        SM_UI_MS=ms
    """)
    check('antibiotic coverage is conditional and symptom-safe, and field values use the subtitle color',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        assert(not M.WoundSummary.antibioticActive(s))
        w.infection=.4;assert(not M.WoundSummary.antibioticActive(s))
        s.examined[w.id]=0;assert(not M.WoundSummary.antibioticActive(s))
        w.infection=0;assert(not M.WoundSummary.antibioticActive(s))
        M.doseAntibiotic(s,M.now(),1,1);assert(M.WoundSummary.antibioticActive(s))
        s.doses[1].expires=M.now();assert(not M.WoundSummary.antibioticActive(s))
        s.doses={};s.sepsis=.4;assert(not M.WoundSummary.antibioticActive(s))
        local header=M.HealthUI.header(panel,900)
        for _,row in ipairs(header) do assert(row.text~=getText('UI_SM_036')) end
        M.doseAntibiotic(s,M.now(),.1,1)
        local active=false
        for _,row in ipairs(M.HealthUI.header(panel,900)) do if row.text==getText('UI_SM_036') then active=true end end
        assert(active)
        local rows=M.WoundSummary.display(getText('UI_SM_176')..getText('UI_SM_Early'),300)
        assert(#rows==1 and rows[1].labelColor[1]==.95 and rows[1].color[1]==.65 and rows[1].indent>0)
    """)
    check('mini-health part hover is regional and bar hover owns the overall statistics',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        M.add(s,'fracture',13,1,0);s.examined[w.id]=0
        local mini=M.MiniHealth:new(p);mini.hoverPart=0
        local lines=mini:infoLines();local text=table.concat(lines,' ')
        assert(lines[1]==M.partNames[1] and not string.find(text,M.catalog.fracture.label,1,true))
        assert(not string.find(text,getText('UI_SM_Health'),1,true) and not string.find(text,getText('UI_SM_MiniHint'),1,true))
        mini.hoverPart=nil;lines=mini:infoLines();text=table.concat(lines,' ')
        assert(string.find(text,getText('UI_SM_Health'),1,true) and string.find(text,getText('UI_SM_Blood'),1,true))
        assert(not string.find(text,M.catalog[w.kind].label,1,true))
    """)
    check('compact summaries hide numeric clutter and preserve findings and diagnosis gates',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        w.retained=true;w.infection=.4;w.dressing.kind='pressure';s.examined[w.id]=0
        local text=table.concat(M.WoundSummary.compact(p,s,w),' ')
        assert(string.find(text,getText('UI_SM_SummaryForeign'),1,true))
        assert(not string.find(text,'%%') and not string.find(text,'Completed') and not string.find(text,'Remaining'))
        assert(M.WoundSummary.next(p,s,w)~='close')
        assert(not string.find(table.concat(M.WoundSummary.more(p,s,w),' '),'deferred'))
        for _,line in ipairs(M.WoundSummary.more(p,s,w)) do
            assert(not string.find(line,'Treatment Needed',1,true))
        end
        assert(not string.find(table.concat(M.HealthUI.lines(panel,w.part),' '),'Treatment Needed',1,true))
        local mini=M.MiniHealth:new(p);mini.hoverPart=w.part
        assert(not string.find(table.concat(mini:infoLines(),' '),'Treatment Needed',1,true))
        s.examined[w.id]=nil;text=table.concat(M.WoundSummary.compact(p,s,w),' ')
        assert(not string.find(text,getText('UI_SM_SummaryForeign'),1,true))
        assert(not string.find(text,M.infectionStage(w),1,true))
        local hidden=M.add(s,'internal',7,1,0,{retained=true})
        assert(#M.WoundSummary.more(p,s,hidden)==0 and M.WoundSummary.next(p,s,hidden)=='examine')
        panel:focusRegion(7)
        assert(not string.find(table.concat(M.WoundSummary.consolidated(p,s,hidden),' '),getText('UI_SM_SummaryForeign'),1,true))
    """)
    check('overall status uses activity advice and qualitative volume and red-cell deficits',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        local function lines()
            local rows=M.HealthUI.header(panel,900);local text={}
            for _,row in ipairs(rows) do text[#text+1]=row.text end
            return rows,table.concat(text,' ')
        end
        local rows,text=lines()
        assert(rows[2].text==getText('UI_SM_285') and not string.find(text,'%%'))
        local cases={{94,69,'light','mild'},{74,49,'moderate','moderate'},
            {54,29,'heavy','severe'},{29,22,'critical','severe'}}
        for _,case in ipairs(cases) do
            s.blood=case[1];s.cells=case[2];rows,text=lines()
            assert(string.find(text,getText('UI_SM_BloodLoss_'..case[3]),1,true))
            assert(string.find(text,getText('UI_SM_Anemia_'..case[4]),1,true))
            assert(not string.find(text,'%%'))
        end
        s.blood=100;s.cells=45;rows,text=lines()
        assert(string.find(text,getText('UI_SM_Anemia_moderate'),1,true))
        assert(not string.find(text,getText('UI_SM_BloodLoss_light'),1,true))
        s.cells=100;s.injuries={};rows,text=lines()
        assert(rows[2].text==panel.healthPanel.javaObject:getDamageStatusString() and #rows==2)
        M.HealthUI.layout(panel)
        local nativeWidth=panel.width
        s.sepsis=.6;M.HealthUI.layout(panel)
        local warning=getText('UI_SM_458');local count=0
        for _,row in ipairs(M.HealthUI.header(panel,panel.width)) do
            if row.text==warning then
                count=count+1
                assert(row.x+getTextManager():MeasureStringX(UIFont.Small,row.text)<=panel.width-12)
            end
        end
        assert(count==1,'sepsis instruction was split across header rows')
        s.sepsis=0;M.HealthUI.layout(panel)
        assert(panel.width==nativeWidth,'sepsis width persisted in healthy view')
    """)
    check('qualitative bleeding bands respond to dressings and held pressure',"""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
        w.part=2;w.clot=0;w.progress=0;w.trauma=0;w.controlProgress=0
        for _,entry in ipairs({{0,'none'},{.025,'light'},{.1,'moderate'},{.25,'heavy'},{.5,'extreme'}}) do
            w.bleed=entry[1]
            assert(M.bleedingText(p,w)==getText('UI_SM_Bleeding_'..entry[2]))
        end
        M.runtimeFor(p).pressure=w.id
        assert(M.bleedingText(p,w)==getText('UI_SM_Bleeding_heavy'))
        M.runtimeFor(p).pressure=nil;M.state(p).tourniquets={[w.part]={applied=0,security=1}}
        assert(math.abs(M.bleedRate(w,false,M.state(p))-.05)<.000001)
    """)
    check('Mini Health Plus display yields to the integrated widget without changing its configuration',"""
        local M=SurvivorMedicine;local active=getActivatedMods;local mhp=TwisTonFire_MHP
        local installed=M.adaptersInstalled;M.adaptersInstalled=false
        getActivatedMods=function() return {contains=function(self,id) return id=='MiniHealthPlus' end} end
        local panel={playerNeedsTreatment=function() return false end,
            refreshGameModOptionVisibility=function(self,enabled) self.enabled=enabled end}
        local handle=setmetatable({enabled=true},{__index=panel})
        TwisTonFire_MHP={handle=handle,MiniHealthPanel=panel,MiniHealthTreatment={doBodyPartContextMenu=function() end}}
        M.installAdapters();assert(handle.enabled==false)
        handle:refreshGameModOptionVisibility(true,false);assert(handle.enabled==false)
        local option=M.option;M.option=function(key) if key=='MiniHealth' then return false end return option(key) end
        handle:refreshGameModOptionVisibility(true,false);assert(handle.enabled==true)
        M.option=option;M.enabled=false
        handle:refreshGameModOptionVisibility(true,false);assert(handle.enabled==true)
        M.enabled=true;M.adaptersInstalled=installed;getActivatedMods=active;TwisTonFire_MHP=mhp
    """)
    settings=run('return SM_HEALTH_TEST_PLAYER:getModData().SM_HealthUI','health preferences')[1]
    buffer=J('java.nio.ByteBuffer').allocate(8192);settings.save(buffer);buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')());restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    assert restored.rawget('expanded').rawget(0.0)
    checks.append({'name':'native ModData preserves expanded body-region preferences','passed':True})
    def plain(table):
        out={};it=table.iterator()
        while it.advance():
            v=it.getValue()
            if hasattr(v,'iterator'):v=plain(v)
            elif not isinstance(v,(str,int,float,bool)):v=str(v)
            out[str(it.getKey())]=v
        return out
    medical=run("""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};s.dressings={};local a=M.add(s,'gunshot',0,1,0);local b=M.add(s,'scratch',0,1,0)
        a.dressing={kind='ordinary',clean=.8,security=.9,saturation=.3,itemType='Base.Bandage'}
        s.tourniquets={[0]={applied=12,security=.9}}
        return s
    """,'independent dressing save fixture')[1]
    buffer=J('java.nio.ByteBuffer').allocate(65536);medical.save(buffer);buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
    restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    Manager.env.rawset('SM_INDIVIDUAL_RESTORED',restored)
    check('native save roundtrip preserves independent dressings and regional tourniquet',"""
        local s=SM_INDIVIDUAL_RESTORED;local a,b=s.injuries[1],s.injuries[2]
        SurvivorMedicine.bindDressings(s)
        assert(a.id~=b.id and a.part==b.part)
        assert(a.dressing.kind=='ordinary' and a.dressing.saturation==.3)
        assert(a.dressing~=b.dressing and b.dressing.kind=='none')
        assert(s.tourniquets[0].applied==12 and s.tourniquets[0].security==.9)
    """)
    snapshots=json.loads((CACHE/'procedure-ui-drawcalls.json').read_text(encoding='utf-8'))
    for size in [16,22]:
        for scenario in ['healthy','wounds','expanded','consolidated','duplicate']:
            run(f'SM_UI_FONT={size};SM_UI_SCREEN_W=1280;SM_UI_SCREEN_H=800','native preview font')
            scene=run("""
                local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL()
                local s=M.state(p)
                if 'SCENARIO'=='healthy' then s.injuries={}
                else
                    s.examined[w.id]=0;w.infection=.4;w.dressing.kind='pressure'
                    local f=M.add(s,'fracture',13,1,0);f.supported=true;f.supportType='Base.Splint';s.examined[f.id]=0
                    M.add(s,'burn',3,1,0)
                end
                panel:updateBodyPartList();M.HealthUI.select(panel,0)
                if 'SCENARIO'=='expanded' then panel.smSettings.expanded[0]=true;panel.smSettings.expanded[13]=true end
                M.HealthUI.layout(panel)
                if 'SCENARIO'=='consolidated' then panel.smSettings.expanded[0]=true;M.HealthUI.measure(panel) end
                if 'SCENARIO'=='duplicate' then
                    s.injuries={};s.dressings={};w=M.add(s,'gunshot',6,1,0);s.examined[w.id]=0
                    local second=M.add(s,'scratch',6,1,0);s.examined[second.id]=0
                    w.dressing.kind='ordinary'
                    panel:updateBodyPartList();M.HealthUI.select(panel,6,true);M.HealthUI.layout(panel)
                end
                return SM_HEALTH_RENDER(panel)
            """.replace('SCENARIO',scenario),'native Health preview')[1]
            result=plain(scene);result.update(procedure='native-health-'+scenario,font_size=size);snapshots.append(result)
    (CACHE/'procedure-ui-drawcalls.json').write_text(json.dumps(snapshots,indent=2))
    return checks
