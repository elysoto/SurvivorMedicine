# Survivor Medicine â€” Workshop upload

The local page preview is `index.html`. It includes minigames, Mini Health animation, UI examples, inventory items and textured model examples. Every image links to its full-size file.

## Prepared files

- `description.bbcode.txt`: full text-only Workshop description, ready to paste.
- `description-media.template.bbcode.txt`: shorter page that embeds six images (Health tab, blood-loss tooltip, treatment menus, Mini Health figure, new items and bleeding survival tables). The minigame GIFs are not embedded; upload them to the Workshop gallery.
- `media/`: 12 minigame GIFs and the image boards. `media-manifest.json` records sizes and hashes.
- `media-urls.json` and `embed_media.py`: assemble the final illustrated description after your media has public URLs.
- `preview.png` in the Workshop upload folder: static primary preview. The mod's original poster remains unchanged.

## Upload the mod

1. In PZ, open Workshop > Create/Update and select **SurvivorMedicine**. The prepared folder is `<Zomboid user directory>/Workshop/SurvivorMedicine`.
2. Review title, tags and text. Visibility starts **Private** for review. There is no published Workshop ID yet; the uploader creates it on the first successful upload.
3. Upload when you are ready. Avoid enabling both your local and Workshop copy.

No Workshop item was created or published by this preparation task.

## Add the illustrated page

1. Upload the files in `media/` using your item's image controls or an image host that supplies direct public image URLs. Keep the GIF originals animated. If a preview service converts a GIF to a still image, use the original animated image's direct URL for the description.
2. Fill each value in `media-urls.json` with that file's direct HTTPS image URL. The keys match the exact filenames.
3. Run `python embed_media.py media-urls.json`. It creates `description-with-media.bbcode.txt`; paste that into the Workshop description editor. To also update the local uploader file, pass `--workshop-file "<Zomboid user directory>/Workshop/SurvivorMedicine/workshop.txt"`.
4. Review the Steam preview and save the page. The six selected images are embedded; upload the minigame GIFs separately to the gallery.

The image template is deliberately shorter than the text-only description to leave room for real uploaded URLs. The assembler refuses an oversized description. It does not contact Steam, upload media or publish changes. Steam documents the description API and its size constraint at https://partner.steamgames.com/doc/api/ISteamUGC#SetItemDescription.

## Gallery uploads

Embedded images count toward the 8,000-byte description limit (about 170 bytes each). Upload these to the Workshop item gallery instead, in this order: `suturing.gif`, `fragment-extraction.gif`, `bleeding-control.gif`, `debridement.gif`, `burn-debridement.gif`, `tissue-repair.gif`, `joint-reduction.gif`, `fracture-alignment.gif`, `irrigation.gif`, `abscess-drainage.gif`, `colony-isolation.gif`, `batch-assay.gif`, `world-items.png`.

## What the visuals represent

Three images (`health-panel-ingame.png`, `blood-loss-tooltip.png`, `mini-health-figure.png`) are real in-game screenshots; `treatment-menus.png` is rendered from the current menu builders. The rest remain offline renders as described below. The illustrated description embeds the real Health screenshot instead of the offline Health render.

All 12 minigame animations were refreshed from current Lua drawing code and scripted inputs in a detached PZ Java/Kahlua VM; their fixtures complete procedure checkpoints. Health examples use the mod's actual layout and drawing code. Context-menu entries come from the actual builders; their native-style image chrome is approximated. World-item views are offline textured mesh renders. These are not recordings/screenshots from a running world.

Minigame GIFs were decoded and checked for multiple frames and looping. Captured text layouts report no out-of-window text. The scripted captures exercise treatment checkpoints, but do not cover every wound profile or replace live gameplay testing.

The focused native wound, damage-compensation and isolated dedicated-server probes passed. The server probe used two simulated players, not full game clients. The updated broader development suite passed 758 checks; it covers current cutaway extraction, procedure UI, dressing behavior and the installed Proper Vehicle Injuries 42.21 collision handler. No live UI test was performed and no game world or save selection was modified.

The upload folder contains the current staged mod files. Full multiplayer gameplay and third-party interactions still need live verification.


## Description size check

Steam permits an 8,000-byte Workshop description. Keep the final UTF-8 payload below that limit, including BBCode, links and newlines. The text-only copy is 7907 bytes. The illustrated template fits six 300-character URLs below the limit; longer real URLs are checked by embed_media.py and may require shorter copy. Check the assembled upload text, not the rendered HTML or the whole workshop.txt file. No live UI test is required by this packaging step.

## Bleeding survival tables

`media/bleeding-survival-tables.png` contains all three comparison tables. The illustrated description embeds this image; the text-only version uses native Steam tables. Fill its URL in `media-urls.json` alongside the existing images. Times are world-clock hours:minutes and use the assumptions printed with the tables.
