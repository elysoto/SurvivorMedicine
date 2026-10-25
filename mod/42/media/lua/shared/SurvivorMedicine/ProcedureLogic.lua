local M=require "SurvivorMedicine/Procedures"
local P=M.P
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
local function angleError(a,b) return math.abs((a-b+math.pi)%(math.pi*2)-math.pi) end
local function jitter(seed,n)
    local value=math.sin(seed*12.9898+n*78.233)*43758.5453
    return value-math.floor(value)
end
local function nearestSegment(p,a,b)
    local dx,dy=b.x-a.x,b.y-a.y
    local t=clamp(((p.x-a.x)*dx+(p.y-a.y)*dy)/(dx*dx+dy*dy),0,1)
    return distance(p,point(a.x+dx*t,a.y+dy*t)),t
end

function L.new(work,traits,commit,fault)
    local o={work=work,traits=traits,commit=commit,fault=fault,time=0,mouse=point(.5,.5),
        held=false,phase="place",covered={},travel=0,deviation=0,feedback=getText("UI_SM_334"),faultLock=0}
    setmetatable(o,{__index=L})
    o:reset()
    return o
end
function L:extractionAngle()
    if self.curve then
        -- Align for the upcoming sweep, rather than the old polyline chord.
        return self.segment==1 and angle(self.curve[1],self.curve[2]) or angle(self.curve[2],self.curve[3])
    end
    return angle(self.points[self.segment],self.points[self.segment+1])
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
    local length=.30+.14*jitter(seed,7)
    local direction=(jitter(self.work.seed,6)*math.pi*2+(self.unit-1)*2.1)%(math.pi*2)
    local start=point(.46+.08*jitter(seed,3),.42+.16*jitter(seed,4))
    local function advance(p,d,heading)
        return point(clamp(p.x+d*math.cos(heading),.13,.87),clamp(p.y+d*math.sin(heading),.15,.84))
    end
    self.curve=nil
    if self.work.material=="glass" then
        local bend=advance(start,length*.45,direction)
        local turn=(.55+.4*jitter(seed,8))*(jitter(seed,9)>.5 and 1 or -1)
        local finish=advance(bend,length*.55,direction+turn)
        self.curve={start,bend,finish}
        self.points={start,point((start.x+2*bend.x+finish.x)/4,(start.y+2*bend.y+finish.y)/4),finish}
    else self.points={start,advance(start,length,direction)} end
    self.lane=(self.work.material=="glass" and .035 or .045)+self.radius*.6
    self.segment=1;self.routeProgress=0;self.extractProgress=0;self.resistance=0
    self.fragment=point(start.x,start.y);self.fragmentAngle=self:extractionAngle()
    self.gripAngle=self.fragmentAngle+.65+.6*jitter(seed,10)
    self.angleTolerance=.18+self.radius*2;self.gripQuality=1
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
    end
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
function L:extractionMove()
    local a,b=self.points[self.segment],self.points[self.segment+1]
    -- Score the same sampled curve that is drawn; a decorative curved guide
    -- over straight hit corridors would penalise players following the artwork.
    local off,t=math.huge,0
    for i=1,24 do
        local d,f=nearestSegment(self.tip,self:extractionPoint(self.segment,(i-1)/24),self:extractionPoint(self.segment,i/24))
        if d<off then off,t=d,(i-1+f)/24 end
    end
    local alignment=(1-self.gripQuality)/.15
    self.resistance=clamp(off/self.lane*.75+alignment*.25,0,1)
    if off>self.lane then self:extractionSlip(getText("UI_SM_Extract_slip"),1);return end
    -- Do not mistake normal visible hand wobble for deliberately pushing a
    -- fragment deeper. Judge backtracking in field distance, not a fraction of
    -- a short glass segment, which otherwise makes small oscillations punitive.
    local backwards=(self.routeProgress-t)*distance(a,b)
    if backwards>math.max(.035,self.traits.wobble*2.2) then
        self:extractionSlip(getText("UI_SM_Extract_backwards"),.4);return
    end
    self.deviation=math.max(self.deviation,off)
    self.routeProgress=math.max(self.routeProgress,t)
    self.fragment=point(self.tip.x,self.tip.y)
    local heading=angle(self:extractionPoint(self.segment,math.max(0,t-.01)),self:extractionPoint(self.segment,math.min(1,t+.01)))
    if heading then self.gripAngle=heading;self.fragmentAngle=heading end
    self.extractProgress=(self.segment-1+self.routeProgress)/(#self.points-1)
    if t>=.98 and self:near(b,self.radius) then
        self.fragment=point(b.x,b.y);self.held=false
        if self.segment<#self.points-1 then
            self.segment=self.segment+1;self.routeProgress=0;self.phase="rotate"
            self.feedback=getText("UI_SM_Extract_turnHelp")
        else self:accept(self.gripQuality*(1-.45*clamp(self.deviation/self.lane,0,1))) end
    end
end
function L:reset()
    self.unit=P.next(self.work); self.done=self.unit>self.work.total
    self.held=false; self.phase="place"; self.covered={}; self.travel=0; self.deviation=0
    self.cleanInputTravel=0;self.cleanInputLast=point(self.mouse.x,self.mouse.y)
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
        self.cleanPressure=0;self.cleanSpeed=0;self.cleanMotion=0;self.cleanPenalty=0
        self.cleanExposure=0;self.cleanRunoff=0;self.cleanLoads={}
        self.cleanBand={math.max(.28,.43-self.traits.skill*.009),math.min(.8,.66+self.traits.skill*.009)}
        self.cleanRadius=.023+self.radius*.3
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
function L:press(x,y)
    if self.done or self.blocked then return end
    self.mouse=point(x,y); self:positionTip()
    local k=self.work.kind
    if k=="extract" then return self:extractionPress() end
    if self.phase=="tension" then
        if self:near(point(.18+.64*self.tension,.86),self.radius*1.6) then self.held=true end
        return
    end
    if self.phase=="secure" then
        if self:near(self.points[3],self.radius*1.5) then self:accept(self.alignScore) end
        return
    end
    local start=k=="isolate" and self.unit==1 and (self.cutTip or self.points[1]) or k=="reduce" and self.reductionPoint or (self.phase=="lift" and self.points[3] or (self.phase=="ligate" and self.points[2] or self.points[1]))
    if k=="clean" then
        self.held=true; self.last=self.tip;self.cleanInputLast=point(x,y);self.cleanMotion=0; return
    end
    if k=="explore" and self.phase=="inspect" then
        self.held=true; self.last=self.tip; return
    end
    local hit=distance(self.tip,start)
    if hit>(k=="isolate" and self.unit==1 and self.lane or self.radius*1.7) then
        if k=="isolate" then self:bad(getText("UI_SM_416"),.6)
        elseif k=="control" then self:bad(getText("UI_SM_265"),.5)
        elseif k=="debride" then self:bad(getText("UI_SM_309"),.5) end
        return
    end
    self.held=true; self.last=self.tip; self.travel=0; self.deviation=0
    if k=="isolate" and self.unit==1 then
        self.cutAngle=angle(point(0,0),point((self.tip.x-self.work.colonyLayout.center.x)/.037,(self.tip.y-self.work.colonyLayout.center.y)/.066))
    end
    self.entryScore=clamp(1-hit/(self.radius*2),0,1)
    if k=="control" and self.phase=="place" then
        -- One forceps holds this source only. Passing and tying the thread is
        -- required before releasing that instrument to work on the next source.
        self.held=false;self.phase="ligate"
    elseif k=="test" or (self.tensionBand and (k=="fracture" or k=="dress")) then
        self.held=false; self.phase="tension"; self.tension=.1
    end
end
function L:positionTip()
    -- All wobble is visible and the exact same tip is used for hit testing.
    -- There is no random displacement added secretly at click/release time.
    local amp=self.traits.wobble
    self.tip=point(clamp(self.mouse.x+amp*math.sin(self.time*3.1),0,1),
        clamp(self.mouse.y+amp*.7*math.sin(self.time*4.3+.7),0,1))
end
function L:move(x,y)
    if self.done or self.blocked then return end
    self.mouse=point(clamp(x,0,1),clamp(y,0,1)); self:positionTip()
    if self.work.kind=="extract" and (self.phase=="align" or self.phase=="rotate") then
        if self.held then self:extractionRotate() end
        return
    end
    local k=self.work.kind
    if k=="clean" then
        local input=point(clamp(x,0,1),clamp(y,0,1))
        self.cleanMotion=self.cleanMotion+distance(input,self.cleanInputLast)
        self.cleanInputLast=input
        return
    end
    if not self.held then return end
    if self.phase=="tension" then
        self.tension=clamp((x-.18)/.64,0,1); return
    end
    local previous=self.last or self.tip
    local delta=distance(previous,self.tip)
    self.travel=self.travel+delta
    self.last=self.tip
    if delta>.16 then
        if k=="extract" then self:extractionSlip(getText("UI_SM_248"),.7);return end
        self:bad(getText("UI_SM_248"),.7)
        self.held=false; return
    end
    if k=="isolate" then
        -- Sample the swept tip, so a fast drag cannot jump across contamination.
        -- During transfer, include the carried agar plug rather than just forceps.
        local plug=self.unit>1
        for _,source in ipairs(self.objects) do
            local rx=source.rx*.72+(plug and .018 or 0)
            local ry=source.ry*.72+(plug and .030 or 0)
            for i=0,12 do
                local t=i/12
                local nx=(previous.x+(self.tip.x-previous.x)*t-source.x)/rx
                local ny=(previous.y+(self.tip.y-previous.y)*t-source.y)/ry
                if nx*nx+ny*ny<1 then
                    self:bad(getText("UI_SM_ColonyContact"),1);self.held=false;return
                end
            end
        end
    end
    if k=="isolate" and self.unit==1 then
        local nx,ny=(self.tip.x-self.work.colonyLayout.center.x)/.037,(self.tip.y-self.work.colonyLayout.center.y)/.066
        local off=math.abs(math.sqrt(nx*nx+ny*ny)-1)*.037
        if off>self.lane then self:bad(getText("UI_SM_ColonyEdge"),.7);self.held=false;return end
        local current=angle(point(0,0),point(nx,ny))
        local delta=current-self.cutAngle
        -- Normalize explicitly across the signed-angle seam in the native VM.
        if delta>math.pi then delta=delta-math.pi*2
        elseif delta< -math.pi then delta=delta+math.pi*2 end
        -- A cut must trace the circumference. Shortcuts, jumps and stationary
        -- clicks cannot accumulate a full turn; backward travel unwinds it.
        if math.abs(delta)>.6 then self:bad(getText("UI_SM_ColonyEdge"),.7);self.held=false;return end
        if not self.cutDirection and math.abs(delta)>.01 then self.cutDirection=delta>0 and 1 or -1 end
        self.cutSweep=clamp(self.cutSweep+delta*(self.cutDirection or 1),0,math.pi*2)
        self.cutAngle=current;self.cutTip=point(self.tip.x,self.tip.y)
        if self.cutSweep>=math.pi*2-.08 and distance(self.tip,P.colonyCut(self.work,0))<.013 then
            self.held=false;self:accept(1-.4*clamp(off/self.lane,0,1))
        end
    elseif k=="isolate" or k=="drain" then
        local target=self.points[2]
        local off=nearestSegment(self.tip,self.points[1],target)
        self.deviation=math.max(self.deviation,off)
        if off>self.lane then
            self:bad(getText(k=="isolate" and "UI_SM_416" or "UI_SM_131"),1);self.held=false
        elseif self:near(target,k=="isolate" and self.radius*.65 or self.radius) and self.travel>.1 then
            self.held=false;self:accept(1-.5*self.deviation/self.lane)
        end
    elseif k=="control" and self.phase=="ligate" then
        local off=nearestSegment(self.tip,self.points[2],self.points[3])
        self.deviation=math.max(self.deviation,off)
    elseif k=="suture" then
        local off=nearestSegment(self.tip,self.points[1],self.points[2])
        self.deviation=math.max(self.deviation,off)
    elseif k=="extract" then
        self:extractionMove()
    elseif k=="explore" then
        if self.phase=="place" then
            if self:near(self.points[2]) then self.held=false; self.phase="inspect" end
        else
            for i=3,5 do
                if self:near(self.points[i],self.inspectionRadius) then self.covered[i]=true end
            end
            if self.covered[3] and self.covered[4] and self.covered[5] then
                self.held=false; self:accept(1)
            end
        end
    elseif k=="debride" then
        if self.phase=="lift" then
            if self:near(self.points[4],self.radius*2) then
                self.held=false; self:accept(1-.5*clamp(self.deviation/self.lane,0,1))
            end
        else
                local off=math.huge
                for i=1,24 do
                    off=math.min(off,nearestSegment(self.tip,P.debridementCutPoint(self.unit,(i-1)/24,self.work),P.debridementCutPoint(self.unit,i/24,self.work)))
                end
            self.deviation=math.max(self.deviation,off)
            if off>self.lane then
                self:bad(getText("UI_SM_053"),1)
                self.held=false
            else
                if self:near(self.points[2],self.radius*1.6) then self.covered[2]=true end
                if self.covered[2] and self:near(self.points[3]) then self.held=false; self.phase="lift" end
            end
        end
    elseif k=="reduce" then
        local best,progress=1,0
        for i=1,24 do
            local off,t=nearestSegment(self.tip,P.reductionPoint(self.work,self.unit,(i-1)/24),P.reductionPoint(self.work,self.unit,i/24))
            if off<best then best,progress=off,(i-1+t)/24 end
        end
        self.deviation=math.max(self.deviation,best)
        self.resistance=clamp(best/self.lane,0,1)
        if best>self.lane then
            self:bad(getText("UI_SM_376"),1)
            self.held=false
        else
            -- Releasing or slipping keeps the last valid bone position; it must
            -- never teleport back to the beginning of this motion.
            self.reductionPoint={x=self.tip.x,y=self.tip.y,angle=P.reductionPoint(self.work,self.unit,progress).angle}
            local n=2
            while self.covered[n] do n=n+1 end
            if n<=4 and self:near(self.points[n],self.radius*1.5) and (n<4 or progress>=.97) then self.covered[n]=true end
            if self.covered[4] then
                -- Settle onto the exact joint position once the scored endpoint
                -- is reached; hand tremor must not leave the final head unseated.
                self.reductionPoint=self.points[4]
                self.held=false; self:accept(1-.45*self.deviation/self.lane)
            end
        end
    elseif k=="dress" and self.unit>1 and self.unit<5 then
        for i,p in ipairs(self.points) do
            if self:near(p,self.radius*1.5) then self.covered[i]=true end
        end
    end
end
function L:release(x,y)
    if self.done or self.blocked then return end
    self.mouse=point(clamp(x,0,1),clamp(y,0,1)); self:positionTip()
    if self.work.kind=="extract" then return self:extractionRelease() end
    if not self.held then return end
    self.held=false
    local k=self.work.kind
    if self.phase=="tension" then
        self.tension=clamp((x-.18)/.64,0,1)
        local band=self.tensionBand or {.48,.7}
        local centre=(band[1]+band[2])/2
        local off=math.abs(self.tension-centre)
        local score=clamp(1-off/(k=="test" and .12 or .36),0,1)
        if k=="test" and off>(band[2]-band[1])/2 then self:bad(getText("UI_SM_342"),.5); return end
        if self.tension<.2 then self:bad(getText("UI_SM_473"),.3); return end
        if score<.55 then self:bad(getText("UI_SM_486"),.7) end
        self:accept(score*(self.entryScore or 1))
    elseif k=="control" and self.phase=="ligate" then
        local a,b=self.points[2],self.points[3]
        local dx,dy=b.x-a.x,b.y-a.y;local length=distance(a,b)
        local across=((self.tip.x-a.x)*dx+(self.tip.y-a.y)*dy)/(length*length)
        if self.travel<length*.65 or across<.65 or not self:near(b,self.radius*1.5) then
            self:bad(getText("UI_SM_435"),.8);return
        end
        self.entryScore=(self.entryScore or 1)*clamp(1-self.deviation*.6,.4,1)
        self.phase="tension";self.tension=.1
    elseif k=="suture" then
        local exit=clamp(1-distance(self.tip,self.points[2])/(self.radius*2),0,1)
        local a,b=self.points[1],self.points[2]
        local dx,dy=b.x-a.x,b.y-a.y;local length=distance(a,b)
        local across=((self.tip.x-a.x)*dx+(self.tip.y-a.y)*dy)/(length*length)
        -- Travel scales with the real stitch span. A generous click area must
        -- not let a release on the entry side count as crossing the wound.
        if self.travel<length*.65 or across<.65 or exit==0 then self:bad(getText("UI_SM_435"),.8); return end
        self.entryScore=math.sqrt(self.entryScore*exit)*clamp(1-self.deviation*.6,.4,1)
        self.phase="tension"; self.tension=.1
    elseif k=="repair" then
        local off=distance(self.tip,self.points[2])
        if off>self.radius*2 then self:bad(getText("UI_SM_132"),.7); return end
        self.alignScore=clamp(1-off/(self.radius*3),0,1)
        self.phase="secure"
    elseif k=="fracture" then
        local off=distance(self.tip,self.points[2])
        if off>self.radius*2 then self:bad(getText("UI_SM_442"),.7); return end
        self:accept(clamp(1-off/(self.radius*3),0,1))
    elseif k=="dress" then
        if self.unit==1 then
            local off=distance(self.tip,self.points[2])
            if off<=self.radius*2 then self:accept(clamp(1-off/(self.radius*3),0,1)) end
        elseif self.covered[1] and self.covered[2] and self.covered[3] then self:accept(1)
        else self:bad(getText("UI_SM_517"),.4) end
    end
end
-- Time-based flushing: cursor events never award instantaneous cleaning.
function L:irrigate(dt)
    dt=clamp(dt,0,.1)
    if dt<=0 then return end
    local speed=self.cleanMotion/dt;self.cleanMotion=0
    self.cleanSpeed=self.cleanSpeed+(speed-self.cleanSpeed)*math.min(1,dt*12)
    self.cleanPressure=clamp(self.cleanPressure+dt*(self.held and .48 or -.7),0,1)
    local pressure=self.cleanPressure
    if pressure<.08 then return end
    local low,high=self.cleanBand[1],self.cleanBand[2]
    local flow=clamp(pressure/low,0,1)
    local sweep=clamp(self.cleanSpeed/.045,0,1)*clamp((.48-self.cleanSpeed)/.26,0,1)
    local contact=false
    for i,p in ipairs(self.points) do
        if self.cleanLoads[i]>0 and self:near(p,self.cleanRadius) then
            contact=true
            local efficiency=pressure>high and .35 or 1
            self.cleanLoads[i]=math.max(0,self.cleanLoads[i]-dt*flow*sweep*efficiency/.85)
            self.covered[i]=self.cleanLoads[i]<=0
        end
    end
    self.cleanRunoff=0
    for _,load in ipairs(self.cleanLoads) do self.cleanRunoff=self.cleanRunoff+load/#self.cleanLoads end
    if contact then
        self.cleanExposure=self.cleanExposure+dt
        if pressure>high then
            self.cleanPenalty=self.cleanPenalty+dt*(pressure-high)*2
            self:bad(getText("UI_SM_IrrigationPressure"),.12)
        end
    end
    if self.cleanRunoff<=.0001 then
        self.held=false
        self:accept(clamp(1-self.cleanPenalty/math.max(1,self.cleanExposure),.35,1))
    end
end
function L:update(dt)
    self.time=self.time+dt
    self.faultLock=math.max(0,self.faultLock-dt)
    self:positionTip()
    if self.work.kind=="clean" and not self.done and not self.blocked then self:irrigate(dt);return end
    -- Evaluate a held tool's visible drift even when the physical mouse rests.
    if self.held and self.phase~="tension" then self:move(self.mouse.x,self.mouse.y) end
end
return M
