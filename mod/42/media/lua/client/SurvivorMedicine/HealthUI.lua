require "ISUI/ISResizeWidget"
require "ISUI/ISToolTip"
require "XpSystem/ISUI/ISHealthPanel"
local M=require "SurvivorMedicine/Anatomy"
local H={installed=false}
M.HealthUI=H
local ORDER={8,9,6,7,4,5,2,3,0,1,10,11,12,13,14,15,16}
local rank={};for i,index in ipairs(ORDER) do rank[index]=i end
local function owned(panel)
    return M.enabled and panel and panel:getDoctor():isLocalPlayer() and (panel:getDoctor()==panel:getPatient() or (isClient() and M.Net.inReach(panel:getDoctor(),panel:getPatient()) and M.Net.hasState(panel:getPatient())))
end
local function font() return getTextManager():getFontHeight(UIFont.Small) end
local function known(state,w) return not M.catalog[w.kind].internal or state.examined[w.id]~=nil end
H.wounds=M.Anatomy.wounds
-- One nested list owns clinical text and its hit targets. Both rendering and
-- hit testing build from these same rows so wrapping cannot move a menu target.
local DRESSINGS={"adhesive","ordinary","pressure","packing","tourniquet","remove","release"}
function H.canRemoveHealedSplint(part,wounds)
    if not part:isSplint() or part:getFractureTime()>0 then return false end
    for _,w in ipairs(wounds) do
        if w.supported and M.catalog[w.kind].orthopedic then return false end
    end
    return true
end
function H.removeHealedSplint(doctor,patient,part)
    ISTimedActionQueue.add(ISSplint:new(doctor,patient,nil,nil,part,false))
end
function H.actionTooltip(key,w)
    local description=key=="clean" and w and w.kind=="burn" and "UI_SM_Action_cleanBurn" or (key=="direct" and "UI_SM_ButtonHelp_pressure" or "UI_SM_Action_"..key)
    return M.treatmentLabel(key,w).." <LINE> "..getText(description)
end
-- Size controls against the actual clipped column, including a containing
-- character window resized by another tab/mod after our own layout pass.
function H.listWidth(list)
    local left=list:getAbsoluteX();local right=left+list:getWidth()
    local owner=list.parent
    while owner do
        right=math.min(right,owner:getAbsoluteX()+owner:getWidth()-12)
        owner=owner.parent
    end
    return math.max(0,right-left)
end
function H.buttonWidth(width)
    -- Always reserve two slots, even when only one action is available.
    return math.max(0,math.floor((width-28-18-8)/2))
end
function H.emergencyButtons(player,state,w,width,patient)
    patient=patient or player
    local buttons={}
    local pressure=M.pressureState(player,w.id,patient)
    if pressure or (M.treatmentKnown(state,w,"direct") and M.T.eligible(state,w,"direct")) then
        local label=pressure and getText(pressure=="holding" and "UI_SM_Button_releasePressure" or "UI_SM_Button_cancelPressure") or M.buttonLabels.direct
        local help=pressure and getText(pressure=="holding" and "UI_SM_Help_releasePressure" or "UI_SM_Help_cancelPressure") or H.actionTooltip("direct")
        buttons[#buttons+1]={key="direct",label=label,tooltip=help,icon="direct"}
    end
    local d=w.dressing
    if d.kind~="none" then
        if d.kind~="tourniquet" and (d.clean<=.5 or d.saturation>.8 or d.security<.5) then
            buttons[#buttons+1]={key="bandage",label=getText("UI_SM_Button_change"),
                tooltip=getText("UI_SM_ChangeBandage").." <LINE> "..getText("UI_SM_ButtonHelp_change"),icon="ordinary"}
        end
    else
        for _,key in ipairs({"adhesive","ordinary","pressure","packing","tourniquet"}) do
            if M.treatmentKnown(state,w,key) and M.T.eligible(state,w,key) then
                buttons[#buttons+1]={key="bandage",label=getText("UI_SM_Bandage"),
                    tooltip=getText("UI_SM_Bandage").." <LINE> "..getText("UI_SM_ButtonHelp_bandage"),icon="ordinary"};break
            end
        end
    end
    if #buttons==0 then return end
    local buttonWidth=H.buttonWidth(width)
    local labels={}
    for i,button in ipairs(buttons) do
        button.x=28+(i-1)*(buttonWidth+8);button.width=buttonWidth
        button.lines=M.wrapText(button.label,buttonWidth-34);labels[#labels+1]=button.label
    end
    return {text=table.concat(labels," / "),buttons=buttons,id=w.id,gap=5}
end
function H.managed(panel,index)
    return #M.onPart(M.state(panel:getPatient()),index)>0
        or panel:getPatient():getBodyDamage():getBodyParts():get(index):getStiffness()>=5
end
function H.headingColor(panel,index)
    local player=panel:getPatient();local state=M.state(player);local rate=0
    for _,w in ipairs(M.onPart(state,index)) do
        -- Undiagnosed internal wounds must not announce their location by tint.
        if known(state,w) then rate=math.max(rate,M.bleedRate(w,M.runtimeFor(player).pressure==w.id,state)) end
    end
    if rate>=.4 then return {1,.10,.10} end
    if rate>=.2 then return {1,.30,.30} end
    if rate>=.05 then return {1,.48,.48} end
    if rate>0 then return {1,.65,.65} end
    return {1,1,1}
end
-- Collapsed rows stay one line and never disclose undiagnosed internal wounds.
-- The return value is separately colored text segments, already fitted to width.
function H.compactSummary(panel,index,width)
    local player=panel:getPatient();local state=M.state(player)
    local wounds=H.wounds(state,index);local selected,bestRate,bestRank=nil,-1,-1
    local status,statusColor,warning
    local rankByKind={internal=8,gunshot=7,avulsion=6,deep=5,fracture=4,bite=3,cut=2,scratch=1}
    for _,w in ipairs(wounds) do
        local rate=M.catalog[w.kind].internal and 0 or M.bleedRate(w,M.runtimeFor(player).pressure==w.id,state)
        local severity=rate>=.4 and 4 or (rate>=.2 and 3 or (rate>=.05 and 2 or (rate>0 and 1 or 0)))
        local priority,text,color=0,nil,nil
        local known=state.examined[w.id]~=nil
        if severity>0 then
            local names={"light","moderate","heavy","extreme"};local colors={{1,.65,.65},{1,.48,.48},{1,.3,.3},{1,.1,.1}}
            priority=10+severity;text=getText("UI_SM_CompactBleeding_"..names[severity]);color=colors[severity]
        elseif known and ((w.infection or 0)>.05 or (w.abscess or 0)>.1) then
            priority=9;text=M.infectionStage(w);color={1,.75,.4}
        elseif known and (M.Care.needsCleaning(w) or (w.stages.close and ((w.contamination or 0)>.25 or w.irrigationNeeded))) then
            priority=8;text=getText("UI_SM_DirtyWound");color={1,.75,.4}
        elseif known and w.retained then
            priority=7;text=getText("UI_SM_SummaryForeign");color={.78,.65,1}
        elseif w.kind=="fracture" and (not w.supported or (M.limb(w.part) and not M.supportProfile(w).rigid)) then
            priority=7;text=getText("UI_SM_CompactSupportNeeded");color={1,.75,.4}
        end
        local rank=rankByKind[w.kind] or 0
        if priority>bestRate or (priority==bestRate and rank>bestRank) then
            selected,bestRate,bestRank=w,priority,rank;status,statusColor=text,color
        end
    end
    local label
    if selected then
        label=M.woundLabel(state,selected)
        warning=bestRate>0
        if not warning and M.tourniquet(state,selected) then status=getText("UI_SM_474");statusColor={1,.75,.4}
        elseif not warning and selected.supported then
            local support=selected.supportType
            local key=support=="SurvivorMedicine.StabilizationWrap" and "UI_SM_CompactStable"
                or (support=="SurvivorMedicine.CastKit" and "UI_SM_074"
                or (M.supportProfile(selected).rigid and "UI_SM_CompactSplinted" or M.supportProfile(selected).labelKey))
            status=getText(key);statusColor={.65,.85,.75}
        elseif not warning then status,statusColor=M.WoundSummary.dressingStatus(selected) end
    else
        local stiffness=player:getBodyDamage():getBodyParts():get(index):getStiffness()
        if stiffness>=5 then label=getText(stiffness<20 and "IGUI_health_MinorStiffness" or "IGUI_health_Stiffness") end
    end
    if not label or width<=0 then return {} end
    local tm=getTextManager();local function measure(s) return tm:MeasureStringX(UIFont.Small,s) end
    local separator=" - ";local extra=#wounds>1 and (" +"..tostring(#wounds-1)) or ""
    local suffix=status and separator..status..extra or extra
    if warning and measure(label..suffix)>width and measure(status)<=width then
        return {{text=status,color=statusColor}}
    end
    if warning and measure(label..suffix)>width then label=status end
    if measure(label..suffix)>width then suffix=extra end
    if measure(label..suffix)>width then suffix="" end
    if measure(label..suffix)>width then
        -- Keep UTF-8 characters whole when truncating translated names.
        local result="";local i=1;local ellipsis="..."
        if measure(ellipsis)>width then return {} end
        while i<=#label do
            local b=string.byte(label,i);local n=b<128 and 1 or (b<224 and 2 or (b<240 and 3 or 4))
            local nextText=result..string.sub(label,i,i+n-1)
            if measure(nextText..ellipsis)>width then break end
            result=nextText;i=i+n
        end
        return {{text=result..ellipsis,color=warning and statusColor or M.WoundSummary.labelColor}}
    end
    local result={{text=label,color=M.WoundSummary.labelColor}}
    if suffix~="" then
        if status and suffix~=extra then result[#result+1]={text=separator..status,color=statusColor} end
        if extra~="" then result[#result+1]={text=extra,color=M.WoundSummary.valueColor} end
    end
    return result
end
function H.content(panel,index,width,forTooltip)
    local player=panel:getPatient();local state=M.state(player);local rows={}
    if not forTooltip and not panel.smSettings.expanded[index] then return rows end
    local function add(text,indent,color,id,dressing,bullet,nested)
        for i,line in ipairs(M.wrapText(text,width-indent-18)) do
            rows[#rows+1]={text=line,indent=indent,color=color or M.WoundSummary.labelColor,id=id,dressing=dressing,bullet=bullet and i==1,gap=0,nested=nested}
        end
    end
    local wounds=M.onPart(state,index)
    -- Native exercise stiffness belongs to the region, independently of each
    -- custom wound or its dressing. Match vanilla's visible thresholds/colors.
    local stiffness=player:getBodyDamage():getBodyParts():get(index):getStiffness()
    local strain=stiffness>=5 and getText(stiffness<20 and "IGUI_health_MinorStiffness" or "IGUI_health_Stiffness")
    local strainColor=stiffness<20 and {1,.58,0} or {.89,.28,.28}
    if #wounds>0 and H.canRemoveHealedSplint(player:getBodyDamage():getBodyParts():get(index),wounds) then
        add(getText("IGUI_health_Splinted"),42,{.28,.89,.28},nil,nil,true)
    end
    if #wounds==0 then
        if strain then add(strain,42,strainColor,nil,nil,true) end
        return rows
    end
    local device=wounds[1] and M.tourniquet(state,wounds[1])
    if device then add(getText("UI_SM_474"),28,{1,.75,.4}) end
    if strain then add(strain,42,strainColor,nil,nil,true) end
    for _,w in ipairs(wounds) do
        local title=M.woundLabel(state,w)
        local status,color=M.WoundSummary.dressingStatus(w)
        local dressing=known(state,w) and status~=nil and M.catalog[w.kind].open
        -- Wound names are headings; all wound-specific findings sit below them.
        add(title,28,nil,w.id)
        local function clinical(text)
            for i,row in ipairs(M.WoundSummary.display(text,width-74)) do
                -- Standalone summaries separate clinical blocks; this nested
                -- list uses evenly spaced peer statuses within each injury.
                row.indent=row.indent+56;row.labelX=56;row.id=w.id;row.bullet=i==1;row.bulletX=42;row.nested=true;row.gap=0;rows[#rows+1]=row
            end
        end
        local summary,key=M.WoundSummary.consolidated(player,state,w)
        for i,text in ipairs(summary) do
            -- Antiseptic protects the wound itself, so it stays in the clinical
            -- summary independently of the dressing disclosure.
            if not key or i<#summary then clinical(text) end
        end
        if dressing then
            local d=w.dressing
            local conditions={getText(d.clean<=.5 and "UI_SM_108" or "UI_SM_076")}
            if d.saturation>.8 then conditions[#conditions+1]=getText("UI_SM_Saturated") end
            if d.security<.5 then conditions[#conditions+1]=getText("UI_SM_235") end
            local label=d.kind=="tourniquet" and getText("UI_SM_474") or getText("UI_SM_Bandage")
            local first=#rows+1
            add(label..": "..table.concat(conditions," / "),56,color,w.id,nil,true,true)
            if rows[first] then rows[first].dressingInfo=true;rows[first].bulletX=42 end
            if forTooltip then add(M.dressingName(d.kind),66,M.WoundSummary.valueColor,w.id,nil,nil,true) end
        end
        local emergency=H.emergencyButtons(panel:getDoctor(),state,w,width,player)
        if emergency then rows[#rows+1]=emergency end
        local covered=key=="direct"
        for _,dressing in ipairs(DRESSINGS) do if key==dressing and key~="remove" then covered=true;break end end
        if key and not covered then
            local cleaning=key=="wash" or key=="washSoap" or key=="clean"
            local label=cleaning and getText("UI_SM_076") or M.buttonLabel(key,w)
            local tooltip=cleaning and getText("UI_SM_MenuClean") or H.actionTooltip(key,w)
            local buttonWidth=H.buttonWidth(width)
            if emergency and #emergency.buttons==1 then
                -- Fill the second slot before starting another action row.
                emergency.buttons[2]={key=key,next=key,label=label,icon=key,
                    x=28+buttonWidth+8,width=buttonWidth,lines=M.wrapText(label,buttonWidth-34),tooltip=tooltip}
                emergency.text=emergency.text.." / "..label
            else
                rows[#rows+1]={text=label,buttonLines=M.wrapText(label,buttonWidth-34),width=buttonWidth,tooltip=tooltip,indent=28,id=w.id,next=key,gap=4}
            end
        end
        -- Emergency recommendations must not hide cleaning after a dressing
        -- is removed. Keep the menu accessible as a separate shortcut.
        if key~="wash" and key~="washSoap" and key~="clean" and state.examined[w.id]~=nil then
            local needsCleaning=M.menuAvailable(state,w,"wash") or M.menuAvailable(state,w,"washSoap")
                or M.menuAvailable(state,w,"clean")
            local canDisinfect=M.menuAvailable(state,w,"disinfect") or M.menuAvailable(state,w,"iodine")
            if needsCleaning or canDisinfect then
                local label=getText(needsCleaning and "UI_SM_076" or "UI_SM_112")
                local tooltip=getText(needsCleaning and "UI_SM_MenuClean" or "UI_SM_112")
                -- A standalone shortcut can use extra space to keep its label
                -- on one line without affecting paired emergency buttons.
                local labelWidth=getTextManager():MeasureStringX(UIFont.Small,label)+38
                local buttonWidth=math.min(width-46,math.max(H.buttonWidth(width),labelWidth))
                rows[#rows+1]={text=label,buttonLines=M.wrapText(label,buttonWidth-34),width=buttonWidth,
                    tooltip=tooltip,indent=28,id=w.id,next=needsCleaning and "cleanMenu" or "disinfectMenu",gap=4}
            end
        end
        if #rows>0 then rows[#rows].gap=6 end
    end
    return rows
end
function H.lines(panel,index)
    local lines={}
    for _,row in ipairs(H.content(panel,index,H.listWidth(panel.listbox))) do lines[#lines+1]=(row.label or "")..row.text end
    return lines,H.wounds(M.state(panel:getPatient()),index)
end
function H.tooltip(panel,index)
    local function colored(text,color)
        return string.format("<RGB:%.2f,%.2f,%.2f> ",color[1],color[2],color[3])..text
    end
    -- Every line states its own indent: rich text keeps the last <INDENT> until
    -- changed, so only nested dressing details may be indented.
    -- Keep the region heading distinct from findings with one blank line.
    local lines={"<INDENT:0> "..colored(M.partNames[index+1],H.headingColor(panel,index)),""}
    -- Hover summaries must not depend on disclosure state. Action controls have
    -- their own tooltips; include only clinical text in the region summary.
    for _,row in ipairs(H.content(panel,index,H.listWidth(panel.listbox),true)) do
        if not row.buttons and not row.next then
            -- Rich text trims the space at a colour change, so a label such as
            -- "Healing: " needs <SPACE> (as vanilla uses) before its value.
            local label=row.label and colored(row.label,row.labelColor or M.WoundSummary.labelColor).."<SPACE> " or ""
            lines[#lines+1]="<INDENT:"..(row.nested and 16 or 0).."> "..label..colored(row.text,row.color or M.WoundSummary.labelColor)
        end
    end
    return table.concat(lines," <LINE> ")
end
function H.rowHeight(row)
    if row.buttons then
        local lines=1;for _,button in ipairs(row.buttons) do lines=math.max(lines,#button.lines) end
        return math.max(24,lines*(font()+4)+8)+(row.gap or 0)
    end
    if row.buttonLines then return math.max(24,#row.buttonLines*(font()+4)+8)+(row.gap or 0) end
    return font()+1+(row.gap or 0)
end
function H.measure(panel)
    local total=0
    for _,item in ipairs(panel.listbox.items) do
        if H.managed(panel,item.item.bodyPart:getIndex()) then
            local height=font()+10
            for _,row in ipairs(H.content(panel,item.item.bodyPart:getIndex(),H.listWidth(panel.listbox))) do height=height+H.rowHeight(row) end
            item.height=height
        end
        total=total+(item.height or panel.listbox.itemheight)
    end
    panel.listbox:setScrollHeight(total)
end
function H.hit(list,x,y)
    local row=list:rowAt(x,y);local item=list.items[row]
    if not item then return end
    local top=0;for i=1,row-1 do top=top+(list.items[i].height or list.itemheight) end
    local cursor=top+font()+6
    for _,entry in ipairs(H.content(list.parent,item.item.bodyPart:getIndex(),H.listWidth(list))) do
        if y>=cursor and y<cursor+H.rowHeight(entry)-(entry.gap or 0) then
            if entry.buttons then
                for _,button in ipairs(entry.buttons) do
                    if x>=button.x and x<=button.x+button.width then
                        return item,{id=entry.id,button=button}
                    end
                end
                return item
            end
            if entry.next and (x<entry.indent or x>entry.indent+entry.width) then return item end
            return item,entry
        end
        cursor=cursor+H.rowHeight(entry)
    end
    return item
end
function H.select(panel,index,reveal)
    panel.smSelected=index
    if reveal then
        panel.smSettings.expanded[index]=true;H.measure(panel)
        local top=0
        for _,row in ipairs(panel.listbox.items) do
            if row.item.bodyPart:getIndex()==index then break end
            top=top+(row.height or panel.listbox.itemheight)
        end
        panel.listbox:setYScroll(-math.min(top,math.max(0,panel.listbox:getScrollHeight()-panel.listbox.height)))
    end
    for i,row in ipairs(panel.listbox.items) do if row.item.bodyPart:getIndex()==index then panel.listbox.selected=i end end
    for _,bp in ipairs(panel.bodyPartPanel.bps) do
        if bp.bodyPart:getIndex()==index then panel.bodyPartPanel.selectedBp=bp;panel.bodyPartPanel.lockedSelection=true;break end
    end
end
-- Keep the native anatomy origin, Fitness control and tab-derived width.
-- Clinical content scrolls inside a fixed native-height window.
local function circulation(state)
    -- Volume and red-cell reserve recover separately. Describe each deficit
    -- without exposing the numeric reserves outside Mini Health.
    local blood=state.blood<30 and "critical" or state.blood<55 and "heavy"
        or state.blood<75 and "moderate" or state.blood<95 and "light" or nil
    local anemia=state.cells<30 and "severe" or state.cells<50 and "moderate"
        or state.cells<70 and "mild" or nil
    return blood,anemia
end
local function activityWarning(player,state,blood,anemia)
    if blood or anemia then return true end
    local pressure=M.runtimeFor(player).pressure
    for _,w in ipairs(state.injuries) do
        local def=M.catalog[w.kind]
        if M.bleedRate(w,pressure==w.id,state)>=.05 then return true end
        if w.progress<1 and def then
            if def.major or def.orthopedic or w.kind=="concussion" then return true end
            if w.progress<.75 and (w.kind=="bite" or w.kind=="burn" or (w.kind=="cut" and w.stages.close)) then return true end
        end
    end
    return false
end
-- Leave a narrow rail on each side of the native body figure.
function H.columnX(panel)
    return math.max(panel.healthPanel:getRight()+10,panel.bodyPartPanel:getRight()+23)
end
function H.bars(panel)
    local figure=panel.bodyPartPanel
    local y=math.max(figure:getY()+8,panel.fitness:getBottom()+7)
    local h=math.max(0,figure:getBottom()-y-8)
    return {
        {key="health",x=figure:getX()-9,y=y,w=5,h=h},
        {key="blood",x=figure:getRight()+2,y=y,w=5,h=h},
        {key="cells",x=figure:getRight()+11,y=y,w=5,h=h},
    }
end
function H.drawBars(panel)
    local patient=panel:getPatient();local state=M.state(patient)
    local values={health=M.Native.health(patient:getBodyDamage()),blood=state.blood,cells=state.cells}
    local colors={health={.55,.9,.62},blood={1,.18,.18},cells={.95,.56,.26}}
    for _,bar in ipairs(H.bars(panel)) do
        local value=M.clamp(values[bar.key] or 0,0,100)
        local c=colors[bar.key]
        if bar.key=="health" and value<30 then c=colors.blood end
        panel:drawRect(bar.x,bar.y,bar.w,bar.h,.45,.1,.1,.1)
        local fill=bar.h*value/100
        panel:drawRect(bar.x,bar.y+bar.h-fill,bar.w,fill,1,c[1],c[2],c[3])
    end
end
function H.header(panel,width)
    local player=panel:getPatient();local state=M.state(player);local f=font()
    local x=H.columnX(panel)
    local y=panel.healthPanel:getY()+10+f+6
    local rows={}
    local function add(text,color,help)
        for _,line in ipairs(M.wrapText(text,width-x-12)) do
            rows[#rows+1]={text=line,x=x,y=y,color=color,help=help};y=y+f
        end
    end
    add(getText("IGUI_health_Overall_Body_Status"),{1,1,1})
    local blood,anemia=circulation(state)
    local warning,kind=M.urgent(state,true)
    local bloodWarning=kind=="critical" or kind=="severe"
    if bloodWarning then
        add(getText("UI_SM_BloodLoss_"..blood),{1,.3,.3},"blood")
    elseif warning then add(warning,{1,.4,.45},kind)
    elseif activityWarning(player,state,blood,anemia) then add(getText("UI_SM_285"),{1,.8,.45},"activity")
    else
        local tint=math.max((100-M.Native.health(player:getBodyDamage()))/100,.2)
        add(panel.healthPanel.javaObject:getDamageStatusString(),{1,1-tint,1-tint})
    end
    if blood and not bloodWarning then
        add(getText("UI_SM_BloodLoss_"..blood),blood=="light" and {1,.65,.65} or {1,.48,.48},"blood")
    end
    if anemia then add(getText("UI_SM_Anemia_"..anemia),anemia=="severe" and {1,.48,.48} or {1,.75,.4},"anemia") end
    if M.WoundSummary.antibioticActive(state) then
        add(getText("UI_SM_036"),{.7,.84,.8},"antibiotics")
    end
    return rows,y+4
end
function H.hideStatusTooltip(panel)
    if panel.smStatusTooltip then
        panel.smStatusTooltip:removeFromUIManager();panel.smStatusTooltip=nil
    end
end
function H.statusHover(panel,rows)
    local hovered
    if panel:isMouseOver() then
        local x,y=panel:getMouseX(),panel:getMouseY()
        for _,row in ipairs(rows) do
            if row.help and x>=row.x and x<=row.x+getTextManager():MeasureStringX(UIFont.Small,row.text)
                and y>=row.y and y<row.y+font() then hovered=row;break end
        end
    end
    if not hovered and panel:isMouseOver() then
        local x,y=panel:getMouseX(),panel:getMouseY()
        local labels={health="UI_SM_Health",blood="UI_SM_Blood",cells="UI_SM_337"}
        for _,bar in ipairs(H.bars(panel)) do
            if x>=bar.x-2 and x<=bar.x+bar.w+2 and y>=bar.y and y<bar.y+bar.h then
                local patient=panel:getPatient();local state=M.state(patient)
                local values={health=M.Native.health(patient:getBodyDamage()),blood=state.blood,cells=state.cells}
                hovered={label=labels[bar.key],value=M.clamp(values[bar.key] or 0,0,100)};break
            end
        end
    end
    if not hovered then H.hideStatusTooltip(panel);return end
    if not panel.smStatusTooltip then
        local tip=ISToolTip:new();tip:initialise();tip.owner=panel;tip.maxLineWidth=400
        tip:setVisible(true);tip:setAlwaysOnTop(true);tip:addToUIManager()
        panel.smStatusTooltip=tip
    end
    panel.smStatusTooltip.description=hovered.label and string.format("%s: %.0f%%",getText(hovered.label),hovered.value)
        or getText("UI_SM_StatusHelp_"..hovered.help)
end
function H.layout(panel)
    local f=font();local b=panel.smBaseLayout
    -- The interactive body already draws its outline and wound/strain layers.
    -- Java's renderer uses different male artwork, creating a double silhouette.
    -- Retain its native status API and geometry without drawing a second body.
    panel.healthPanel:setVisible(false)
    panel.bodyPartPanel.smScale=1
    panel.bodyPartPanel:setX(b.x+10);panel.bodyPartPanel:setY(b.y)
    panel.bodyPartPanel:setWidth(b.w);panel.bodyPartPanel:setHeight(b.h)
    panel.fitness:setY(panel.healthPanel:getY())
    panel.fitness:setHeight(f+6)
    panel.fitness:setWidth(math.max(100,getTextManager():MeasureStringX(UIFont.Small,panel.fitness.title)+20))
    local right=panel.fitness:getRight()
    if panel._antibodiesBtn then
        local button=panel._antibodiesBtn
        button:setX(right+10);button:setY(panel.fitness:getY());button:setHeight(f+6)
        -- Visibility belongs to Antibodies (diagnosis option and First Aid gate).
        if button:getIsVisible() then right=button:getRight() end
    end
    panel.smMedicines:setX(right+10);panel.smMedicines:setY(panel.fitness:getY())
    local left=H.columnX(panel)
    local state=M.state(panel:getPatient())
    local needed=math.max(panel.smBaseWidth,panel.tabtotalwidth,panel.smMedicines:getRight()+11,
        left+getTextManager():MeasureStringX(UIFont.Small,getText("IGUI_health_Overall_Body_Status"))+12,
        getTextManager():MeasureStringX(UIFont.Small,getText("IGUI_health_RightClickTreatement"))+20)
    -- Keep the sepsis instruction on one line at the player's normal font size.
    -- Measure the actual translation; healthy views retain their native width.
    local warning,kind=M.urgent(state,true)
    if kind=="sepsis" then
        needed=math.max(needed,left+getTextManager():MeasureStringX(UIFont.Small,warning)+12)
    end
    -- Only grow an injured view when its paired emergency controls would split
    -- words. Wrapped labels remain compact at large fonts and in translations.
    for _,w in ipairs(state.injuries) do
        if M.T.eligible(state,w,"direct") or M.runtimeFor(panel:getPatient()).pressure==w.id then
            local wordWidth=0
            for _,label in ipairs({M.buttonLabels.direct,getText("UI_SM_Button_releasePressure"),getText("UI_SM_Button_cancelPressure"),getText("UI_SM_Bandage"),getText("UI_SM_Button_change")}) do
                for word in string.gmatch(label,"%S+") do wordWidth=math.max(wordWidth,getTextManager():MeasureStringX(UIFont.Small,word)) end
            end
            needed=math.max(needed,left+2*(wordWidth+42)+54+12)
            break
        end
    end
    local width=math.min(needed,getCore():getScreenWidth()-50)
    panel:setWidthAndParentWidth(width)
    local _,top=H.header(panel,width)
    panel.listbox:setX(H.columnX(panel));panel.listbox:setY(top)
    panel.listbox:setWidth(width-panel.listbox.x-12)
    H.measure(panel)
    -- Reserve the optional one-line postoperative footer even while inactive,
    -- so its warnings cannot grow the window during play.
    local tocHeight=M.OnlyCure and f+4 or 0
    -- Injury count and disclosures affect scroll height, never window height.
    local nativeHeight=math.max(panel.smBaseHeight,panel.healthPanel:getBottom()+tocHeight+f+20)
    local minimum=panel.healthPanel:getBottom()+tocHeight+f+20
    local height=M.clamp(panel.smSettings.height or nativeHeight,minimum,
        math.max(minimum,getCore():getScreenHeight()-panel:getAbsoluteY()-50))
    panel:setHeightAndParentHeight(height)
    panel.listbox:setHeight(math.max(0,height-top-f-20))
    local bar=panel.listbox.vscroll
    -- Java anchors move the native widget without updating its Lua x field.
    -- Keep both coordinates current after resizing, including the list stencil.
    bar:setX(panel.listbox:getWidth()-bar:getWidth()+1);bar:setY(0)
    bar:setHeight(panel.listbox:getHeight());bar:setVisible(true)
    panel.allTextHeight=height-f-20
    local size=math.max(16,f+4)
    panel.smResize:setX(width-size-2);panel.smResize:setY(height-size-2)
    panel.smResize:setWidth(size);panel.smResize:setHeight(size)
    panel.smResetSize:setX(width-2*size-6);panel.smResetSize:setY(height-size-2)
    panel.smResetSize:setWidth(size);panel.smResetSize:setHeight(size)
    panel.smMiniToggle:setX(width-3*size-10);panel.smMiniToggle:setY(height-size-2)
    panel.smMiniToggle:setWidth(size);panel.smMiniToggle:setHeight(size)
end
function H.restore(panel)
    H.hideStatusTooltip(panel)
    if not panel.smActive then return end
    panel.smActive=false
    for _,child in ipairs({panel.smMedicines,panel.smResize,panel.smResetSize,panel.smMiniToggle}) do child:setVisible(false) end
    local b=panel.smBaseLayout
    panel.bodyPartPanel:setX(b.x);panel.bodyPartPanel:setY(b.y)
    panel.bodyPartPanel:setWidth(b.w);panel.bodyPartPanel:setHeight(b.h);panel.bodyPartPanel.smScale=1
    panel.healthPanel:setVisible(true)
end
function H.attach(panel)
    panel.smActive=true
    if panel.smSettings then
        for _,child in ipairs({panel.smMedicines,panel.smResize,panel.smResetSize,panel.smMiniToggle}) do child:setVisible(true) end
        return
    end
    panel.smBaseWidth=panel:getWidth();panel.smBaseHeight=panel:getHeight()
    panel.smBaseLayout={x=panel.bodyPartPanel:getX(),y=panel.bodyPartPanel:getY(),w=panel.bodyPartPanel:getWidth(),h=panel.bodyPartPanel:getHeight()}
    local data=panel:getPatient():getModData()
    data.SM_HealthUI=data.SM_HealthUI or {expanded={}}
    panel.smSettings=data.SM_HealthUI
    local function button(label,width,fn)
        local b=ISButton:new(0,0,math.max(width,getTextManager():MeasureStringX(UIFont.Small,label)+20),font()+8,label,panel,fn)
        b:initialise();panel:addChild(b);return b
    end
    panel.smMedicines=button(getText("UI_SM_244"),110,function(self) M.medicines(self) end)
    panel.smResize=ISResizeWidget:new(0,0,16,16,panel,true)
    -- Layout positions this grip explicitly. Bottom anchors would also move it
    -- when Java resizes the containing tabs, independently of its Lua position.
    panel.smResize.anchorLeft=true;panel.smResize.anchorRight=false
    panel.smResize.anchorTop=true;panel.smResize.anchorBottom=false
    panel.smResize:initialise();panel:addChild(panel.smResize)
    panel.smResize.resizeFunction=function(target,width,height)
        target.smSettings.height=height;H.layout(target)
    end
    function panel.smResize:onMouseDown(x,y)
        if not self:getIsVisible() then return end
        self.smDragY=getMouseY();self.smDragHeight=self.target:getHeight()
        self.resizing=true;self:setCapture(true)
        return true
    end
    local function moveGrip(grip,over)
        grip.mouseOver=over
        if grip.resizing then
            -- Measure from a fixed screen-space origin, never from the moving
            -- grip or target.height (which can lag Java's anchored geometry).
            grip.resizeFunction(grip.target,grip.target:getWidth(),
                grip.smDragHeight+getMouseY()-grip.smDragY)
        end
    end
    function panel.smResize:onMouseMove(dx,dy) moveGrip(self,true) end
    function panel.smResize:onMouseMoveOutside(dx,dy) moveGrip(self,false) end
    function panel.smResize:onMouseUp(x,y)
        self.resizing=false;self.smDragY=nil;self.smDragHeight=nil
        self:setCapture(false)
        return true
    end
    panel.smResize.onMouseUpOutside=panel.smResize.onMouseUp
    function panel.smResize:render()
        self:drawTextureScaled(getTexture("media/ui/ResizeIcon.png"),1,1,self.width-2,self.height-2,1,1,1,1)
    end
    panel.smResetSize=ISButton:new(0,0,16,16,"",panel,function(target)
        target.smSettings.height=nil;H.layout(target)
    end)
    panel.smResetSize:initialise();panel.smResetSize.tooltip=getText("UI_SM_ResetPanelSize")
    panel:addChild(panel.smResetSize)
    function panel.smResetSize:render()
        ISButton.render(self)
        local x,y=self.width/2,self.height/2
        self:drawRectBorder(x-5,y-5,8,7,1,.85,.9,.88)
        self:drawRectBorder(x-3,y-3,8,7,1,.85,.9,.88)
    end
    panel.smMiniToggle=ISButton:new(0,0,16,16,"M",panel,function(target)
        local doctor=target:getDoctor()
        if doctor and M.MiniHealth then M.MiniHealth.toggle(doctor) end
    end)
    panel.smMiniToggle:initialise();panel.smMiniToggle.tooltip=getText("UI_SM_ToggleMiniHealth")
    panel:addChild(panel.smMiniToggle)
    -- Shared medicine menu uses the native patient, with no duplicate controls.
    panel.character=panel:getDoctor()
    panel.native=panel
    H.layout(panel)
end
function H.drawRow(list,y,item,alt)
    local panel=list.parent;local index=item.item.bodyPart:getIndex();local f=font()
    local rows=H.content(panel,index,H.listWidth(list));local height=f+10
    for _,row in ipairs(rows) do height=height+H.rowHeight(row) end
    item.tooltip=H.tooltip(panel,index)
    if list.selected==item.itemindex then list:drawRect(0,y,list.width,height,.16,.3,.52,.55) end
    local color=H.headingColor(panel,index)
    local heading=M.fitText(M.partNames[index+1],H.listWidth(list)-40)
    if panel.smSettings.expanded[index] then
        list:drawText(heading.." v",5,y+4,color[1],color[2],color[3],1,UIFont.Small)
    else
        local tm=getTextManager();local function measure(text) return tm:MeasureStringX(UIFont.Small,text) end
        local prefix=" - ";local caret=" >"
        list:drawText(heading,5,y+4,color[1],color[2],color[3],1,UIFont.Small)
        local x=5+measure(heading)
        local available=math.max(0,H.listWidth(list)-x-measure(prefix)-measure(caret)-8)
        local summary=H.compactSummary(panel,index,available)
        if #summary>0 then
            list:drawText(prefix,x,y+4,color[1],color[2],color[3],1,UIFont.Small)
            x=x+measure(prefix)
        end
        for _,segment in ipairs(summary) do
            local c=segment.color;list:drawText(segment.text,x,y+4,c[1],c[2],c[3],1,UIFont.Small)
            x=x+measure(segment.text)
        end
        list:drawText(caret,x,y+4,color[1],color[2],color[3],1,UIFont.Small)
    end
    local ly=y+f+6
    local hoveredEntry
    if list:isMouseOver() then local _,entry=H.hit(list,list:getMouseX(),list:getMouseY());hoveredEntry=entry end
    -- Use the native list tooltip lifecycle, replacing its row summary only
    -- while the pointer is over a specific action (including disabled Holding).
    if hoveredEntry then
        if hoveredEntry.button then item.tooltip=hoveredEntry.button.tooltip
        elseif hoveredEntry.next then item.tooltip=hoveredEntry.tooltip end
    end
    local function button(x,w,h,lines,icon,hovered,disabled)
        -- Draw inside the row to share native scrolling, clipping and hit tests.
        list:drawRect(x,ly,w,h,1,hovered and .3 or 0,hovered and .3 or 0,hovered and .3 or 0)
        list:drawRect(x,ly,w,1,1,.7,.7,.7);list:drawRect(x,ly+h-1,w,1,1,.7,.7,.7)
        list:drawRect(x,ly,1,h,1,.7,.7,.7);list:drawRect(x+w-1,ly,1,h,1,.7,.7,.7)
        list:drawTextureScaled(getTexture(M.P.actionIcons[icon]),x+6,ly+(h-20)/2,20,20,1,1,1,1)
        local textTop=ly+(h-#lines*(f+4))/2
        for i,line in ipairs(lines) do list:drawTextCentre(line,x+30+(w-30)/2,textTop+(i-1)*(f+4),disabled and .6 or 1,disabled and .6 or 1,disabled and .6 or 1,1,UIFont.Small) end
    end
    for _,row in ipairs(rows) do
        local h=H.rowHeight(row)-(row.gap or 0)
        if row.buttons then
            for _,choice in ipairs(row.buttons) do
                local hover=hoveredEntry and hoveredEntry.id==row.id and hoveredEntry.button and hoveredEntry.button.key==choice.key
                button(choice.x,choice.width,h,choice.lines,choice.icon,hover,choice.disabled)
            end
        elseif row.next then
            button(row.indent,row.width,h,row.buttonLines,row.next=="cleanMenu" and "clean" or (row.next=="disinfectMenu" and "disinfect" or row.next),hoveredEntry and hoveredEntry.id==row.id and hoveredEntry.next==row.next)
        else
            if row.bullet then list:drawText("-",row.bulletX or 28,ly,row.color[1],row.color[2],row.color[3],1,UIFont.Small) end
            if row.label then list:drawText(row.label,row.labelX or 42,ly,row.labelColor[1],row.labelColor[2],row.labelColor[3],1,UIFont.Small) end
            list:drawText(row.text,row.indent,ly,row.color[1],row.color[2],row.color[3],1,UIFont.Small)
        end
        ly=ly+H.rowHeight(row)
    end
    list:drawRect(0,y+height-1,list.width,1,.15,.8,.85,.85)
    return y+height
end
function H.emergencyClick(panel,id,key,x,y)
    local player=panel:getPatient();local state=M.state(player);local w=M.find(state,id)
    if not w then return end
    if key=="direct" then
        if M.treatmentKnown(state,w,key) then return M.queue(panel:getDoctor(),id,key,false,player) end
        return
    end
    local context=ISContextMenu.get(panel.playerNum,getMouseX(),getMouseY())
    M.addDressingOptions(context,panel:getDoctor(),w,player)
    return context
end
function H.quickTreatment(panel,id,key)
    local player=panel:getPatient();local state=M.state(player);local w=M.find(state,id)
    if w and key=="disinfectMenu" and (M.menuAvailable(state,w,"disinfect") or M.menuAvailable(state,w,"iodine")) then
        local context=ISContextMenu.get(panel.playerNum,getMouseX(),getMouseY())
        M.addTreatmentMenus(context,panel:getDoctor(),w,player,"disinfect")
        return context
    end
    if w and ((key=="cleanMenu" and (M.menuAvailable(state,w,"wash") or M.menuAvailable(state,w,"clean")
        or M.menuAvailable(state,w,"disinfect") or M.menuAvailable(state,w,"iodine")))
        or ((key=="wash" or key=="washSoap" or key=="clean") and M.menuAvailable(state,w,key))) then
        local context=ISContextMenu.get(panel.playerNum,getMouseX(),getMouseY())
        M.addTreatmentMenus(context,panel:getDoctor(),w,player,"clean")
        return context
    end
    if w and (M.menuAvailable(state,w,key) or (key=="direct" and M.pressureState(panel:getDoctor(),id,player))) then return M.queue(panel:getDoctor(),id,key,false,player) end
end
H.overlays=M.Anatomy.overlays
function H.alignCharacterTitleButtons(window)
    local width=window:getWidth()
    for _,button in ipairs({window.pinButton,window.collapseButton}) do
        if button then
            local x=width-button:getWidth()-1
            if button:getX()~=x then button:setX(x) end
        end
    end
end
function H.install()
    if H.installed then return end
    H.installed=true
    -- Tabs share this title bar. Other mods can move the buttons before a tab
    -- changes the Java window width, leaving their Lua and actual positions out
    -- of sync. Align against actual geometry after the normal window render.
    if ISCharacterInfoWindow and type(ISCharacterInfoWindow.render)=="function" then
        local renderCharacterWindow=ISCharacterInfoWindow.render
        function ISCharacterInfoWindow:render(...)
            local result=renderCharacterWindow(self,...)
            if M.enabled then H.alignCharacterTitleButtons(self) end
            return result
        end
    end
    local create=ISHealthPanel.createChildren
    function ISHealthPanel:createChildren() create(self);if owned(self) then H.attach(self) end end
    -- Vanilla update sizes every ancestor to its text content. Let it continue
    -- patient/list updates, but suppress that competing geometry pass for our
    -- view: even immediately restoring the height moves anchored resize grips.
    local setWidth=ISHealthPanel.setWidthAndParentWidth
    function ISHealthPanel:setWidthAndParentWidth(width)
        if not self.smNativeUpdate then return setWidth(self,width) end
    end
    local setHeight=ISHealthPanel.setHeightAndParentHeight
    function ISHealthPanel:setHeightAndParentHeight(height)
        if not self.smNativeUpdate then return setHeight(self,height) end
    end
    local update=ISHealthPanel.update
    function ISHealthPanel:update()
        if isClient() and M.enabled and self:getDoctor():isLocalPlayer() and self:isReallyVisible() then
            M.Net.watch(self:getDoctor(),self:getPatient())
        end
        self.smNativeUpdate=owned(self)
        update(self)
        self.smNativeUpdate=nil
        if owned(self) then
            H.attach(self)
            -- Hidden character tabs still update. Only the active Health view
            -- may resize their shared parent; otherwise Fitness/other tabs jump.
            if self:isReallyVisible() then H.layout(self) else H.hideStatusTooltip(self) end
        else H.restore(self) end
    end
    local prerender=ISHealthPanel.prerender
    function ISHealthPanel:prerender()
        if not owned(self) then return prerender(self) end
        -- Vanilla shows this hit map only during inventory drag and deselects it
        -- otherwise. It is our permanent anatomy view, with persistent selection.
        self.bodyPartPanel:setVisible(true)
        ISPanelJoypad.prerender(self)
    end
    local render=ISHealthPanel.render
    function ISHealthPanel:render()
        if not owned(self) then return render(self) end
        H.drawBars(self)
        local rows=H.header(self,self.width)
        H.statusHover(self,rows)
        for _,row in ipairs(rows) do
            self:drawText(row.text,row.x,row.y,row.color[1],row.color[2],row.color[3],1,UIFont.Small)
        end
        if M.OnlyCure then M.OnlyCure.render(self) end
        local y=self.height-font()-10
        if self:getDoctor():getJoypadBind()~=-1 then
            self:drawTextureScaled(self.abutton,10,y,font(),font(),1,1,1,1)
            self:drawText(getText("IGUI_health_JoypadTreatment"),font()+12,y,1,1,1,1,UIFont.Small)
        else
            self:drawText(M.fitText(getText("IGUI_health_RightClickTreatement"),self.width-2*math.max(16,font()+4)-28),10,y,1,1,1,1,UIFont.Small)
        end
    end
    local parts=ISHealthPanel.getDamagedParts
    function ISHealthPanel:getDamagedParts()
        local result=parts(self)
        if not owned(self) then return result end
        local seen={};for _,p in ipairs(result) do seen[p:getIndex()]=true end
        for _,w in ipairs(M.state(self:getPatient()).injuries) do
            if not seen[w.part] then result[#result+1]=self:getPatient():getBodyDamage():getBodyParts():get(w.part);seen[w.part]=true end
        end
        table.sort(result,function(a,b) return rank[a:getIndex()]<rank[b:getIndex()] end)
        return result
    end
    local listUpdate=ISHealthPanel.updateBodyPartList
    function ISHealthPanel:updateBodyPartList()
        local selected=self.smSelected;local scroll=self.listbox:getYScroll()
        listUpdate(self)
        if owned(self) and self.smSettings then
            if selected then H.select(self,selected) end
            self.listbox:setYScroll(scroll)
        end
    end
    local draw=ISHealthBodyPartListBox.doDrawItem
    function ISHealthBodyPartListBox:doDrawItem(y,item,alt)
        if owned(self.parent) and H.managed(self.parent,item.item.bodyPart:getIndex()) then return H.drawRow(self,y,item,alt) end
        return draw(self,y,item,alt)
    end
    local up=ISHealthBodyPartListBox.onMouseUp
    function ISHealthBodyPartListBox:onMouseUp(x,y)
        local row=self:rowAt(x,y);local item=self.items[row]
        if not item or not owned(self.parent) then return up(self,x,y) end
        up(self,x,y) -- retains native drag/drop treatment and selection behavior
        H.select(self.parent,item.item.bodyPart:getIndex())
        if ISMouseDrag.dragging and #ISMouseDrag.dragging>0 then return end
        local _,entry=H.hit(self,x,y)
        local settings=self.parent.smSettings;local index=item.item.bodyPart:getIndex()
        local top=0;for i=1,row-1 do top=top+(self.items[i].height or self.itemheight) end
        if entry and entry.button then
            if entry.button.disabled then return end
            if entry.button.next then return H.quickTreatment(self.parent,entry.id,entry.button.next) end
            return H.emergencyClick(self.parent,entry.id,entry.button.key,self.x+x,self.y+y)
        elseif entry and entry.next then return H.quickTreatment(self.parent,entry.id,entry.next)
        elseif y<top+font()+6 then settings.expanded[index]=not settings.expanded[index] end
        H.measure(self.parent)
    end
    local listRight=ISHealthBodyPartListBox.onRightMouseUp
    function ISHealthBodyPartListBox:onRightMouseUp(x,y)
        if not owned(self.parent) then return listRight(self,x,y) end
        local item,entry=H.hit(self,x,y)
        if not item then return end
        H.select(self.parent,item.item.bodyPart:getIndex())
        if entry and entry.id then
            local player=self.parent:getPatient();local state=M.state(player);local w=M.find(state,entry.id)
            if known(state,w) and not M.hasMenuTreatments(player,w) and not M.OnlyCure then return end
            local context=ISContextMenu.get(self.parent.playerNum,getMouseX(),getMouseY())
            if known(state,w) then M.addTreatmentMenus(context,self.parent:getDoctor(),w,player)
            else context:addOption(getText("UI_SM_135"),self.parent:getDoctor(),M.queue,w.id,"examine",false,player).iconTexture=getTexture(M.P.actionIcons.examine) end
            if M.OnlyCure then M.OnlyCure.addMenu(self.parent,item.item.bodyPart,context) end
            return context
        end
        return self.parent:doBodyPartContextMenu(item.item.bodyPart,self.x+x,self.y+y)
    end
    local bodyUp=ISHealthBodyPartPanel.onMouseUp
    function ISHealthBodyPartPanel:onMouseUp(x,y)
        if owned(self.parent) and (not ISMouseDrag.dragging or #ISMouseDrag.dragging==0) then
            -- Vanilla assumes this surface is visible only for item dragging.
            -- Our always-visible anatomy also accepts ordinary selection clicks.
            local bp=self:getPartForCoordinate(x,y)
            if bp then H.select(self.parent,bp.bodyPart:getIndex(),true) end
            return true
        end
        return bodyUp(self,x,y)
    end
    local bodyRender=ISHealthBodyPartPanel.render
    function ISHealthBodyPartPanel:render()
        bodyRender(self)
        if owned(self.parent) then H.overlays(self);M.Anatomy.drawCounts(self,M.state(self.parent:getPatient()),self,0,0,1) end
    end
    local selected=ISHealthBodyPartPanel.cbSetSelected
    function ISHealthBodyPartPanel:cbSetSelected(bp)
        if owned(self.parent) then
            if bp and self.lockedSelection then H.select(self.parent,bp.bodyPart:getIndex(),true) end
            return -- Hover highlights anatomy without changing the selected row.
        end
        selected(self,bp)
    end
    local right=ISHealthBodyPartPanel.onRightMouseUp
    function ISHealthBodyPartPanel:onRightMouseUp(x,y)
        if owned(self.parent) then
            local bp=self:getPartForCoordinate(x,y)
            if bp then H.select(self.parent,bp.bodyPart:getIndex(),true);return self.parent:doBodyPartContextMenu(bp.bodyPart,self.x+x,self.y+y) end
        end
        return right(self,x,y)
    end
    local menu=ISHealthPanel.doBodyPartContextMenu
    function ISHealthPanel:doBodyPartContextMenu(part,x,y)
        if not owned(self) then return menu(self,part,x,y) end
        -- Scrolled list callbacks use content coordinates. Native fallback
        -- expects panel-local screen coordinates, just like the body figure.
        x,y=getMouseX()-self:getAbsoluteX(),getMouseY()-self:getAbsoluteY()
        H.select(self,part:getIndex())
        local state=M.state(self:getPatient());local wounds=M.onPart(state,part:getIndex())
        -- Vanilla's removal menu assumes a splint item exists. Cloth-only
        -- stabilization deliberately has no native splint item, so provide
        -- the safe removal action ourselves after its fracture has healed.
        local itemlessSplint=false
        if #wounds==0 and H.canRemoveHealedSplint(part,wounds) then
            local item=part:getSplintItem();itemlessSplint=not item or item==""
        end
        if #wounds==0 and not itemlessSplint then
            local result=menu(self,part,x,y)
            M.Clinic.addColdPackOption(getPlayerContextMenu(self.playerNum),self:getDoctor(),self:getPatient(),part:getIndex())
            return result
        end
        local available={}
        for _,w in ipairs(wounds) do if not known(state,w) or M.hasMenuTreatments(self:getPatient(),w) then available[#available+1]=w end end
        local oldSplint=H.canRemoveHealedSplint(part,wounds)
        if #available==0 and not oldSplint and not M.OnlyCure and not M.Cold.available(self:getPatient(),part:getIndex()) then return end
        local context=ISContextMenu.get(self.playerNum,getMouseX(),getMouseY())
        for _,w in ipairs(available) do
            if known(state,w) then
                local option=context:addOption(M.woundLabel(state,w))
                option.iconTexture=getTexture(M.P.injuryIcons[w.kind])
                local sub=ISContextMenu:getNew(context);context:addSubMenu(option,sub);M.addTreatmentMenus(sub,self:getDoctor(),w,self:getPatient())
            else context:addOption(getText("UI_SM_138"),self:getDoctor(),M.queue,w.id,"examine",false,self:getPatient()).iconTexture=getTexture(M.P.actionIcons.examine) end
        end
        if oldSplint then
            local option=context:addOption(getText("ContextMenu_Remove_Splint"),self:getDoctor(),H.removeHealedSplint,self:getPatient(),part)
            option.iconTexture=getTexture(M.P.actionIcons.unsupport)
            local tip=ISToolTip:new();tip:initialise();tip.name=getText("ContextMenu_Remove_Splint")
            tip.description=getText("UI_SM_Action_unsupport");option.toolTip=tip
        end
        M.Clinic.addColdPackOption(context,self:getDoctor(),self:getPatient(),part:getIndex())
        if M.OnlyCure then M.OnlyCure.addMenu(self,part,context) end
        return context
    end
    function ISHealthPanel:focusRegion(index) H.attach(self);self:updateBodyPartList();H.select(self,index,true) end
end
return M
