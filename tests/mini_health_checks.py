"""Exercise diagnostic gating, treatment routing, UI persistence and lifecycle."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
import json

def verify(J,Manager,run,root,mod):
    data=json.loads(__import__('json').dumps(atlas_metadata(game_dir())))
    lua='SM_HEALTH_TEXTURES={'
    for name,v in data.items():lua+='['+json.dumps(name)+']={'+','.join(k+'='+str(n) for k,n in v.items())+'},'
    run(lua+'}','mini anatomy atlas metadata')
    run((root/'tests/mini_texture_fixture.lua').read_text(encoding='utf-8'),'mini native texture adapter')
    art=run((mod/'42/media/lua/client/SurvivorMedicine/StabilizationArt.lua').read_text(encoding='utf-8'),'location-specific stabilization artwork')
    Manager.env.rawset('SM_STABILIZATION_ART',art[1])
    run('''
        for _,sex in ipairs({'male','female'}) do
            for _,part in ipairs({0,1,2,3,4,5,11,12,13,14,15,16}) do
                local runs=SM_STABILIZATION_ART[sex][part]
                assert(type(runs)=='table' and #runs>7)
                for _,row in ipairs(runs) do assert(#row==4 and row[3]>0 and row[4]>=1 and row[4]<=4) end
            end
        end
        assert(SM_STABILIZATION_ART.male[0][1][1]~=SM_STABILIZATION_ART.male[1][1][1])
    ''','every supported body part has positioned stabilization artwork')
    source=(mod/'42/media/lua/client/SurvivorMedicine/Anatomy.lua').read_text(encoding='utf-8')
    source=source.replace('local StabilizationArt=require "SurvivorMedicine/StabilizationArt"','local StabilizationArt=SM_STABILIZATION_ART')
    run(source.replace('local M=require "SurvivorMedicine/Panel"','local M=SurvivorMedicine'),'shared anatomy overlays')
    result=run((mod/'42/media/lua/client/SurvivorMedicine/MiniHealthArt.lua').read_text(encoding='utf-8'),'high-resolution mini artwork bounds')
    Manager.env.rawset('SM_MINI_ART',result[1])
    text=(mod/'42/media/lua/client/SurvivorMedicine/MiniHealth.lua').read_text(encoding='utf-8')
    text=text.replace('local Art=require "SurvivorMedicine/MiniHealthArt"','local Art=SM_MINI_ART')
    text='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line
                   for line in text.splitlines() if not line.startswith('require '))
    run(text,'shipping mini health panel')
    run((root/'tests/mini_health_fixture.lua').read_text(encoding='utf-8'),'mini health UI boundaries')
    run('SM_MINI_OLD_XP=addXp; addXp=function() end','detach mini XP')
    run("""
        local M=SurvivorMedicine;local Mini=M.MiniHealth
        local p=SM_UI_PLAYER('cut');p.isLocalPlayer=function() return true end
        local option,sync=M.option,Mini.sync;M.option=function(key) return true end
        local calls=0;Mini.sync=function(player) assert(player==p);calls=calls+1 end
        local panel=Mini:new(p);panel.hovering=true
        local x,y,w,h=panel:closeRect();panel:onMouseDown(x+w/2,y+h/2);panel:onMouseUp(x+w/2,y+h/2)
        assert(p:getModData().SM_MiniHealthPreferences.hidden==true and calls==1)
        Mini.toggle(p);assert(p:getModData().SM_MiniHealthPreferences.hidden==false and calls==2)
        M.option=option;Mini.sync=sync
    """,'mini close and reopen controls preserve character preference')
    rows=run('return SM_MINI_CHECKS()','mini health checks')[1]
    checks=[]
    for i in range(1,rows.len()+1):
        row=rows.rawget(float(i))
        checks.append(dict(name=str(row.rawget('name')),passed=bool(row.rawget('passed')),
                           error=str(row.rawget('error')) if row.rawget('error') is not None else None))
    from PIL import Image
    textures=sorted((mod/'42/media/ui/SurvivorMedicine/MiniHealth').glob('SM_Mini_bps_*.png'))
    assert len(textures)==36
    for path in textures:
        name=path.stem.removeprefix('SM_Mini_')
        assert name in data, name
        with Image.open(path) as image:
            native=data[name]
            assert image.mode=='RGBA' and abs(image.width/4-native['width'])<=4 and abs(image.height/4-native['height'])<=4, name
    checks.append(dict(name='male and female high-resolution body vectors match native anatomy at approximately 4x',passed=True))
    saved=Manager.env.rawget('SM_MINI_SAVED')
    buffer=J('java.nio.ByteBuffer').allocate(4096);saved.save(buffer);buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
    restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    assert restored.rawget('size')=='xxxl' and restored.rawget('x')==200
    assert restored.rawget('opacity')==.4 and restored.rawget('locked')
    checks.append(dict(name='native saved UI preferences preserve size, position and display controls',passed=True))
    def plain(table):
        iterator=table.iterator();result={}
        while iterator.advance():
            value=iterator.getValue()
            if hasattr(value,'iterator'):value=plain(value)
            elif not isinstance(value,(str,int,float,bool)):value=str(value)
            result[str(iterator.getKey())]=value
        return result
    path=CACHE/'procedure-ui-drawcalls.json';snapshots=json.loads(path.read_text(encoding='utf-8'))
    for font in [16,22]:
        for size in ['tiny','small','medium','large','xl','xxl','xxxl']:
            for scenario in ['normal']:
                snapshot=plain(run(f"return SM_MINI_SNAPSHOT('{size}',{font},'{scenario}')",'mini preview')[1])
                snapshot.update(procedure='mini-health-'+size+'-'+scenario,font_size=font);snapshots.append(snapshot)
        for scenario in ['critical','procedure','quick','saved','hover','infection','female']:
            snapshot=plain(run(f"return SM_MINI_SNAPSHOT('medium',{font},'{scenario}')",'mini progress preview')[1])
            snapshot.update(procedure='mini-health-'+scenario,font_size=font);snapshots.append(snapshot)
    for frame in range(13):
        run(f'SM_UI_MS={frame*100}','pulse clock')
        snapshot=plain(run("return SM_MINI_SNAPSHOT('medium',16,'critical')",'pulse frame')[1])
        snapshot.update(procedure=f'mini-health-pulse-{frame:02}',font_size=16);snapshots.append(snapshot)
    path.write_text(json.dumps(snapshots,indent=2))
    run('addXp=SM_MINI_OLD_XP','restore mini XP')
    return checks
