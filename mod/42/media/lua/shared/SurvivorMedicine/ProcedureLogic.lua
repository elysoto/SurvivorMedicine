local M=require "SurvivorMedicine/Procedures"
local P=M.P
local L={}
P.Logic=L
P.timingKinds={control=true,repair=true,suture=true,fracture=true,dress=true,test=true}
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
-- acos(cos) also handles negative angles across the native VM's remainder seam.
local function angleError(a,b) return math.acos(clamp(math.cos(a-b),-1,1)) end
local function jitter(seed,n)
    local value=math.sin(seed*12.9898+n*78.233)*43758.5453
    return value-math.floor(value)
end
local function nearestSegment(p,a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    local t=clamp(((p.x-a.x)*dx+(p.y-a.y)*dy)/math.max(.00000001,dx*dx+dy*dy),0,1)
    return distance(p,point(a.x+dx*t,a.y+dy*t)),t
end

function L.new(work,traits,commit,fault)
    local o={work=work,traits=traits,commit=commit,fault=fault,time=0,mouse=point(.5,.5),
        held=false,phase="place",covered={},travel=0,deviation=0,feedback=getText("UI_SM_334"),faultLock=0}
    setmetatable(o,{__index=L})
    o:reset()
    return o
end
function L:extractionAngle(segment,t)
    segment=segment or self.segment
    t=t or self.routeProgress or 0
    if self.curve then
        local u=(segment-1+t)/2
        local c=self.curve
        return angle(point(0,0),point((1-u)*(c[2].x-c[1].x)+u*(c[3].x-c[2].x),
            (1-u)*(c[2].y-c[1].y)+u*(c[3].y-c[2].y)))
    end
    return angle(self.points[segment],self.points[segment+1])
end
function L:extractionPoint(segment,t)
    local a,b=self.points[segment],self.points[segment+1]
    if not self.curve then return point(a.x+(b.x-a.x)*t,a.y+(b.y-a.y)*t) end
    local u=(segment-1+t)/2;local v=1-u
    local c=self.curve
    return point(v*v*c[1].x+2*v*u*c[2].x+u*u*c[3].x,
                 v*v*c[1].y+2*v*u*c[2].y+u*u*c[3].y)
end
function L:gripHandle()
    return point(self.fragment.x+.115*math.cos(self.gripAngle),self.fragment.y+.115*math.sin(self.gripAngle))
end
function L:resetExtraction(seed)
    -- Place the fragment in the actual opening, then withdraw through a nearby
    -- side edge. Fixed board-sized paths send narrow punctures far across skin.
    local region=P.woundAt(self.work,.35+.30*jitter(seed,4))
    local start=point(region.x+(jitter(seed,3)-.5)*(region.right-region.left)*.25,region.y)
    local side=jitter(self.work.seed,6)>.5 and 0 or math.pi
    local direction=(side+(self.unit-1)*math.pi+(jitter(seed,7)-.5)*1.1)%(math.pi*2)
    local function advance(p,d,heading)
        return point(clamp(p.x+d*math.cos(heading),.08,.92),clamp(p.y+d*math.sin(heading),.08,.92))
    end
    local edgeDistance=.001
    for i=1,500 do
        edgeDistance=i*.001
        if not P.insideWound(self.work,advance(start,edgeDistance,direction)) then break end
    end
    local length=edgeDistance+.04
    self.extractionExitEdge=advance(start,edgeDistance,direction)
    self.curve=nil
    if self.work.material=="glass" then
        local turn=(.55+.4*jitter(seed,8))*(jitter(seed,9)>.5 and 1 or -1)
        local finish=advance(start,length,direction)
        local bend=advance(start,length*.5,direction+turn*.65)
        self.curve={start,bend,finish}
        self.points={start,point((start.x+2*bend.x+finish.x)/4,(start.y+2*bend.y+finish.y)/4),finish}
    else self.points={start,advance(start,length,direction)} end
    self.lane=((self.work.material=="glass" and .014 or .019)+self.radius*.25)*4/3
    self.segment=1;self.routeProgress=0;self.extractProgress=0;self.resistance=0
    self.fragment=point(start.x,start.y);self.fragmentAngle=self:extractionAngle()
    self.gripAngle=self.fragmentAngle+.65+.6*jitter(seed,10)
    self.angleTolerance=.18+self.radius*2;self.gripQuality=1
    self.pullLoad=0;self.contactLoad=0;self.pullTime=self.time
    self.phase="align";self.feedback=getText("UI_SM_Extract_alignHelp")
end
function L:extractionSlip(message,amount)
    self:bad(message,amount);self.held=false
    self.phase=self.segment>1 and "rotate" or "align"
end
function L:extractionPress()
    if self.phase=="align" or self.phase=="rotate" then
        if self:near(self:gripHandle(),math.min(.05,self.radius*1.2)) then self.held=true end
    elseif self.phase=="withdraw" and self:near(self.fragment,self.radius*1.3) then
        self.held=true;self.last=point(self.tip.x,self.tip.y)
        self.pullTime=self.time;self.pullLoad=0;self.contactLoad=0;self.extractionTravel=0;self.extractionOff=0
    end
end
function L:turnExtraction(delta)
    if self.work.kind~="extract" or self.phase~="withdraw" or not self.held or self.done or self.blocked then return end
    self.gripAngle=self.gripAngle+delta
    self.fragmentAngle=self.gripAngle
end
function L:extractionRotate()
    local heading=angle(self.fragment,self.tip)
    if heading and distance(self.fragment,self.tip)>.04 then
        self.gripAngle=heading
        if self.phase=="rotate" then self.fragmentAngle=heading end
    end
end
function L:extractionRelease()
    if not self.held then return end
    self.held=false
    if self.phase=="align" or self.phase=="rotate" then
        self:extractionRotate()
        local error=angleError(self.gripAngle,self:extractionAngle())
        if error>self.angleTolerance then self:bad(getText("UI_SM_Extract_angleMiss"),.3);return end
        self.gripQuality=math.min(self.gripQuality,1-.15*error/self.angleTolerance)
        self.fragmentAngle=self.gripAngle;self.phase="withdraw"
        self.feedback=getText("UI_SM_Extract_pullHelp")
    else
        self.phase=self.segment>1 and "rotate" or "align"
        self.feedback=getText("UI_SM_Extract_released")
    end
end
function L:extractionProjection(p)
    -- Score the same sampled curve that is drawn; a decorative curved guide
    -- over straight hit corridors would penalise players following the artwork.
    local off,t=math.huge,0
    for i=1,24 do
        local d,f=nearestSegment(p,self:extractionPoint(self.segment,(i-1)/24),self:extractionPoint(self.segment,i/24))
        if d<off then off,t=d,(i-1+f)/24 end
    end
    return off,t
end
function L:extractionMove()
    local a,b=self.points[self.segment],self.points[self.segment+1]
    local off,t=self:extractionProjection(self.tip)
    off=math.max(off,self.extractionOff or 0);self.extractionOff=0
    local elapsed=math.max(0,self.time-self.pullTime);self.pullTime=self.time
    local previous=self.fragment
    local travel=math.max(distance(previous,self.tip),self.extractionTravel or 0);self.extractionTravel=0
    -- A forward yank loads the grip; easing off lets resistance settle. Time
    -- comes from the update clock, never the number of mouse events received.
    self.pullLoad=math.max(0,self.pullLoad-elapsed*.65)+math.max(0,travel-.14*elapsed)*7
    local heading=self:extractionAngle(self.segment,t)
    local alignment=heading and angleError(self.gripAngle,heading)/self.angleTolerance or 0
    local contact=math.max(off/self.lane,alignment)
    self.contactLoad=math.max(0,self.contactLoad+elapsed*(contact>1 and (contact-1)*3 or -.8))
    self.resistance=clamp(math.max(off/self.lane*.75,alignment*.65,self.pullLoad,self.contactLoad),0,1)
    if off>self.lane*2 or alignment>2.4 or self.pullLoad>=1 or self.contactLoad>=.6 then
        self:extractionSlip(getText("UI_SM_Extract_slip"),1);return
    end
    -- Do not mistake normal visible hand wobble for deliberately pushing a
    -- fragment deeper. Judge backtracking in field distance, not a fraction of
    -- a short glass segment, which otherwise makes small oscillations punitive.
    local backwards=(self.routeProgress-t)*distance(a,b)
    if backwards>math.max(.035,self.traits.wobble*2.2) then
        self:extractionSlip(getText("UI_SM_Extract_backwards"),.4);return
    end
    self.deviation=math.max(self.deviation,off,self.lane*clamp(alignment*.6+self.pullLoad*.4,0,1))
    self.routeProgress=math.max(self.routeProgress,t)
    self.fragment=point(self.tip.x,self.tip.y)
    -- Keep the player's orientation. Scrolling or releasing and regripping
    -- corrects it; the path must never rotate the instrument automatically.
    self.extractProgress=(self.segment-1+self.routeProgress)/(#self.points-1)
    if t>=.98 and self:near(b,self.radius) and contact<=1 and self.pullLoad<.65 then
        self.fragment=point(b.x,b.y);self.held=false
        if self.segment<#self.points-1 then
            self.segment=self.segment+1;self.routeProgress=0;self.phase="rotate"
            self.feedback=getText("UI_SM_Extract_turnHelp")
        else self:accept(self.gripQuality*(1-.45*clamp(self.deviation/self.lane,0,1))) end
    end
end
function L:assayReference(index) return .26+.48*jitter(self.work.seed+index*19,54) end
function L:configureChallenge()
    if self.done then return end
    local k=self.work.kind;local seed=self.work.seed+self.unit*19
    self.stageScore=1;self.stable=0;self.challengePenalty=0;self.challengeContact=0
    self.force=0;self.forceLoad=0;self.contactLoad=0;self.challengeDt=.016
    self.opening=0;self.observed={};self.observationError=0;self.observationTime=0
    self.drainProgress=0;self.cutCompletion=0;self.needleReady=false
    self.traceProgress=0;self.traceTravel=0;self.traceTip=nil
    self.hitRadius=.018+self.radius*.12
    self.toolAngle=0;self.resistance=0
    self.tensionClock=0;self.tensionCooldown=0
    if k=="suture" then
        local span=distance(self.points[1],self.points[2])
        self.hitRadius=math.max(.006,math.min(.014+self.radius*.06,span*.20))
        self.lane=self.hitRadius*1.25
        local center=.55+.08*jitter(seed,2)
        self.tensionBand={center-.085,center+.085}
    elseif k=="control" then
        self.hitRadius=.012+self.radius*.07;self.lane=.009+self.radius*.08
        self.toolAngle=self:targetAngle()+.55;self.tensionBand={.54,.69}
    elseif k=="repair" then
        self.hitRadius=math.max(.006,math.min(.014,distance(self.points[1],self.points[2])*.23))
        self.lane=math.max(.006,math.min(.012,distance(self.points[2],self.points[3])*.23))
        self.tensionBand={.48,.65}
    elseif k=="debride" then
        self.hitRadius=.014;self.lane=.009+self.radius*.10
    elseif k=="explore" then
        self.hitRadius=.022;self.inspectionRadius=math.min(.025+self.radius*.12,distance(self.points[3],self.points[5])*.28)
        self.exploreTiming=nil
    elseif k=="reduce" then
        self.lane=.020+self.radius*.18;self.hitRadius=.028
        self.toolAngle=P.reductionPoint(self.work,self.unit,0).angle+.35
        self.reductionPoint.angle=self.toolAngle
    elseif k=="fracture" then
        self.hitRadius=.022;self.toolAngle=self.unit==1 and -.30 or self.unit==2 and .28 or self.unit==3 and .18 or 0
        self.tensionBand=self.unit==4 and {.49,.70} or nil
    elseif k=="dress" then
        self.hitRadius=.025;self.lane=.027+self.radius*.12
        self.tensionBand=self.unit==5 and {.45,.72} or nil
    elseif k=="drain" then
        self.hitRadius=.018;self.lane=.011+self.radius*.10
        if self.unit==2 then self.phase="place" end
    elseif k=="isolate" and self.unit>1 then
        self.hitRadius=.018;self.lane=.015+self.radius*.12
    elseif k=="test" then
        local center=self:assayReference(self.unit)
        self.tensionBand={center-.05,center+.05};self.phase="tension"
    elseif k=="clean" then
        self.cleanDebris={}
        self.toolAngle=math.pi
        for i=1,#self.points do
            self.cleanDebris[i]={kind=1+math.floor(jitter(seed,i+91)*3),size=.8+.5*jitter(seed,i+101),
                angle=jitter(seed,i+111)*math.pi*2,tone=jitter(seed,i+121)}
        end
        self.feedback=getText("UI_SM_IrrigationHold")
    end
end

function L:reset()
    self.unit=P.next(self.work); self.done=self.unit>self.work.total
    self.held=false; self.phase="place"; self.covered={}; self.travel=0; self.deviation=0
    self.tension=.1; self.last=nil
    self.points={}
    -- Preserve source positions while the final paid ligature finishes animating.
    if self.done then return end
    self.objects={}
    local k=self.work.kind
    local seed=self.work.seed+self.unit*19
    local y=.25+.5*jitter(seed,1)
    local tolerance=self.traits.tolerance
    self.radius=tolerance
    if k=="isolate" then
        self.points=P.colonyRoute(self.work,self.unit)
        self.objects=self.work.colonyLayout.bad
        self.lane=self.unit==1 and (.007+self.traits.skill*.0008+self.traits.preparation*.007)
            or (.018+self.traits.skill*.0018+self.traits.preparation*.022)
        self.cutSweep=0;self.cutTip=nil;self.cutAngle=nil;self.cutDirection=nil
    elseif k=="drain" then
        self.points=P.abscessPath(self.unit)
        self.lane=.045+tolerance*.5
    elseif k=="test" then
        self.points={point(.18+.64*.1,.86)}; self.tensionBand={.22+self.unit*.13,.32+self.unit*.13}
        -- The assay starts on its actual slider; no unrelated calibration click
        -- or duplicate tension control precedes the colour comparison.
        self.phase="tension"
    elseif k=="suture" then
        local entry,exit=P.suturePair(self.work,self.unit,0)
        self.points={entry,exit}
        self.tensionBand={.48,.7}
    elseif k=="extract" then
        self:resetExtraction(seed)
    elseif k=="control" then
        for i=1,self.work.total do
            local p=P.woundAt(self.work,.12+.76*(i-.5)/self.work.total)
            self.objects[i]=point(p.x+(jitter(self.work.seed,i)-.5)*(p.right-p.left)*.2,p.y)
        end
        local source=self.objects[self.unit]
        local entry,exit=P.ligaturePair(source)
        self.points={source,entry,exit}; self.tensionBand={.52,.76}
    elseif k=="explore" then
        local region=P.region(self.work,self.unit)
        local above=P.woundAt(self.work,.16+(self.unit-1)*.34-.1)
        local below=P.woundAt(self.work,.16+(self.unit-1)*.34+.1)
        self.points={point(region.x-.08,region.y),point(region.x-.29,region.y),
            point(above.x,above.y),point(region.x+(region.right-region.left)*.2,region.y),point(below.x,below.y)}
        -- Compact puncture wounds still require a sweep, rather than covering
        -- every inspection cue with one click inside an oversized hit radius.
        self.inspectionRadius=math.min(self.radius*1.5,distance(self.points[3],self.points[5])*.35)
    elseif k=="debride" then
        local band=(self.unit-1)%3
        self.points={P.debridementCutPoint(self.unit,0,self.work),P.debridementCutPoint(self.unit,.5,self.work),P.debridementCutPoint(self.unit,1,self.work),point(.88,.2+.25*band)}
        self.lane=.04+tolerance*.4
    elseif k=="repair" then
        local displaced,aligned,stitch=P.repairSite(self.work,self.unit)
        self.points={displaced,aligned,stitch}
    elseif k=="reduce" then
        self.points={}
        for i=1,4 do self.points[i]=P.reductionPoint(self.work,self.unit,(i-1)/3) end
        self.reductionPoint=self.points[1]
        self.lane=.055+tolerance*.4
    elseif k=="fracture" then
        if self.unit<=2 then
            self.points={point(.35+(self.unit-1)*.3,.35+(self.unit-1)*.3),point(.5,.35+(self.unit-1)*.3)}
        elseif self.unit==3 then self.points={point(.91,.5),point(.6,.5)}
        else self.points={point(.5,.5)}; self.tensionBand={.5,.72} end
    elseif k=="clean" then
        self.cleanPressure=0;self.cleanPenalty=0
        self.cleanExposure=0;self.cleanRunoff=1;self.cleanLoads={}
        self.cleanBand={math.max(.28,.43-self.traits.skill*.009),math.min(.8,.66+self.traits.skill*.009)}
        self.cleanRadius=.035+self.radius*.3
        local count=self.work.profile=="bite" and 5 or self.work.profile=="puncture" and 4 or 3
        for i=1,count do
            local t=.13+.74*((i-1+.2+.6*jitter(seed,i))/(count))
            local p=P.woundAt(self.work,t)
            p.x=p.x+(jitter(seed,i+31)-.5)*(p.right-p.left)*.65
            self.points[i]=p;self.cleanLoads[i]=1
        end
    elseif k=="dress" then
        local pad=P.dressingBounds(self.work)
        if self.unit==1 then
            local sourceX=math.min(.82,1-(pad.right-pad.left)/2-.025)
            local sourceY=math.max(.3,(pad.bottom-pad.top)/2+.035)
            self.points={point(sourceX,sourceY),point(pad.x,pad.y)}
        elseif self.unit<5 then self.points=P.dressingWrap(self.work,self.unit-1)
        else self.points={point(pad.x,pad.y)}; self.tensionBand={.5,.72} end
    end
    self.tip=self.points[1] or point(.5,.5)
    self:configureChallenge()
end
function L:bad(message,amount)
    self.feedback=message
    if self.faultLock>0 then return end
    self.faultLock=.65
    self.fault(amount or 1)
end
function L:accept(score)
    if self.done then return end
    if self.pending then return end
    local accepted=self.commit(clamp(score,0,1))
    if accepted==nil then self.pending=true;self.blocked=true;return end
    if accepted then
        self.feedback=nil
        self:reset()
    else
        self.feedback=getText("UI_SM_482")
        self.blocked=true
    end
end
function L:near(p,r) return distance(self.tip,p)<=(r or self.radius) end
function L:positionTip()
    -- All wobble is visible and the exact same tip is used for hit testing.
    -- There is no random displacement added secretly at click/release time.
    local amp=self.traits.wobble
    if self.work.kind=="explore" then amp=amp*1.8 end
    if self.work.kind=="repair" and self.phase~="tension" then
        -- Small internal repair sites must remain controllable at First Aid 0.
        local span=distance(self.points[self.phase=="secure" and 3 or 1],self.points[2])
        amp=math.min(amp,(self.phase=="secure" and self.lane or self.hitRadius)*.3,span*.025)
    end
    if self.work.kind=="extract" then
        amp=amp*1.4
        local seed=self.work.seed or 1
        self.tip=point(clamp(self.mouse.x+amp*(.65*math.sin(self.time*5.1+seed)+.35*math.sin(self.time*11.7)),0,1),
            clamp(self.mouse.y+amp*(.55*math.sin(self.time*6.3+.7)+.25*math.sin(self.time*13.1+seed)),0,1))
        return
    end
    local offset=self.repairGrabOffset
    self.tip=point(clamp(self.mouse.x+amp*math.sin(self.time*3.1)+(offset and offset.x or 0),0,1),
        clamp(self.mouse.y+amp*.7*math.sin(self.time*4.3+.7)+(offset and offset.y or 0),0,1))
end
-- Continuous procedure controls. Geometry is shared by scoring and drawing.
function L:targetAngle()
    local k=self.work.kind
    if k=="control" then
        local source=self.objects[self.unit];local shape=P.shape(self.work)
        local root=P.woundAt(self.work,(source.y-shape.top)/(shape.bottom-shape.top)-.12)
        local side=self.unit%2==0 and -1 or 1
        local tangent=angle(point(0,0),point(source.x-root.x-math.pi*side*.012,source.y-.012-root.y)) or math.pi*.5
        local axis=tangent+math.pi*.5
        if math.cos(axis)<0 then axis=axis+math.pi end
        -- The artwork's default handle axis is (.82,-.57); return its rotation.
        return axis-math.atan(-.57/.82)
    end
    if k=="reduce" then return P.reductionPoint(self.work,self.unit,self.traceProgress).angle end
    if k=="fracture" then return 0 end
    return 0
end
function L:turnTool(delta)
    if self.work.kind=="extract" then self:turnExtraction(delta);return end
    if self.done or self.blocked then return end
    if self.work.kind=="explore" and self.phase=="inspect" then
        self.opening=clamp(self.opening+delta*.55,0,1.15);return
    end
    self.toolAngle=self.toolAngle+delta
end
function L:stopExploration()
    local t=self.exploreTiming
    if self.done or self.blocked or self.work.kind~="explore" or not t or t.cooldown>0 then return false end
    if self.opening<.5 or self.opening>.85 then return false end
    if t.value<t.low or t.value>t.high then
        t.cooldown=.3;self.challengePenalty=math.min(.4,self.challengePenalty+.025)
        self:bad(getText("UI_SM_ControlTimingMiss"),.12);return false
    end
    self.covered[t.index]=true;self.observed[t.index]=1
    self.observationError=self.observationError+math.abs(t.value-(t.low+t.high)/2)/((t.high-t.low)/2)
    self.observationTime=self.observationTime+1;self.exploreTiming=nil;self.feedback=nil
    if self.covered[3] and self.covered[4] and self.covered[5] then
        self:accept(clamp(1-.15*self.observationError/self.observationTime-self.challengePenalty,.3,1))
    end
    return true
end
function L:controlHandle(rotation)
    local source=self.points[1]
    local target=self:targetAngle()
    -- A half-speed rotation requires twice the pointer arc. Invert that same
    -- mapping for the click handle so drawing and hit testing agree.
    local heading=target+math.atan(-.57/.82)+((rotation or self.toolAngle)-target)*2
    return point(source.x+.15*math.cos(heading),source.y+.15*math.sin(heading)*(self.aspect or 1))
end
function L:pointerOrientation()
    if self.work.kind~="control" or self.phase~="place" then return end
    local source=self.points[1]
    if distance(source,self.mouse)<.06 then return end
    local heading=angle(source,point(self.mouse.x,source.y+(self.mouse.y-source.y)/(self.aspect or 1)))
    if heading then
        local target=self:targetAngle();local delta=heading-target-math.atan(-.57/.82)
        if delta>math.pi then delta=delta-math.pi*2 elseif delta< -math.pi then delta=delta+math.pi*2 end
        self.toolAngle=target+delta*.5
    end
end
function L:colonyEntryAngle()
    return angle(self.points[2],self.work.colonyLayout.transfer or point(.62,.34))
end
function L:route(t)
    local k=self.work.kind;local pts=self.points
    if k=="debride" and self.phase~="lift" then return P.debridementCutPoint(self.unit,t,self.work) end
    if k=="reduce" then return P.reductionPoint(self.work,self.unit,t) end
    local a,b,c
    if k=="suture" then a,b=pts[1],pts[2]
    elseif k=="control" then a,b=pts[2],pts[3]
    elseif k=="repair" and self.phase=="secure" then a,b=pts[3],pts[2]
    elseif k=="dress" and self.unit>1 and self.unit<5 then
        a,b=pts[1],pts[3]
        return point(a.x+(b.x-a.x)*t,a.y+.035*math.sin(math.pi*t))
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
function L:resetTrace()
    self.traceProgress=0;self.traceTip=nil;self.traceTravel=0;self.contactLoad=0
    self.challengeContact=0;self.resistance=0;self.faultLock=0;self.needleReady=false
end
function L:resetRepairAttempt()
    -- Retry geometry must match the visible tissue/needle marker. Preserve the
    -- work receipt, alignment grade and accumulated quality penalties.
    local faultLock=self.faultLock
    self:resetTrace();self.faultLock=faultLock
    self.held=false;self.last=nil;self.travel=0;self.force=0;self.forceLoad=0;self.repairGrabOffset=nil
    -- Failed paths are graded through saved faults, not a second permanent
    -- worst-deviation penalty on the next otherwise clean needle pass.
    self.deviation=0;self.needleScore=nil
    if self.phase=="place" then self.challengePenalty=0;self.alignScore=nil;self.stageScore=1 end
end
function L:controlMarkerState()
    if self.phase=="place" then
        local target=self:controlHandle(self:targetAngle())
        local ratio=math.max(distance(self.tip,target)/self.hitRadius,
            angleError(self.toolAngle,self:targetAngle())/(.28+self.radius))
        return ratio<=1 and "good" or ratio<=1.8 and "warn" or "bad"
    elseif self.phase=="ligate" then
        local best,t=math.huge,0
        for i=1,32 do
            local d,f=nearestSegment(self.tip,self:route((i-1)/32),self:route(i/32))
            if d<best then best,t=d,(i-1+f)/32 end
        end
        local ratio=best/self.lane
        if t>self.traceProgress+.12 then ratio=math.max(ratio,1.5) end
        return ratio<=1 and "good" or ratio<=1.8 and "warn" or "bad"
    end
    local band=self.tensionBand
    if self.tension<band[1] or self.tension>band[2] then return "bad" end
    return "good"
end
function L:stopTension()
    if not P.timingKinds[self.work.kind] or self.phase~="tension" or self.done or self.blocked or self.tensionCooldown>0 then return false end
    local band=self.tensionBand
    if self.tension<band[1] or self.tension>band[2] then
        self.tensionCooldown=.35;self:bad(getText("UI_SM_ControlTimingMiss"),.4);return false
    end
    local center=(band[1]+band[2])/2
    local score=clamp(1-math.abs(self.tension-center)/(band[2]-band[1])*.6,.4,1)
    local performance=score*self.stageScore*(self.entryScore or 1)
    if self.work.kind=="repair" then
        -- Alignment, needle entry, needle path and knot timing contribute
        -- equally. Multiplication compounds ordinary small errors too harshly.
        performance=((self.alignScore or 1)+(self.needleScore or 1)+(self.entryScore or 1)+score)/4
    end
    self.held=false;self:accept(performance);return true
end
function L:challengeFault(message,amount)
    if self.work.kind=="suture" or self.work.kind=="control" and self.phase=="ligate" then self:resetTrace() end
    if self.work.kind=="repair" then self:resetRepairAttempt() end
    self:bad(getText(message),amount or .5);self.held=false
end
function L:trace(previous,current,lane)
    local worst=0;local reached=self.traceProgress
    -- Short ligatures still need a continuous pass, but ordinary mouse events
    -- can span several pixels. Subdivide relative to the anatomy's actual span
    -- so valid input cannot stall merely because its event rate is lower.
    local spacing=math.max(.0001,math.min(.004,distance(self:route(0),self:route(1))*.04))
    local sweep=math.max(1,math.min(160,math.ceil(distance(previous,current)/spacing)))
    for step=0,sweep do
        local sample=point(previous.x+(current.x-previous.x)*step/sweep,previous.y+(current.y-previous.y)*step/sweep)
        local best,t=math.huge,0
        for i=1,32 do
            local d,f=nearestSegment(sample,self:route((i-1)/32),self:route(i/32))
            if d<best then best,t=d,(i-1+f)/32 end
        end
        worst=math.max(worst,best)
        -- A nearby endpoint cannot substitute for tracing the intervening cut.
        if best<=lane and t<=reached+.10 then reached=math.max(reached,t) end
    end
    self.challengeContact=math.max(self.challengeContact or 0,worst/lane)
    self.deviation=math.max(self.deviation,math.min(worst,lane*2))
    self.resistance=clamp(math.max(worst/lane*.7,self.contactLoad),0,1)
    if worst>lane*2.3 then self:challengeFault("UI_SM_ChallengeScrape",.7);return false end
    self.traceTravel=self.traceTravel+distance(previous,current)
    self.traceProgress=reached
    if worst<=lane then self.traceTip=point(current.x,current.y) end
    return reached>=.97 and worst<=lane
end
function L:needleDropRadius()
    return self.work.kind=="repair" and math.max(.022,self.hitRadius) or self.hitRadius
end
function L:needleFinished()
    local needleScore=clamp(1-.35*self.deviation/math.max(.001,self.lane),.3,1)
    if self.work.kind=="repair" then self.needleScore=needleScore
    else self.stageScore=self.stageScore*needleScore end
    self.held=false;self.phase="tension";self.tension=.1;self.stable=0
    if P.timingKinds[self.work.kind] then self.tensionClock=.1;self.tensionCooldown=0 end
    self.resistance=0;self.contactLoad=0;self.challengeContact=0;self.faultLock=0;self.feedback=nil
end
function L:press(x,y)
    if self.done or self.blocked then return end
    self.mouse=point(clamp(x,0,1),clamp(y,0,1));self:positionTip()
    local k=self.work.kind
    self:pointerOrientation()
    if k=="extract" then return self:extractionPress() end
    if self.phase=="tension" then return self:stopTension() end
    if k=="clean" then
        self.held=true;return
    end
    if k=="explore" and self.phase=="inspect" then
        self.held=false
        if self.opening<.5 or self.opening>.85 then return end
        local selected,best=nil,self.inspectionRadius
        for i=3,5 do
            local d=distance(self.mouse,self.points[i])
            if not self.covered[i] and d<=best then selected,best=i,d end
        end
        if selected then
            local center=.35+.3*jitter(self.work.seed or 1,selected+151)
            local half=.09+.003*clamp(self.traits.skill,0,10)
            self.exploreTiming={index=selected,clock=.1,value=.1,low=center-half,high=center+half,cooldown=0}
            self.feedback=nil
        end
        return
    end
    if k=="drain" and self.phase=="drain" then
        if self:near(self.points[2],.025) then self.held=true;self.last=point(self.tip.x,self.tip.y) end
        return
    end
    local start
    if k=="control" and self.phase=="place" then start=self:controlHandle(self:targetAngle())
    elseif k=="repair" then start=self.phase=="secure" and self.points[3] or self.points[1]
    elseif k=="control" then start=self.points[2]
    elseif k=="debride" and self.phase=="lift" then start=self.points[3]
    elseif k=="isolate" and self.unit==1 then start=self.cutTip or self.points[1]
    elseif k=="reduce" then start=self.reductionPoint
    else start=self.traceTip or self.points[1] end
    local radius=self.hitRadius
    if k=="isolate" and self.unit==1 then radius=self.lane end
    local hit=distance(self.tip,start)
    if hit>radius then
        if k=="isolate" then self:bad(getText("UI_SM_ColonyContact"),.6) end
        if k=="control" and self.phase=="place" then self:bad(getText("UI_SM_ChallengeAngle"),.25) end
        return
    end
    if k=="control" and self.phase=="place" then
        local error=angleError(self.toolAngle,self:targetAngle())
        if error>.28+self.radius then self:bad(getText("UI_SM_ChallengeAngle"),.25);return end
        self.stageScore=clamp(1-hit/radius*.3-error*.25,.4,1)
        self.phase="ligate";self.feedback=nil;self:resetTrace();return
    end
    if k=="control" or k=="suture" then
        -- Each grab is a new needle pass. Completed vessels and quality faults
        -- live in the work receipt and are not reset here.
        self:resetTrace()
    end
    if k=="repair" then
        self:resetRepairAttempt();self.faultLock=0
        if self.phase=="place" then
            -- Preserve where the user grabbed the tissue; do not jump it to
            -- an off-centre click or ask them to compensate at the drop point.
            self.repairGrabOffset=point(start.x-self.tip.x,start.y-self.tip.y)
            self:positionTip()
        end
    end
    self.held=true;self.last=point(self.tip.x,self.tip.y);self.travel=0
    self.feedback=nil
    self.entryScore=clamp(1-hit/math.max(.001,radius)*.3,.4,1)
    if k=="isolate" and self.unit==1 then
        self.cutAngle=angle(point(0,0),point((self.tip.x-self.work.colonyLayout.center.x)/.037,(self.tip.y-self.work.colonyLayout.center.y)/.066))
    end
    if k=="fracture" and self.unit==4 or k=="dress" and self.unit==5 then
        self.held=false;self.phase="tension";self.tension=.1;self.stable=0
    end
end
function L:move(x,y)
    if self.done or self.blocked then return end
    local previousMouse=self.mouse
    self.mouse=point(clamp(x,0,1),clamp(y,0,1));self:positionTip()
    local k=self.work.kind
    self:pointerOrientation()
    if k=="extract" then
        if self.phase=="align" or self.phase=="rotate" then if self.held then self:extractionRotate() end;return end
        if not self.held then return end
        if not self.extractionTick then
            self.extractionTravel=(self.extractionTravel or 0)+distance(previousMouse,self.mouse)
            local off=self:extractionProjection(self.tip);self.extractionOff=math.max(self.extractionOff or 0,off);return
        end
    elseif k=="clean" then
        return
    end
    if not self.held then return end
    if self.phase=="tension" then return end
    local previous=self.last or self.tip;local delta=distance(previous,self.tip)
    self.last=point(self.tip.x,self.tip.y)
    -- Rendered hand tremor is not deliberate dragging. update() also invokes
    -- move() while the pointer is stationary, so tip travel accumulates forever.
    local travelDelta=k=="repair" and self.phase=="place" and distance(previousMouse,self.mouse) or delta
    self.travel=self.travel+travelDelta
    if delta>.16 then self:challengeFault("UI_SM_248",.7);return end
    if k=="extract" then self:extractionMove();return end
    if k=="isolate" then
        if self.unit==3 then
            for i=0,12 do
                local p=point(previous.x+(self.tip.x-previous.x)*i/12,previous.y+(self.tip.y-previous.y)*i/12)
                local d=distance(p,self.points[2])
                local heading=angle(self.points[2],p)
                if d>.040 and d<.080 and heading and angleError(heading,self:colonyEntryAngle())>.48 then
                    self:challengeFault("UI_SM_ColonyContact",.6);return
                end
            end
        end
        for _,source in ipairs(self.objects) do
            local plug=self.unit>1
            local rx=source.rx*.72+(plug and .037 or 0);local ry=source.ry*.72+(plug and .066 or 0)
            for i=0,12 do
                local t=i/12
                local nx=(previous.x+(self.tip.x-previous.x)*t-source.x)/rx
                local ny=(previous.y+(self.tip.y-previous.y)*t-source.y)/ry
                if nx*nx+ny*ny<1 then self:challengeFault("UI_SM_ColonyContact",1);return end
            end
        end
        if self.unit==1 then
            local nx,ny=(self.tip.x-self.work.colonyLayout.center.x)/.037,(self.tip.y-self.work.colonyLayout.center.y)/.066
            local off=math.abs(math.sqrt(nx*nx+ny*ny)-1)*.037
            if off>self.lane then self:challengeFault("UI_SM_ColonyEdge",.7);return end
            local current=angle(point(0,0),point(nx,ny));local turn=current-self.cutAngle
            if turn>math.pi then turn=turn-math.pi*2 elseif turn< -math.pi then turn=turn+math.pi*2 end
            if math.abs(turn)>.6 then self:challengeFault("UI_SM_ColonyEdge",.7);return end
            if not self.cutDirection and math.abs(turn)>.01 then self.cutDirection=turn>0 and 1 or -1 end
            self.cutSweep=clamp(self.cutSweep+turn*(self.cutDirection or 1),0,math.pi*2);self.cutAngle=current;self.cutTip=point(self.tip.x,self.tip.y)
            self.deviation=math.max(self.deviation,off)
            if self.cutSweep>=math.pi*2-.08 and self:near(P.colonyCut(self.work,0),.013) then
                self.held=false;self:accept(1-.4*clamp(self.deviation/self.lane,0,1))
            end
            return
        end
    end
    if k=="explore" then
        if self.phase=="place" then
            self.opening=clamp((self.points[1].x-self.tip.x)/(self.points[1].x-self.points[2].x),0,1.15)
            self.resistance=clamp(math.max(0,self.opening-.75)*3,0,1)
        end
        return
    end
    if k=="drain" and self.phase=="drain" then return end
    if k=="debride" and self.phase=="lift" then
        if self.cutCompletion<.97 then self:challengeFault("UI_SM_ChallengeAttached",.35);self.phase="place";return end
        local speed=delta/math.max(.016,self.challengeDt or .016)
        self.resistance=clamp((speed-.5)*.5,0,1)
        if self:near(self.points[4],.035) then self.held=false;self:accept(clamp(1-.4*self.deviation/self.lane-.15*self.resistance,.3,1)) end
        return
    end
    if k=="repair" and self.phase~="secure" or k=="fracture" and self.unit<4 or k=="dress" and self.unit==1 then
        return -- alignment and placement are checked on release
    end
    if k=="reduce" then
        local desired=self:targetAngle();local error=angleError(self.toolAngle,desired)
        local speed=delta/math.max(.016,self.challengeDt or .016)
        self.forceLoad=clamp(self.forceLoad+math.max(0,speed-.45)*.02,0,1.5)
        self.challengeContact=math.max(self.challengeContact or 0,error/.30,self.force>.78 and self.force*2 or 0)
        self.resistance=clamp(math.max(self.forceLoad,error/.5),0,1)
        if self.force<.32 or self.force>.78 or error>.30 then return end
    end
    local finished=self:trace(previous,self.tip,self.lane)
    if not self.held then return end
    if k=="reduce" then
        local p=self.traceTip or self.reductionPoint
        self.reductionPoint={x=p.x,y=p.y,angle=self.toolAngle}
        if finished then self.reductionPoint=self.points[4];self.held=false;self:accept(clamp(1-.4*self.deviation/self.lane-.25*self.forceLoad,.3,1)) end
    elseif k=="debride" then
        self.cutCompletion=self.traceProgress
        if finished then self.held=false;self.phase="lift" end
    elseif k=="suture" or k=="control" or k=="repair" then
        if finished then self.needleReady=true end
    elseif k=="dress" then
        self.covered[1]=self.traceProgress>.05;self.covered[2]=self.traceProgress>.5;self.covered[3]=finished
    elseif k=="drain" and finished then
        self.held=false
        if self.unit~=2 then self:accept(clamp(1-.4*self.deviation/self.lane,.3,1))
        else self.phase="drain";self.force=0 end
    elseif k=="isolate" and finished then
        self.held=false;self:accept(clamp(1-.4*self.deviation/self.lane,.3,1))
    end
end
function L:release(x,y)
    if self.done or self.blocked then return end
    self.mouse=point(clamp(x,0,1),clamp(y,0,1));self:positionTip()
    if self.work.kind=="extract" then return self:extractionRelease() end
    if not self.held then return end
    self.held=false;local k=self.work.kind
    if k=="clean" or k=="reduce" then return end
    if self.phase=="tension" then return end
    if k=="suture" or k=="control" and self.phase=="ligate" or k=="repair" and self.phase=="secure" then
        local ready=self.needleReady
        if k=="repair" and self.traceProgress>=.85
            and self.traceTravel>=distance(self:route(0),self:route(1))*.75 then ready=true end
        if not ready or not self:near(self:route(1),self:needleDropRadius()) then
            if k=="control" or k=="suture" then self:resetTrace() end
            if k=="repair" then self:resetRepairAttempt() end
            self:bad(getText(k=="control" and "UI_SM_ControlRetry" or "UI_SM_435"),.4);return
        end
        self:needleFinished();return
    end
    if k=="repair" then
        local span=distance(self.points[1],self.points[2]);local off=distance(self.tip,self.points[2])
        if self.travel<span*.8 or distance(self.tip,self.points[1])<span*.8 or off>self.hitRadius or self.travel>span*2.5 then
            self:resetRepairAttempt();self:bad(getText("UI_SM_ChallengeAlignment"),.5);return
        end
        self.alignScore=clamp(1-off/self.hitRadius*.35-self.challengePenalty,.3,1)
        self.stageScore=self.alignScore;self.phase="secure";self.repairGrabOffset=nil;self:resetTrace();self.needleReady=false;return
    end
    if k=="explore" then
        if self.phase=="place" then
            if self.opening<.50 then self.feedback=getText("UI_SM_ChallengeOpen");return end
            if self.opening>.85 then self:bad(getText("UI_SM_ChallengeStretch"),.4);return end
            self.phase="inspect"
        end
        return
    end
    if k=="debride" and self.phase~="lift" then
        self.cutCompletion=self.traceProgress
        if self.cutCompletion>.15 then self.phase="lift" end
        return
    end
    if k=="fracture" or k=="dress" and self.unit==1 then
        local off=distance(self.tip,self.points[2]);local span=distance(self.points[1],self.points[2])
        local angular=(k=="fracture") and angleError(self.toolAngle,0) or 0
        if self.travel<span*.8 or off>self.hitRadius or angular>.12+self.radius then self:bad(getText("UI_SM_ChallengeAlignment"),.4);return end
        self:accept(clamp(1-off/self.hitRadius*.3-angular*.5,.3,1));return
    end
    if k=="dress" then
        if not self.covered[3] then self:bad(getText("UI_SM_517"),.3);return end
        self:accept(clamp(1-.4*self.deviation/self.lane,.3,1))
    end
end

function L:irrigate(dt)
    dt=clamp(dt,0,.1);if dt<=0 then return end
    local build=1.8-.09*clamp(self.traits.skill,0,10)
    self.cleanPressure=clamp(self.cleanPressure+dt*(self.held and build or -2.1),0,1)
    local pressure=self.cleanPressure
    if not self.held or pressure<.08 then self.feedback=getText("UI_SM_IrrigationHold");return end
    local low,high=self.cleanBand[1],self.cleanBand[2]
    local flow=clamp(pressure/low,0,1)
    local contact=false
    -- Rinse every piece within the spray footprint. The cursor can sweep
    -- freely between pieces; the nozzle and debris consistently flow left.
    for i,p in ipairs(self.points) do
        if self.cleanLoads[i]>0 and self:near(p,self.cleanRadius) then
            contact=true
            local efficiency=pressure>high and .35 or 1
            local travel=dt*flow*efficiency*.1
            p.x=p.x-travel
            self.cleanLoads[i]=P.insideWound(self.work,p) and 1 or 0
            self.covered[i]=self.cleanLoads[i]<=0
            self.feedback=getText("UI_SM_IrrigationFlushing")
        end
    end
    self.cleanRunoff=0
    for _,load in ipairs(self.cleanLoads) do self.cleanRunoff=self.cleanRunoff+load/#self.cleanLoads end
    if contact then
        self.cleanExposure=self.cleanExposure+dt
        if pressure>high then self.cleanPenalty=self.cleanPenalty+dt*(pressure-high)*2;self:bad(getText("UI_SM_IrrigationPressure"),.12) end
    else self.feedback=getText("UI_SM_IrrigationAim") end
    if self.cleanRunoff<=.0001 then self.held=false;self:accept(clamp(1-self.cleanPenalty/math.max(1,self.cleanExposure),.35,1)) end
end
function L:update(dt)
    local limit=P.timingKinds[self.work.kind] and self.phase=="tension" and .25 or .1
    dt=math.max(0,math.min(dt,limit));self.time=self.time+dt
    self.faultLock=math.max(0,self.faultLock-dt);self:positionTip()
    if self.done or self.blocked or dt<=0 then return end
    self:pointerOrientation()
    self.challengeDt=dt;local k=self.work.kind
    if k=="clean" then self:irrigate(dt);return end
    if k=="extract" then
        if self.held and self.phase~="tension" then self.extractionTick=true;self:move(self.mouse.x,self.mouse.y);self.extractionTick=nil end
        return
    end
    if self.phase=="tension" then
        if self.tensionCooldown>0 then self.tensionCooldown=math.max(0,self.tensionCooldown-dt);return end
        local speed=(k=="control" and 1 or 2)*(1.8-.08*clamp(self.traits.skill,0,10))
        -- Bound long frames so the marker cannot skip the whole target range.
        local advance=math.min(dt,1/45)*speed
        self.tensionClock=(self.tensionClock+advance)%2
        self.tension=self.tensionClock<=1 and self.tensionClock or 2-self.tensionClock
        return
    end
    self.force=clamp(self.force+dt*(self.held and .42 or -.65),0,1)
    self.forceLoad=math.max(0,self.forceLoad-dt*.4)
    if self.held then self:move(self.mouse.x,self.mouse.y) end
    if self.done or self.blocked then return end
    local contact=self.challengeContact or 0;self.challengeContact=0
    self.contactLoad=math.max(0,self.contactLoad+dt*(contact>1 and (contact-1)*2 or -.8))
    if self.contactLoad>.6 and self.held then self:challengeFault("UI_SM_ChallengeScrape",.5) end
    if k=="repair" and self.phase~="secure" and self.held then
        local span=distance(self.points[1],self.points[2])
        if self.travel>span*1.5 then self.challengePenalty=math.min(.4,self.challengePenalty+dt*.2);self.resistance=clamp(self.challengePenalty*3,0,1) end
    elseif k=="explore" then
        if self.opening>.85 then self.challengePenalty=math.min(.4,self.challengePenalty+dt*.08) end
        if self.phase=="inspect" and self.exploreTiming then
            local t=self.exploreTiming
            t.cooldown=math.max(0,t.cooldown-dt)
            if self.opening>=.5 and self.opening<=.85 then
                t.clock=(t.clock+math.min(dt,1/45)*(4.8-.18*clamp(self.traits.skill,0,10)))%2
                t.value=t.clock<=1 and t.clock or 2-t.clock
            end
        end
    elseif k=="drain" and self.phase=="drain" then
        self.resistance=clamp(math.max(0,self.force-.66)*3,0,1)
        if self.held and self:near(self.points[2],.03) and self.force>=.30 and self.force<=.70 then
            self.drainProgress=math.min(1,self.drainProgress+dt*.55)
        elseif self.force>.75 then self.challengePenalty=math.min(.4,self.challengePenalty+dt*.08);self:bad(getText("UI_SM_ChallengeStretch"),.15) end
        if self.drainProgress>=1 then self.held=false;self:accept(clamp(1-.4*self.deviation/self.lane-self.challengePenalty,.3,1)) end
    end
end

return M
