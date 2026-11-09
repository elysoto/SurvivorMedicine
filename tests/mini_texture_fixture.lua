-- Native atlas bounds and draw offsets; retain the detached item-icon resolver.
local texture=getTexture
function getTexture(path)
    local name=string.match(path,'([^/]+)$');name=string.gsub(name,'%.png$','')
    local meta=SM_HEALTH_TEXTURES[name]
    if not meta then return texture(path) end
    return {name=name,meta=meta,getWidth=function() return meta.width end,getHeight=function() return meta.height end,
        getOffsetX=function() return meta.offsetX end,getOffsetY=function() return meta.offsetY end,
        getWidthOrig=function() return meta.origWidth end,getHeightOrig=function() return meta.origHeight end}
end
function ISPanel:drawTextureScaledUniform(tex,x,y,s,a,r,g,b)
    self:drawTextureScaled('native-ui-assets/'..tex.name..'.png',x+tex.meta.offsetX*s,y+tex.meta.offsetY*s,
        tex.meta.width*s,tex.meta.height*s,a,r or 1,g or 1,b or 1)
end
function ISPanel:setAlwaysOnTop(value) self.alwaysOnTop=value end
ISToolTip=ISPanel:derive('SMFixtureToolTip')
function ISToolTip:new() return ISPanel.new(self,0,0,320,150) end
