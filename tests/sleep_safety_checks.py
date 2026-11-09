"""Exercise shipping sleep protection without loading a world."""
def verify(J, Manager, run, root, mod):
    rows = run(r'''
        local M=SurvivorMedicine
        local server,tell=isServer,M.tell
        local messages=0
        isServer=function() return false end
        M.tell=function() messages=messages+1 end
        local results={}
        local function test(name,fn)
            local ok,err=pcall(fn)
            results[#results+1]={name=name,passed=ok,error=not ok and tostring(err) or nil}
        end
        local function fixture(blood,flow)
            local s={blood=blood,cells=100,injuries={},nextId=1,sepsis=0,lastDose=-100000,
                doses={},antibioticCourse=0,examined={},last=0}
            local w=M.add(s,'gunshot',0,1,0);w.bleed=flow
            local p={sleeping=true,wakes=0,thirst=0}
            function p:isAsleep() return self.sleeping end
            function p:forceAwake() self.wakes=self.wakes+1 end
            function p:getStats() return {get=function() return self.thirst end} end
            return p,s,w,{pain={},stiffness={}}
        end
        test('medical sleep wakes only below 50 blood with net loss',function()
            local p,s,w,rt=fixture(50,1)
            assert(not M.wakeForBloodLoss(p,s,rt) and p.wakes==0)
            s.blood=49;assert(M.wakeForBloodLoss(p,s,rt) and p.wakes==1)
            p.sleeping=false;assert(not M.wakeForBloodLoss(p,s,rt) and p.wakes==1)
        end)
        test('medical sleep permits stable low blood and controlled saturated dressings',function()
            local p,s,w,rt=fixture(40,.2)
            assert(not M.wakeForBloodLoss(p,s,rt))
            w.bleed=0;w.dressing={kind='pressure',clean=0,security=0,saturation=1}
            assert(not M.wakeForBloodLoss(p,s,rt) and p.wakes==0)
            w.bleed=1;w.clot=1;assert(not M.wakeForBloodLoss(p,s,rt))
        end)
        test('medical sleep accounts for shock thirst and all wounds including internal bleeding',function()
            local p,s,w,rt=fixture(40,.15)
            assert(not M.wakeForBloodLoss(p,s,rt))
            p.thirst=.5;assert(M.wakeForBloodLoss(p,s,rt))
            p.thirst=0;s.blood=20;assert(M.wakeForBloodLoss(p,s,rt))
            s.blood=40;local internal=M.add(s,'internal',6,1,0);internal.bleed=.1
            assert(M.wakeForBloodLoss(p,s,rt))
        end)
        test('medical sleep detects saturation defeating previously sufficient dressing',function()
            local p,s,w,rt=fixture(49,.5)
            w.dressing={kind='packing',clean=1,security=1,saturation=0}
            assert(not M.wakeForBloodLoss(p,s,rt))
            w.dressing.saturation=1;assert(M.wakeForBloodLoss(p,s,rt))
        end)
        test('medical sleep requests matching-session wake from authoritative server',function()
            local p,s,w,rt=fixture(40,1)
            p.getOnlineID=function() return 730 end
            local net,send=M.Net,sendServerCommand
            M.Net={connections={[730]={epoch='sleep-session'}}}
            local packets={}
            sendServerCommand=function(patient,module,command,data)
                packets[#packets+1]={patient,module,command,data}
            end
            isServer=function() return true end
            local ok,err=pcall(function()
                assert(M.wakeForBloodLoss(p,s,rt) and p.wakes==1)
                assert(#packets==1 and packets[1][1]==p and packets[1][2]=='SurvivorMedicine')
                assert(packets[1][3]=='medicalWake' and packets[1][4].epoch=='sleep-session')
            end)
            isServer=function() return false end;M.Net=net;sendServerCommand=send
            assert(ok,err)
        end)
        test('engine wakes before zero-elapsed sleep and once when crossing threshold during catch-up',function()
            local saved={}
            for _,key in ipairs({'enabled','authority','state','now','runtimeFor','extended','straining',
                'isCold','applyBurden','urgent','OnlyCure'}) do saved[key]=M[key] end
            local transitions=M.Care.transitions;M.Care.transitions=function() end
            local p,s,w,rt=fixture(49,1);local now=0
            p.isDead=function() return false end
            p.getBodyDamage=function() return {getBodyParts=function() return {size=function() return 0 end} end,
                ReduceGeneralHealth=function() error('unexpected critical health damage') end} end
            M.enabled=true;M.authority=function() return true end;M.state=function() return s end
            M.now=function() return now end;M.runtimeFor=function() return rt end
            M.extended=function() end;M.straining=function() return false end
            M.isCold=function() return false end;M.applyBurden=function() end
            M.urgent=function() end;M.OnlyCure=nil
            local ok,err=pcall(function()
                M.update(p);assert(p.wakes==1 and s.last==0)
                p.wakes=0;s.blood=50.2;now=3
                M.update(p);assert(p.wakes==1 and s.blood<50 and s.last==3)
            end)
            for _,key in ipairs({'enabled','authority','state','now','runtimeFor','extended','straining',
                'isCold','applyBurden','urgent','OnlyCure'}) do M[key]=saved[key] end
            M.Care.transitions=transitions;assert(ok,err)
        end)
        M.tell=tell;isServer=server
        return results
    ''', 'shipping medical sleep protection')[1]
    result=[]
    for i in range(1,int(rows.len())+1):
        row=rows.rawget(J('java.lang.Double')(float(i)))
        result.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
                       'error':str(row.rawget('error')) if row.rawget('error') else None})
    # Invoke the real API through Lua, then verify its native wake-request flag.
    field=J('sun.misc.Unsafe').class_.getDeclaredField('theUnsafe');field.setAccessible(True)
    player=field.get(None).allocateInstance(J('zombie.characters.IsoPlayer').class_)
    character=J('zombie.characters.IsoGameCharacter')
    asleep=character.class_.getDeclaredField('asleep');asleep.setAccessible(True);asleep.setBoolean(player,True)
    Manager.env.rawset('SM_SLEEP_PLAYER',player)
    run('SM_SLEEP_PLAYER:forceAwake()', 'native forceAwake Lua binding')
    wake=character.class_.getDeclaredField('forceWakeUp');wake.setAccessible(True)
    result.append({'name':'native forceAwake requests normal engine waking through Lua',
                   'passed':bool(wake.getBoolean(player)),'error':None})
    return result
