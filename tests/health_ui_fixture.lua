-- Native health-panel methods run against detached UI surfaces, not a save.
local M=SurvivorMedicine
ISUIElement=ISPanel
ISMouseDrag={dragging={}}
Joypad={Texture={AButton="A"}};JoypadState={players={}}
ISCharacterInfoWindow={createChildren=function(self) self.smBaseCreated=true end,render=function(self) self.smBaseRendered=true end}
function ISPanel:getX() return self.x end
function ISPanel:getY() return self.y end
function ISPanel:getWidth() return self.width end
function ISPanel:getHeight() return self.height end
function ISPanel:getRight() return self.x+self.width end
function ISPanel:getBottom() return self.y+self.height end
function ISPanel:instantiate() end
function ISPanel:setAnchorLeft() end
function ISPanel:setAnchorRight() end
function ISPanel:setAnchorTop() end
function ISPanel:setAnchorBottom() end
function ISPanel:setHeightAndParentHeight(h) self.height=h end
function ISPanel:noBackground() end
function ISPanel:render() end
function ISPanel:isReallyVisible() return true end
function ISPanel:isMouseOver() return false end
function ISPanel:getIsVisible() return self.visible~=false end
local core=getCore()
function getCore()
    return {getScreenWidth=core.getScreenWidth,getScreenHeight=core.getScreenHeight,getGameMode=function() return 'Sandbox' end,isTutorial=function() return false end}
end
MusicIntensityConfig={getInstance=function() return {checkHealthPanelVisible=function() end} end}
-- Draw original cropped atlas regions with the same offsets as the native API.
function getTexture(path)
    local name=string.match(path,'([^/]+)$');name=string.gsub(name,'%.png$','')
    local meta=SM_HEALTH_TEXTURES[name]
    if not meta then
        if string.sub(path,1,15)=="media/textures/" or string.sub(path,1,5)=="Item_" or path=="media/ui/AnimalActions_Grab.png" then return path end
        return nil
    end
    return {name=name,meta=meta,getWidth=function() return meta.width end,getHeight=function() return meta.height end,
        getWidthOrig=function() return meta.origWidth end,getHeightOrig=function() return meta.origHeight end,
        getOffsetX=function() return meta.offsetX end,getOffsetY=function() return meta.offsetY end}
end
function ISUIElement.drawTextureScaledUniform(self,tex,x,y,s,a,r,g,b)
    self:drawTextureScaled('native-ui-assets/'..tex.name..'.png',x+tex.meta.offsetX*s,y+tex.meta.offsetY*s,
        tex.meta.width*s,tex.meta.height*s,a,r or 1,g or 1,b or 1)
end
function ISUIElement:drawTexture(tex,x,y,a,r,g,b) return ISUIElement.drawTextureScaledUniform(self,tex,x,y,1,a,r,g,b) end
local oldListNew=ISScrollingListBox.new
function ISScrollingListBox:new(...)
    local o=oldListNew(self,...);o.backgroundColor={a=0};o.vscroll={width=17,setHeight=function(self,v) self.height=v end,
        setX=function(self,v) self.x=v end,setY=function(self,v) self.y=v end,
        getWidth=function(self) return self.width end,setVisible=function(self,v) self.visible=v end};return o
end
function ISScrollingListBox:onMouseUp(x,y) self.selected=self:rowAt(x,y) end
function ISScrollingListBox:rowAt(x,y)
    local cursor=0
    for i,row in ipairs(self.items) do local h=row.height or self.itemheight;if y>=cursor and y<cursor+h then return i end;cursor=cursor+h end
    return -1
end
SM_HEALTH_DROP=nil
function SM_HEALTH_PLAYER()
    local p,w=SM_UI_PLAYER('cut')
    function p:isLocalPlayer() return true end
    function p:isFemale() return false end
    function p:getJoypadBind() return -1 end
    function p:getMoodles() return {getMoodleLevel=function() return 0 end} end
    local parts={};local Types=BodyPartType
    for i=0,16 do
        local index=i
        parts[i]={getIndex=function() return index end,getType=function() return Types.FromIndex(index) end,
            getHealth=function() return 100 end,setBandaged=function() end,setSplint=function() end,setSplintItem=function() end,
            getAdditionalPain=function() return 0 end,getStiffness=function() return 0 end}
        for _,name in ipairs({'bandaged','stitched','HasInjury'}) do
            parts[i][name]=function()
                local view=M.Native.project(M.state(p),index);return view[name]
            end
        end
        parts[i].getSplintFactor=function() return M.Native.project(M.state(p),index).getSplintFactor end
        parts[i].isSplint=function() return false end
        parts[i].getFractureTime=function() return 0 end
    end
    local list={get=function(self,i) return parts[i] end,size=function() return 17 end}
    local body={getBodyParts=function() return list end,getBodyPart=function(self,typ) return parts[Types.ToIndex(typ)] end,
        getHealth=function() return 100 end,getPainReduction=function() return 0 end}
    function p:getBodyDamage() return body end
    return p,w
end
function SM_HEALTH_PANEL()
    local p,w=SM_HEALTH_PLAYER()
    local panel=ISHealthPanel:new(p,0,0,430,350)
    panel:createChildren();panel:updateBodyPartList()
    return panel,p,w
end
function SM_HEALTH_RENDER(panel)
    SM_UI_COMMANDS={}
    panel:prerender();panel:render()
    panel.bodyPartPanel.owner=panel;panel.bodyPartPanel:prerender();panel.bodyPartPanel:render()
    panel.listbox.owner=panel
    panel.listbox:setStencilRect(0,0,panel.listbox.width,panel.listbox.height)
    local y=0
    for i,row in ipairs(panel.listbox.items) do row.itemindex=i;local nextY=panel.listbox:doDrawItem(y,row,false);row.height=nextY-y;y=nextY end
    panel.listbox:clearStencilRect()
    for _,button in ipairs({panel.fitness,panel.smMedicines}) do button.owner=panel;button:prerender() end
    return {width=panel.width,height=panel.height,commands=SM_UI_COMMANDS}
end
