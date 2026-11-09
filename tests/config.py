"""Locate the local game and keep generated test data outside release files."""
import os
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TESTS = ROOT / "tests"
CACHE = TESTS / ".cache"
CACHE.mkdir(parents=True, exist_ok=True)


def game_dir():
    configured = os.environ.get("PZ_GAME_DIR")
    if configured:
        candidates = [Path(configured).expanduser()]
    else:
        steam_roots = []
        if os.name == "nt":
            try:
                import winreg
                with winreg.OpenKey(winreg.HKEY_CURRENT_USER, r"Software\Valve\Steam") as key:
                    steam_roots.append(Path(winreg.QueryValueEx(key, "SteamPath")[0]))
            except OSError:
                pass
            steam_roots.append(Path(os.environ.get("PROGRAMFILES(X86)", "C:/Program Files (x86)")) / "Steam")
        else:
            steam_roots.extend([Path.home() / ".steam/steam", Path.home() / ".local/share/Steam"])
        libraries = list(steam_roots)
        for steam in steam_roots:
            manifest = steam / "steamapps/libraryfolders.vdf"
            if manifest.is_file():
                text = manifest.read_text(encoding="utf-8", errors="replace")
                libraries.extend(Path(p.replace("\\\\", "\\")) for p in re.findall(r'"path"\s+"([^"]+)"', text))
        candidates = [p / "steamapps/common/ProjectZomboid" for p in libraries]
    for path in candidates:
        if (path / "projectzomboid.jar").is_file() and (path / "media/lua").is_dir():
            return path.resolve()
    raise SystemExit("Project Zomboid not found. Set PZ_GAME_DIR to its installation folder.")


def workshop_dir(game):
    configured = os.environ.get("PZ_WORKSHOP_DIR")
    if configured:
        return Path(configured).expanduser().resolve()
    return game.parent.parent / "workshop/content/108600"


def atlas_metadata(game):
    """Read UI geometry from local packs rather than distributing game data."""
    from native_ui_pack import pages
    result = {}
    for path in sorted((game / "media/texturepacks").glob("UI*.pack")):
        for _, regions, _ in pages(path):
            for name, (x, y, width, height, ox, oy, ow, oh) in regions:
                if not name.startswith(("bps_", "male_", "female_")):
                    continue
                result[name] = dict(width=width, height=height, offsetX=ox, offsetY=oy,
                                    origWidth=ow, origHeight=oh)
    if not any(name.startswith("female_bandage_") for name in result):
        raise RuntimeError("Native body-part textures were not found in the installed UI packs")
    return result
