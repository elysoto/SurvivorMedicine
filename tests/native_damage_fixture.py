"""Run detached PZ Java objects and the candidate Lua against the installed jar.

No running game, save, enabled-mod list, or installed source is changed. Unsafe
only constructs a minimal detached character fixture in this separate JVM.
Reflection below is a CONTROL experiment, not a shipped Lua implementation.
"""
from pathlib import Path
import hashlib
import io
import json
import os
import sys
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
from config import game_dir, CACHE
GAME = game_dir()
os.chdir(GAME)
import jpype
from lupa.lua51 import LuaRuntime

dll_handles = [os.add_dll_directory(str(GAME / "jre64/bin")),
               os.add_dll_directory(str(GAME))]
jpype.startJVM(str(GAME / "jre64/bin/server/jvm.dll"),
              "-Djava.awt.headless=true", "--enable-native-access=ALL-UNNAMED",
              classpath=[str(GAME)] + [str(p) for p in GAME.glob("*.jar")])
J = jpype.JClass
J("zombie.core.random.RandStandard").INSTANCE.init()
filesystem = J("zombie.ZomboidFileSystem").instance
filesystem.setCacheDir(str(CACHE / "damage-java-cache"))
filesystem.init()
Manager = J("zombie.Lua.LuaManager")
Manager.init()
unsafe_field = J("sun.misc.Unsafe").class_.getDeclaredField("theUnsafe")
unsafe_field.setAccessible(True)
unsafe = unsafe_field.get(None)
Character = J("zombie.characters.IsoGameCharacter")
Part = J("zombie.characters.BodyDamage.BodyPart")
PartType = J("zombie.characters.BodyDamage.BodyPartType")
Time = J("zombie.GameTime").getInstance()


def field(obj, owner, name, value):
    f = owner.class_.getDeclaredField(name)
    f.setAccessible(True)
    f.set(obj, value)


def character():
    c = unsafe.allocateInstance(J("zombie.characters.IsoPlayer").class_)
    field(c, Character, "cheats", J("zombie.characters.PlayerCheats")())
    field(c, Character, "characterTraits", J("zombie.characters.traits.CharacterTraits")())
    field(c, Character, "wornItems", J("zombie.characters.WornItems.WornItems")(
        J("zombie.characters.WornItems.BodyLocations").getGroup("Human")))
    c.setHealth(1.0)
    return c


def wound(covered=True, bullet=False, deep=True):
    p = Part(PartType.Hand_L, character())
    if deep:
        p.setDeepWoundTime(50.0)
    if bullet:
        p.setHaveBullet(True, 0)
    p.setBandaged(covered, 100.0)
    p.setBleedingTime(0.0)  # Avoid changing any character's general health.
    p.setAlcoholLevel(100.0)  # Keep fixture infection stochasticity out of this test.
    p.SetHealth(50.0)
    return p


lua = LuaRuntime(unpack_returned_tuples=True)
probe = lua.execute((HERE / "HODamageFeasibility.lua").read_text(encoding="utf-8"))
bind = lua.eval("function(fn) return function(self, ...) return fn(...) end end")


def proxy(p):
    t = lua.table()
    for name in ["bandaged", "stitched", "haveBullet", "getDeepWoundTime",
                 "getScratchTime", "getCutTime", "getBiteTime", "getBurnTime",
                 "getFractureTime", "isSplint", "getDamageScaler", "getHealth",
                 "AddHealth"]:
        t[name] = bind(getattr(p, name))
    return t
