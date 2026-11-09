"""Detached native-wound bridge checks against the installed Java and Lua VM."""
from pathlib import Path
import re

root=Path(__file__).resolve().parent.parent
validator=(root/'tests/validate_mod.py').resolve()
source=validator.read_text(encoding='utf-8')
env={'__file__':str(validator),'__name__':'__main__'}
exec(compile(source.split("tests=r'''")[0],str(validator),'exec'),env)
J,Manager,run=env['J'],env['Manager'],env['run']
# The periodic native packet must not bypass the guarded fracture handoff.
# Compare to the installed game's flag constants, not copied bit positions.
packet=J('zombie.network.packets.BodyPartSyncPacket')
authority=(root/'mod/42/media/lua/server/SurvivorMedicine/NetworkAuthority.lua').read_text(encoding='utf-8')
match=re.search(r'if N\.nativeBridge then mask=index==0 and (0x[0-9a-f]+) or (0x[0-9a-f]+)',authority)
assert match, 'native body sync masks not found'
for mask in (int(match.group(1),16),int(match.group(2),16)):
    for name in ('BD_fractureTime','BD_splint','BD_splintFactor','BD_splintItem'):
        assert not mask & int(getattr(packet,name)), (name,hex(mask))
    for name in ('BD_Health','BD_scratchTime','BD_cutTime','BD_deepWoundTime','BD_burnTime'):
        assert mask & int(getattr(packet,name)), (name,hex(mask))
mod=root/'mod'
native=(mod/'42/media/lua/shared/SurvivorMedicine/NativeCompatibility.lua').read_text(encoding='utf-8')
engine=(mod/'42/media/lua/shared/SurvivorMedicine/Engine.lua').read_text(encoding='utf-8')
run(native.replace('local M=require "SurvivorMedicine/Simulation"','local M=SurvivorMedicine'),'native compatibility')
run(engine.replace('local M=require "SurvivorMedicine/NativeCompatibility"','local M=SurvivorMedicine')
    .replace('require "SurvivorMedicine/ColdCare"',''),'engine')
u=J('sun.misc.Unsafe').class_.getDeclaredField('theUnsafe');u.setAccessible(True);unsafe=u.get(None)
character=J('zombie.characters.IsoGameCharacter')
def put(obj,owner,name,value):
    f=owner.class_.getDeclaredField(name);f.setAccessible(True);f.set(obj,value)
player=unsafe.allocateInstance(J('zombie.characters.IsoPlayer').class_)
put(player,character,'cheats',J('zombie.characters.PlayerCheats')())
put(player,character,'characterTraits',J('zombie.characters.traits.CharacterTraits')())
put(player,character,'wornItems',J('zombie.characters.WornItems.WornItems')(
    J('zombie.characters.WornItems.BodyLocations').getGroup('Human')))
put(player,character,'descriptor',J('zombie.characters.SurvivorDesc')())
player.setHealth(1.)
J('zombie.characters.IsoPlayer').players[0]=player
body=unsafe.allocateInstance(J('zombie.characters.BodyDamage.BodyDamage').class_)
parts=J('java.util.ArrayList')();part=J('zombie.characters.BodyDamage.BodyPart');types=J('zombie.characters.BodyDamage.BodyPartType')
for i in range(17): parts.add(part(types.FromIndex(i),player))
put(body,J('zombie.characters.BodyDamage.BodyDamage'),'parentChar',player)
put(body,J('zombie.characters.BodyDamage.BodyDamage'),'bodyParts',parts)
put(player,character,'bodyDamage',body)
put(player,J('zombie.characters.IsoPlayer'),'fitness',J('zombie.characters.BodyDamage.Fitness')(player))
Manager.env.rawset('SM_BRIDGE_PLAYER',player);Manager.env.rawset('SM_BRIDGE_PART',parts.get(0))
run((root/'tests/native_bridge_tests.lua').read_text(encoding='utf-8'),'native wound bridge')
run('''
local M=SurvivorMedicine;local p=SM_BRIDGE_PLAYER;local part=SM_BRIDGE_PART
local oldClient,oldNet,oldInfo=isClient,M.Net,getPlayerInfoPanel
local rec={fractureGuards={[0]={timer=40},[1]={timer=20}}}
local captures,reports=0,0
isClient=function() return true end;M.Net={clients={[p:getPlayerNum()]=rec},
 captureLocalReset=function(who,index) assert(who==p);captures=captures+1;return {part=index} end,
 reportLocalReset=function(who,capture) assert(who==p and capture);reports=reports+1 end}
getPlayerInfoPanel=function() return nil end
local ok,err=pcall(function()
 part:RestoreToFullHealth()
 assert(rec.fractureGuards[0]==nil and rec.fractureGuards[1]~=nil)
 p:getBodyDamage():RestoreToFullHealth()
 assert(rec.fractureGuards[1]==nil and captures==0 and reports==0)
end)
isClient,M.Net,getPlayerInfoPanel=oldClient,oldNet,oldInfo
assert(ok,tostring(err))
''','local full heal invalidates fracture confirmations')
run('''
local p=SM_BRIDGE_PART;local N=SurvivorMedicine.Native
p:setFractureTime(0)
local before=N.fractureWrites[p] or 0
p:generateFractureNew(30)
assert(N.fractureWrites[p]==before+1)
''','direct generated fracture tracking')
J('zombie.characters.IsoPlayer').players[0]=None
run('''
local M=SurvivorMedicine;local p=SM_BRIDGE_PLAYER;local part=SM_BRIDGE_PART
local oldClient,oldNet=isClient,M.Net
isClient=function() return true end;M.Net={hasState=function(who) return who==p end}
local s=M.state(p);local w=M.add(s,'fracture',0,1,0)
w.nativeFracture=true;w.nativeInitial=40;w.progress=.25;w.supported=true
w.nativeSupportFactor=.1;w.nativeSupportItem='Base.RippedSheets'
part:setFractureTime(0)
local ok,err=pcall(function()
 assert(not p:isLocalPlayer())
 assert(M.Native.read(part,'getFractureTime')==0 and part:getFractureTime()==30)
 assert(part:isSplint() and math.abs(part:getSplintFactor()-.1)<.001)
 assert(part:getSplintItem()=='Base.RippedSheets')
 part:setFractureTime(35);assert(part:getFractureTime()==30)
 for i=#s.injuries,1,-1 do if s.injuries[i]==w then M.removeInjury(s,i) end end
 assert(M.Native.read(part,'getFractureTime')==35 and part:getFractureTime()==0)
 part:setSplint(true,1);part:setSplintItem('Base.RippedSheets')
 assert(M.Native.read(part,'isSplint') and not part:isSplint())
 assert(part:getSplintFactor()==0 and part:getSplintItem()==nil)
end)
isClient,M.Net=oldClient,oldNet;assert(ok,tostring(err))
''','remote native fracture getter hooks')
network=(mod/'42/media/lua/shared/SurvivorMedicine/Network.lua').read_text(encoding='utf-8')
run(network.replace('local M=require "SurvivorMedicine/ClinicCore"','local M=SurvivorMedicine'),'reset witness validation')
run('''
local M=SurvivorMedicine;local N=M.Net;local p=SM_BRIDGE_PART
local w=M.NativeWounds.read(p);w.nativeFracture=M.Native.read(p,'getFractureTime');w.generation=0;w.serverFractureWrites=0
local s={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
 bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
 resetWitness=w,resetRevision=0,resetImpactSerial=0}
assert(not N.snapshotValid(s))
s.resetWitness=nil;s.resetRevision=nil;s.resetImpactSerial=nil
assert(N.snapshotValid(s))
''','reset witness matches real Java body part')
run("""
local M=SurvivorMedicine;local p=SM_BRIDGE_PLAYER
local s=M.state(p);s.blood=30;s.cells=40;s.sepsis=.8;s.doses={{strength=1}}
M.Native.resetSystemic(p)
assert(s.blood==100 and s.cells==100 and s.sepsis==0 and #s.doses==0)
""",'systemic admin reset')
run("""
SM_ADMIN_OLD={Events=Events,checkPermissions=checkPermissions,Capability=Capability,isServer=isServer,
 getPlayerByOnlineID=getPlayerByOnlineID,getTimestampMs=getTimestampMs,reset=SurvivorMedicine.Native.resetSystemic}
SM_ADMIN_HANDLERS={};Events={OnClientCommand={Add=function(fn) SM_ADMIN_HANDLERS[#SM_ADMIN_HANDLERS+1]=fn end}}
Capability={UseHealthCheat='heal'};SM_ADMIN_TIME=1000;getTimestampMs=function() return SM_ADMIN_TIME end
SM_ADMIN_PLAYERS={};getPlayerByOnlineID=function(id) return SM_ADMIN_PLAYERS[id] end
checkPermissions=function(p,c) return p.allowed==true and c=='heal' end
SM_ADMIN_CALLS={};SurvivorMedicine.Native.resetSystemic=function(p) SM_ADMIN_CALLS[#SM_ADMIN_CALLS+1]=p end
""",'admin test setup')
admin=(mod/'42/media/lua/server/SurvivorMedicine/AdminHeal.lua').read_text(encoding='utf-8')
run('isServer=function() return false end','single-player admin observer context')
run(admin.replace('local M=require "SurvivorMedicine/NetworkAuthority"',
                  'error("single-player must not load server authority")'),'single-player admin observer')
run('assert(#SM_ADMIN_HANDLERS==0); isServer=function() return true end',
    'single-player does not register the server observer')
run(admin.replace('local M=require "SurvivorMedicine/NetworkAuthority"','local M=SurvivorMedicine'),'admin heal observer')
run("""
local h=SM_ADMIN_HANDLERS[1];local args={action='healthFullBody',id=2,bodyPartIndex=0}
local admin={allowed=true,getOnlineID=function() return 1 end}
local patient={allowed=false,getOnlineID=function() return 2 end}
SM_ADMIN_PLAYERS[1]=admin;SM_ADMIN_PLAYERS[2]=patient
local function send(cmd,p,a) h('player',cmd,p,a or args) end
send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==0)
send('onHealthCheatCurrentPlayer',admin);assert(#SM_ADMIN_CALLS==0) -- cannot target someone else directly
send('onHealthCheat',patient);send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==0)
send('onHealthCheat',admin);send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==1 and SM_ADMIN_CALLS[1]==patient)
send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==1)
send('onHealthCheat',admin);admin.allowed=false;send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==1)
admin.allowed=true;send('onHealthCheat',admin);SM_ADMIN_TIME=SM_ADMIN_TIME+30001
send('onHealthCheatCurrentPlayer',patient);assert(#SM_ADMIN_CALLS==1)
local own={action='healthFullBody',id=1,bodyPartIndex=0}
send('onHealthCheatCurrentPlayer',admin,own);assert(#SM_ADMIN_CALLS==2 and SM_ADMIN_CALLS[2]==admin)
Events=SM_ADMIN_OLD.Events;checkPermissions=SM_ADMIN_OLD.checkPermissions;Capability=SM_ADMIN_OLD.Capability
isServer=SM_ADMIN_OLD.isServer
getPlayerByOnlineID=SM_ADMIN_OLD.getPlayerByOnlineID;getTimestampMs=SM_ADMIN_OLD.getTimestampMs
SurvivorMedicine.Native.resetSystemic=SM_ADMIN_OLD.reset
""",'authorized admin heal and denied client requests')
# Exercise PZ's actual network table serializer, including nested numeric arrays.
wire=run("""
local s={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
 bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
 infectionDelta=-20,infectionTargets={{id=7,scale=40,level=.8},{id=8,scale=80,level=.4}}}
assert(SurvivorMedicine.Net.snapshotValid(s));return s
""",'nested infection packet')[1]
network=J('zombie.network.TableNetworkUtils');buffer=J('java.nio.ByteBuffer').allocate(65536)
network.save(wire,J('zombie.core.network.ByteBufferWriter')(buffer));buffer.flip()
roundtrip=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
network.load(roundtrip,J('zombie.core.network.ByteBufferReader')(buffer))
Manager.env.rawset('SM_WIRE_ROUNDTRIP',roundtrip)
run("""
local s=SM_WIRE_ROUNDTRIP
assert(SurvivorMedicine.Net.snapshotValid(s) and #s.infectionTargets==2)
assert(s.infectionTargets[1].id==7 and s.infectionTargets[2].scale==80)
local state={injuries={},nextId=7,examined={}}
local first=SurvivorMedicine.add(state,'cut',0,1,0);first.infection=.8
local second=SurvivorMedicine.add(state,'burn',0,2,0);second.infection=.4
SurvivorMedicine.Native.adjustInfection(state,0,s.infectionDelta,s.infectionTargets)
assert(math.abs(first.infection-.6)<.001 and math.abs(second.infection-.2)<.001)
""",'nested infection packet network round trip')
effect=run("""
local s={health=100,deep=0,scratch=0,cut=0,bite=0,burn=0,fracture=0,bleeding=0,stitch=0,infection=0,
 bandageLife=0,bullet=false,glass=false,infected=false,burnWash=false,covered=false,dirty=false,splint=false,
 healingEffect='burnClean',effectValue=0,effectTargets={{id=9,scale=40,contamination=.8}}}
assert(SurvivorMedicine.Net.snapshotValid(s));return s
""",'nested native-effect packet')[1]
buffer.clear();network.save(effect,J('zombie.core.network.ByteBufferWriter')(buffer));buffer.flip()
roundtrip=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
network.load(roundtrip,J('zombie.core.network.ByteBufferReader')(buffer))
Manager.env.rawset('SM_WIRE_ROUNDTRIP',roundtrip)
run("""
local s=SM_WIRE_ROUNDTRIP
assert(SurvivorMedicine.Net.snapshotValid(s) and #s.effectTargets==1)
assert(s.effectTargets[1].id==9 and math.abs(s.effectTargets[1].contamination-.8)<.0001)
local M=SurvivorMedicine;local state={injuries={},nextId=9,examined={}}
local burn=M.add(state,'burn',0,1,0);burn.contamination=.8
assert(M.applyNativeEffect(state,0,s.healingEffect,s.effectValue,M.now(),s.effectTargets))
assert(math.abs(burn.contamination-.24)<.001)
""",'native-effect packet network round trip')
print('PASS native wound bridge: real Lua and Java fixtures')
