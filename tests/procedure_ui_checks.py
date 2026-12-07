"""Exercise shipping action/UI Lua; capture original draw calls for QA."""
from config import CACHE, game_dir, workshop_dir, atlas_metadata
import json

def verify(run, root, mod):
    run((root/'tests/procedure_ui_fixture.lua').read_text(encoding='utf-8'), 'detached UI adapter')
    from pathlib import Path
    run((game_dir() / 'media/lua/client/PZAPI/ModOptions.lua').read_text(encoding='utf-8-sig'),'actual bundled B42 mod options API')
    native=(game_dir()/'media/lua/client/TimedActions/ISQueueActionsAction.lua').read_text(encoding='utf-8')
    run('\n'.join(line for line in native.splitlines() if not line.startswith('require ')),'actual native queue continuation action')
    for name in ['ClinicCore','Network']:
        source=(mod/f'42/media/lua/shared/SurvivorMedicine/{name}.lua').read_text(encoding='utf-8')
        run(source.replace(source.splitlines()[0],'local M=SurvivorMedicine'),'shared action dependency '+name)
    for name in ['Audio','ProcedureWindow','Action','WoundSummary','Panel','NetworkClient']:
        text=(mod/f'42/media/lua/client/SurvivorMedicine/{name}.lua').read_text(encoding='utf-8')
        source='\n'.join('local M=SurvivorMedicine' if line.startswith('local M=require ') else line
            for line in text.splitlines() if not line.startswith('require '))
        run(source,'shipping '+name)
    run('SM_UI_OLD_XP=addXp; addXp=function() end; SurvivorMedicine.enabled=true','detach XP side effects')
    rows=run('return SM_UI_CHECKS()','shipping action and UI regression checks')[1]
    checks=[]
    run('''
        local M=SurvivorMedicine;local clock=SM_UI_MS
        local ok,err=pcall(function()
            local player,w=SM_UI_PLAYER('cut');w.stages.control=true;w.stages.repair=true;w.stages.explore=true
            local action=SM_UI_ACTION(player,w,'close')
            assert(action.automatic and action.game and action.autoPlan.total>0,'automatic action did not start')
            local game=action.game;game:update();game.field:prerender()
            game:close();assert(not action.cancelled and not action.finished and action.game==nil,'closing interrupted the action')
            SM_UI_MS=SM_UI_MS+math.ceil(action.autoDuration*1000)+100;action:update()
            assert(action.committed and w.stages.close and action.finished,'closed illustration did not finish treatment')
        end)
        SM_UI_MS=clock
        assert(ok,tostring(err))
    ''','automatic visual close preserves timed treatment')
    checks.append({'name':'automatic illustration closes independently of paid treatment','passed':True})
    run('''
        local M=SurvivorMedicine;local clock=SM_UI_MS
        local option=M.Audio.options:getOption('procedureDisplay');local value=option:getValue()
        local ok,err=pcall(function()
            option:setValue(false)
            local p,w=SM_UI_PLAYER('cut');w.stages.control=true;w.stages.repair=true;w.stages.explore=true
            local action=SM_UI_ACTION(p,w,'close');assert(action.automatic and not action.game)
            SM_UI_MS=SM_UI_MS+math.ceil(action.autoDuration*1000)+100;action:update()
            assert(action.committed and w.stages.close)
            option:setValue(true)
            local p2,w2=SM_UI_PLAYER('cut');w2.stages.control=true;w2.stages.repair=true;w2.stages.explore=true
            local cancelled=SM_UI_ACTION(p2,w2,'close');local button=cancelled.game.cancelTreatment
            button.callback(button.target);assert(cancelled.cancelled and not w2.stages.close)
        end)
        option:setValue(value);SM_UI_MS=clock
        assert(ok,tostring(err))
    ''','automatic illustration setting and explicit cancellation')
    checks.append({'name':'illustrations are optional and their cancel button interrupts treatment','passed':True})
    run('''
        local M=SurvivorMedicine;local clock=SM_UI_MS
        local ok,err=pcall(function()
            for _,case in ipairs({{'close','cut'},{'extract','gunshot'},{'control','gunshot'},
                {'debride','burn'},{'debride','necrosis'},{'repair','gunshot'},
                {'reduce','dislocation'},{'support','fracture'},{'clean','deep'},{'drain','deep'}}) do
                SM_UI_SNAPSHOT(case[1],case[2],16,1280,720)
                local action=SM_UI_ACTIVE;assert(action.automatic and action.game,case[1]..' failed to start')
                SM_UI_MS=SM_UI_MS+math.floor(action.autoDuration*500)
                action:update();assert(not action.cancelled,case[1]..' cancelled during playback')
                if case[1]=='close' then for i=1,#action.work.units do assert(action.game.sutureClosure[i]==1) end end
                action.game:update();SM_UI_COMMANDS={};action.game:prerender();action.game.field:prerender();action.game.stats:prerender()
                SM_UI_MS=SM_UI_MS+math.ceil(action.autoDuration*500)+100
                action:update();assert(action.committed and action.finished,case[1]..' did not finish')
            end
        end)
        SM_UI_MS=clock
        assert(ok,tostring(err))
    ''','automatic medical procedure rendering')
    checks.append({'name':'all automatic medical illustrations render during timed care','passed':True})
    run('''
        local M=SurvivorMedicine
        local ok,err=pcall(function()
            for _,case in ipairs({{0,'hand'},{2,'forearm'},{4,'upperarm'},{11,'thigh'},{13,'lowerleg'},{15,'foot'}}) do
                local p,w=SM_UI_PLAYER('fracture');w.part=case[1]
                local a=SM_UI_ACTION(p,w,'support');assert(a.game,case[2]..' missing window')
                a.autoProgress=.8;a.autoCompleted=3;a.game.logic.unit=4
                a.game:update();SM_UI_COMMANDS={};a.game.field:prerender()
                local anatomy,splint=false,false
                for _,command in ipairs(SM_UI_COMMANDS) do
                    if command.source=='media/textures/ProcedureFracture/xray_'..case[2]..'.png' then anatomy=true end
                    if command.source=='media/textures/ProcedureFracture/padded_rigid_splint.png' then splint=true end
                end
                assert(anatomy and splint,'missing anatomy or padded splint for '..case[2]);a:forceStop()
            end
            local p,w=SM_UI_PLAYER('fracture','Base.Plank')
            local a=SM_UI_ACTION(p,w,'support');a.autoProgress=.95;a.autoCompleted=3;a.game.logic.unit=4
            a.game:update();SM_UI_COMMANDS={};a.game.field:prerender()
            local usedSplint,wood=false,false
            for _,command in ipairs(SM_UI_COMMANDS) do
                if command.source=='media/textures/ProcedureFracture/padded_rigid_splint.png' then usedSplint=true end
                if command.kind=='line' and command.r==.47 and command.g==.33 then wood=true end
            end
            assert(not usedSplint and wood,'a plank should use its own improvised support');a:forceStop()
        end)
        assert(ok,tostring(err))
    ''','regional fracture illustrations')
    checks.append({'name':'automatic fracture support uses regional anatomy and padded rigid support','passed':True})
    # Exercise the actual B42 Lua line wrapper against a Java-call spy. The
    # detached drawing adapter used to hide drawLine2's raw-screen behavior.
    native_ui=(game_dir()/'media/lua/client/ISUI/ISUIElement.lua').read_text(encoding='utf-8-sig')
    begin=native_ui.index('function ISUIElement:drawLine(')
    end=native_ui.index('function ISUIElement:drawLineAbsolute',begin)
    getter=(game_dir()/'media/lua/client/ISUI/ISUITextureGetter.lua').read_text(encoding='utf-8-sig')
    run('\n'.join(line for line in getter.splitlines() if not line.startswith('require ')),'native texture getter for line bridge')
    run('SM_NATIVE_LINE_API={}\n'+native_ui[begin:end].replace('ISUIElement:drawLine','SM_NATIVE_LINE_API:drawLine'),'native panel-relative line API')
    run("""
        local M=SurvivorMedicine;local p,w=SM_UI_PLAYER('gunshot');local a=SM_UI_ACTION(p,w,'extract')
        local field=a.game.field;local logic=a.game.logic;local calls=0
        field.drawLine=SM_NATIVE_LINE_API.drawLine
        field.drawLine2=function() error('raw screen-coordinate line drawing is unsafe inside the field') end
        field.javaObject={DrawLine=function(_,texture,x,y,x2,y2,width,r,g,b,alpha)
            assert(texture==nil and width==1 and x==x and y==y and x2==x2 and y2==y2)
            assert(alpha>0 and alpha<=1);calls=calls+1
        end}
        field:extraction(logic);assert(calls>100,'the cutaway must reach native DrawLine')
        calls=0;field:extractionTool(logic);assert(calls>100,'tweezers must reach native DrawLine')
        a.plan={{group='forceps',item={getFullType=function() return 'Base.SutureNeedleHolder' end}}}
        calls=0;field:extractionTool(logic);assert(calls>20,'forceps must reach native DrawLine')
        assert(getText('UI_SM_158',4)=='First Aid: 4')
        assert(getText('UI_SM_317',73)=='Preparation: 73%')
        assert(getText('UI_SM_251',2,'Bandage')=='Need 2 x Bandage')
        a:forceStop()
    """,'extraction tools use the native offset-aware drawing bridge; header placeholders receive their arguments')
    checks.append({'name':'extraction tools reach native DrawLine instead of raw-screen drawLine2; header formatting uses supplied arguments','passed':True})
    run("""
        for _,case in ipairs({{'close','cut'},{'extract','gunshot'},{'control','gunshot'},
            {'debride','necrosis'},{'repair','gunshot'},{'reduce','dislocation'},{'support','fracture'},
            {'clean','deep'},{'drain','deep'}}) do
            SM_UI_SNAPSHOT(case[1],case[2],16,1280,720)
            local a=SM_UI_ACTIVE;local g=a.game
            g.logic.done=true;g.logic.points={};g.field:prerender()
            a:forceStop()
        end
    """,'completed medical procedures render without cleared targets')
    checks.append({'name':'completed procedures never dereference cleared active targets','passed':True})
    pack_rows=run((root/'tests/pack_handling_checks.lua').read_text(encoding='utf-8'),'pack transfer and return regressions')[1]
    for i in range(1,pack_rows.len()+1):
        row=pack_rows.rawget(float(i))
        checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
            'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
    for i in range(1,rows.len()+1):
        row=rows.rawget(float(i))
        checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),
            'error':str(row.rawget('error')) if row.rawget('error') is not None else None})
    def plain(table):
        iterator=table.iterator(); data={}
        while iterator.advance():
            key=iterator.getKey(); value=iterator.getValue()
            if hasattr(value,'iterator'): value=plain(value)
            elif not isinstance(value,(str,int,float,bool)): value=str(value)
            data[str(key)]=value
        return data
    snapshots=[]
    choices=[('close','cut'),('extract','gunshot'),('control','gunshot'),('debride','burn'),
        ('debride','necrosis'),('repair','gunshot'),('reduce','dislocation'),('support','fracture'),
        ('clean','deep'),('drain','deep')]
    for font,width,height in [(16,1280,720),(22,1280,800)]:
        for key,kind in choices:
            snapshot=run(f"return SM_UI_SNAPSHOT('{key}','{kind}',{font},{width},{height})",'render '+key)[1]
            output=plain(snapshot); output.update(procedure=key,font_size=font)
            snapshots.append(output)
    progress=[(key,kind,'last') for key,kind in choices]
    progress.extend([(key,kind,'midway') for key,kind in choices])
    progress.extend([(key,kind,'straight-needle') for key,kind in [('close','cut'),('repair','gunshot')]])
    progress.extend([('reduce','dislocation','joint-'+joint) for joint in ['shoulder','hip','elbow','knee','wrist','ankle']])
    progress.extend([('extract','gunshot','glass'),('close','cut','variant')])
    progress.extend([('extract','gunshot',phase) for phase in ['glass-last','bullet-short','bullet-long','forged-forceps','needle-holder']])
    progress.extend([('debride','necrosis',phase) for phase in ['infected','inflamed']])
    progress.extend([('debride','burn','part-'+str(part)) for part in [0,2,4,6,7,8,9,11,13,15]])
    progress.extend([('debride','burn','burn-'+phase) for phase in ['partial','finished']])
    progress.extend([('close','cut','shape-'+profile) for profile in ['linear','curved','ragged']])
    progress.extend([('close','gunshot','shape-puncture'),('close','bite','shape-bite'),('clean','bite','shape-bite'),('debride','bite','shape-bite')])
    for key,kind,phase in progress:
        snapshot=run(f"return SM_UI_SNAPSHOT('{key}','{kind}',22,1280,800,'{phase}')",'render '+key+' '+phase)[1]
        output=plain(snapshot); output.update(procedure=key+'-'+phase,font_size=22)
        snapshots.append(output)
    for scene in snapshots:
        if scene['procedure'].startswith('debride-part-'):
            part=int(scene['procedure'].rsplit('-',1)[1])
            region={0:'hand',2:'arm',4:'upperarm',6:'torso',7:'abdomen',8:'head',9:'neck',11:'thigh',13:'leg',15:'foot'}[part]
            sources=[c.get('source','') for c in scene['commands'].values() if c.get('kind')=='image']
            assert f'media/textures/ProcedureBurn/{region}_clean.png' in sources
            assert f'media/textures/ProcedureBurn/{region}_raw.png' in sources
            for suffix in ('clean','raw'):
                assert (mod/f'42/media/textures/ProcedureBurn/{region}_{suffix}.png').is_file()
        if scene['procedure'].startswith('reduce'):
            ordered=[c for _,c in sorted(scene['commands'].items(),key=lambda item:float(item[0]))]
            sources=[c['source'] for c in ordered if c.get('kind')=='image' and 'ProcedureJoints/' in c.get('source','')]
            assert len(sources)==5
            assert sources[0].endswith('_fixed_tissue.png') and sources[1].endswith('_moving_tissue.png')
            assert sources[2].endswith('_fixed.png') and sources[3].endswith('_moving.png') and sources[4].endswith('_front.png')
    checks.append({'name':'joint muscle and capsule layers remain behind both articulating bones','passed':True})
    (CACHE/'procedure-ui-drawcalls.json').write_text(json.dumps(snapshots,indent=2),encoding='utf-8')
    import sys
    from PIL import Image,ImageDraw,ImageChops,ImageStat,ImageFilter
    from hashlib import sha256
    def rgba(path):
        # PNG optimizers may choose palette storage without changing pixels.
        # Geometry/alpha checks operate on decoded pixels, not storage mode.
        with Image.open(path) as source:
            return source.convert('RGBA')
    assets=mod/'42/media/textures/ProcedureScenes'
    expected={f'{kind}_{variant}.png' for kind in ['isolate','test'] for variant in [1,2,3]}
    assert {p.name for p in assets.glob('*.png')}==expected
    profiles=['linear','curved','ragged','puncture','bite','surface']
    anatomy=mod/'42/media/textures/ProcedureWounds'
    images={f'{profile}_{variant}{orientation}{skin}.png' for profile in profiles for variant in [1,2,3]
            for orientation in ['', '_horizontal'] for skin in ['', '_skin']}
    assert {p.name for p in anatomy.glob('*.png')}==images
    for path in list(assets.glob('*.png'))+list(anatomy.glob('*.png')):
        image=rgba(path)
        assert image.size==(768,512) and image.mode=='RGBA',path.name
        assert image.getchannel('A').getpixel((0,0))==0,path.name
    for profile in profiles:
        assert len({sha256((anatomy/f'{profile}_{v}.png').read_bytes()).hexdigest() for v in [1,2,3]})==3,profile
    checks.append({'name':'shared wound profiles, orientations, skin layers and anatomy variants exist','passed':True})
    tissue=mod/'42/media/textures/ProcedureTissue'
    pieces={f'{profile}_{v}_{i}.png' for profile in profiles for v in [1,2,3] for i in range(1,7)}
    assert {p.name for p in tissue.glob('*.png')}==pieces | {'margin_texture.png'}
    for name in pieces:
        image=rgba(tissue/name)
        assert image.mode=='RGBA' and image.size==(192,256) and image.getchannel('A').getpixel((0,0))==0,name
    for profile in profiles:
      for variant in [1,2,3]:
        skin=rgba(anatomy/f'{profile}_{variant}_skin.png').getchannel('A')
        work="{profile='"+profile+"',seed="+str(variant-1)+"}"
        shape=plain(run(f'return SurvivorMedicine.P.shape({work})','wound silhouette')[1])
        silhouette=Image.new('L',(768,512));draw=ImageDraw.Draw(silhouette)
        for row,edge in enumerate(value for _,value in sorted(shape['edges'].items(),key=lambda item:float(item[0]))):
            values=[value for _,value in sorted(edge.items(),key=lambda item:float(item[0]))]
            if values[1]>values[0]:draw.rectangle((round(values[0]*768),row*4,round(values[1]*768),row*4+3),fill=255)
        # In a narrow slit the painted lip can completely cover the tiny tip.
        # Check the actual incision silhouette, not transparent pixels in that lip.
        permitted=silhouette.filter(ImageFilter.MaxFilter(31))
        if profile=='bite':
            edge_rows=[value for _,value in sorted(shape['edges'].items(),key=lambda item:float(item[0]))]
            lefts=[];rights=[]
            for edge in edge_rows:
                values=[value for _,value in sorted(edge.items(),key=lambda item:float(item[0]))]
                lefts.append(values[0]);rights.append(values[1])
            assert max(rights)-min(lefts)>.2,'bite must depict a broad missing chunk'
            for tooth in shape['teeth'].values():
                row=min(127,int(tooth['y']*512/4))
                assert min(abs(tooth['x']-lefts[row]),abs(tooth['x']-rights[row]))*768<8,'tooth mark detached from wound edge'
        for index in range(1,7):
            bounds=plain(run(f'return SurvivorMedicine.P.debridementBounds({index},{work})','debridement asset bounds')[1])
            alpha=rgba(tissue/f'{profile}_{variant}_{index}.png').getchannel('A')
            footprint=Image.new('L',(768,512))
            footprint.paste(alpha.resize((round(bounds['w']*768),round(bounds['h']*512)),Image.Resampling.LANCZOS),
                (round(bounds['x']*768),round(bounds['y']*512)))
            outside=ImageStat.Stat(ImageChops.multiply(footprint,skin)).sum[0]
            total=max(1,ImageStat.Stat(footprint).sum[0])
            assert outside/total>.02,(profile,variant,index,'missing overlap over healthy margin')
            beyond=ImageStat.Stat(ImageChops.multiply(footprint,ImageChops.invert(permitted))).sum[0]
            assert beyond/total<.005,(profile,variant,index,'tissue extends beyond cut margin')
            for t in [0,.5,1]:
                point=plain(run(f'return SurvivorMedicine.P.debridementCutPoint({index},{t},{work})','debridement cut position')[1])
                x,y=round(point['x']*768),round(point['y']*512)
                assert skin.getpixel((x,y))>180,(profile,variant,index,t,'cut must follow outer margin')
                assert footprint.crop((x-3,y-3,x+4,y+4)).getextrema()[1]>128,(profile,variant,index,t,'cut must touch damaged tissue')
    run('addXp=SM_UI_OLD_XP','restore XP')
    joints=mod/'42/media/textures/ProcedureJoints'
    expected={f'{joint}_{variant}_{layer}.png' for joint in ['shoulder','hip','elbow','knee','wrist','ankle'] for variant in [1,2,3] for layer in ['fixed_tissue','moving_tissue','fixed','moving','front']}
    assert {p.name for p in joints.glob('*.png')}==expected
    for path in joints.glob('*.png'):
        image=rgba(path)
        assert image.size==(768,512) and image.mode=='RGBA' and image.getchannel('A').getpixel((0,0))==0
    for layer in ['fixed_tissue','moving_tissue','fixed','moving','front']:
        assert len({sha256((joints/f'{joint}_1_{layer}.png').read_bytes()).hexdigest() for joint in ['shoulder','hip','elbow','knee','wrist','ankle']})==6
    tray=rgba(mod/'42/media/textures/ProcedureTools/MedicalTray.png')
    assert tray.mode=='RGBA' and tray.size==(256,512) and tray.getchannel('A').getpixel((0,0))==0
    return checks
