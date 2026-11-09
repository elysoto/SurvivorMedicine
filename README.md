# Survivor Medicine

Wounds, surgery and recovery for Project Zomboid. Ongoing wound damage is handled through blood loss, wound infection and treatment, with automatic Quick care and optional Careful minigames.

[Features, mechanics and compatibility](mod/README.md) | [Workshop page preview](workshop-page/index.html)

## Repository layout

- `mod/` contains the installable mod: Lua, scripts, animations, models, textures and translations.
- `workshop-page/` contains the upload descriptions, local HTML preview and approved promotional media.
- `tests/` contains the maintained detached regression suite and its fixtures.

To install the local source, copy `mod/` into your Zomboid mods directory as `SurvivorMedicine`. The resulting folder should contain `42/`, `common/` and the mod documentation. Enable one copy and restart Project Zomboid after changes.

Version: v1.0.0. See the mod README for multiplayer validation and integration limits.

## Development

See [test setup and usage](tests/README.md). Local experiments, generated test
reports, backups and raw artwork remain outside the repository. The game and
Workshop mod source files are not included.

## License

Original code and its associated documentation are licensed under the
[MIT License](LICENSE). Artwork, audio, meshes, textures and third-party material
are outside that grant; see [asset licensing](ASSETS.md).
