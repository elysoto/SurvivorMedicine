def verify(J,Manager,run,root,mod):
    rows=run((root/'tests/dressing_material_checks.lua').read_text(encoding='utf-8'),'material-specific absorbency and cloth recovery')[1]
    checks=[]
    for i in range(1,rows.len()+1):
        row=rows.rawget(float(i));checks.append({'name':str(row.rawget('name')),'passed':bool(row.rawget('passed')),'error':str(row.rawget('error')) if row.rawget('error') else None})
    saved=Manager.env.rawget('SM_DRESSING_SAVE')
    buffer=J('java.nio.ByteBuffer').allocate(4096);saved.save(buffer);buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
    restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    assert restored.rawget('capacity')==2.5
    materials=restored.rawget('materials')
    assert materials.rawget('Base.Bandage')==1 and materials.rawget('Base.RippedSheets')==1
    checks.append({'name':'native save serialization preserves mixed dressing capacity and exact cloth receipt','passed':True})
    saved=Manager.env.rawget('SM_STABILIZATION_SAVE')
    buffer=J('java.nio.ByteBuffer').allocate(4096);saved.save(buffer);buffer.flip()
    restored=J('se.krka.kahlua.j2se.KahluaTableImpl')(J('java.util.HashMap')())
    restored.load(buffer,J('zombie.iso.IsoWorld').getWorldVersion())
    assert restored.rawget('Base.Bandage')==1 and restored.rawget('Base.RippedSheets')==1
    checks.append({'name':'native save serialization preserves stabilization cloth receipt','passed':True})
    return checks
