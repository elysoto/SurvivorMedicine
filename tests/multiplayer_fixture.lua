local M=SurvivorMedicine
SM_MP_SAVED={isServer=isServer,isClient=isClient,getTimestampMs=getTimestampMs,getPlayerByOnlineID=getPlayerByOnlineID,
 sendServerCommand=sendServerCommand,syncBodyPart=syncBodyPart,syncItemModData=syncItemModData,
 sendRemoveItemFromContainer=sendRemoveItemFromContainer,sendAddItemToContainer=sendAddItemToContainer,
 sendPlayerEffects=sendPlayerEffects,ModData=ModData,now=M.now,addXp=addXp,capture=M.capture}
SM_MP_CLOCK=10000;SM_MP_PLAYERS={};SM_MP_MESSAGES={};SM_MP_STORE={}
isServer=function() return true end;isClient=function() return false end
getTimestampMs=function() return SM_MP_CLOCK end
M.now=function() return SM_MP_CLOCK/1000 end
getPlayerByOnlineID=function(id) return SM_MP_PLAYERS[id] end
ModData={getOrCreate=function() return SM_MP_STORE end}
sendServerCommand=function(player,module,command,data)
 if type(player)=='string' then data=command;command=module;module=player;player=nil end
 SM_MP_MESSAGES[#SM_MP_MESSAGES+1]={player=player,command=command,data=M.Net.copy(data)}
end
sendPlayerEffects=function() end
syncBodyPart=function() end;syncItemModData=function() end
sendRemoveItemFromContainer=function() end;sendAddItemToContainer=function() end;addXp=function() end
M.capture=function() end
function SM_MP_player(id,name)
 local p={id=id,name=name,x=0,y=0,z=0,dead=false,data={},list={},bandages=0}
 local c={}
 function c:getItems() return {size=function() return #p.list end,get=function(_,i) return p.list[i+1] end} end
 function c:getContainingItem() return nil end
 function c:contains(item) for _,v in ipairs(p.list) do if v==item then return true end end return false end
 function c:Remove(item) for i,v in ipairs(p.list) do if v==item then table.remove(p.list,i);item.container=nil;return end end end
 function c:AddItem(fullType)
  SM_MP_NEXT_ITEM=(SM_MP_NEXT_ITEM or 200000)+1
  local item=SM_MP_item(p,SM_MP_NEXT_ITEM)
  item.getFullType=function() return fullType end
  return item
 end
 function p:getInventory() return c end
 function p:getPlayerNum() return 0 end -- Deliberate collision: online IDs must isolate runtime.
 function p:getOnlineID() return self.id end
 function p:getDescriptor() return {getID=function() return p.id end} end
 function p:getUsername() return self.name end
 function p:getModData() return self.data end
 function p:getX() return self.x end;function p:getY() return self.y end;function p:getZ() return self.z end
 function p:isDead() return self.dead end;function p:isLocalPlayer() return false end
 function p:isAsleep() return false end
 function p:isPlayerMoving() return false end
 function p:getVariableBoolean() return false end
 function p:isAiming() return false end;function p:isAttacking() return false end
 function p:getCharacterActions() return {isEmpty=function() return not p.actions end} end
 function p:isRunning() return self.running or false end;function p:isSprinting() return self.sprinting or false end
 function p:isTimedActionInstant() return false end
 function p:setMetabolicTarget(value) self.metabolic=value end
 function p:getReduceInfectionPower() return 0 end
 function p:getPerkLevel() return 0 end;function p:isEquippedClothing() return false end
 function p:getCurrentSquare() return nil end;function p:isSitOnGround() return false end
 function p:getEmitter() return {playSound=function() return 1 end,setVolume=function() end} end
 function p:getStats() return {get=function() return 0 end} end
 local part={health=100,fracture=0}
 function part:getFractureTime() return self.fracture end
 function part:setFractureTime(value) self.fracture=value end
 function part:getHealth() return self.health end
 function part:SetHealth(value) self.health=value end
 function part:manipulatingUsername() return nil end
 function part:getAdditionalPain() return 0 end;function part:setAdditionalPain() end
 function part:getStiffness() return 0 end;function part:setStiffness() end
 function part:setBandaged() p.bandages=p.bandages+1 end
 function part:setSplint() end;function part:setSplintItem() end
 local body={}
 function body:JustTookPill(item)
  M.onAntibioticPill(item,p);item.uses=item.uses-1
 end
 function body:getPainReduction() return 0 end
 function body:getBodyParts() return {size=function() return 17 end,get=function() return part end} end
 function p:getBodyDamage() return body end
 SM_MP_PLAYERS[id]=p
 return p
end
function SM_MP_item(p,id)
 local item={data={},container=p:getInventory(),id=id,uses=1}
 function item:getID() return self.id end;function item:getFullType() return 'Base.Bandage' end
 function item:getModData() return self.data end;function item:getContainer() return self.container end
 function item:getFluidContainer() return nil end;function item:getCurrentUses() return self.uses end
 function item:isEquipped() return false end
 function item:syncItemFields() end
 function item:getWorldItem() return nil end
 p.list[#p.list+1]=item;return item
end
SM_MP_REQUEST=0
function SM_MP_command(p,command,a,rid)
 SM_MP_REQUEST=SM_MP_REQUEST+1;a=a or {};a.rid=rid or tostring(SM_MP_REQUEST)
 a.epoch=M.Net.connections[p.id] and M.Net.connections[p.id].epoch
 if command=='hello' then a.protocol=M.Net.version end
 M.Net.onCommand(M.Net.module,command,p,a)
 for i=#SM_MP_MESSAGES,1,-1 do local msg=SM_MP_MESSAGES[i]
  if msg.command=='reply' and msg.data.rid==a.rid then return msg.data end
 end
end
-- Native projection installation itself is covered with actual Java objects in
-- the existing suite. These two players isolate command and inventory ownership.
SM_MP_NATIVE_INSTALL=M.Native.install;M.Native.install=function() end
