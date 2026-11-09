"""Real original-ID bottle creation, serialization and native pill actions."""
def verify(J, jpype, Manager, run, mod, game, fixture, field, Character):
    checks=[]
    def check(name,passed):
        assert passed,name
        checks.append({'name':name,'passed':True})
    sm=J('zombie.scripting.ScriptManager').instance
    mode=J('zombie.scripting.ScriptLoadMode').Init
    J('zombie.world.WorldDictionary').StartScriptLoading()
    sm.ParseScript(mode,'module Base {}')
    module=sm.getModule('Base')
    raw=(mod/'42/media/scripts/SurvivorMedicine_Antibiotics.txt').read_text(encoding='utf-8')
    body=raw[raw.index('    item Antibiotics'):raw.rindex('}')]
    script=J('zombie.scripting.objects.Item')();script.setModule(module)
    script.Load('Antibiotics',body);script.setRegistry_id(jpype.JShort(32))
    module.items.getScriptMap().put('Antibiotics',script);module.items.getScriptList().add(script)
    bottle=script.InstanceItem(None,True)
    bottle.setID(100001);bottle.setFavorite(True);bottle.setName('My medicine');bottle.setCustomName(True)
    bottle.setCurrentUses(6);bottle.getModData().rawset('OtherModNote','preserved')
    def save(item):
        buffer=J('java.nio.ByteBuffer').allocate(1024*1024)
        item.saveWithSize(buffer,False);buffer.flip();return buffer
    def load(buffer):
        return J('zombie.inventory.InventoryItem').loadItem(buffer,
            J('zombie.iso.IsoWorld').getWorldVersion(),True,script.InstanceItem(None,True))
    container=J('zombie.inventory.ItemContainer')();container.AddItem(bottle)
    player=fixture().getParentChar()
    field(player,Character,'stats',J('zombie.characters.Stats')())
    field(player,J('zombie.characters.IsoPlayer'),'attachedAnimals',J('java.util.ArrayList')())
    field(player,Character,'gameVariables',J('zombie.core.skinnedmodel.advancedanimation.AnimationVariableSource')())
    body_damage=J('zombie.characters.BodyDamage.BodyDamage')(player)
    field(player,Character,'bodyDamage',body_damage)
    J('zombie.characters.IsoPlayer').players[0]=player
    check('native medicine actor is a local player',player.isLocalPlayer())
    Manager.env.rawset('SM_ITEM_PLAYER',player);Manager.env.rawset('SM_ITEM_BOTTLE',bottle)
    run('SurvivorMedicine.enabled=true','enable native medicine fixture')
    check('native use bar reflects six of ten doses',abs(bottle.getCurrentUsesFloat()-.6)<1e-6)
    check('bottle has native consumable tag and dose callback',
          bottle.hasTag(J('zombie.scripting.objects.ItemTag').CONSUMABLE)
          and bottle.getOnEat()=='SurvivorMedicine.onAntibioticPill')
    fresh=J('zombie.inventory.InventoryItemFactory').CreateItem('Base.Antibiotics')
    check('native factory fills fresh original-ID bottles with ten pills',
          fresh.getFullType()=='Base.Antibiotics' and fresh.getCurrentUses()==10)
    check('bottle visual assets are assigned in shipping item script',
          'Icon = SM_Antibiotics,' in body and 'StaticModel = SM_Antibiotics,' in body
          and 'WorldStaticModel = SM_Antibiotics,' in body)
    restored=load(save(bottle))
    check('native save/reload retains six doses, ID, custom label, favorite and other mod data',
          restored is not None and restored.getCurrentUses()==6 and restored.getID()==100001
          and restored.isFavorite() and restored.getName()=='My medicine'
          and restored.getModData().rawget('OtherModNote')=='preserved')
    last=script.InstanceItem(None,True);last.setCurrentUses(1)
    check('native last-pill save/reload retains one dose',load(save(last)).getCurrentUses()==1)
    container.AddItem(fresh);Manager.env.rawset('SM_OVERRIDE_BOTTLE',fresh)
    run("""local M=SurvivorMedicine;local p=SM_ITEM_PLAYER;local b=SM_OVERRIDE_BOTTLE
        local previous=M.medicineDefinitions['Base.Antibiotics'];local s=M.state(p);s.doses={}
        M.registerMedicine('Base.Antibiotics',25)
        p:getBodyDamage():JustTookPill(b)
        assert(b:getCurrentUses()==9 and #s.doses==1 and s.doses[1].strength==.5)
        M.registerMedicine('Base.Antibiotics',0)
        p:getBodyDamage():JustTookPill(b)
        assert(b:getCurrentUses()==8 and #s.doses==1)
        M.medicineDefinitions['Base.Antibiotics']=previous
        """,'native direct pill callback respects configured power and explicit exclusion')
    check('direct native antibiotic callback consumes once and respects power/exclusion',True)
    run('''local p=SM_ITEM_PLAYER; local b=SM_ITEM_BOTTLE; local M=SurvivorMedicine
        local s=M.state(p); s.doses={}
        p:getBodyDamage():JustTookPill(b)
        assert(b:getCurrentUses()==5)
        assert(select(2,M.antibioticStrength(s,M.now()))==M.now()+720)
        ''','native JustTookPill callback consumes one and applies twelve hours')
    check('native JustTookPill consumes exactly one and applies twelve hours',True)
    base=(game/'media/lua/shared/ISBaseObject.lua').read_text(encoding='utf-8-sig')
    run(base,'native ISBaseObject')
    for filename in ['ISBaseTimedAction','ISTakePillAction','ISEatFoodAction']:
        source=(game/f'media/lua/shared/TimedActions/{filename}.lua').read_text(encoding='utf-8-sig')
        source='\n'.join(line for line in source.splitlines() if not line.strip().startswith('require '))
        run(source,'native '+filename)
    source=(mod/'42/media/lua/shared/SurvivorMedicine/MedicineActions.lua').read_text(encoding='utf-8')
    pills=source[source.index('local pillComplete='):source.rindex('return M')]
    run('local M=SurvivorMedicine\n'+pills,'shipping native pill action hook')
    run('''local M=SurvivorMedicine; local p=SM_ITEM_PLAYER; local b=SM_ITEM_BOTTLE
        M.state(p).doses={}
        local a=ISTakePillAction:new(p,b)
        assert(a:complete() and b:getCurrentUses()==4)
        assert(a:complete() and b:getCurrentUses()==4)
        ''','native pill action idempotence')
    check('standard pill action cannot consume twice on duplicate completion',True)
    for remaining in [3,2,1,0]:
        run('SurvivorMedicine.state(SM_ITEM_PLAYER).doses={}','space fixture doses')
        body_damage.JustTookPill(bottle)
        check('native pill consumption remaining '+str(remaining),bottle.getCurrentUses()==remaining)
    check('native last-pill consumption removes the bottle',not container.contains(bottle))
    run('''local a=ISTakePillAction:new(SM_ITEM_PLAYER,SM_ITEM_BOTTLE)
        assert(not a:complete())''','empty bottle cannot grant another dose')
    check('completed empty bottle cannot be reused through pill action',True)
    return checks
