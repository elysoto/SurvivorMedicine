-- Burn-debridement geometry and temporary, per-attempt cut tracking.
-- This module contains no patient state, inventory mutations or network calls.
local M=require "SurvivorMedicine/Core"
local B={}
M.BurnCutting=B
local function point(x,y) return {x=x,y=y} end
local function distance(p,a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    local den=dx*dx+dy*dy
    local t=den>0 and math.max(0,math.min(1,((p.x-a.x)*dx+(p.y-a.y)*dy)/den)) or 0
    return math.sqrt((p.x-a.x-t*dx)^2+(p.y-a.y-t*dy)^2)
end
local function samples(vertices,count)
    local lengths,total={},0
    for i=1,#vertices do
        local a,b=vertices[i],vertices[i%#vertices+1]
        local len=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
        lengths[i]=len;total=total+len
    end
    local result={}
    for i=0,count-1 do
        local d=total*i/count;local edge=1
        while edge<#vertices and d>lengths[edge] do d=d-lengths[edge];edge=edge+1 end
        local a,b=vertices[edge],vertices[edge%#vertices+1]
        local t=lengths[edge]>0 and d/lengths[edge] or 0
        result[#result+1]=point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
    end
    return result
end
local function inside(p,vertices)
    local result=false;local j=#vertices
    for i=1,#vertices do
        local a,b=vertices[i],vertices[j]
        if (a.y>p.y)~=(b.y>p.y) and p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x then result=not result end
        j=i
    end
    return result
end
local function makeStrips(vertices,bands)
    local strips={}
    for row=0,bands-1 do
        local y=(row+.5)/bands;local crossings={}
        for j,a in ipairs(vertices) do
            local b=vertices[j%#vertices+1]
            if (a.y<=y and b.y>y) or (b.y<=y and a.y>y) then
                crossings[#crossings+1]=a.x+(b.x-a.x)*(y-a.y)/(b.y-a.y)
            end
        end
        table.sort(crossings)
        for j=1,#crossings-1,2 do
            if crossings[j+1]>crossings[j] then
                strips[#strips+1]={row=row,left=crossings[j],right=crossings[j+1]}
            end
        end
    end
    return strips
end

-- Polygons share seams. Coordinates use the field's 0..1 coordinate system.
B.pieces={
    {{.17,.49},{.19,.38},{.25,.30},{.36,.27},{.44,.29},
        {.425,.36},{.46,.41},{.44,.49},{.39,.47},{.33,.51},{.25,.47}},
    {{.44,.29},{.55,.28},{.66,.32},{.65,.37},{.68,.43},{.66,.49},
        {.60,.51},{.55,.47},{.49,.51},{.44,.49},{.46,.41},{.425,.36}},
    {{.66,.32},{.75,.36},{.81,.42},{.83,.49},{.78,.51},{.72,.47},
        {.66,.49},{.68,.43},{.65,.37}},
    {{.17,.49},{.25,.47},{.33,.51},{.39,.47},{.44,.49},{.425,.56},
        {.46,.64},{.44,.72},{.34,.71},{.24,.65},{.18,.57}},
    {{.44,.49},{.49,.51},{.55,.47},{.60,.51},{.66,.49},{.645,.57},
        {.68,.64},{.66,.73},{.56,.75},{.44,.72},{.46,.64},{.425,.56}},
    {{.66,.49},{.72,.47},{.78,.51},{.83,.49},{.82,.57},{.76,.65},
        {.66,.73},{.68,.64},{.645,.57}},
}
function B.new(part)
    local attempt={pieces={},cutCount=0,error=0,skinTravel=0}
    -- Facial and abdominal illustrations frame the damaged area more tightly
    -- than limbs. Transform the physical cut geometry with the artwork, not
    -- just the drawing, so the blade and visible edges continue to agree.
    local xscale,yscale=1,1
    if part==8 or part==9 then xscale,yscale=.75,1.08
    elseif part==7 or part==10 then xscale=.85 end
    for i,shape in ipairs(B.pieces) do
        local vertices={};for _,v in ipairs(shape) do
            vertices[#vertices+1]=point(.5+(v[1]-.5)*xscale,.5+(v[2]-.5)*yscale)
        end
        attempt.pieces[i]={vertices=vertices,stations=samples(vertices,64),strips=makeStrips(vertices,128),cut={},count=0,removed=false}
    end
    return attempt
end
-- Irrigation uses the same body-part-specific burn footprint as debridement.
function B.contains(attempt,p)
    for _,piece in ipairs(attempt.pieces) do
        if inside(p,piece.vertices) then return true end
    end
    return false
end

-- Regular wounds already supply an exterior cutting line for each of their
-- six pieces. Build a narrow removable strip between that line and the wound
-- margin. The data is transient: aborting the action never saves partial cuts.
function B.newWound(work,P)
    local attempt={pieces={},cutCount=0,error=0,skinTravel=0}
    local shape=P.shape(work)
    for i,piece in ipairs(shape.pieces) do
        local vertices={}
        for j,q in ipairs(piece.cut) do
            -- Fine irregularity follows the actual scored boundary, so the
            -- frayed edge is not merely decoration outside the cutting path.
            local side=i<=3 and -1 or 1
            local variation=.0012+.0011*math.sin(j*2.17+i*1.37+(work.seed or 0)*.07)
            vertices[#vertices+1]=point(q[1]+side*variation,q[2])
        end
        for j=#piece.cut,1,-1 do
            local q=piece.cut[j]
            local edge=shape.edges[math.max(1,math.min(#shape.edges,math.floor(q[2]*128)+1))]
            local inner=i<=3 and edge[1]+.006 or edge[2]-.006
            if i<=3 then inner=math.max(inner,q[1]+.016) else inner=math.min(inner,q[1]-.016) end
            vertices[#vertices+1]=point(inner,q[2])
        end
        attempt.pieces[i]={vertices=vertices,stations=samples(vertices,64),strips=makeStrips(vertices,128),cut={},count=0,removed=false}
    end
    return attempt
end
function B.cut(attempt,a,b)
    if attempt.finished then return {},0 end
    local length=math.sqrt((a.x-b.x)^2+(a.y-b.y)^2)
    if length<.00001 then return {},0 end
    local outside=0
    for n=1,8 do
        local t=(n-.5)/8;local q=point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
        local safe=false
        for index,piece in ipairs(attempt.pieces) do
            -- A piece can lift at the 90% threshold while the player is
            -- still finishing that same trace. Its boundary remains safe
            -- until mouse-up; a later drag can damage the exposed skin.
            if not piece.removed or (attempt.recent and attempt.recent[index]) then
                if inside(q,piece.vertices) then safe=true;break end
                -- A blade exactly on the outer boundary is not an injury to
                -- healthy skin. Allow the same tolerance as the visible edge.
                for i,v in ipairs(piece.vertices) do
                    if distance(q,v,piece.vertices[i%#piece.vertices+1])<=.012 then safe=true;break end
                end
                if safe then break end
            end
        end
        if not safe then outside=outside+1 end
    end
    local damage=length*outside/8
    attempt.skinTravel=math.min(.45,attempt.skinTravel+damage*.5)
    local newly={}
    for i,piece in ipairs(attempt.pieces) do
        if not piece.removed then
            for j,station in ipairs(piece.stations) do
                if not piece.cut[j] then
                    local d=distance(station,a,b)
                    if d<=.015 then
                        piece.cut[j]=true;piece.count=piece.count+1
                        attempt.cutCount=attempt.cutCount+1;attempt.error=attempt.error+d/.015
                    end
                end
            end
            if piece.count>=math.ceil(#piece.stations*.9) then
                piece.removed=true;newly[#newly+1]=i
                attempt.recent=attempt.recent or {};attempt.recent[i]=true
            end
        end
    end
    local all=true;for _,piece in ipairs(attempt.pieces) do if not piece.removed then all=false;break end end
    attempt.finished=all
    return newly,damage
end
function B.release(attempt) attempt.recent=nil end
function B.quality(attempt)
    if not attempt.finished or attempt.cutCount==0 then return nil end
    return math.max(0,math.min(1,1-attempt.error/attempt.cutCount*.4-attempt.skinTravel))
end
return B
