# Regression tests

These tests run the mod's Lua in the installed Project Zomboid Java/Kahlua
runtime using detached fixtures. They do not open the player's world or change
the installed mod. They were developed against the Windows Steam release of
Build 42.21; other platforms and game builds have not been verified.

Install a compatible 64-bit Python and the dependencies in a virtual environment:

```powershell
py -m venv .venv
.\.venv\Scripts\Activate.ps1
python -m pip install -r tests/requirements.txt
```

The suite discovers Steam libraries on Windows. If discovery fails, set the
game installation path explicitly. Set the Workshop path if its `108600`
content directory is in a different Steam library:

```powershell
$env:PZ_GAME_DIR = 'E:\SteamLibrary\steamapps\common\ProjectZomboid'
$env:PZ_WORKSHOP_DIR = 'E:\SteamLibrary\steamapps\workshop\content\108600'
python tests/validate_mod.py
python tests/native_bridge_probe.py
python tests/compensation_probe.py
```

Omit `PZ_WORKSHOP_DIR` to use the Workshop folder next to the game library.
Checks that need optional Workshop mods report a skip when their source files
are missing. A skip is not a compatibility pass. The suite may need updating
when the game or an optional mod changes.

The server test is separate. It starts a loopback dedicated server and two
protocol-simulated players in a **fresh test-only cache**, uses ports 17341
and 17342, and stops its processes afterward. It does not run full game clients:

```powershell
python tests/native_server_network_probe.py
```

Generated reports, UI draw calls, server worlds and logs are written under
`tests/.cache/`, which is ignored by Git. The validator returns a nonzero exit
code on failure. These checks do not replace live UI testing or a multiplayer
session with two full clients.
