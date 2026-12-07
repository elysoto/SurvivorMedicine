local M=require "SurvivorMedicine/Procedures"
local P=M.P
local BurnCutting=M.BurnCutting or require "SurvivorMedicine/BurnCutting"
-- Scene state for the procedure illustration: target geometry derived from
-- the saved work record, plus the transient pose ProcedurePlayback animates.
-- It never takes input or commits care.
local L={}
P.Logic=L
local function clamp(x,a,b) return M.clamp(x,a,b) end
local function distance(a,b) return math.sqrt((a.x-b.x)^2+(a.y-b.y)^2) end
local function point(x,y) return {x=x,y=y} end
local function angle(a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    local length=math.sqrt(dx*dx+dy*dy)
    if length<.001 then return nil end
    local value=math.acos(clamp(dx/length,-1,1))
    return dy<0 and -value or value
end
local function jitter(seed,n)
    local value=math.sin(seed*12.9898+n*78.233)*43758.5453
    return value-math.floor(value)
end

function L.new(work,traits)
    -- Older saved work predates these layout fields. Fill them once, keeping
    -- partially completed work on its original site order and vessel count.
    if (work.kind=="control" or work.kind=="repair") and work.deepFirst==nil then
        work.deepFirst=#work.units==0
    end
    if (work.kind=="control" or work.kind=="repair") and work.shallowSites==nil then
        work.shallowSites=#work.units==0
    end
    if (work.kind=="control" or work.kind=="repair") and work.siteDepthVersion==nil then
        work.siteDepthVersion=#work.units==0 and 4 or 1
    end
    if work.kind=="control" and work.singleVessel==nil then
        work.singleVessel=#work.units==0
        if work.singleVessel then work.total=2 end
    end
    local o={work=work,traits=traits,time=0,held=false,phase="place",covered={}}
    setmetatable(o,{__index=L})
    if work.burnCut then o.burn=BurnCutting.new(work.burnPart) end
    if work.tissueCut then o.burn=BurnCutting.newWound(work,P) end
    o:reset()
    return o
end
-- The cutaway route runs from the skin to the fragment; withdrawal retraces
-- the same curve.
function L:extractionPoint(segment,t)
    local c=self.curve;local v=1-t
    return point(v*v*c[1].x+2*v*t*c[2].x+t*t*c[3].x,
                 v*v*c[1].y+2*v*t*c[2].y+t*t*c[3].y)
end
function L:extractionAngle(segment,t)
    t=t or self.routeProgress or 0
    local a=self:extractionPoint(1,math.max(0,t-.01))
    local b=self:extractionPoint(1,math.min(1,t+.01))
    return angle(a,b) or math.pi*.5
end
function L:resetExtraction(seed)
    local glass=self.work.material=="glass"
    local depth=glass and (self.work.cutawayDeep and .28 or .25) or .31
    -- Keep the approach gradual so the grip remains above the wound.
    local bend=(jitter(seed,8)-.5)*.04
    local entry=point(.5,.16)
    local finish=point(.5+bend*.6,depth)
    self.curve={entry,point(.5+bend,(entry.y+depth)*.5),finish}
    self.points={entry,finish}
    self.routeProgress=0
    self.fragment=point(finish.x,finish.y);self.fragmentAngle=math.pi*.5
    self.gripAngle=math.pi*.5;self.toolTip=entry
    self.phase="descend"
end
function L:cleanContains(p)
    if self.cleanBurn then return BurnCutting.contains(self.cleanBurn,p) end
    return P.insideWound(self.work,p)
end
function L:cleanDirection(p)
    -- Search outward in screen-space directions and choose the nearest edge.
    -- Aspect is approximate until the field first renders; it affects only
    -- which equally plausible exit the debris drifts toward.
    local aspect=self.aspect or 1.7
    local best,dx,dy=math.huge,-1/aspect,0
    for i=0,15 do
        local heading=i*math.pi/8
        local x,y=math.cos(heading)/aspect,math.sin(heading)
        for step=1,100 do
            local length=step*.01
            if length>=best then break end
            if not self:cleanContains(point(p.x+x*length,p.y+y*length)) then
                best,dx,dy=length,x,y;break
            end
        end
    end
    return dx,dy,math.min(.08,best)
end
function L:assayReference(index) return .26+.48*jitter(self.work.seed+index*19,54) end
-- Starting pose of the tools and debris for the current unit.
function L:resetPose()
    local k=self.work.kind;local seed=self.work.seed+self.unit*19
    self.opening=0;self.drainProgress=0;self.traceProgress=0
    self.toolAngle=0
    if k=="control" then
        self.toolAngle=self:targetAngle()+.55
    elseif k=="reduce" then
        self.toolAngle=P.reductionPoint(self.work,self.unit,0).angle+.35
        self.reductionPoint.angle=self.toolAngle
    elseif k=="fracture" then
        self.toolAngle=self.unit==1 and -.30 or self.unit==2 and .28 or self.unit==3 and .18 or 0
    elseif k=="clean" then
        self.cleanDebris={}
        self.toolAngle=math.pi
        for i=1,#self.points do
            local dx,dy,limit=self:cleanDirection(self.points[i])
            self.cleanDebris[i]={kind=1+math.floor(jitter(seed,i+91)*3),size=.8+.5*jitter(seed,i+101),
                angle=jitter(seed,i+111)*math.pi*2,tone=jitter(seed,i+121),
                dx=dx,dy=dy,limit=math.max(.01,limit),travel=0}
        end
    end
end

function L:reset()
    self.unit=P.next(self.work); self.done=self.unit>self.work.total
    self.held=false; self.phase="place"; self.covered={}
    self.tension=.1
    self.points={}
    -- Preserve source positions while the final ligature is still drawn.
    if self.done then return end
    self.objects={}
    local k=self.work.kind
    local seed=self.work.seed+self.unit*19
    if k=="isolate" then
        self.points=P.colonyRoute(self.work,self.unit)
        self.objects=self.work.colonyLayout.bad
        self.cutSweep=0;self.cutDirection=nil
    elseif k=="drain" then
        self.points=P.abscessPath(self.unit)
    elseif k=="test" then
        self.points={point(.18+.64*.1,.86)}
        self.phase="tension"
    elseif k=="suture" then
        local entry,exit=P.suturePair(self.work,self.unit,0)
        self.points={entry,exit}
    elseif k=="extract" then
        self:resetExtraction(seed)
    elseif k=="control" then
        for i=1,self.work.total do
            if self.work.singleVessel then
                local p=P.woundAt(self.work,.50)
                if self.work.siteDepthVersion==4 then p.y=.255 end
                self.objects[i]=point(p.x+(i==1 and -.024 or .024),p.y)
            else
                local t=.12+.76*(i-.5)/self.work.total
                if self.work.shallowSites then
                    local base,spread=.20,.60
                    if self.work.siteDepthVersion==2 then base,spread=.23,.42 end
                    t=base+spread*(i-.5)/self.work.total
                end
                if self.work.deepFirst~=false then t=1-t end
                local p=P.woundAt(self.work,t)
                self.objects[i]=point(p.x+(jitter(self.work.seed,i)-.5)*(p.right-p.left)*.2,p.y)
            end
        end
        local source=self.objects[self.unit]
        local entry,exit=P.ligaturePair(source)
        self.points={source,entry,exit}
    elseif k=="explore" then
        local region=P.region(self.work,self.unit)
        local above=P.woundAt(self.work,.16+(self.unit-1)*.34-.1)
        local below=P.woundAt(self.work,.16+(self.unit-1)*.34+.1)
        self.points={point(region.x-.08,region.y),point(region.x-.29,region.y),
            point(above.x,above.y),point(region.x+(region.right-region.left)*.2,region.y),point(below.x,below.y)}
    elseif k=="debride" then
        local band=(self.unit-1)%3
        self.points={P.debridementCutPoint(self.unit,0,self.work),P.debridementCutPoint(self.unit,.5,self.work),P.debridementCutPoint(self.unit,1,self.work),point(.88,.2+.25*band)}
    elseif k=="repair" then
        local displaced,aligned,stitch=P.repairSite(self.work,self.unit)
        self.points={displaced,aligned,stitch}
    elseif k=="reduce" then
        self.points={}
        for i=1,4 do self.points[i]=P.reductionPoint(self.work,self.unit,(i-1)/3) end
        self.reductionPoint=self.points[1]
    elseif k=="fracture" then
        if self.unit<=2 then
            self.points={point(.35+(self.unit-1)*.3,.35+(self.unit-1)*.3),point(.5,.35+(self.unit-1)*.3)}
        elseif self.unit==3 then self.points={point(.91,.5),point(.6,.5)}
        else self.points={point(.5,.5)} end
    elseif k=="clean" then
        self.cleanPressure=0;self.cleanRunoff=1;self.cleanLoads={}
        self.cleanBurn=self.work.cleanBurnPart~=nil and BurnCutting.new(self.work.cleanBurnPart) or nil
        local count=self.work.profile=="bite" and 5 or self.work.profile=="puncture" and 4 or 3
        for i=1,count do
            -- Keep pieces evenly separated so enlarged sprites do not merge
            -- into a single apparent target in smaller wound illustrations.
            local t=.10+.80*((i-.5+(jitter(seed,i)-.5)*.2)/count)
            local p
            if self.cleanBurn then
                -- Use separate regions of the actual burn art, rather than
                -- the unrelated oval wound mask used by the old scene.
                local piece=self.cleanBurn.pieces[({1,5,3})[i]]
                local strip=piece.strips[math.ceil(#piece.strips/2)]
                p=point((strip.left+strip.right)/2,(strip.row+.5)/128)
            else
                p=P.woundAt(self.work,t)
                p.x=p.x+(jitter(seed,i+31)-.5)*(p.right-p.left)*.65
            end
            self.points[i]=p;self.cleanLoads[i]=1
        end
    end
    -- Cut pieces are posed by playback; start their scalpel at the centre.
    self.tip=self.burn and point(.5,.5) or self.points[1] or point(.5,.5)
    self:resetPose()
end
function L:targetAngle()
    if self.work.kind=="reduce" then return P.reductionPoint(self.work,self.unit,self.traceProgress).angle end
    -- Horizontal vessels are approached from above the cutaway.
    return 0
end
function L:controlHandle(rotation)
    local source=self.points[1]
    local target=self:targetAngle()
    -- The clamp handle sits on a half-speed rotation arc around the source.
    local heading=target-math.pi*.5+((rotation or self.toolAngle)-target)*2
    local aspect=self.aspect or 1
    local surface=self.work.siteDepthVersion==4 and .16 or .205
    local base=self.work.siteDepthVersion==4 and .195 or .375
    local radius=math.max(base,(source.y-surface+.06)/(.94*aspect))
    -- The handle must remain inside the field at shallow sites.
    radius=math.min(radius,math.max(.06,(source.y-.04)/aspect))
    return point(source.x+radius*math.cos(heading),source.y+radius*math.sin(heading)*aspect)
end
function L:route(t)
    local k=self.work.kind;local pts=self.points
    if k=="debride" then return P.debridementCutPoint(self.unit,t,self.work) end
    if k=="reduce" then return P.reductionPoint(self.work,self.unit,t) end
    local a,b,c
    if k=="suture" then a,b=pts[1],pts[2]
    elseif k=="control" then a,b=pts[2],pts[3]
    elseif k=="repair" and self.phase=="secure" then a,b=pts[3],pts[2]
    elseif k=="isolate" and self.unit==3 then
        a,b=pts[1],pts[2];c=self.work.colonyLayout.transfer or point(.62,.34)
        local u=1-t
        return point(u*u*a.x+2*u*t*c.x+t*t*b.x,u*u*a.y+2*u*t*c.y+t*t*b.y)
    else a,b=pts[1],pts[2] end
    local p=point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t)
    if k=="suture" or k=="control" or (k=="repair" and self.phase=="secure") then
        local dx,dy=b.x-a.x,b.y-a.y;local span=math.max(.001,distance(a,b))
        local bend=math.min(.018,span*.22)*math.sin(math.pi*t)
        p.x=p.x-dy/span*bend;p.y=p.y+dx/span*bend
    end
    return p
end
return M
