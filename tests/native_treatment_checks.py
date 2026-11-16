"""Actual vanilla timed actions bridged to detached Survivor Medicine wounds."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path

def verify(J,Manager,run,root,mod):
    players=J('zombie.characters.IsoPlayer').players
    previous=players[0];players[0]=Manager.env.rawget('SM_N_PLAYER')
    game=game_dir()
    # Native compatibility tests loaded the actual classes and consolidated
    # adapter for burn washing. Reuse them without resetting or double wrapping.
    run("""
        SM_NT_XP=addXp;addXp=function() end
        SM_NT_MOVE=ISHealthPanel.DidPatientMove;ISHealthPanel.DidPatientMove=function() return false end
        function SM_NT_fixture()
            SurvivorMedicine.enabled=true;SM_N_BODY:RestoreToFullHealth()
            local list={};local container={}
            function container:getContainingItem() return nil end
            function container:getItems() return {size=function() return #list end,get=function(self,i) return list[i+1] end} end
            function container:contains(item)
                for _,v in ipairs(list) do
                    if v==item or (type(item)=='string' and (v:getFullType()==item or v:getType()==item)) then return true end
                end
                return false
            end
            function container:Remove(item) for i,v in ipairs(list) do if v==item then table.remove(list,i);return end end end
            function container:AddItem(id)
                local item={id=id,data={},uses=0}
                function item:getFullType() return self.id end
                function item:getType() return string.sub(self.id,string.find(self.id,'.',1,true)+1) end
                function item:getModData() return self.data end
                function item:getContainer() if container:contains(self) then return container end end
                function item:UseAndSync() self.uses=self.uses+1;container:Remove(self) end
                function item:hasComponent() return self.fluid~=nil end
                function item:getFluidContainer() return self.fluid end
                function item:IsDrainable() return self.alcoholPower~=nil end
                function item:getAlcoholPower() return self.alcoholPower or 0 end
                function item:getBandagePower() return 4 end
                list[#list+1]=item;return item
            end
            local p={getDescriptor=function() return SM_N_PLAYER:getDescriptor() end,getInventory=function() return container end,getBodyDamage=function() return SM_N_BODY end,
                getModData=function() return SM_N_PLAYER:getModData() end,isLocalPlayer=function() return true end,
                getPerkLevel=function() return 5 end,getCurrentSquare=function() return nil end,
                isSitOnGround=function() return false end,isTimedActionInstant=function() return false end,
                getX=function() return 0 end,getY=function() return 0 end,isEquippedClothing=function() return false end}
            return p,container,list,SurvivorMedicine.state(p)
        end
    """,'native treatment detached actor/inventory fixtures')
    checks=[]
    def check(name,source):
        run(source,name);checks.append({'name':name,'passed':True})
    check('native heat recipe predicate forwards both item and character to the actual Java callback',"""
        assert(SurvivorMedicine.canSterilize(nil,SM_N_PLAYER))
        assert(SurvivorMedicine.canSterilize(SM_NATIVE_REMEDY,SM_N_PLAYER)==RecipeCodeOnTest.hotFluidContainer(SM_NATIVE_REMEDY,SM_N_PLAYER))
    """)
    check('native adhesive bandaging uses the weaker tier without a wound-type restriction',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'gunshot',13,1,0);local patch=c:AddItem('Base.Bandaid')
        local action=ISApplyBandage:new(p,p,patch,SM_N_PART,true)
        assert(action:complete() and w.dressing.kind=='adhesive' and #list==0)
        assert(w.dressing.itemType=='Base.Bandaid')
        w.dressing.security=1;assert(math.abs(M.bleedRate(w,false,s)-.725)<.000001)
    """)
    check('native self-bandaging can walk on upper regions but not lower legs or another patient',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        M.add(s,'cut',0,1,0);M.add(s,'cut',13,1,0)
        local bandage=c:AddItem('Base.Bandage')
        local upper=ISApplyBandage:new(p,p,bandage,SM_N_BODY:getBodyParts():get(0),true)
        local lower=ISApplyBandage:new(p,p,bandage,SM_N_PART,true)
        local other=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_BODY:getBodyParts():get(0),true)
        assert(not upper.stopOnWalk and lower.stopOnWalk and other.stopOnWalk)
    """)
    check('native stitches honor optional First Aid requirements before consuming supplies',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local old=SandboxVars;SandboxVars={SurvivorMedicine={RequireFirstAid=true}}
        p.getPerkLevel=function() return 0 end
        local w=M.add(s,'cut',13,1,0);local needle=c:AddItem('Base.SutureNeedle')
        local a=ISStitch:new(p,p,needle,SM_N_PART,true)
        assert(not a:isValid() and not a:complete() and #list==1 and not w.stages.close)
        SandboxVars=old
    """)
    check('native cooperative bandaging treats a local human patient using the doctors supplies',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        assert(SM_N_PLAYER:isLocalPlayer() and instanceof(SM_N_PLAYER,'IsoPlayer'))
        local w=M.add(s,'gunshot',13,1,0);local bandage=c:AddItem('Base.Bandage')
        local action=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_PART,true)
        assert(action:complete() and w.dressing.kind=='ordinary' and #list==0)
        assert(M.Native.read(SM_N_PART,'getBleedingTime')==0)
    """)
    check('native cooperative stitches and burn cleaning update the local patients tracked wounds',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local cut=M.add(s,'cut',13,1,0);local needle=c:AddItem('Base.SutureNeedle')
        local stitch=ISStitch:new(p,SM_N_PLAYER,needle,SM_N_PART,true)
        assert(stitch:isValid() and stitch:complete() and cut.stages.close and #list==0)
        assert(M.Native.read(SM_N_PART,'getStitchTime')==0)
        SM_N_BODY:RestoreToFullHealth();s=M.state(SM_N_PLAYER)
        local burn=M.add(s,'burn',13,1,0);burn.contamination=.4
        local bandage=c:AddItem('Base.Bandage')
        local clean=ISCleanBurn:new(p,SM_N_PLAYER,bandage,SM_N_PART)
        assert(clean:isValid() and clean:complete() and #list==0 and bandage.uses==1)
        assert(burn.burnWashReference==M.burnSeverity(burn) and not M.burnNeedsWash(burn))
        assert(not burn.sterileUntil and M.Native.read(SM_N_PART,'getBurnTime')==0)
    """)
    check('native bandage completion is idempotent with multiple wounds on the same region',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local a=M.add(s,'gunshot',13,1,0);local b=M.add(s,'cut',13,1,0)
        local bandage=c:AddItem('Base.Bandage')
        local action=ISApplyBandage:new(p,p,bandage,SM_N_PART,true)
        assert(action:complete() and action:complete())
        assert(a.dressing~=b.dressing and a.dressing.kind=='ordinary' and b.dressing.kind=='none' and #list==0)
    """)
    check('native bandage applies to one wound and removal preserves the tourniquet',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local a=M.add(s,'gunshot',13,1,0);local b=M.add(s,'cut',13,1,0)
        local first=c:AddItem('Base.Bandage')
        assert(ISApplyBandage:new(p,p,first,SM_N_PART,true):complete())
        assert(a.dressing~=b.dressing and a.dressing.kind=='ordinary' and b.dressing.kind=='none' and #list==0)
        assert(not SM_N_PART:bandaged())
        M.T.apply(p,s,a,'tourniquet',1,{clean=1})
        local removal=ISApplyBandage:new(p,p,nil,SM_N_PART,false)
        local random=ZombRand;ZombRand=function() return 0 end
        local completed=removal:complete() and removal:complete();ZombRand=random;assert(completed)
        assert(a.dressing.kind=='none' and b.dressing.kind=='none' and not SM_N_PART:bandaged())
        assert(#list==1)
        local types={};for _,item in ipairs(list) do types[item:getFullType()]=(types[item:getFullType()] or 0)+1 end
        assert(types['Base.BandageDirty']==1)
        assert(M.tourniquet(s,a))
    """)
    check('native stitches respect repair prerequisites and consume the selected suture once',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'deep',13,1,0);local needle=c:AddItem('Base.SutureNeedle')
        local blocked=ISStitch:new(p,p,needle,SM_N_PART,true)
        assert(not blocked:isValid() and not blocked:complete() and #list==1 and not w.stages.close)
        w.stages.repair=true
        local action=ISStitch:new(p,p,needle,SM_N_PART,true)
        assert(action:isValid() and action.maxTime==M.T.duration(p,'close',false,w)*48)
        assert(action:complete() and w.stages.close and #list==0)
        assert(action:complete() and #list==0)
        assert(M.Native.read(SM_N_PART,'getStitchTime')==0 and SM_N_PART:stitched())
    """)
    check('native needle-and-thread stitching retains the needle and spends the selected thread',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'deep',13,1,0);w.stages.repair=true
        local needle=c:AddItem('Base.Needle');local thread=c:AddItem('Base.Thread')
        local action=ISStitch:new(p,p,thread,SM_N_PART,true)
        assert(action:complete() and c:contains(needle) and not c:contains(thread) and thread.uses==1)
        assert(not ISStitch:new(p,p,nil,SM_N_PART,false):complete(),'stitch removal needs a cutting tool')
        local cutter=c:AddItem('Base.Scalpel')
        local removal=ISStitch:new(p,p,nil,SM_N_PART,false)
        w.stages.dress=true
        assert(removal:complete() and not w.stages.close and not w.stages.dress and w.reopened)
        assert(not ISStitch:new(p,p,nil,SM_N_PART,false):complete())
    """)
    check('native splint apply/remove returns exact materials once across both treatment paths',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'fracture',13,1,0)
        local wood=c:AddItem('Base.Plank');local rag=c:AddItem('Base.RippedSheets')
        local apply=ISSplint:new(p,p,rag,wood,SM_N_PART,true)
        assert(apply.maxTime==M.T.duration(p,'support',false,w)*48 and apply:complete())
        assert(#list==0 and w.supported and w.supportType=='Base.Plank')
        local remove=ISSplint:new(p,p,nil,nil,SM_N_PART,false)
        assert(remove:complete() and not w.supported and #list==2)
        assert(remove:complete() and #list==2)
        assert(not ISSplint:new(p,p,nil,nil,SM_N_PART,false):complete() and #list==2)
        local splint=c:AddItem('Base.Splint')
        assert(ISSplint:new(p,p,nil,splint,SM_N_PART,true):complete())
        assert(M.T.apply(p,s,w,'unsupport',.7,{clean=1}) and #list==3)
        assert(not w.supported and w.supportReturns==nil and w.supportType==nil)
    """)
    check('native fracture splint records and clears the actual vanilla support item',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        SM_N_PART:setFractureTime(30)
        local w=M.add(s,'fracture',13,1,0);w.nativeFracture=true;w.nativeInitial=30
        local splint=c:AddItem('Base.Splint')
        local apply=ISSplint:new(p,p,nil,splint,SM_N_PART,true)
        assert(apply:complete() and M.Native.read(SM_N_PART,'isSplint'))
        assert(M.Native.read(SM_N_PART,'getSplintItem')=='Base.Splint' and w.nativeSupportItem=='Base.Splint')
        local remove=ISSplint:new(p,p,nil,nil,SM_N_PART,false)
        assert(remove:complete() and not M.Native.read(SM_N_PART,'isSplint'))
        assert(M.Native.read(SM_N_PART,'getSplintItem')==nil and #list==1)
    """)
    check('cast doubles the existing native splint factor independently of the cast applicator',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        SM_N_PART:setFractureTime(30);SM_N_PART:setSplint(true,3.5);SM_N_PART:setSplintItem('Base.Splint')
        local w=M.add(s,'fracture',13,1,0);w.nativeFracture=true;w.nativeInitial=30
        w.supported=true;w.supportType='Base.Splint';w.alignmentQuality=.8;w.nativeSupportFactor=3.5
        p.getPerkLevel=function() return 0 end
        assert(M.T.apply(p,s,w,'cast',.7,{clean=1}))
        assert(w.supportType=='SurvivorMedicine.CastKit' and w.nativeSupportFactor==7)
        assert(M.Native.read(SM_N_PART,'getSplintFactor')==7 and M.Native.read(SM_N_PART,'getFractureTime')==30)
        assert(#list==1 and list[1]:getFullType()=='Base.Splint')
    """)
    check('rigid splint factors are halved at every First Aid level and casting doubles them',"""
        local M=SurvivorMedicine
        for _,level in ipairs({0,5,10}) do
            local p,c,list,s=SM_NT_fixture();p.getPerkLevel=function() return level end
            SM_N_PART:setFractureTime(30)
            local w=M.add(s,'fracture',13,1,0);w.nativeFracture=true;w.nativeInitial=30
            assert(M.T.apply(p,s,w,'support',.8,{clean=1,supportType='Base.Splint'}))
            local expected=.25+level*.25
            assert(math.abs(M.Native.read(SM_N_PART,'getSplintFactor')-expected)<.0001)
            assert(M.T.apply(p,s,w,'cast',.8,{clean=1}))
            assert(math.abs(M.Native.read(SM_N_PART,'getSplintFactor')-expected*2)<.0001)
        end
    """)
    check('healed vanilla splint remains removable and returns its item even beside an unrelated wound',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        SM_N_PART:setFractureTime(30)
        local w=M.add(s,'fracture',13,1,0);w.nativeFracture=true;w.nativeInitial=30
        local splint=c:AddItem('Base.Splint')
        assert(ISSplint:new(p,p,nil,splint,SM_N_PART,true):complete() and #list==0)
        SM_N_PART:setFractureTime(0);M.syncNativeFractures(p,s,M.now())
        assert(not M.find(s,w.id) and SM_N_PART:getSplintItem()=='Base.Splint')
        M.add(s,'scratch',13,1,M.now())
        local remove=ISSplint:new(p,p,nil,nil,SM_N_PART,false)
        assert(remove:complete() and #list==1 and list[1]:getFullType()=='Base.Splint')
        assert(not M.Native.read(SM_N_PART,'isSplint'))
    """)
    check('healed itemless stabilization removes without manufacturing a splint item',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        SM_N_PART:setFractureTime(30);SM_N_PART:setSplintItem(nil)
        local w=M.add(s,'fracture',13,1,0);w.nativeFracture=true;w.nativeInitial=30
        assert(M.T.apply(p,s,w,'stabilize',.7,{clean=1,dressingType='Base.RippedSheets'}))
        assert(M.Native.read(SM_N_PART,'isSplint') and M.Native.read(SM_N_PART,'getSplintItem')==nil)
        SM_N_PART:setFractureTime(0);M.syncNativeFractures(p,s,M.now())
        assert(ISSplint:new(p,p,nil,nil,SM_N_PART,false):complete())
        assert(not M.Native.read(SM_N_PART,'isSplint') and #list==0)
        SM_N_PART:setSplint(true,.1);SM_N_PART:setSplintItem('')
        assert(SM_N_PART:getSplintItem()==nil)
        assert(ISSplint:new(p,p,nil,nil,SM_N_PART,false):complete())
        assert(not M.Native.read(SM_N_PART,'isSplint') and #list==0)
    """)
    check('native extraction rechecks coverings before payment and works after explicit bandage removal',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'gunshot',13,1,0,{retained=true})
        c:AddItem('Base.Tweezers');c:AddItem('Base.Bandage')
        local started=ISRemoveBullet:new(p,p,SM_N_PART)
        w.dressing.kind='pressure'
        assert(not started:complete() and w.retained and #list==2)
        assert(ISApplyBandage:new(p,p,nil,SM_N_PART,false):complete())
        assert(w.dressing.kind=='none' and #list==2)
        assert(ISRemoveBullet:new(p,p,SM_N_PART):complete() and not w.retained and #list==1)
        w.retained=true;c:AddItem('Base.Bandage')
        local cast=M.add(s,'fracture',13,1,0);cast.supported=true;cast.supportType='SurvivorMedicine.CastKit'
        assert(not ISRemoveBullet:new(p,p,SM_N_PART):complete() and w.retained and #list==2)
    """)
    check('native bullet and glass actions select the correct retained object without generating wounds',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local bullet=M.add(s,'gunshot',13,1,0,{retained=true})
        local glass=M.add(s,'deep',13,1,0,{retained=true,debris=true})
        local tweezers=c:AddItem('Base.Tweezers');c:AddItem('Base.Bandage');c:AddItem('Base.Bandage')
        local removeGlass=ISRemoveGlass:new(p,p,SM_N_PART,false)
        assert(removeGlass:complete() and not glass.retained and bullet.retained)
        assert(ISRemoveBullet:new(p,p,SM_N_PART):complete() and not bullet.retained)
        assert(#s.injuries==2 and c:contains(tweezers) and #list==1)
        assert(not ISRemoveBullet:new(p,p,SM_N_PART):complete())
        M.importPart(p,s,13,M.now());assert(#s.injuries==2)
        assert(M.Native.read(SM_N_PART,'getDeepWoundTime')>0 and M.Native.read(SM_N_PART,'getBleedingTime')==0)
    """)
    check('native extraction rejects missing instruments, missing selected items and vanished targets',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'gunshot',13,1,0,{retained=true})
        c:AddItem('Base.Bandage')
        assert(not ISRemoveBullet:new(p,p,SM_N_PART):complete() and w.retained and #list==1)
        c:AddItem('Base.Tweezers')
        local a=ISRemoveBullet:new(p,p,SM_N_PART)
        s.injuries={}
        assert(not a:isValid() and not a:complete() and #list==2)
        local burn=M.add(s,'burn',13,1,0);local herb=c:AddItem('Base.PlantainCataplasm')
        local apply=ISPlantainCataplasm:new(p,p,herb,SM_N_PART)
        c:Remove(herb);c:AddItem('Base.PlantainCataplasm')
        assert(not apply:complete() and burn.topicals==nil)
    """)
    check('native disinfection respects fluid quantity/concentration and never performs irrigation or source control',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'deep',13,1,0);w.contamination=.8;w.infection=.7;w.abscess=.5;w.cavityOpen=true
        local alcohol=c:AddItem('Base.Disinfectant')
        local f={amount=.3,concentration=.5,getAmount=function(self) return self.amount end,
            getProperties=function(self) return {getAlcohol=function() return self.amount*self.concentration end} end,
            adjustAmount=function(self,n) self.amount=n end};alcohol.fluid=f
        local a=ISDisinfect:new(p,p,alcohol,SM_N_PART)
        assert(a:complete() and math.abs(f.amount-.15)<.00001)
        local contamination=w.contamination
        assert(contamination<.8 and w.infection==.7 and w.abscess==.5 and not w.cavityClean)
        assert(w.sterileUntil>M.now() and a:complete() and w.contamination==contamination and math.abs(f.amount-.15)<.00001)
        local weak=c:AddItem('Base.Disinfectant');weak.fluid={getAmount=function() return .3 end,
            getProperties=function() return {getAlcohol=function() return .03 end} end}
        assert(not ISDisinfect:new(p,p,weak,SM_N_PART):complete())
        -- Test a fresh application: the preceding successful disinfectant
        -- intentionally leaves protection active and blocks repeat treatment.
        w.sterileUntil=0
        local wipes=c:AddItem('Base.AlcoholWipes');wipes.alcoholPower=4
        assert(ISDisinfect:new(p,p,wipes,SM_N_PART):complete() and wipes.uses==1)
    """)
    check('all three native poultices project finite local effects without stacking or systemic antibiotic coverage',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local wound=M.add(s,'cut',13,1,0);local fracture=M.add(s,'fracture',13,1,0)
        local plantain=c:AddItem('Base.PlantainCataplasm')
        assert(ISPlantainCataplasm:new(p,p,plantain,SM_N_PART):complete())
        local garlic=c:AddItem('Base.WildGarlicCataplasm')
        assert(ISGarlicCataplasm:new(p,p,garlic,SM_N_PART):complete())
        local comfrey=c:AddItem('Base.ComfreyCataplasm')
        assert(ISComfreyCataplasm:new(p,p,comfrey,SM_N_PART):complete() and #list==0)
        local power=wound.topicals.plantain.strength
        local another=c:AddItem('Base.PlantainCataplasm')
        assert(ISPlantainCataplasm:new(p,p,another,SM_N_PART):complete() and wound.topicals.plantain.strength==power)
        assert(SM_N_PART:getPlantainFactor()>0 and SM_N_PART:getGarlicFactor()>0 and SM_N_PART:getComfreyFactor()>0)
        assert(M.topicalStrength(wound,'plantain',M.now()+721)==0)
        assert(M.antibioticStrength(s,M.now())==0 and not fracture.supported)
        assert(M.Native.read(SM_N_PART,'getPlantainFactor')==0)
    """)
    check('poultice benefits alter recovery/local infection only and expire',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture();local now=M.now()
        local a=M.add(s,'cut',11,1,0);local b=M.add(s,'cut',12,1,0)
        b.topicals={plantain={strength=.25,expires=now+720}}
        M.step(s,1,{now=now+1,strain=false,cold=false,random=function() return .999 end})
        assert(math.abs(b.progress/a.progress-1.25)<.001)
        a.infection=.5;b.infection=.5;a.contamination=.5;b.contamination=.5
        b.topicals.garlic={strength=.25,expires=now+720}
        M.infectionStep(a,1,0,now+1,1);M.infectionStep(b,1,0,now+1,1)
        assert(b.infection<a.infection)
        a.abscess=.5;b.abscess=.5;a.infection=.7;b.infection=.7
        M.infectionStep(a,1,0,now+1,1);M.infectionStep(b,1,0,now+1,1)
        assert(math.abs(a.infection-b.infection)<.000001)
    """)
    check('native Quick closure and splinting reuse paid Careful checkpoints',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local w=M.add(s,'deep',13,1,0);w.stages.repair=true
        local used=c:AddItem('Base.SutureNeedle');c:Remove(used)
        local work=M.P.work(w,'close');work.sutureMethod='suture';work.paid.suture=1
        work.units[1]={quality=.8,mode='careful'}
        local action=ISStitch:new(p,p,used,SM_N_PART,true)
        assert(action:isValid() and action:complete() and #list==0 and w.stages.close)
        assert(#work.units==work.total)
        local f=M.add(s,'fracture',13,1,0)
        local splint=c:AddItem('Base.Splint');c:Remove(splint)
        local alignment=M.P.work(f,'support');alignment.supportType='Base.Splint'
        alignment.paid.support=1;alignment.paid.dressing=2
        alignment.units[1]={quality=.8,mode='careful'}
        local support=ISSplint:new(p,p,nil,splint,SM_N_PART,true)
        assert(support:complete() and f.supported and f.supportType=='Base.Splint' and #list==0)
        assert(#alignment.units==alignment.total)
        assert(ISSplint:new(p,p,nil,nil,SM_N_PART,false):complete() and #list==1)
    """)
    check('native dry burn cleaning stays distinct from Careful irrigation when minigames are forced',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local previous=SandboxVars;SandboxVars={SurvivorMedicine={RequireMinigames=true}}
        local burn=M.add(s,'burn',13,1,0);burn.contamination=.5
        local bandage=c:AddItem('Base.Bandage')
        local ok,err=pcall(function()
            local action=ISCleanBurn:new(p,p,bandage,SM_N_PART)
            assert(action:isValid() and action:complete() and bandage.uses==1)
            assert(not burn.sterileUntil and not burn.procedures and burn.burnWashReference==40)
            local cut=M.add(s,'cut',13,1,0);local suture=c:AddItem('Base.SutureNeedle')
            local stitch=ISStitch:new(p,p,suture,SM_N_PART,true)
            assert(not stitch:isValid() and not stitch:complete() and not cut.stages.close and #list==1)
        end)
        SandboxVars=previous;assert(ok,err)
    """)
    check('native mechanical burn cleaning neither discounts nor completes paid partial irrigation',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local burn=M.add(s,'burn',13,1,0);burn.contamination=.5
        local work=M.P.work(burn,'clean');work.units[1]={quality=.8};work.paid.fluid=1;work.paid.dressing=1
        local bandage=c:AddItem('Base.Bandage')
        local action=ISCleanBurn:new(p,p,bandage,SM_N_PART)
        assert(action:getDuration()==M.T.duration(p,'clean',false,nil,{{item=bandage,consume=true,group='dressing'}})*48)
        assert(action:complete() and bandage.uses==1 and #list==0 and not burn.sterileUntil)
        assert(burn.procedures.clean==work and #work.units==1 and work.paid.fluid==1 and work.paid.dressing==1)
    """)
    check('native duration previews use confirmed client mirrors and never take ownership of NPCs',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local wound=M.add(s,'gunshot',13,1,0);local bandage=c:AddItem('Base.Bandage')
        local client,server,net=isClient,isServer,M.Net
        M.Net={hasState=function(patient) return patient==SM_N_PLAYER end}
        isClient=function() return true end;isServer=function() return false end
        local ok,err=pcall(function()
            local action=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_PART,true)
            assert(action.smTreatmentId==wound.id and action:getDuration()==M.T.duration(p,'ordinary',false,wound)*48)
        end)
        isClient=client;isServer=server;M.Net=net;assert(ok,err)
        local npc={getX=function() return 0 end,getY=function() return 0 end,
            getModData=function() error('NPC medical state must stay native') end}
        local suture=c:AddItem('Base.SutureNeedle')
        local native=ISStitch:new(p,npc,suture,SM_N_PART,true)
        assert(not native.smTreatmentOwned and native:getDuration()==130)
    """)
    check('multiplayer self-bandaging uses the confirmed mirror to allow walking only on eligible regions',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        M.add(s,'cut',11,1,0);M.add(s,'cut',13,1,0)
        local bandage=c:AddItem('Base.Bandage')
        local client,server,net=isClient,isServer,M.Net
        M.Net={hasState=function(patient) return patient==p end}
        isClient=function() return true end;isServer=function() return false end
        local ok,err=pcall(function()
            local upper=ISApplyBandage:new(p,p,bandage,SM_N_BODY:getBodyParts():get(11),true)
            local lower=ISApplyBandage:new(p,p,bandage,SM_N_PART,true)
            assert(not upper.stopOnWalk and lower.stopOnWalk and upper.stopOnRun and upper.stopOnAim)
            M.Net.hasState=function() return false end
            local unconfirmed=ISApplyBandage:new(p,p,bandage,SM_N_BODY:getBodyParts():get(11),true)
            assert(unconfirmed.stopOnWalk)
        end)
        isClient=client;isServer=server;M.Net=net;assert(ok,err)
    """)
    check('server native completion respects other-doctor locks, releases its own failed lock and commits once',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        local wound=M.add(s,'gunshot',13,1,0);local bandage=c:AddItem('Base.Bandage')
        local client,server,net,remove=isClient,isServer,M.Net,sendRemoveItemFromContainer
        p.getOnlineID=function() return 501 end;p.getUsername=function() return 'NativeDoctor' end
        p.isLocalPlayer=function() return false end
        local allowed=false;local removed=0
        M.Net={connections={[SM_N_PLAYER:getOnlineID()]={player=SM_N_PLAYER}},canNativeTreat=function() return allowed end}
        isClient=function() return false end;isServer=function() return true end
        sendRemoveItemFromContainer=function(container,item) assert(container==c and item==bandage);removed=removed+1 end
        local ok,err=pcall(function()
            SM_N_PART:setManipulatingUsername('OtherDoctor')
            local blocked=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_PART,true)
            assert(not blocked:complete() and SM_N_PART:manipulatingUsername()=='OtherDoctor' and #list==1)
            SM_N_PART:setManipulatingUsername('NativeDoctor')
            local failed=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_PART,true)
            assert(not failed:complete() and not SM_N_PART:manipulatingUsername() and #list==1)
            allowed=true;SM_N_PART:setManipulatingUsername('NativeDoctor')
            local action=ISApplyBandage:new(p,SM_N_PLAYER,bandage,SM_N_PART,true)
            assert(action:getDuration()==M.T.duration(p,'ordinary',false,wound)*48)
            assert(action:complete() and action:complete() and removed==1 and #list==0 and wound.dressing.kind=='ordinary')
        end)
        SM_N_PART:setManipulatingUsername(nil)
        isClient=client;isServer=server;M.Net=net;sendRemoveItemFromContainer=remove
        assert(ok,err)
    """)
    check('disabled simulation retains native action duration',"""
        local M=SurvivorMedicine;local p,c,list,s=SM_NT_fixture()
        M.enabled=false
        local a=ISRemoveBullet:new(p,p,SM_N_PART)
        assert(a:getDuration()==220)
        M.enabled=true
        addXp=SM_NT_XP;ISHealthPanel.DidPatientMove=SM_NT_MOVE
        SM_N_BODY:RestoreToFullHealth()
    """)
    players[0]=previous
    return checks
