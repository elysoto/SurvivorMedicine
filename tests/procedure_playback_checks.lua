local P=SurvivorMedicine.P
local expected={suture='tighten',control='tighten',repair='tighten',extract='withdraw',
    clean='irrigate',debride='remove',drain='wick',reduce='seating',fracture='secure',
    isolate='transfer',test='compare'}
for kind,last in pairs(expected) do
    local initial=P.playbackFrame(kind,0,3)
    local final=P.playbackFrame(kind,1,3)
    assert(initial.unit==1 and initial.phaseProgress==0,kind)
    assert(final.unit==3 and final.phase==last and final.phaseProgress==1,kind)
    local halfway=P.playbackFrame(kind,.5,3)
    assert(halfway.unit==2 and halfway.unitProgress==.5,kind)
    assert(P.playbackFrame(kind,-5,3).progress==0 and P.playbackFrame(kind,5,3).progress==1,kind)
end
assert(P.playbackFrame('unknown',.5,1)==nil)
local plan=P.playbackPlan({{kind='control',total=2,completed=1},{kind='repair',total=3,completed=0}})
assert(plan.total==4 and #plan.stages==2)
assert(plan.originalTotal==5 and P.playbackRemaining(plan)==.8)
assert(P.playbackDue(plan,.249)==0 and P.playbackDue(plan,.25)==1 and P.playbackDue(plan,1)==4)
local kind,unit=P.playbackStage(plan,1);assert(kind=='control' and unit==2)
kind,unit=P.playbackStage(plan,2);assert(kind=='repair' and unit==1)
kind,unit=P.playbackStage(plan,4);assert(kind=='repair' and unit==3)
assert(P.playbackStage(plan,5)==nil)
local position=P.playbackPosition(plan,.8,0)
assert(position.kind=='control' and position.unit==2 and position.unitProgress==1)
position=P.playbackPosition(plan,.375,1)
assert(position.kind=='repair' and position.unit==1 and position.unitProgress==.5)
assert(P.playbackPosition(plan,1,4)==nil)
local work={kind='extract',units={}}
local logic={work=work,unit=1,points={{x=.5,y=.2},{x=.5,y=.4}},
    extractionPoint=function(_,_,t) return {x=.5,y=.2+t*.2} end,
    extractionAngle=function() return 1 end,
    commit=function() error('playback must never commit treatment') end}
assert(P.playbackPose(logic,{kind='extract',unit=1,unitProgress=.25}))
assert(logic.phase=='descend' and math.abs(logic.toolTip.y-.3)<.00001 and logic.fragment.y==.4 and #work.units==0)
assert(P.playbackPose(logic,{kind='extract',unit=1,unitProgress=.75}))
assert(logic.phase=='withdraw' and logic.toolTip.y==logic.fragment.y and #work.units==0)
assert(not P.playbackPose(logic,{kind='extract',unit=2,unitProgress=.5}))
local fracture={work={kind='fracture',total=4,units={}},unit=2,points={{x=.3,y=.5},{x=.5,y=.5}}}
assert(P.playbackPose(fracture,{kind='fracture',unit=2,unitProgress=.5}))
assert(math.abs(fracture.fractureAnimation-.375)<.00001)
assert(P.automaticQuality(.5,0)==.44 and P.automaticQuality(.5,1)==.56)
assert(P.automaticQuality(.01,0)==.05 and P.automaticQuality(.98,1)==1)
local kind,count,care=P.kind,P.count,SurvivorMedicine.T
P.kind=function(_,key) return ({repair='repair',clean='clean',debride='debride',ordinary=nil})[key] end
P.count=function(_,k) return k=='control' and 2 or 3 end
SurvivorMedicine.T={required=function(w) return w.bleeding end}
local wound={stages={},bleeding=true,procedures={}}
local planned=P.automaticTreatmentPlan(wound,'repair')
assert(planned.total==5 and #planned.stages==2)
for _ in pairs(wound.procedures) do error('planning mutated saved work') end
wound.procedures.control={total=2,units={{quality=.8}}}
planned=P.automaticTreatmentPlan(wound,'repair')
assert(planned.total==4 and planned.stages[1].completed==1)
wound.stages.control=true
planned=P.automaticTreatmentPlan(wound,'repair')
assert(planned.total==3 and planned.stages[1].kind=='repair')
wound.procedures.repair={total=3,units={},combinedControlTotal=2}
planned=P.automaticTreatmentPlan(wound,'repair')
assert(planned.total==3 and planned.originalTotal==5 and P.playbackRemaining(planned)==.6)
assert(P.automaticTreatmentPlan(wound,'clean').total==1)
assert(P.automaticTreatmentPlan(wound,'debride').total==1)
assert(P.automaticTreatmentPlan(wound,'ordinary')==nil)
P.kind,P.count,SurvivorMedicine.T=kind,count,care
