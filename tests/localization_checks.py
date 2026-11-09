"""Locale completeness, native JSON loading, UTF-8 layouts and retained glass."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
from pathlib import Path
import json,re,struct

def verify(J,Manager,run,root,mod):
    folder=mod/'42/media/lua/shared/Translate';game=game_dir()
    checks=[];languages=['EN','RU','CN','KO','JP','ES'];reference={p.name:json.loads(p.read_text(encoding='utf8')) for p in (folder/'EN').glob('*.json')}
    placeholder=re.compile(r'%(?:[-+#0]*\d*(?:\.\d+)?[cdiouxXeEfgGqs]|%)')
    for lang in languages:
        for name,english in reference.items():
            text=(folder/lang/name).read_text(encoding='utf8');data=json.loads(text)
            assert data.keys()==english.keys(),(lang,name)
            for key,value in data.items():
                assert value and '\ufffd' not in value and '???' not in value,(lang,key)
                assert placeholder.findall(value)==placeholder.findall(english[key]),(lang,key)
        checks.append({'name':'complete UTF-8 '+lang+' UI/items/recipes/sandbox keys and matching format placeholders','passed':True})
    # Read our translations using the actual B42 JSON-loading entry point.
    J('zombie.core.Languages').instance.init()
    native=next(m for m in J('zombie.core.Translator').class_.getDeclaredMethods() if str(m.getName())=='tryFillMapFromFile');native.setAccessible(True)
    for lang in languages:
        language=J('zombie.core.Languages').instance.getByName(lang)
        for filename in reference:
            category=filename[:-5];mapping=J('java.util.HashMap')()
            native.invoke(None,str(mod/'42'),category,mapping,language,J('java.util.function.Function').identity())
            expected=json.loads((folder/lang/filename).read_text(encoding='utf8'))
            assert mapping.size()==len(expected),(lang,category,mapping.size(),len(expected))
            for key,value in expected.items():assert mapping.get(key)==value,(lang,key)
    checks.append({'name':'actual B42 Translator loads every UI/item/recipe/sandbox entry in all six languages','passed':True})
    # Atlas audit covers native literal icon names missed by inventory-icon checks.
    names=set()
    from native_ui_pack import pages as ui_pages
    for _,regions,_ in ui_pages(game/'media/texturepacks/UI.pack'):
        names.update(name for name,_ in regions)
    for path in (game/'media/texturepacks').glob('*.pack'):
        with path.open('rb') as f:
            if f.read(4)!=b'PZPK':continue
            def integer():return struct.unpack('<i',f.read(4))[0]
            def string():return f.read(integer()).decode('utf8')
            version=integer();pages=integer()
            if version!=1:continue
            for _ in range(pages):
                string();count=integer();integer()
                for _ in range(count):names.add(string());f.seek(32,1)
                size=integer();f.seek(size,1)
    for file in mod.rglob('*.lua'):
        for icon in re.findall(r'"(Item_[\w]+)"',file.read_text(encoding='utf8')):
            assert icon in names or (mod/'42/media/textures'/(icon+'.png')).exists(),icon
    checks.append({'name':'every literal native action/procedure icon resolves in installed B42 atlases','passed':True})
    run("""
        local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
        s.injuries={};local g=M.add(s,'deep',8,1,0,{retained=true,debris=true});s.examined[g.id]=0
        SM_UI_COMMANDS={};M.HealthUI.overlays(panel.bodyPartPanel)
        local lines=0;for _,cmd in ipairs(SM_UI_COMMANDS) do if cmd.kind=='line' then lines=lines+1 end end
        assert(lines==6)
        s.examined[g.id]=nil;SM_UI_COMMANDS={};M.HealthUI.overlays(panel.bodyPartPanel)
        for _,cmd in ipairs(SM_UI_COMMANDS) do assert(cmd.kind~='line') end
        s.examined[g.id]=0;g.dressing.kind='pressure';SM_UI_COMMANDS={};M.HealthUI.overlays(panel.bodyPartPanel)
        for _,cmd in ipairs(SM_UI_COMMANDS) do assert(cmd.kind~='line') end
    """,'missing head-glass overlay renders original shards only when examined and uncovered')
    checks.append({'name':'retained-glass markers cover omitted regions and obey dressing/examination gates','passed':True})
    # Preview measurements approximate complete code points, not UTF-8 byte counts.
    run("""
        SM_LOC_TEXTMANAGER=getTextManager
        function getTextManager()
            return {getFontHeight=function() return SM_UI_FONT end,
                MeasureStringX=function(self,font,text)
                    local h=SM_UI_FONT+(font==UIFont.Medium and 3 or 0)
                    local cjk=SM_LOC_LANGUAGE=='CN' or SM_LOC_LANGUAGE=='KO' or SM_LOC_LANGUAGE=='JP'
                    return #text*h*(cjk and 1.05 or .65)
                end}
        end
    """,'UTF-8 preview font metrics')
    def plain(table):
        out={};it=table.iterator()
        while it.advance():
            value=it.getValue()
            if hasattr(value,'iterator'):value=plain(value)
            elif not isinstance(value,(str,int,float,bool)):value=str(value)
            out[str(it.getKey())]=value
        return out
    snapshots=json.loads((CACHE/'procedure-ui-drawcalls.json').read_text(encoding='utf-8'))
    for lang in languages:
        values=json.loads((folder/lang/'UI.json').read_text(encoding='utf8'))
        table=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
        for key,value in values.items():table.rawset(key,value)
        for key,value in json.loads((game/'media/lua/shared/Translate'/lang/'IG_UI.json').read_text(encoding='utf-8-sig')).items():table.rawset(key,value)
        native_labels=json.loads((game/'media/lua/shared/Translate'/lang/'ContextMenu.json').read_text(encoding='utf-8-sig'))
        table.rawset('ContextMenu_Fitness',native_labels['ContextMenu_Fitness'])
        Manager.env.rawset('SM_TEST_TRANSLATIONS',table)
        for key,value in values.items():
            tokens=placeholder.findall(value)
            if not tokens or all(x=='%%' for x in tokens):continue
            specs=[x for x in tokens if x!='%%']
            label=values['UI_SM_135']
            inputs=[label if x.endswith('s') else 7 for x in specs]
            params=','.join('getText("UI_SM_135")' if isinstance(v,str) else str(v) for v in inputs)
            output=run('return string.format(getText('+json.dumps(key)+'),'+params+')',lang+' native Unicode format '+key)[1]
            assert str(output)==value%tuple(inputs),(lang,key)
        # Rebuild tables whose display labels are intentionally resolved at load.
        for area,name in [('shared','Core'),('shared','Infections'),('shared','WoundCare'),('shared','Procedures'),('shared','ProcedureLogic'),('shared','Treatments'),('client','ProcedureWindow'),('client','Action'),('client','WoundSummary'),('client','Panel'),('client','MiniHealth')]:
            source=(mod/('42/media/lua/'+area+'/SurvivorMedicine/'+name+'.lua')).read_text(encoding='utf8')
            source=source.replace('local Art=require "SurvivorMedicine/MiniHealthArt"','local Art=SM_MINI_ART')
            source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line for line in source.splitlines() if not line.startswith('require '))
            run(source,lang+' '+name)
        run('SM_UI_FONT=22;SM_UI_SCREEN_W=1280;SM_UI_SCREEN_H=800;SM_LOC_LANGUAGE="'+lang+'"','locale preview settings')
        source="""
            local M=SurvivorMedicine;local panel,p,w=SM_HEALTH_PANEL();local s=M.state(p)
            s.examined[w.id]=0;w.debris=true;w.retained=true;w.part=8;panel:updateBodyPartList()
            M.HealthUI.select(panel,8);panel.smSettings.expanded[8]=true;M.HealthUI.layout(panel)
            return SM_HEALTH_RENDER(panel)
        """
        views=[('overview',source),('suture',"return SM_UI_SNAPSHOT('close','cut',22,1280,800)"),
            ('mini',"return SM_MINI_SNAPSHOT('medium',22,'critical')")]
        for view,call in views:
            scene=plain(run(call,lang+' '+view+' preview')[1]);scene.update(procedure='native-health-'+view+'-'+lang,font_size=22,language=lang);snapshots.append(scene)
        run("""
            local M=SurvivorMedicine;local s=getText('UI_SM_200');local rows=M.wrapText(s,120)
            assert(#rows>1)
            for _,row in ipairs(rows) do assert(getTextManager():MeasureStringX(UIFont.Small,row)<=120) end
            assert(string.gsub(table.concat(rows,''),'%s+','')==string.gsub(s,'%s+',''))
        """,lang+' wrap stays within region width')
        checks.append({'name':lang+' localized UI loads in Kahlua and wraps complete UTF-8 characters','passed':True})
        run("""
            local M=SurvivorMedicine;local p,w=SM_UI_PLAYER('gunshot')
            local previous=SandboxVars
            SandboxVars={SurvivorMedicine={Minigames=false,RequireMinigames=false}}
            local ok,reason=M.T.check(p,M.state(p),w,'extract',true)
            SandboxVars=previous
            assert(not ok and reason==getText('UI_SM_069'))
        """,lang+' disabled Careful action uses translated feedback')
        checks.append({'name':lang+' disabled Careful action uses translated feedback','passed':True})
    (CACHE/'procedure-ui-drawcalls.json').write_text(json.dumps(snapshots,indent=2))
    run('getTextManager=SM_LOC_TEXTMANAGER','restore preview font boundary')
    return checks
