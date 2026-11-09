# Artwork - Survivor Medicine v1.0.0

Buttons and treatment menus share item-icon mappings, using native instrument
icons and the mod's prepared-supply artwork. Direct pressure uses a hand icon.

Inventory artwork is in `42/media/textures/Item_SM_*.png`; the poster is in
`common/poster.png`. The visual style uses muted ivory, olive, steel and amber.
Original artwork includes generated images and code-drawn supply illustrations.

World-item textures are in `42/media/textures/WorldItems/SurvivorMedicine`.
Bundled world-item meshes are in `42/media/models_X/SurvivorMedicine`.
The Field Medical Pack has an oval cloth bundle, bindings and raised tool
and vial details. Other supplies use jar, vial, bottle, bandage, packet,
carton, syringe, cloth and book forms. Inventory icons match these forms.

The Health panel and Mini Health reference native anatomical masks, outlines
and wound overlays. The mod adds injury overlays and critical-state animation.

`ProcedureWindow.lua` draws procedure instruments, targets, thread, supports,
fluid and contamination feedback over textures in
`42/media/textures/ProcedureScenes`. These are clinical illustrations rather
than representations of the player's exact anatomy. Interactive drawing
positions follow the same normalized coordinates as the scoring logic.
Burn debridement uses paired damaged and cleaned illustrations in
`42/media/textures/ProcedureBurn`, selected by body region. Cuttable regions
and pointer targets share the geometry in `BurnCutting.lua`.
Regular-wound debridement uses a mottled tissue texture clipped to its
cuttable, irregular margins; removed fragments use the same texture in the tray.
Irrigation, abscess drainage, debridement and suturing share the views in
`42/media/textures/ProcedureBody`. Their aligned skin layers use the patient's
vanilla skin selection, while drapes, hair and the background retain their
original colors. Wound and treatment details are drawn above those layers.

The Workshop media directory contains procedure animations, still previews,
UI examples and item boards. `workshop-page/media-manifest.json` in the source
repository records the complete publication media inventory and hashes.
Some UI examples are actual in-game screenshots; procedure animations and
model boards are offline renders.

Asset licensing is separate from the original code's MIT license. See
`ASSETS.md` at the source repository root. That notice does not establish
redistribution permission for adapted third-party assets.
