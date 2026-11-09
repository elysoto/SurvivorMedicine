-- Observe vanilla's admin-health exchange without replacing its handlers.
-- A remote target's response is accepted only after an authorized request.
if not isServer() then return end
local M=require "SurvivorMedicine/NetworkAuthority"
local pending={}

local function permitted(player)
    return player and checkPermissions(player,Capability.UseHealthCheat)
end

local function onCommand(module,command,player,args)
    if not M.enabled or module~="player" or type(args)~="table"
        or args.action~="healthFullBody" or type(args.id)~="number"
        or type(args.bodyPartIndex)~="number" or args.bodyPartIndex%1~=0
        or args.bodyPartIndex<0 or args.bodyPartIndex>16 then return end
    local now=getTimestampMs()
    if command=="onHealthCheat" then
        local target=getPlayerByOnlineID(args.id)
        if target and permitted(player) then
            pending[args.id]={target=target,admin=player,adminID=player:getOnlineID(),expires=now+30000}
        end
    elseif command=="onHealthCheatCurrentPlayer" then
        -- Vanilla heals the responding player, not the ID supplied by it.
        if not player or player:getOnlineID()~=args.id or getPlayerByOnlineID(args.id)~=player then return end
        local ticket=pending[args.id]
        pending[args.id]=nil
        local approved=permitted(player) or (ticket and ticket.target==player and now<=ticket.expires
            and getPlayerByOnlineID(ticket.adminID)==ticket.admin and permitted(ticket.admin))
        if approved then M.Native.resetSystemic(player) end
    end
end
Events.OnClientCommand.Add(onCommand)
return M
