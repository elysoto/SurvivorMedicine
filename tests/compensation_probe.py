"""Detached feasibility probe; never loads a save or changes an installed mod.

Uses actual Build 42 BodyPart.DamageUpdate. A fixed snapshot before the native
update predicts wound damage, and a post-update credit is capped by the observed
drop. Cases compare against a counterfactual with no ongoing wound damage.
"""
import json
import os
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent

# Reuse the detached fixture and the same Lua coefficient calculation used in
# the earlier study, stopping before that script's tests or output writes.
setup = (HERE / 'native_damage_fixture.py').read_text(encoding='utf-8')
exec(compile(setup.split('checks = []')[0], str(HERE / 'native_damage_fixture.py'), 'exec'))

def run_case(name, *, health=50, covered=False, bullet=False, deep=True,
             fracture=False, frames=1, assumed_frames=None, after_snapshot=None, after_native=None, hit_event=False, expected=None):
    part = wound(covered=covered, bullet=bullet, deep=deep)
    if fracture:
        part.setFractureTime(40)
    part.SetHealth(health)
    initial = part.getHealth()
    def fingerprint():
        return (part.bandaged(),part.stitched(),part.haveBullet(),part.haveGlass(),
                part.getScratchTime()>0,part.getCutTime()>0,part.getBiteTime()>0,
                part.getDeepWoundTime()>0,part.getBurnTime()>0,
                part.getFractureTime()>0,part.isSplint())
    initial_state=fingerprint()
    dose = probe.continuousPartDose(proxy(part), Time.getMultiplier())
    # The current design explicitly preserves unsplinted native fracture damage.
    if fracture:
        dose -= 3.125 * part.getDamageScaler() * Time.getMultiplier()
    predicted = dose * (frames if assumed_frames is None else assumed_frames)
    if after_snapshot:
        after_snapshot(part)
    for _ in range(frames):
        part.DamageUpdate()
    if after_native:
        after_native(part)
    observed = part.getHealth()
    native_fracture = (3.125 * part.getDamageScaler() * Time.getMultiplier() * frames) if fracture else 0
    tolerance=0.00001*frames
    unexplained = initial-observed > predicted+native_fracture+tolerance
    changed = fingerprint()!=initial_state
    # One-update refund even when more loss occurred, unless a treatment state
    # changed, a hit event was observed, or the part reached zero.
    refund = 0 if changed or hit_event or observed<=0 else min(predicted, max(0.0, initial-observed-native_fracture))
    part.AddHealth(refund)
    final = part.getHealth()
    return {'name':name, 'initial':initial, 'native_after':observed,
            'predicted':predicted, 'refund':refund, 'final':final,
            'state_changed':changed,'unexplained_loss':unexplained,
            'expected':expected, 'error':None if expected is None else final-expected}

cases = [
    run_case('stable deep wound', expected=50),
    run_case('full health', health=100, expected=100),
    run_case('bandaged deep plus bullet', covered=True, bullet=True, expected=50),
    run_case('100 native updates in one sample', frames=100, expected=50),
    run_case('two native updates but one predicted', frames=2, assumed_frames=1, expected=50),
    run_case('30 native updates but one predicted', frames=30, assumed_frames=1, expected=50),
    run_case('new direct hit after wound update', after_native=lambda p:p.AddDamage(10), expected=40),
    run_case('detected hit after wound update', after_native=lambda p:p.AddDamage(10), hit_event=True, expected=40),
    run_case('bandaged after snapshot', after_snapshot=lambda p:p.setBandaged(True,100), expected=50),
    run_case('bandaged and hit after snapshot', after_snapshot=lambda p:p.setBandaged(True,100),
             after_native=lambda p:p.AddDamage(10), expected=40),
    run_case('new unbandaged wound after snapshot with existing wound',
             after_snapshot=lambda p:p.setCutTime(40), expected=50),
    run_case('native fracture and wound share region', fracture=True,
             expected=50 - 3.125 * wound().getDamageScaler() * Time.getMultiplier()),
    run_case('new wound after snapshot', deep=False, after_snapshot=lambda p:p.setDeepWoundTime(50), expected=50),
    run_case('direct fatal hit before refund', health=.01, after_native=lambda p:p.AddDamage(10), expected=0),
    run_case('healing and wound update in same sample', after_native=lambda p:p.AddHealth(.01), expected=50.01),
    run_case('temporary bandage and unreported hit', after_snapshot=lambda p:p.setBandaged(True,100),
             after_native=lambda p:(p.setBandaged(False,0),p.AddDamage(10)), expected=40),
]
normal_multiplier=Time.getMultiplier()
Time.setMultiplier(10)
fast_multiplier=Time.getMultiplier()
cases.append(run_case('10x multiplier stable wound', expected=50))
cases.append(run_case('10x multiplier treatment change and hit',
    after_snapshot=lambda p:p.setBandaged(True,100), after_native=lambda p:p.AddDamage(10), expected=40))
Time.setMultiplier(1)
# Execute the same policy through the game's actual Kahlua bridge. The detached
# fixture cannot run a full world frame; Python only sequences native calls.
compiler=J('se.krka.kahlua.luaj.compiler.LuaCompiler')
args=jpype.JArray(J('java.lang.Object'))
closure=compiler.loadstring((HERE/'compensation_kahlua_probe.lua').read_text(encoding='utf-8'),
                            'detached compensation probe', Manager.env)
result=Manager.thread.pcall(closure,args([]))
if not result[0]: raise RuntimeError(str(list(result)))
snapshot=Manager.env.rawget('SM_CompSnapshot'); finish=Manager.env.rawget('SM_CompFinish')
def call(fn,*values):
    result=Manager.thread.pcall(fn,args(list(values)))
    if not result[0]: raise RuntimeError(str(list(result)))
    return result
def vm_case(name,mutation=None,event=False,updates=1):
    p=wound(covered=False);p.SetHealth(50)
    counts=Manager.env.rawget('SM_ImpactCount')
    events_before=float(counts.rawget(p.getParentChar()) or 0)
    snap=call(snapshot,p,J('java.lang.Double')(Time.getMultiplier()))[1]
    for _ in range(updates): p.DamageUpdate()
    if mutation: mutation(p)
    if event:
        J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',p.getParentChar(),'WEAPONHIT',J('java.lang.Double')(1))
    result=call(finish,p,snap)
    return {'name':name,'health':p.getHealth(),'refund':float(result[1]),
            'state_changed':bool(result[2]),'suspect':bool(result[3]),
            'events_emitted':float(counts.rawget(p.getParentChar()) or 0)-events_before}
vm_cases=[vm_case('real Kahlua stable'),
          vm_case('real Kahlua two wound updates',updates=2),
          vm_case('real Kahlua damage with event',lambda p:p.AddDamage(1),True),
          vm_case('real Kahlua unreported damage',lambda p:p.AddDamage(1)),
          vm_case('real Kahlua dressing changed',lambda p:p.setBandaged(True,100))]
def fracture_vm_case(name, *, active_before, active_after, has_wound=False, supported=False, event=False):
    p=wound(covered=False,deep=has_wound);p.setFractureTime(40)
    if supported: p.setSplint(True,.1)
    p.SetHealth(50)
    snap=call(snapshot,p,J('java.lang.Double')(Time.getMultiplier()),J('java.lang.Boolean').valueOf(active_before))[1]
    p.DamageUpdate()
    if event:
        p.AddDamage(1)
        J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',p.getParentChar(),'WEAPONHIT',J('java.lang.Double')(1))
    result=call(finish,p,snap,J('java.lang.Boolean').valueOf(active_after))
    return {'name':name,'health':p.getHealth(),'refund':float(result[1]),
            'changed':bool(result[2]),'hit_detected':bool(result[3])}
fracture_cases=[
    fracture_vm_case('fracture at rest',active_before=False,active_after=False),
    fracture_vm_case('fracture in use',active_before=True,active_after=True),
    fracture_vm_case('wound plus fracture at rest',active_before=False,active_after=False,has_wound=True),
    fracture_vm_case('wound plus fracture in use',active_before=True,active_after=True,has_wound=True),
    fracture_vm_case('supported fracture in use',active_before=True,active_after=True,supported=True),
    fracture_vm_case('rest changes to use',active_before=False,active_after=True),
    fracture_vm_case('use changes to rest',active_before=True,active_after=False),
    fracture_vm_case('hit at rest',active_before=False,active_after=False,event=True),
]
native=wound(covered=False,deep=False)
native.setScratchTime(20);native.setCutTime(30);native.setFractureTime(40)
native_simultaneous={'scratch':native.getScratchTime(),'laceration':native.getCutTime(),
                     'fracture':native.getFractureTime()}
native.setScratchTime(35)
native_simultaneous['scratch_after_second_set']=native.getScratchTime()
def native_mapping_tests():
    out=[]
    def record(name, passed, **data):
        out.append({'name':name,'passed':bool(passed),**data})
    p=wound(covered=False,deep=False)
    p.setScratched(True,True);p.setCut(True,True);p.setFractureTime(40)
    before={'scratch':p.getScratchTime(),'cut':p.getCutTime(),'fracture':p.getFractureTime(),
            'scratch_visible':bool(p.scratched()),'cut_visible':bool(p.isCut())}
    p.setBandaged(True,100)
    covered={'scratch':p.getScratchTime(),'cut':p.getCutTime(),'fracture':p.getFractureTime(),
             'scratch_visible':bool(p.scratched()),'cut_visible':bool(p.isCut()),'bandaged':bool(p.bandaged())}
    p.setBandaged(False,0)
    removed={'scratch_visible':bool(p.scratched()),'cut_visible':bool(p.isCut())}
    record('different wound types and fracture share one bandage',
           before['scratch']>0 and before['cut']>0 and covered['scratch']==before['scratch']
           and covered['cut']==before['cut'] and covered['fracture']==40 and covered['bandaged']
           and not covered['scratch_visible'] and not covered['cut_visible']
           and removed['scratch_visible'] and removed['cut_visible'],before=before,covered=covered,removed=removed)
    p=wound(covered=False,deep=True); p.setFractureTime(40);p.setHaveBullet(True,0);p.setBleedingTime(0)
    snap=call(snapshot,p,J('java.lang.Double')(Time.getMultiplier()),J('java.lang.Boolean').valueOf(False))[1]
    p.DamageUpdate(); result=call(finish,p,snap,J('java.lang.Boolean').valueOf(False))
    record('deep wound bullet and fracture coexist through compensation',
           p.getDeepWoundTime()>0 and p.haveBullet() and p.getFractureTime()>0
           and abs(p.getHealth()-50)<.0001,health=p.getHealth(),refund=float(result[1]))
    p=wound(covered=False,deep=True);p.setStitchTime(40);p.setStitched(True)
    record('native stitch clears deep wound timer',p.getDeepWoundTime()==0 and p.stitched(),
           deep=p.getDeepWoundTime(),stitched=bool(p.stitched()))
    p=wound(covered=False,deep=False);p.setHaveBullet(True,0);p.setHaveBullet(True,0)
    record('bullet is a boolean retained flag',p.haveBullet(),bullet=bool(p.haveBullet()))
    p=wound(covered=False,deep=False);p.setCutTime(90);p.setCut(True,True)
    record('native repeated laceration replaces rather than necessarily worsens its timer',
           p.getCutTime()<90,before=90,after=p.getCutTime())
    return out
mapping_cases=native_mapping_tests()
first=wound(covered=False);second=wound(covered=False)
first.SetHealth(50);second.SetHealth(50)
snap1=call(snapshot,first,J('java.lang.Double')(Time.getMultiplier()))[1]
snap2=call(snapshot,second,J('java.lang.Double')(Time.getMultiplier()))[1]
first.DamageUpdate();second.DamageUpdate();first.AddDamage(1)
J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',first.getParentChar(),'WEAPONHIT',J('java.lang.Double')(1))
result1=call(finish,first,snap1);result2=call(finish,second,snap2)
multiplayer_isolation={'first_refund':float(result1[1]),'second_refund':float(result2[1]),
    'passed':float(result1[1])==0 and abs(second.getHealth()-50)<.0001}
first=wound(covered=False);second=wound(covered=False)
first.SetHealth(50);second.SetHealth(50)
for frame in range(30):
    snap1=call(snapshot,first,J('java.lang.Double')(Time.getMultiplier()))[1]
    snap2=call(snapshot,second,J('java.lang.Double')(Time.getMultiplier()))[1]
    first.DamageUpdate();second.DamageUpdate()
    if frame==14:
        first.AddDamage(1)
        J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',first.getParentChar(),'WEAPONHIT',J('java.lang.Double')(1))
    call(finish,first,snap1);call(finish,second,snap2)
multiplayer_isolation['per_frame_first_health']=first.getHealth()
multiplayer_isolation['per_frame_second_health']=second.getHealth()
multiplayer_isolation['per_frame_passed']=abs(first.getHealth()-(49-.014285714))<.0001 and abs(second.getHealth()-50)<.0001
def native_player():
    player=character()
    body=unsafe.allocateInstance(J('zombie.characters.BodyDamage.BodyDamage').class_)
    parts=J('java.util.ArrayList')()
    for i in range(17):
        part=Part(PartType.FromIndex(i),player);part.SetHealth(100);parts.add(part)
    field(body,J('zombie.characters.BodyDamage.BodyDamage'),'parentChar',player)
    field(body,J('zombie.characters.BodyDamage.BodyDamage'),'bodyParts',parts)
    field(player,Character,'bodyDamage',body)
    part=parts.get(0);part.setDeepWoundTime(50);part.setAlcoholLevel(100);part.SetHealth(50)
    return player,part
tick=Manager.env.rawget('SM_CompTick');disconnect=Manager.env.rawget('SM_CompDisconnect')
player_a,part_a=native_player();player_b,part_b=native_player()
for frame in range(30):
    call(tick,player_a,J('java.lang.Double')(Time.getMultiplier()))
    call(tick,player_b,J('java.lang.Double')(Time.getMultiplier()))
    part_a.DamageUpdate();part_b.DamageUpdate()
    if frame==14:
        part_a.AddDamage(1)
        J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',player_a,'WEAPONHIT',J('java.lang.Double')(1))
call(tick,player_a,J('java.lang.Double')(Time.getMultiplier()))
call(tick,player_b,J('java.lang.Double')(Time.getMultiplier()))
multiplayer_isolation['boundary_first_health']=part_a.getHealth()
multiplayer_isolation['boundary_second_health']=part_b.getHealth()
multiplayer_isolation['boundary_passed']=abs(part_a.getHealth()-(49-.014285714))<.0001 and abs(part_b.getHealth()-50)<.0001
before=part_b.getHealth();part_b.DamageUpdate();call(disconnect,player_b)
call(tick,player_b,J('java.lang.Double')(Time.getMultiplier()))
multiplayer_isolation['disconnect_discards_snapshot']=part_b.getHealth()<before
server_tick=Manager.env.rawget('SM_CompServerTick')
player_a,part_a=native_player();player_b,part_b=native_player()
online=J('java.util.ArrayList')();online.add(player_a);online.add(player_b)
# Installed IngameState runs world update before OnTick. Prime once, then
# reproduce the world -> tick sequence for both authoritative players.
call(server_tick,online,J('java.lang.Double')(Time.getMultiplier()))
for frame in range(30):
    part_a.DamageUpdate();part_b.DamageUpdate()
    if frame==14:
        part_a.AddDamage(1)
        J('zombie.Lua.LuaEventManager').triggerEvent('OnPlayerGetDamage',player_a,'WEAPONHIT',J('java.lang.Double')(1))
    call(server_tick,online,J('java.lang.Double')(Time.getMultiplier()))
multiplayer_isolation['server_ontick_first_health']=part_a.getHealth()
multiplayer_isolation['server_ontick_second_health']=part_b.getHealth()
multiplayer_isolation['server_ontick_passed']=abs(part_a.getHealth()-(49-.014285714))<.0001 and abs(part_b.getHealth()-50)<.0001
module_source=(ROOT/'mod/42/media/lua/shared/SurvivorMedicine/Compensation.lua').read_text(encoding='utf-8')
call(compiler.loadstring('SurvivorMedicine={Native={read=function(p,n) return p[n](p) end}}', 'comp fixture',Manager.env))
call(compiler.loadstring(module_source.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'), 'comp module',Manager.env))
Manager.env.rawset('SM_C_PART_A',wound(covered=False))
Manager.env.rawset('SM_C_PART_B',wound(covered=False))
Manager.env.rawset('SM_C_TIME',Time)
module_tests=r'''
local C=SurvivorMedicine.Compensation
local function actor(part)
 local p={moving=false,attacking=false,actions=false}
 function p:isPlayerMoving() return self.moving end
 function p:isAttacking() return self.attacking end
 function p:isAiming() return false end
 function p:getCharacterActions() return {isEmpty=function() return not p.actions end} end
 function p:getBodyDamage() return {getBodyParts=function() return {size=function() return 1 end,get=function() return part end} end} end
 return p
end
local a,b=actor(SM_C_PART_A),actor(SM_C_PART_B)
-- The native update uses the multiplier at the previous player callback.
-- A lower multiplier at the next callback must not shrink that refund.
SM_C_PART_A:setDeepWoundTime(0);SM_C_PART_A:setBurnTime(60);SM_C_PART_A:SetHealth(50)
SM_C_TIME:setMultiplier(2);local beforeMultiplier=SM_C_TIME:getMultiplier()
C.tick(a,beforeMultiplier);SM_C_PART_A:DamageUpdate()
SM_C_TIME:setMultiplier(.8);C.tick(a,SM_C_TIME:getMultiplier())
assert(math.abs(SM_C_PART_A:getHealth()-50)<.0001)
C.forget(a);SM_C_PART_A:SetHealth(50)
SM_C_TIME:setMultiplier(2);C.tick(a,SM_C_TIME:getMultiplier());SM_C_PART_A:DamageUpdate()
SM_C_PART_A:AddDamage(1);C.noteDamage(a)
SM_C_TIME:setMultiplier(.8);C.tick(a,SM_C_TIME:getMultiplier())
assert(SM_C_PART_A:getHealth()<49)
C.forget(a);SM_C_PART_A:SetHealth(50)
for i=1,80 do
 SM_C_TIME:setMultiplier(i%2==0 and .7 or 2.2)
 C.tick(a,SM_C_TIME:getMultiplier());SM_C_PART_A:DamageUpdate()
end
SM_C_TIME:setMultiplier(1);C.tick(a,SM_C_TIME:getMultiplier())
assert(math.abs(SM_C_PART_A:getHealth()-50)<.001)
C.forget(a)
SM_C_PART_A:setBurnTime(0);SM_C_PART_A:setDeepWoundTime(50)
SM_C_PART_A:SetHealth(50);SM_C_PART_B:SetHealth(50)
for i=1,30 do
 C.tick(a,.8);C.tick(b,.8)
 SM_C_PART_A:DamageUpdate();SM_C_PART_B:DamageUpdate()
 if i==15 then SM_C_PART_A:AddDamage(1);C.noteDamage(a) end
end
C.tick(a,.8);C.tick(b,.8)
assert(math.abs(SM_C_PART_A:getHealth()-(49-.014285714))<.0001)
assert(math.abs(SM_C_PART_B:getHealth()-50)<.0001)
assert(C.used(0,false,true) and not C.used(0,true,false))
assert(C.used(15,true,false) and not C.used(15,false,true))
assert(not C.used(8,true,false) and C.used(8,false,true))
assert(C.used(6,true,false) and C.used(6,false,true))
C.forget(a);C.forget(b)
-- A hand fracture is compensated at rest, and half is compensated while attacking. The
-- native fracture clock remains active throughout.
SM_C_PART_A:setDeepWoundTime(0);SM_C_PART_A:setFractureTime(40);SM_C_PART_A:SetHealth(50)
a.attacking=false;C.tick(a,.8);SM_C_PART_A:DamageUpdate();C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-50)<.0001 and SM_C_PART_A:getFractureTime()>0)
C.forget(a);a.attacking=true;C.tick(a,.8);SM_C_PART_A:DamageUpdate();C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-(50-.007142857))<.0001)
-- A separately recorded hit during use is never refunded as fracture damage.
C.forget(a);SM_C_PART_A:SetHealth(50);C.tick(a,.8);SM_C_PART_A:DamageUpdate()
SM_C_PART_A:AddDamage(1);C.noteDamage(a);C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-(49-.014285714))<.0001)
-- A transition to activity invalidates the preceding at-rest estimate.
C.forget(a);SM_C_PART_A:SetHealth(50);a.attacking=false
C.tick(a,.8);SM_C_PART_A:DamageUpdate();a.attacking=true;C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-(50-.014285714))<.0001)
C.forget(a)
-- Remote timed actions are client-owned. Verify that fresh reports control
-- compensation and that missing or expired reports never cause false healing.
local previousServer,previousRuntime,previousClock=isServer,SurvivorMedicine.runtimeFor,getTimestampMs
local stamp,remote=10000,{}
isServer=function() return true end;getTimestampMs=function() return stamp end
SurvivorMedicine.runtimeFor=function() return remote end
SM_C_PART_A:setDeepWoundTime(0);SM_C_PART_A:setFractureTime(40);a.attacking=false
local function remoteCase(active,reported,advance,shouldRefund,changedDuringSample)
 C.forget(a);SM_C_PART_A:SetHealth(50);remote.actionActive=active;remote.actionReportedAt=reported
 C.tick(a,.8);SM_C_PART_A:DamageUpdate();stamp=stamp+(advance or 0);C.tick(a,.8)
 local expected=shouldRefund and 50 or (changedDuringSample and 50-.014285714 or 50-.007142857)
 assert(math.abs(SM_C_PART_A:getHealth()-expected)<.0001)
end
remoteCase(false,stamp,0,true)
remoteCase(true,stamp,0,false)
remoteCase(false,nil,0,false)
remoteCase(false,stamp-3000,0,false)
remoteCase(false,stamp,3000,false,true)
isServer,SurvivorMedicine.runtimeFor,getTimestampMs=previousServer,previousRuntime,previousClock
C.forget(a)
-- Custom physiology damage occurs after settlement. A fresh baseline keeps
-- it from being mistaken for vanilla wound damage on the following update.
SM_C_PART_A:setFractureTime(0);SM_C_PART_A:setDeepWoundTime(40);SM_C_PART_A:SetHealth(50)
C.tick(a,.8);SM_C_PART_A:AddDamage(1);C.tick(a,.8,true)
SM_C_PART_A:DamageUpdate();C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-49)<.0001)
C.forget(a)
-- Exercise the actual local scheduler, including damage from our own model.
local M=SurvivorMedicine;local priorUpdate,priorEnabled,priorTime=M.update,M.enabled,getGameTime
M.enabled=true;getGameTime=function() return {getMultiplier=function() return .8 end} end
function a:isDead() return false end
M.update=function() SM_C_PART_A:AddDamage(1) end
SM_C_PART_A:SetHealth(50);C.updateLocal(a);SM_C_PART_A:DamageUpdate();C.updateLocal(a)
assert(math.abs(SM_C_PART_A:getHealth()-48)<.0001)
M.update,M.enabled,getGameTime=priorUpdate,priorEnabled,priorTime
C.forget(a)
-- No native damage is applied while invulnerable, so an unrelated change must
-- not be refunded and a later transition must not reuse an old snapshot.
function a:isInvulnerable() return self.invulnerable==true end
SM_C_PART_A:SetHealth(50);C.tick(a,.8);a.invulnerable=true
SM_C_PART_A:AddDamage(1);C.tick(a,.8);a.invulnerable=false;C.tick(a,.8)
assert(math.abs(SM_C_PART_A:getHealth()-49)<.0001)
C.forget(a)
SM_COMP_MODULE_TEST_PASSED=true
'''
call(compiler.loadstring(module_tests,'comp module tests',Manager.env))
multiplayer_isolation['shipping_module_vm_passed']=bool(Manager.env.rawget('SM_COMP_MODULE_TEST_PASSED'))
native_source=(ROOT/'mod/42/media/lua/shared/SurvivorMedicine/NativeWounds.lua').read_text(encoding='utf-8')
call(compiler.loadstring(native_source.replace('local M=require "SurvivorMedicine/Engine"','local M=SurvivorMedicine'),
                         'native wound writer',Manager.env))
writer_tests=r'''
local W=SurvivorMedicine.NativeWounds;local p=SM_C_PART_A
p:RestoreToFullHealth();p:setFractureTime(40);p:SetHealth(50)
p:SetInfected(true);p:setComfreyFactor(55);p:setGetBandageXp(true)
W.writeTimers(p,{scratch=10,cut=0,bite=0,burn=0,deep=20,stitch=0,bullet=true,glass=false})
assert(p:getScratchTime()==10 and p:getDeepWoundTime()==20 and p:haveBullet())
local native=W.read(p)
assert(native.scratch==10 and native.deep==20 and native.bullet and native.health==50)
assert(p:scratched() and p:deepWounded() and p:IsInfected())
assert(p:getComfreyFactor()==55 and p:isGetBandageXp())
assert(p:getBleedingTime()==0 and p:getFractureTime()==40 and p:getHealth()==50,
 tostring(p:getBleedingTime())..','..tostring(p:getFractureTime())..','..tostring(p:getHealth()))
W.writeTimers(p,{scratch=5,cut=0,bite=0,burn=0,deep=10,stitch=15,bullet=false,glass=true})
assert(p:scratched() and p:deepWounded() and p:stitched() and p:haveGlass())
p:setBandaged(true,30,false,'Base.Bandage')
W.writeTimers(p,{scratch=5,cut=0,bite=0,burn=0,deep=10,stitch=15,bullet=false,glass=true})
assert(p:bandaged() and p:getScratchTime()==5 and p:getDeepWoundTime()==10 and p:getStitchTime()==15)
p:setBandaged(false,0,false,nil)
assert(p:scratched() and p:deepWounded() and p:stitched())
p:setComfreyFactor(55);p:setGetBandageXp(true)
-- Removing a bullet may create native deep/bleeding clocks; the final
-- projected clocks must win and the unrelated fracture must survive.
W.writeTimers(p,{scratch=0,cut=0,bite=0,burn=0,deep=0,stitch=0,bullet=false,glass=false})
assert(not p:haveBullet() and not p:haveGlass() and p:getScratchTime()==0 and p:getDeepWoundTime()==0)
assert(not p:scratched() and not p:deepWounded() and not p:stitched() and p:IsInfected())
assert(p:getComfreyFactor()==55 and p:isGetBandageXp())
assert(p:getBleedingTime()==0 and p:getFractureTime()==40 and p:getHealth()==50,
 tostring(p:getBleedingTime())..','..tostring(p:getFractureTime())..','..tostring(p:getHealth()))
SM_COMP_WRITER_TEST_PASSED=true
'''
call(compiler.loadstring(writer_tests,'native wound writer tests',Manager.env))
multiplayer_isolation['native_writer_vm_passed']=bool(Manager.env.rawget('SM_COMP_WRITER_TEST_PASSED'))
assert all(row['passed'] for row in mapping_cases)
for key in ['passed','per_frame_passed','boundary_passed','disconnect_discards_snapshot',
            'server_ontick_passed','shipping_module_vm_passed','native_writer_vm_passed']:
    assert multiplayer_isolation[key],key
print(json.dumps({'normal_multiplier':normal_multiplier, 'fast_multiplier':fast_multiplier,
                  'cases':cases,'kahlua_cases':vm_cases,'fracture_cases':fracture_cases,
                  'native_simultaneous':native_simultaneous,'mapping_cases':mapping_cases,
                  'multiplayer_isolation':multiplayer_isolation}, indent=2))
jpype.shutdownJVM()
