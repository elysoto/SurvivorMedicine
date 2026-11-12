local M=require "SurvivorMedicine/Panel"
local StabilizationArt=require "SurvivorMedicine/StabilizationArt"
local A={}
M.Anatomy=A
function A.pulse()
    return .35+.65*(.5+.5*math.sin((getTimestampMs()%1300)*math.pi/650))
end
function A.critical(player,state,w)
    local known=state.examined[w.id]~=nil
    if M.catalog[w.kind].internal and not known then return false end
    local rate=M.bleedRate(w,M.runtimeFor(player).pressure==w.id,state)
    local device=M.tourniquet(state,w)
    return rate>=.2 or (M.catalog[w.kind].internal and rate>.01)
        or (device and M.now()-device.applied>90)
        or (known and (w.infection>.65 or (state.sepsis>.35 and (w.infection>.25 or (w.abscess or 0)>.1))))
end
local PART={"hand_left","hand_right","lowerarm_left","lowerarm_right","upperarm_left","upperarm_right",
    "chest","abdomen","head","neck","groin","upperleg_left","upperleg_right","lowerleg_left","lowerleg_right","foot_left","foot_right"}
function A.wounds(state,index)
    local result={}
    for _,w in ipairs(M.onPart(state,index)) do
        if not M.catalog[w.kind].internal or state.examined[w.id]~=nil then result[#result+1]=w end
    end
    return result
end
-- Counts represent known injury records, never invented bullet positions.
-- Draw at the owner's scale so main Health and Mini Health share one marker.
function A.drawCounts(surface,state,figure,x,y,scale,opacity)
    opacity=opacity or 1
    local height=getTextManager():getFontHeight(UIFont.Small)
    for _,bp in ipairs(figure.bps) do
        local count=#A.wounds(state,bp.bodyPart:getIndex())
        if count>1 then
            local text=getText("UI_SM_WoundCount",tostring(count))
            local width=getTextManager():MeasureStringX(UIFont.Small,text)
            local px=x+(bp.centerX+6)*scale;local py=y+(bp.centerY-10)*scale
            surface:drawRect(px-width/2-2,py-1,width+4,height+2,.8*opacity,.04,.07,.08)
            surface:drawTextCentre(text,px,py,1,.9,.7,opacity,UIFont.Small)
        end
    end
end
-- Vanilla omits retained-glass textures for these regions. Draw original shard
-- symbols in native body coordinates, so scaling and knowledge gates stay shared.
local GLASS_REGIONS={[4]=true,[5]=true,[6]=true,[7]=true,[8]=true,[9]=true,[10]=true,[11]=true,[12]=true,[13]=true,[14]=true}
function A.glassShards(figure,index,alpha,critical)
    for _,bp in ipairs(figure.bps) do
        if bp.bodyPart:getIndex()==index then
            local x,y=bp.centerX,bp.centerY
            for _,offset in ipairs({{-3,-2},{2,2}}) do
                local a,b=x+offset[1],y+offset[2]
                figure:drawLine2(a-1,b-3,a+2,b+1,alpha,critical and 1 or .75,critical and .25 or .95,critical and .2 or .95)
                figure:drawLine2(a+2,b+1,a-2,b+2,alpha,critical and 1 or .55,critical and .25 or .85,critical and .2 or .9)
                figure:drawLine2(a-2,b+2,a-1,b-3,alpha,critical and 1 or .85,critical and .25 or 1,critical and .2 or 1)
            end
            return
        end
    end
end
-- A soft tied wrap, deliberately distinct from the rigid native splint.  Draw
-- in the figure's own coordinates so both health panels use the same artwork.
function A.stabilizationWrap(figure,bp,alpha,critical)
    local r,g,b=critical and 1 or .82,critical and .3 or .75,critical and .25 or .58
    local sex=figure.parent:getPatient():isFemale() and "female" or "male"
    local runs=StabilizationArt[sex][bp.bodyPart:getIndex()]
    if not runs then return end
    local shades={.55,.68,.88,1}
    -- Mask-shaped, panel-local cloth follows each sex and body-part outline.
    for _,run in ipairs(runs) do
        local shade=shades[run[4]]
        figure:drawRect(run[1],run[2],run[3],1,alpha,r*shade,g*shade,b*shade)
    end
end
function A.overlays(figure)
    local panel=figure.parent;local state=M.state(panel:getPatient())
    local sex=panel:getPatient():isFemale() and "female" or "male"
    local critical=false;local pulse=1
    local function layer(index,name,alpha)
        if name=="glass" and GLASS_REGIONS[index] then A.glassShards(figure,index,(alpha or 1)*pulse,critical);return end
        local texture=getTexture("media/ui/BodyDamage/"..sex.."_"..name.."_"..PART[index+1]..".png")
        if texture then figure:drawTexture(texture,0,0,(alpha or 1)*pulse,1,critical and .3 or 1,critical and .25 or 1) end
    end
    -- Systemic symptoms can warn on the outline without identifying an unknown
    -- source. Only already-examined infected regions receive a local sepsis pulse.
    if state.sepsis>.35 then
        figure:drawTexture(getTexture("media/ui/BodyParts/bps_"..sex.."_outlines"),0,0,.65*A.pulse(),1,.2,.15)
    end
    for _,bp in ipairs(figure.bps) do
        local index=bp.bodyPart:getIndex();local wounds=A.wounds(state,index)
        -- The permanent hit-map/selection layer can obscure the Java body's
        -- native tint. Paint strain explicitly here, independently of wounds
        -- and selection; Mini Health already owns this tint in its base pass.
        local stiffness=bp.bodyPart:getStiffness()
        if stiffness>=5 and not figure.drawsNativeStrain then
            local alpha=.30+.25*math.min(stiffness/40,1)
            figure:drawTexture(bp.texture,0,0,alpha,stiffness<20 and 1 or .89,
                stiffness<20 and .58 or .28,stiffness<20 and 0 or .28)
        end
        critical=false
        for _,w in ipairs(wounds) do if A.critical(panel:getPatient(),state,w) then critical=true end end
        pulse=critical and A.pulse() or 1
        local dressed,dirty,supported,sling,casted,elastic,stabilized=false,false,false,false,false,false,false
        for _,w in ipairs(wounds) do
            if w.dressing.kind~="none" then dressed=true;dirty=dirty or w.dressing.clean<=.5 end
            casted=casted or (w.supported and w.supportType=="SurvivorMedicine.CastKit")
            elastic=elastic or (w.supported and w.supportType=="SurvivorMedicine.ElasticBandage")
            local wrapped=w.supported and (w.stabilized==true or w.supportType=="SurvivorMedicine.StabilizationWrap")
            stabilized=stabilized or wrapped
            supported=supported or (w.supported==true and not wrapped and M.supportProfile(w).rigid);sling=sling or w.supportType=="SurvivorMedicine.Sling"
        end
        if dressed then layer(index,dirty and "bandagedirty" or "bandage")
        else
            local layers={}
            for _,w in ipairs(wounds) do
                local name=({scratch="scratch",cut="scratch",bite="bite",deep="deepwound",gunshot="deepwound",avulsion="deepwound",burn="burn"})[w.kind]
                if name then layers[name]=true end
                if w.stages.close then layers.stitches=true end
                if state.examined[w.id] then
                    if w.infection>.25 then layers.infection=true end
                    if w.retained then layers[w.debris and "glass" or "bullet"]=true end
                end
            end
            for _,name in ipairs({"scratch","bite","deepwound","burn","stitches","infection","glass","bullet"}) do
                if layers[name] then layer(index,name) end
            end
        end
        if dressed then
            for _,w in ipairs(wounds) do
                if w.dressing.kind~="none" and (w.dressing.security<.5 or w.dressing.saturation>.8) then
                    figure:drawLine2(bp.centerX-6,bp.centerY-3,bp.centerX+6,bp.centerY+4,pulse,.65,.2,.15)
                end
            end
        end
        if casted or elastic then layer(index,"bandage") elseif supported then layer(index,"splint") end
        if stabilized then A.stabilizationWrap(figure,bp,pulse,critical) end
        -- Non-vanilla conditions are distinct symbols/tints on the actual body
        -- mask, not an x-ray of unexamined damage. Dressings hide wound graphics.
        for _,w in ipairs(wounds) do
            if not dressed and (w.kind=="frostbite" or w.kind=="bruise" or w.kind=="necrosis") then
                local c=w.kind=="frostbite" and {.5,.7,1} or (w.kind=="bruise" and {.5,.25,.6} or {.35,.4,.25})
                figure:drawTexture(bp.texture,0,0,.5*pulse,critical and 1 or c[1],critical and .3 or c[2],critical and .25 or c[3])
            end
            if state.examined[w.id] and M.catalog[w.kind].orthopedic and not supported and not stabilized then layer(index,"bones",.8) end
        end
        if sling then
            local x,y=bp.centerX,bp.centerY
            figure:drawLine2(x-8,y-8,x+8,y+8,pulse,critical and 1 or .9,critical and .3 or .86,critical and .25 or .7)
            figure:drawLine2(x-8,y+8,x+8,y+8,pulse,critical and 1 or .9,critical and .3 or .86,critical and .25 or .7)
        end
        if critical then
            -- Keep the warning visible when the actual injury has no native
            -- sprite, and when a dressing conceals the underlying wound art.
            figure:drawTexture(bp.texture,0,0,.2*pulse,1,.15,.12)
        end
    end
end
return M
