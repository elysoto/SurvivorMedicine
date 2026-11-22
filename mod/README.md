# Survivor Medicine v1.0.0

Medical overhaul for Project Zomboid Build 42.21.0, with single-player and
server-backed multiplayer self-care and cooperative treatment. Mod ID: `SurvivorMedicine`. Version remains v1.0.0 until explicitly changed.

## Installation and scope

Restart Project Zomboid after installing or updating. Enable Survivor Medicine
on an isolated test world before using it in a valued save. The development
installation does not change original saves, Workshop files, or mod selections.

The mod owns wound recovery, blood loss, red-cell recovery, contamination,
wound infection, sepsis and treatment. Native wound timers and fractures remain
active so the game's movement, combat, animation and pain effects can use them.
The mod conservatively compensates estimated ongoing native wound damage and
unsplinted fracture damage at rest. It preserves acute hits and leaves fracture
damage during use; uncertain updates may retain a small amount of native damage.
There is no health floor, godmode or periodic full heal. Antibiotics do not cure
zombification.

Vanilla exposes a single deep-wound timer and retained-bullet flag per body
part. If another penetrating wound occurs while a bullet remains in that part,
the available state may not distinguish a second gunshot from another deep
wound, and the new injury can be classified as a gunshot.

In multiplayer, examine another player through the native Medical Check / Health
interface. The same injury buttons, treatment menus and optional Careful minigames
work on that patient. Medicines uses the treating player's inventory and can
administer medicine to the patient. First Aid skill and supplies belong to the
doctor; injury effects belong to the patient.

Single-player and multiplayer share treatment ownership and cleanup. Holding
pressure affects the patient being treated; stopping that action releases only
its pressure. Receiving care does not replace the action a character performs
on somebody else, and delayed cleanup cannot clear a newer treatment.
Cooperative care checks that the patient is alive, nearby and stationary. Quick
completion rechecks these conditions before paying supplies; already completed
Careful work remains saved when care is interrupted, except that new
debridement procedures restart their cuts. Single-player production
follows B42's perform-before-complete lifecycle, with cancellation kept separate
from presentation cleanup so Quick jobs can finish and spend supplies once.
Direct pressure is indefinite. Toggle-off and handoffs retire the actual native
hold as well as its Lua owner, preserving queued activities. Retired callbacks
cannot reset a newer queue. Local updates reconcile orphaned pressure actions
so an off toggle cannot leave a native hold blocking clothing or other work.

NPC treatment remains outside the scope. Bandits' NPC health is not converted
into Survivor Medicine injuries.

Hover over treatment-menu actions to see their purpose, limitations and selected
supplies. Choose **Bandage**, **Pressure bandage** or **Pack wound**, then the material.
Adhesive bandages are a weaker choice under Bandage; they cannot supply packing
or pressure bandages. Material choices retain the existing one-item Bandage and
two-item compression/packing requirements. Mixed supplies remain available when
a complete automatic selection uses different materials. Selecting a named
material never silently substitutes another type. Tooltips distinguish bandages, compression, packing,
and tourniquets, and show quantities, fluid volumes,
individual uses and tools kept after treatment. Supply previews follow the same
planner as execution, including Field Medical Pack preference and supplies
already spent on completed Careful steps. Execution checks inventory again.

Dressing absorbency is additive: rags provide 1.0 capacity per piece, bandages
(including alcohol/dirty variants) 1.5, and prepared pressure pads 2.0. A pressure
bandage made from two rags has capacity 2.0; mixed bandage/rag 2.5; two bandages
3.0. This changes saturation speed, not initial compression. At the same blood
flow, two bandages last 50% longer than two rags. Other dressing materials retain
the default capacity of 1.0 per piece. Mixed cleanliness takes the lowest value;
every dressing piece must be sterile for the application to be sterile.

Removing or replacing an ordinary/pressure bandage rolls recovery separately
for each piece: bandages have a 75% chance to return as dirty bandages, and ripped
sheets a 50% chance to return as dirty ripped sheets. Disinfected variants use
the same chances. Unrecovered pieces are discarded. No sterility is retained.
Packing gauze, adhesive bandages and
prepared disposable dressings are discarded. Supplies used for other procedures
are not refunded. Receipts and capacity are saved with the wound and Careful
work; only recorded supplies are returned, never inferred from a display label.

Optional **Include blood loss in reported health** is off by default. When
enabled, Lua `BodyDamage:getHealth()` and `getOverallBodyHealth()` report the
lower of native health and blood percentage for Survivor Medicine players.
Stored health, damage, healing and blood are unchanged. Our own health/blood
readouts remain separate. Java readers and other health sources can bypass this
projection; a healing mod may interpret low reported blood as missing health.

## Multiplayer operation and current validation

Install the same SurvivorMedicine build on the server and every client, then
restart them. The mod ID is unchanged. Multiplayer is no longer disabled at
startup; single-player still uses its existing local treatment path.

- The server owns medical progression, blood, infection, doses, treatment results
  and saved procedure checkpoints. Clients render the interface and minigames.
- The server observes native injuries and owns damage compensation. Clients
  report unresolved local injuries through an acknowledged outbox; matching
  server echoes are deduplicated and out-of-order reports are retained. A heal
  invalidates older reports for the affected body part. Immediate hits remain.
- The server checks treatment stage, distance, movement, supplies, Quick duration
  and checkpoint sequence. Supplies are spent from the doctor's inventory,
  including nested containers. Retried completions cannot spend them twice.
- A body-region lock prevents overlapping treatment of related wounds. Direct
  pressure lasts only while its session remains active. Self-pressure permits
  walking; running, sprinting, aiming, attacking, disconnecting or a lost heartbeat
  interrupts it. Treating another person still requires staying in place. Paid Careful
  checkpoints remain; unopened/unfinished steps do not complete themselves.
- Reconnects restore the same character's medical state without charging offline
  progression. A new character gets a new state. UI preferences stay client-side.
- Server medical data is stored under Global ModData `SurvivorMedicine.Players`.
  This is an added namespace, not a required correction to an existing save schema.
  Player ModData transmissions from other mods cannot overwrite that authority.
- Culture work, supply preparation and medicine administration use server
  transactions. Growth runs on the server for carried and tracked loaded items.

Validation includes real Kahlua server/client command tests with independent
player fixtures and an isolated dedicated-server startup/shutdown. Two real
clients have not yet been connected for a live gameplay trial. Test combat,
medicine, surgery, reconnects and interruptions before adopting it on a valued
multiplayer world.

The compatible-mod list below describes the existing single-player integrations.
It does not certify those combinations in multiplayer. The Only Cure+ surgical
adapter remains a single-player integration. Registered external wound-timer,
infection, burn-wash and herbal-compress adjustments have multiplayer transport, but complete third-party
mod interactions have not been verified in multiplayer.

## Health interface

Press H to open the enhanced native Health tab. The original character tabs,
Fitness entry point and native anatomy size remain. Medicines beside Fitness
opens carried medicines; it is not a second health or surgery window.

Injured regions expand into wound details. Typical order:

- Wound name as a heading.
- Indented wound findings, bleeding, healing and active Antiseptic protection.
- Bandage condition (Clean or Dirty, plus Saturated or Loose when applicable).
- Available treatment buttons.

A serviceable dressing and active Antiseptic are light green; compromised
dressings and infection warnings are amber; bleeding uses shades of red; foreign
material is lavender. Green means treatment/protection is present, not that the
injury is healed. Inflammation and infection findings stay with their wound; the
body-part tooltip also identifies the dressing type.

Antiseptic belongs to the wound. Its remaining duration is not printed in the
status list. Foreign
material and Unknown are short labels. New wounds do not display a default
Healing phase; recovery text appears after meaningful healing. There are no
Treatment Needed, completed-stage or interrupted-stage summary lines.

Pressure holds direct pressure; it can still be useful on a bleeding dressed
wound. Stitch closes a suitable laceration; a bandage alone does not close it.
Bandage offers dressing choices; Change appears when replacement is needed.
Button tooltips contain the full description. Right-click supplies procedure
and material choices; completed examination and inappropriate stages are hidden.

Overall status describes blood loss and anemia without numeric reserves. The
Sepsis: need antibiotics warning stays on one line at normal font size, with
only the necessary extra panel width. The green Antibiotics status appears
only while a medicine dose is active and disappears when it expires. Infection
warnings are independent of whether medicine has been taken.

Collapsed body parts show only their name/caret: white without bleeding,
progressively brighter red as bleeding increases. Open a body part to see its
injuries, muscle strain and other statuses. The native
body renderer preserves muscle-strain highlights beneath custom overlays. The
Health window preserves its original baseline dimensions, keeps a fixed height,
and scrolls overflowing content. The bottom-right grip adjusts height manually;
the adjacent reset button restores the original height. Actions fill two
slots per row, and condition rows use compact spacing.
Body-part entries list wounds, native muscle strain and clinical findings as peer
bullets. Bandaged sits below the conditions; expanding it shows dressing type
and condition. Muscle strain appears once per region, independent of the dressing.

## Mini Health

One transparent Mini Health widget uses 4x-resolution vector-based body artwork
with native anatomical hit masks. It provides injury,
dressing, retained-material and support overlays, plus blood/red-cell bars.
Critical overlays pulse red, infection is yellow/amber and orthopedic support
uses its own accent. Hovering a body part shows that part's disclosed findings;
hovering the reserve bars shows overall statistics. Left-click a body part for
its treatment menu; double-click opens the main Health panel at that region.
Hover over the widget and click its top-left gear for display settings.
Display settings are available only from the gear button. Left- and right-clicking
anatomy open treatment choices. Size offers Tiny, Small, Medium, Large, XL, XXL and XXXL. Their body
heights are 140, 180, 220, 260, 320, 400 and 480 pixels. Large is the default
(previously Medium). Pre-release Mini Health preferences reset to the new default;
new size selections and positions are saved normally.

The integrated widget suppresses Mini Health Plus's display while enabled,
without changing its saved options. Turning our widget off restores its normal
visibility lifecycle.

## Injuries and recovery

Eighteen injury types cover cuts, scratches, bites, deep wounds, gunshots,
burns, fractures, dislocations, sprains, avulsion, internal injuries, joint and
nerve injuries, bruising, concussion, frostbite, necrosis and infestation.
Retained bullets/glass are independent of repair and do not automatically
create infection. Known internal injuries and retained material require
examination before their diagnostic treatment options appear.

Blood volume and red cells recover separately. At default settings, red cells
regenerate 12.5 percentage points per 24 hours before infection/sepsis penalties;
the Blood Recovery sandbox multiplier scales this rate. Ongoing bleeding reduces both;
restoring volume does not instantly remove anemia. Recovery settings are
independent from bleeding severity. Rest and sleep do not become exertion
merely because the character carries too much. Overloaded movement, running,
attacking, jumping and fence climbing can strain injuries. Regional exertion
mechanics remain deferred.

Repair and closure keep their own saved surgical grades. A good bandage,
antiseptic or poultice cannot overwrite poor surgery's healing/reopening grade.
Reworking a poor deep repair unlocks repair again; only actual repair/closure
can replace the corresponding grade. Ordinary native-imported wounds without
recorded surgical grades use their general wound quality.
Tissue repair fixes deeper structures; closure stitches the skin edges. Grades
below 40% show separate Tissue repair needs review / Stitches need review
warnings. Correcting one does not hide poor work in the other. These warnings
come from current saved grades and disappear when corrected or the injury fully
heals and is removed. Poor work slows healing; it does not permanently block it.

## Bleeding and dressings

Each body part has one wound of each type; another wound of the same type worsens
the existing one. Different wound types can coexist with a fracture. Each open
wound needs its own dressing and tracks its condition and supplies separately.
Treating or removing one dressing leaves the others in place. Vanilla exposes
only one bandage flag per body part, so it reports a part as bandaged once all
its open wounds are covered. Surgical progress belongs to each wound.

At default settings, dressing capacity subtracts blood points per minute:
ordinary 0.05, pressure 0.2, packing 0.4. Continuous held pressure adds 0.3 on
one wound, including over a dressing. Neck location scales bleeding by 2.0;
torso by 1.5. Head scales by 1.75, groin by 1.25 and limbs by 1.0. Surgery, clotting and
tissue recovery still reduce the underlying flow. No external treatment controls
internal bleeding.

Deep limb wounds, gunshots and avulsions impose native muscle strain as an
injury burden: respectively 10, 25 and 30 points at severity 1 before healing.
The contribution scales with severity and remaining injury progress, adding
across wounds up to the existing 40-point injury cap per body region. It stays
present while the injury persists and decreases as it heals. Exercise and
post-tourniquet strain remain separate native contributions. Surface wounds and
non-limb gunshots do not gain this additional muscle-strain penalty.

An active tourniquet also builds native muscle strain on its body region:
one point per minute, capped at 100. The floor is applied once per region,
regardless of wound count, and preserves existing exercise/injury strain.
Removing it stops the buildup; accumulated strain recovers through vanilla's
normal stiffness recovery. Recognized external TOC tourniquets follow this too.

Tourniquets are saved independently per body region. A secure device reduces
that region's external bleeding by 90%, including wounds added later. It stops
new clot formation without erasing existing clots. Releasing it preserves wound
dressings. Existing development-save tourniquet dressings are converted once
when their independent device storage is initialized; ordinary wound data is
unchanged. Prolonged use causes numbness and can damage nerves.

Base bleeding is 0.4 for deep wounds and 0.75 for gunshots and avulsions before
location and severity. Clotting builds a fixed bleeding reduction of 0.001 per
minute, applied alongside dressing and held-pressure capacity. There is no flow
cutoff: a small wound seals sooner because it needs less total reduction.
Clotting runs at full speed at 50% blood or above; below that, its speed is blood
divided by 50, with a 25% minimum. Exertion halves clot growth for major wounds;
scratches and lacerations clot normally. Tourniquets pause new clotting and preserve existing clots; internal bleeding
does not clot. Infection still slows tissue/red-cell recovery, not clot formation
or existing clot strength. Existing wound records and clots remain usable without
a save migration; the new base rates apply to newly created wounds.
Blood recovery is shared by the patient, not multiplied by wound count.
Below 25% blood, health damage accelerates as 10 * ((25 - blood) / 25)^3 per
minute, reaching 10 at zero blood. This replaces the old linear damage curve.

Bleeding and dressing saturation continue during sleep. If blood is below 50%
and current bleeding exceeds blood-volume recovery, the character wakes through
the native wake-up system. This also interrupts attempts to sleep while already
in that state. Saturated dressings alone do not wake a character whose bleeding
is controlled. Waking neither restores blood nor maintains dressings.

Direct pressure is continuous care on one wound. Before starting, the option
says Apply pressure; while held it says Holding pressure. Walking during self-care
is permitted except for lower legs and feet, which require kneeling. Running,
sprinting, aiming or another queued action releases it. No lasting pressure buff
remains. Pressure is optional before bandaging or ordinary closure; major surgery
retains its prerequisites. Covered surgical and cleaning procedures remain
visible in their normal Quick/Careful menus. Selecting one queues the required
cast removal and wound-dressing removal, then the chosen treatment. Casts are
removed through their own tracked supported injury, even when it differs from
the surgical wound. Cutting a cast off spends it.

The entire preparation is checked for skills, mode and supplies before removal
starts, including a cutting tool for casts. Each step uses its normal timed
action and remains interruptible. The next step waits for physical completion
and rechecks live state/supplies. Cancelling prevents subsequent treatment;
completed removal stays completed. The procedure itself cannot execute through
coverings, including server and native-action execution. Tooltips list the
removal steps and their tools. Vessel-control dressings and abscess packing
are removed automatically before a selected subsequent invasive/irrigation step.


Dirty dressings increase contamination risk. A fully clean dressing reaches the dirty
threshold after about three days at rest, or one day of sustained strenuous activity.
Saturation tracks blood separately and does not itself make the dressing dirty.
Saturation above 80% and looseness reduce available bleeding-control capacity; neither can make bleeding worse than
leaving the wound uncovered or erase an established clot. Saturation follows
actual blood flow, and exertion loosens dressings during early recovery.

Vanilla readers receive one conservative regional bandage summary: a remaining
exposed open wound keeps the region unbandaged for native treatment eligibility.
Vanilla bandage actions cover one uncovered wound per application; native
whole-region removal removes all wound dressings, while our menus remove one.
Tourniquets remain independent of both removal routes. Native medical clocks stay
cleared, preventing duplicate vanilla injury damage. Server state includes wound
IDs and regional devices through the existing snapshot/save protocol.

## Cleaning, infection and support

Clean wound groups Wash, Irrigate and Disinfect. Washing with water or soap is
for scratches, abrasions and lacerations. Deep punctures, bites, gunshots,
avulsions and opened cavities use irrigation, with automatic and Careful choices.
Burns have a Clean burn action. Irrigation and burn cleaning use fluid but do
not consume or apply a dressing. Surface washing spends 0.25 L clean carried
water and, when selected, one soap use. Herbal applications have their own
Apply poultice menu.

After examination, Dirty wound identifies a cleaning need; the suggested button
says Wash, Irrigate or Clean burn. An opened unclean cavity also needs irrigation.
Disinfection cannot substitute for required deep irrigation, even if it reduces
the dirt/germ level. Required cleaning must be completed before closing a wound.
Remove covering dressings/casts before access; closed wounds may need reopening.
Wash, Irrigate and Clean burn appear only when cleaning is needed. Disinfection
is available only when Antiseptic protection is absent or expired.
Physical cleaning grants no Antiseptic protection and preserves any protection
already supplied by alcohol or iodine. Bullets/glass, abscesses and dead tissue
remain separate problems requiring their own treatments.

Careful minigames briefly show the saved step quality as Excellent, Good, Fair
or Poor, with a matching color. The final result shows the overall average for
about 2.6 seconds without spending supplies again. Hover Preparation for the
starting-quality explanation: First Aid, wound cleanliness, equipment, lighting,
posture and active pain relief contribute. Supply cleanliness and tool sterility
are tracked separately; performance and mistakes modify the final quality.

Careful irrigation has one set of individually varied grit, splinters and fibers.
Move the nozzle freely over debris while holding left mouse or Space to rinse. Every piece
inside the spray footprint moves left, matching the nozzle, and clears once
outside. Sweep between pieces without clicking or choosing an angle. Keep the
pressure gauge green; release the held controls to lower pressure. Either input
keeps rinsing active while held; releasing one does not cancel the other. First Aid slows pressure
buildup and widens its safe band. Excess pressure causes modest local trauma
and lowers quality. There are no repeat dirt waves.

Timing bars use a steady two-second round trip. Higher First Aid widens the
successful timing zones, and per-frame advancement is bounded to avoid jumps
after slow frames. Bleeding control frames the active wound and tool targets.

Space-based procedures temporarily suppress the treating player's native
hand-to-hand input so a timing press or irrigation hold cannot also shove and
cancel treatment. Closing restores the previous permission after Space is
released. Movement and Escape still interrupt care.

Native character washing helps only eligible exposed regions actually washed,
using clean water and the native resource consumption. This does not imply
support for other mods' independent bathing/healing systems.

Alcohol and iodine reduce contamination and protect for 3 and 6 hours
respectively. Alcohol causes more temporary soreness. Protection slows new
contamination/infection growth; it does not remove dead tissue or an abscess.
Plantain supports recovery, garlic helps uncomplicated local infection, and
comfrey supports fracture recovery through vanilla's comfrey factor. Other
topical effects last 12 hours, refresh rather than stack, and do not provide
systemic antibiotic coverage.

Inflamed is the early infection-meter warning, not a separate simulation of
normal healing inflammation. Infection and Spreading infection indicate more
advanced local problems. Deep contaminated infections can develop abscesses
and necrosis. Drainage opens an abscess and leaves packing; irrigate the cavity
before closure. Debridement removes dead tissue. Persistent sources can defeat
antibiotics until the source is treated. Sepsis requires systemic treatment.

Fractures use the native fracture timer, movement and combat effects, healing,
and unsplinted damage. Stabilize a limb fracture with one cloth on a hand,
forearm or foot, or two on an upper arm, thigh or shin. This is minimal native
support: it stops unsplinted fracture damage but heals at the untreated rate.
Elastic support treats sprains. Slings support arm injuries but do not replace
rigid fracture support. Splints and improvised supports retain their selected
material and alignment quality. Casts require a suitably aligned rigid splint
and no active open wound on that region; application returns the old support.
For native fractures a cast doubles the existing splint's healing factor,
preserving the original factor even when another person applies the cast.
New rigid splints use factor `0.25 + 0.25 × First Aid`; cloth stabilization
remains at 0.1. Existing applied supports retain their saved native factor.
Cutting a cast off spends it. Other support removal returns reusable materials.

## Adhesive bandages and optional skill requirements

Vanilla adhesive bandages (`Base.Bandaid`) are a separate lightweight dressing,
available on any external wound. At full integrity they reduce the bleeding
rate by 0.025, versus 0.05 for a bandage, 0.2 for a pressure bandage
and 0.4 for packing. They cannot supply bulk dressings, packing, tourniquets or
surgical gauze. Like other dressings, saturation and loosening weaken control.
Their absorbency capacity follows the same rule as other dressings.

`Require First Aid levels` is off by default. When enabled, the treating
character needs the configured level for both Quick and Careful treatment.
Unavailable actions remain visible with the required level. Each threshold
can be configured from 0 to 10; 0 disables that individual requirement.

| Treatment | Default minimum First Aid |
|---|---:|
| Wound packing | 2 |
| Fragment extraction | 2 |
| Joint reduction | 2 |
| Suturing | 2 |
| Abscess drainage | 3 |
| Debridement | 3 |
| Surgical bleeding control | 3 |
| Tissue repair | 4 |

Examination, bandages, pressure bandages, direct pressure, tourniquets,
cleaning and removal remain accessible without a skill requirement. Clinical
prerequisites and supplies still apply. Requirements are checked again before
Quick completion or a Careful checkpoint, including native actions and server
execution; they cannot be bypassed by changing treatment mode.

## Quick and Careful procedures

Quick procedures are automatic timed actions. The major-surgery stages total a
44.5-second baseline before skill and duration modifiers. Most Quick treatment
and medical preparation times divide by `1 + 0.3 * First Aid`: level 10 takes
one quarter of the level-0 time. Ordinary and adhesive bandages instead use
vanilla's 2.5-second timing at level 0 and approximately 1.67 seconds at level
10. Alcohol wound disinfection starts at 5 seconds
and takes 1.25 seconds at level 10; the Field Medical Pack bonus applies separately
after skill scaling (0.9375 seconds at level 10). Careful procedures have
no procedure countdown: they take as long as the player needs to complete the
interactive work while the world remains active at 1x. First Aid, preparation,
lighting, pain and relevant tools affect preparation/precision.

Quick self-care allows walking while holding direct pressure, applying an
adhesive bandage, ordinary or pressure bandage, applying/releasing a tourniquet,
or removing a dressing. Lower-leg/foot work requires kneeling and stays
stationary. Packing, Careful procedures and treating somebody else require
standing still. Running or aiming interrupts care. Starting another treatment,
equipping/eating or a valid inventory transfer releases held pressure before
the new action. Pressure returns to the same wound after the whole queue
finishes, including clothing changes and medical-pack returns, if the wound
still bleeds. There is no pressure benefit while hands are busy. Opening
inventory/menus and rejected/no-op transfers do not release it.

Pressure is a toggle: click to start, Release to stop, or Cancel while waiting
to return. Esc or cancelling the queue also cancels the return. Running,
sprinting, aiming, combat, sleep and driving cancel it; healed/nonbleeding
wounds and unavailable patients are not resumed. Lower-leg/foot care cannot
resume while walking. Return requests are transient and are not saved.

Closing a procedure board or
pressing Escape stops it. Completed checkpoints, grades and spent supplies stay
saved; continuation does not charge them twice. New debridement procedures use one final
checkpoint: interrupted cuts restart, while pain or bleeding from a mistake
still affects the patient. Older partially completed procedures keep their saved
checkpoints. Switching unfinished work to
Quick completes only the remaining portion. Native completion callbacks cannot
double-apply treatment or spend another set of supplies.

Careful games cover bleeding control, extraction,
debridement, tissue repair, closure, irrigation, abscess drainage, reduction,
fracture alignment, colony isolation and batch assay. Careful debridement
uses region-specific illustrations: trace tissue edges in any order, and shared
cuts count for both pieces. First Aid steadies the blade; cutting healthy skin
causes pain and light bleeding. Instruments,
wound profiles, stitch locations and orthopedic scenes match the procedure.
Joint reduction has shoulder, elbow, wrist, hip, knee and ankle variants.
Extraction uses a layered cutaway and a dashed channel for controlled insertion
and withdrawal. Bleeding control reuses one regular or forged
forceps and secures each vessel with a stitch. Suturing draws thread and the
actual needle type. Completed physical work accumulates visibly.

## Medicines and supply preparation

Base.Antibiotics keeps its original item ID, native bottle and use bar. New
bottles contain 10 pills. A whole pill provides full treatment strength for
12 hours. Native consumption and save/reload use the engine's remaining uses.

Items exposing ReduceInfectionPower are recognized generically: power 50 is
full strength; a positive whole dose has a default 10% minimum strength. Apply
that minimum before fractional consumption. Ten whole minimum-strength remedies
reach 100%; a tenth of one contributes 1%. Contributions expire independently
after 12 hours and the sum caps at full strength. Weak doses do not refresh
strong ones. Continuing infection sources can counteract treatment, so there
is no fixed number of pills that cures every septic case.

Callback-only medicines can be learned when their native infection-reduction
effect is observed during actual consumption. Explicit registrations and
full-ID sandbox overrides support exceptional items. Names are not used to
infer whether a medicine is an antibiotic. Other mods' custom injection or
infusion actions need review if they bypass the observed pill/food routes.

Used reusable tools and dressings require washing before disinfection. Dirty
bandage IDs are recognized independently of language. Saved preparation after
washing takes precedence over the original item ID. Disinfect > With alcohol
and Disinfect > With hot water produce the same Disinfected state and preparation
benefit; heat does not create a separate higher tier. A tool reused on the same wound does
not repeatedly count its own contact as cross-contamination. Preparation belongs
to each tool or dressing and is preserved when items move between containers.

A needle can be made at a crafting surface from one paperclip and one retained
hammer/club hammer, file or whetstone. Alternatively, use one fishing hook and a
retained file at a crafting surface. Both recipes output the standard Base.Needle
for vanilla recipes and medical-tool compatibility. No manual or skill unlock is
required; ordinary washing and disinfection rules still apply.

Removing stitches/preparing for rework requires a retained scalpel, scissors
or small knife (Small Knife, Paring Knife or Pocket Knife), without consuming
dressings. These tools use the usual washing/disinfection and contact rules.

The reusable Field Medical Pack has capacity 4, weight 0.1 and 90% weight reduction.
Wear it at the front or back waist using the standard fanny-pack slots.
Find it in locations that can contain First Aid Kits, sometimes with a few supplies.
Craft it at a suitable surface with one clean ripped sheet, four leather strips,
three thread uses, a reusable needle and reusable scissors. Tailoring 1 is required; no manual is needed.
It accepts medical items and usable treatment supplies, and has no sealing mechanic.
Items already inside remain there even if they would not pass the filter.
Quick wound treatments take 25% less time when all currently required supplies
and tools are together in one Field Medical Pack carried by the treating character.
Complete packs are preferred when selecting supplies; an explicitly selected
native item is respected. Packs do not stack. Examination, direct pressure,
removal actions, Careful minigames and production/crafting receive no bonus.
When Quick care uses a nested pack, the mod queues a normal inventory transfer
of the whole pack into the doctor's main inventory, then returns it to the
original carried container after treatment. Contents are used in place: tools
and partly consumed multi-use supplies remain inside. A cancelled treatment
also cancels the return; the pack stays accessible. If its original container
is no longer carried or has no room, it is not returned automatically.

## Antibiotic production

The Field Medicine Manual is rare medical loot (relative weight 0.2). Routine medical supplies appear in both clinic drug and tool lists, hospital
storage, medical-office counters and appropriate first-aid supplies. Clinic
weights are: elastic support 4; iodine, pressure pads, burn dressings and prepared
irrigation 3; cast kits and slings 2. Testing kits remain rare (0.2), and starter
cultures very rare (0.1). Craftable supplies retain their recipes. Already-filled
containers are not rerolled by an update.

Study the Field Medicine Manual through its inventory menu. Use ordinary accessible
B42 crafting tables/counters; there is no clinic station, electricity
requirement or development-station conversion.

A rare medical starter is already verified. A specimen collected from a spoiled
whole orange, lemon or watermelon has a 60% suitability chance; other spoiled
fruit/vegetables 25%; foraged specimens 20%. Suitability is saved once. Good
handling cannot convert an unsuitable organism into useful medicine.

Route: sample or reusable verified starter -> prepare -> 24-hour growth ->
process -> test -> package. Preparation uses yeast, two sugars, 0.05 L rubbing
alcohol, an empty jar and a clean sheet. A raw sample is consumed; a starter is
retained. Native crafting and inventory-context procedures share the route.

Careful preparation cuts around one clean colony, lifts its agar plug and
transfers it. Its position, ten contaminant colonies and lift waypoint are
randomized per batch with a clear route. Layout persists before payment on the
source and afterward on the batch; cancelling/reopening does not reroll it.
First Aid/preparation widen tolerances; fatigue, stress and operator pain affect
visible tremor. Tool/plug contact with contaminant growth penalizes quality.

Culture Testing Kits are rare hospital/clinic medical loot, with five tests per
kit. Kits cannot be crafted. Testing spends one use, including for a failed batch;
resuming paid Careful work does not spend another use. Quick testing is available; Careful uses
the existing comparator bracket. Verified batches yield medicine according to
quality. Save one reusable starter from a verified batch for a jar, clean sheet
and two pills of yield, once per batch. Failed batches cannot produce either.
Growth updates in carried inventory and registered loaded-world storage; there
is no offline or unloaded-area catch-up.

## Compatible mods and integration status

These are specific code-reviewed integrations, not a promise about every
combination or future Workshop update. Automated checks run against the installed
Java/Kahlua engine. Native UI graphics are also reviewed through detached rendered
previews; a full mod-list trial in a live world is still required.

| Mod | Current support |
|---|---|
| Antibodies (lgd_antibodies) | Dedicated adapter projects our wounds/treatment into its read model. Knox immunity/cure remains separate from bacterial wound infection. |
| Hardship: Inertia (HardshipInertia) | Dedicated leg-injury adapter; avoids counting projected/native leg injuries twice. |
| Working Seatbelt (WorkingSeatbelt) | Fractures stay native so crash protection reads the real fracture timer. |
| Proper Vehicle Injuries MP (ProperVehicleInjuriesMP), 42.21 branch v4.0.1 | The collision adapter imports newly generated wounds and applicable recovery baselines. Detached tests exercise the installed collision handler and Working Seatbelt interaction; live gameplay has not been verified. Only single-player use is supported by Survivor Medicine. Known upstream helmet/duration problems are not fixed here. |
| Medicine Moodles (MedicineMoodlesB42) | Antibiotic duration and strength reflect our independently expiring doses. Other medicine moodles retain their own behavior. |
| Nested Health Info (NestedHealthInfo) | Our local-player rows provide the nested view and avoid duplicate drawing; other patients/disabled behavior keep the captured original methods. Optional/redundant for our own player. |
| Mini Health Plus (MiniHealthPlus) | Native treatment-menu bridge; its display yields to our widget while enabled and returns when our widget is disabled. |
| ReBandaged | Its menu builder yields for Survivor Medicine-owned wounds. Its special dressing features are not automatically imported into our dressing model. |
| TwisTonFire - Exercises Plus (twistexercisesplus) | Fitness retains its original callback and resolves the active Fitness UI. Not a replacement exercise/strain simulation. |
| Take A Bath And Shower New (TakeABathAndShowerNew), downloaded 42.20 branch | Its existing benefit callback converts timer recovery, wound infection, burn washing and herbal compress factors into our owned wounds. Native comfort/health effects, salt consumption, daily limits and recovery multipliers stay under the bath mod's control. |
| Challenge Traits (OCsChallengeTraits), downloaded 42.20 branch | New-game handoff imports its initialized injuries after its trait callback, preserving stopped bleeding and dirty/partly clean starting dressings. Native bandage life is converted to our cleanliness scale; subsequent dressing wear follows our model. |
| PZ Pulse (PZ_Pulse), reviewed collector | Reads our projected vanilla wounds and dressings. Our blood/red cells, sepsis, extra injury types and procedure checkpoints are not exposed by a dedicated Pulse extension. |

Additional downloaded-mod findings from the October 21, 2026 code audit:

| Mod | Assessment |
|---|---|
| They Knew Continued (TheyKnewContinued) | Code-level compatibility expected: its cure clears Knox flags, not our ordinary wounds/sepsis. No dedicated adapter or combined-world trial is claimed. |
| Bandits / Week One | Player injuries produced through native wound methods enter our normal importer. NPC health remains theirs. No combined combat trial is claimed. |
| Flesh & Blood / IsoGore | Reviewed gore/body code does not provide our medical progression. No medical adapter identified from those paths; body visuals and NPC gore still need visual playtesting. |
| First Aid VHS Tapes | Uses native Doctor XP/media; no dedicated wound adapter identified as necessary. |
| Injury Indicator | Native wound projections provide basic information; custom reserves/sepsis need its own extension if desired. |
| The Only Cure+ (Field Surgery) v3.3.2 (TheOnlyCurePlus), Workshop 3818733381 | Dedicated single-player adapter: amputated regions/children are cleared and excluded from injury import; surgical stumps enter our physiology, queued stitches target their stump, and TOC interactions/body overlays are retained. See the ownership details below. |
| Radial Medicine Menu | Downloaded legacy folder. Some native pill/bandage actions route through our hooks, but old APIs and medical menus need B42 review; not certified compatible. |
| zRe Vaccine ReMod / Immersive Medicine | Downloaded legacy medical code, not a supported B42 combination. Do not treat ordinary health increases as restoring our blood/red cells or sepsis. |

Other weapon, clothing, map and loot mods do not need individual patches merely
because they are installed. Mods writing native wound timers back after reading
our projected timers, maintaining their own medical progression, replacing the
Health UI, or consuming medicine through custom actions need individual review.
The downloaded-mod scan is not a certification of all downloaded packs.

### The Only Cure+ (Field Surgery)

The reviewed download is [Workshop 3818733381](https://steamcommunity.com/sharedfiles/filedetails/?id=3818733381),
mod ID TheOnlyCurePlus, v3.3.2. It is a separate fork from the original The Only
Cure. Do not enable both editions. Its TombBody fit add-on requires TombBody and
is not a generic patch for other body replacements.

The adapter loads automatically with **TheOnlyCurePlus** enabled. It targets
this downloaded v3.3.2 API; compatibility with the separate original edition is
not claimed. No Workshop files, world selections or save files are edited.

With TheOnlyCurePlus active, use its wearable tourniquets: Survivor Medicine's
Apply Tourniquet options are hidden and custom applications are blocked by the
shared treatment checks. Existing custom tourniquets remain removable. TOC's
devices count for its surgery safety checks and our bleeding model.
Without TheOnlyCurePlus, our tourniquets accept two dressing pieces, one loose
belt (including a rope belt), leash or rope, or five uses of twine. Twine uses
can come from multiple bundles; unused twine stays in its container. Equipped
belts must be removed first. These alternatives do not alter TOC's recipes.

- The Only Cure+ retains surgery outcomes, Knox cure windows, anatomical limb
  loss, cicatrization/prosthesis eligibility, prostheses, adaptation, shock,
  convalescence and phantom pain. Its original actions still handle supplies.
- Survivor Medicine owns the adjacent surgical wound, bleeding/blood loss,
  local bacterial infection, systemic sepsis and antibiotic coverage. TOC's
  parallel hourly sepsis damage/infection effects are suppressed for our local
  player. Its sepsis display reflects our systemic value. Use Survivor Medicine
  infection/medicine options for this clinical model; TOC's independent sepsis
  speed/enable options no longer govern that second model while integrated.
- An amputation clears custom wounds, pressure and active procedures from the
  removed segment and its children, preserving unrelated injuries and blood
  loss. Removed regions cannot import fresh native wounds. Periodic missing-limb
  cleanup also clears custom wounds; ordinary healing never regrows a limb.
- The stump is represented by a deep wound on TOC's adjacent surviving body
  region. Its nominal tissue-recovery baseline uses TOC's cicatrization maximum;
  our care/infection modifiers affect that wound. TOC independently retains its
  cicatrization milestone for prosthesis eligibility. Preparing the amputation
  already fulfills structural repair, so its queued stitches can
  close that specific stump without repeating those operations. Supplies and
  treatment validity still apply.
- Repeated saw damage updates one laceration rather than creating a new injury
  each tick. Damage-free trait/admin amputations do not invent a new surgical
  injury. TOC exertion-related bleeding reopens the stump's clot on that
  region. Physical TOC tourniquets use our bleeding suppression and prolonged-use
  consequences; they remain TOC clothing items, not removable bandage copies.
- Stump dirt is synchronized with our contamination. TOC cleaning consumes its
  original item and reduces local contamination/infection; it does not directly
  cure systemic sepsis. Cauterization stops bleeding and closes the wound while
  preserving infection consequences and TOC's cicatrization result.
- Amputation, stump-cleaning and Knox-examination interactions are appended to
  our treatment menus. Native TOC missing-limb/prosthesis list entries remain;
  its body overlays and postoperative notice are rendered in the enhanced
  Health tab. This does not add amputated-limb artwork to Mini Health.

When attaching to an existing TOC character, missing segments are synchronized
and an open stump is attached once, preserving its existing postoperative
infection burden. Tracking prevents a healed custom wound from being recreated
on each update. This uses optional saved adapter fields, with no schema/version
migration. Existing native-body resets retain their normal Survivor Medicine
healing behavior and do not change TOC's anatomical limb data.

The adapter replaces TOC's local postoperative infection route, so it also
avoids the downloaded version's BodyDamage antibiotic-check mismatch. Our
12-hour dose strength/duration applies directly through our physiology.
Detached checks exercise downloaded TOC data, surgical damage, cleaning and
cauterization code, native Java body parts, queued closure, tourniquets and menu
integration. Full-world surgery and visual playtesting remain necessary.

### Do not combine complete medical overhauls

Medicae, Wounds Overhaul, Wound Expansion (including its ZombieBuddy add-on),
and Extensive Health Rework Evolved overlap wound ownership. Survivor Medicine
currently disables itself when their known IDs are enabled. Immersive Medicine
is also an overlapping medical system and is not a supported combination, even
though the legacy iMeds ID is not part of that automatic exclusion list.

The Only Cure+ and bathing adapters are optional integrations, not additional
automatic exclusions. The Only Cure+ adapter is single-player only; bathing in
multiplayer has transport support but has not been verified with full clients.

## Native compatibility contract

Lua wound getters expose our detailed injuries to native-style readers. Native
wound clocks and fractures remain active for vanilla injury effects; ongoing
wound damage and unsplinted fracture damage at rest are conservatively
compensated as described above. Native treatment routes
for bandaging, suturing/removal, splints, bullets/glass, disinfection, burn washing
and poultices share one adapter for selection, validation, timing and one-time
completion. It covers self-care, another local co-op human and connected human
patients on the server. Client duration previews use confirmed mirrored state;
medical effects remain authoritative. Supplies, cancellation and completed checkpoints stay
accounted for. The actual supported external item/action must still be available.

RestoreToFullHealth on a body part clears its custom injuries; whole-body restore
also clears custom blood loss, anemia, sepsis and doses. Knowledge/UI preferences
remain. An arbitrary health-number increase is not a full medical reset. Mods
that write injury timers or infection values directly need review; getters alone
do not imply that every external setter mutates our custom state.

In multiplayer, Survivor Medicine does not provide a client-requested full-heal
command. A server-side full heal clears the corresponding custom injuries;
the client preserves a fracture when it cannot establish that it is the same
injury the server healed. Healed fractures retain their native splints until
the player removes them, as in vanilla. Vanilla's
administrative whole-body health cheat also resets blood, red cells and sepsis
when the server verifies the admin's
authority, including for a remote patient. External heal tools need multiplayer
testing. Vanilla's health-cheat commands retain their own authorization
behavior; Survivor Medicine does not enforce permissions on those commands.

Registered synchronous healing callbacks can use
`M.NativeEdits.withHealing(player, options, callback, ...)`. Inside that scope,
existing owned wound timers, infection, compress factors and burn-wash setters
update our state while preserving native wound behavior. Setter calls outside the
scope, NPCs and body parts with no owned injuries keep native behavior. Pending
native injuries are imported before the callback. In multiplayer, queued timer,
infection, burn-wash and herbal effects skip wounds changed in the meantime.
Errors and multiple/nil return values are preserved. Callbacks that generate damage
must use the damage/import route instead. `stitchMatures=true` explicitly selects vanilla-style increasing
stitch recovery for callbacks such as bathing; ordinary remaining injury timers
still heal by decreasing. This is an opt-in integration boundary, not automatic
support for every mod that writes wound fields.

Challenge Traits uses a new-game import boundary instead: its deliberate zero
bleeding is preserved only during that handoff, never inferred for later damage.
Existing imported dressings retain their native dirty state/life in all imports.
No existing custom wound is retroactively changed when installing this adapter.


## Options, languages and release verification

Procedure sounds are configurable through Options -> Survivor Medicine when
ModOptions is installed. Gameplay options live in Sandbox -> Survivor Medicine,
including bleeding, tissue/blood recovery, infection, complications, duration,
extra injuries, minigames, Mini Health and medicine-strength overrides.

English, Russian, Simplified Chinese, Korean, Japanese and Spanish are included
using B42 JSON catalogs. Native-speaker review is still needed. Action icons use
item/native art; procedure fields contain anatomy, tools and persistent work.
Public branding remains in English.

Automated checks cover physiology, supply transactions, medicine consumption,
saved procedure continuation, native read/reset bridges, supported adapters,
locale loading and UI layout. They do not replace live input/mod-list testing.
Test bleeding control, surgery interruptions, save/reload, sleep, full recovery,
crashes, Antibodies and Fitness together in an isolated world before release.


## Item visuals

Medical supplies use self-contained item models and matching transparent inventory
icons rendered from the same textured geometry. Culture batches and mold samples
use distinct lidded jars; starter cultures use capped vials. Antibiotics remain
Base.Antibiotics with the native pill-bottle shape and ten-dose use bar. These
visual selections do not alter recipes, item IDs, medical effects or require
other medical mods. World scale, lighting and held placement need live review.

## Required minigames

Sandbox Options > Survivor Medicine > Require minigames is off by default.
When enabled it keeps minigames enabled and requires Careful treatment wherever
a matching minigame exists. Timed actions without a matching minigame remain
available. Quick completion and native treatment bypasses are rejected before
consumption. Culture preparation and batch testing must use their Careful
inventory actions; their automatic crafting recipes are unavailable.

### Controlled extraction

Careful extraction shows an illustrative cutaway of the injured tissue. Hold at the wound and guide the instrument down the dashed channel; its jaws grip the bullet or glass automatically. Keep holding and retrace the path to withdraw it. Scraping tissue or pulling too abruptly can cause a fault or a lost grip. Releasing resets the current attempt. First Aid, preparation, the selected instrument, pain, stress and fatigue affect handling. The cutaway is an illustration, not an X-ray or a diagnosis of fragment depth.

### Careful procedure controls

All Careful procedures use the visible instrument position for scoring. Continuous cuts and wraps require ordered coverage; reaching the endpoint alone does not complete them. Brief edge contact allows correction, while large deviations or sustained scraping cause local faults. Completed checkpoints and their supplies remain saved as before. Quick care remains automatic unless Require minigames is enabled.

| Procedure | Controls and quality |
|---|---|
| Suturing | Place the needle accurately, follow its curved pass, then click or press Space when the moving knot marker reaches green. Wound geometry sets the entry and exit tolerances. |
| Bleeding control | In a magnified view, move the pointer around the vessel at half rotation sensitivity and click the green X. Start the needle pass at its green X, guide the smaller needle tip along the arrow into the outlined finish square, then click or press Space when the moving tension marker reaches green. First Aid slows the sweep from 1.8 bar widths per second at level 0 to 1.0 at level 10. The slightly wider camera fits each vessel’s targets. Only the current step’s instructions and targets are shown; cursor feedback is green, yellow or red. Releasing early or leaving the needle path resets that pass to its original X; completed vessels and quality penalties remain saved. One reusable forceps is used for each source in turn. |
| Wound opening | During careful extraction and deep tissue repair, drag the retractor toward the arrow and release. Retraction is temporary and must be repeated if the procedure is interrupted. |
| Debridement | Trace around damaged tissue in any order; each freed piece lifts away. Avoid healthy tissue. Cuts are not saved if the procedure is interrupted. |
| Tissue repair | Actually translate the tissue into alignment, then pass the needle and stop the moving knot bar with click or Space. Successful timing animates the tissue closing and the thread settling. A click at the original position cannot complete alignment. Alignment, needle entry, needle path and knot timing are graded evenly rather than multiplied. Failed attempts reset their trace deviation at the visible grab marker; saved work and recorded mistake penalties remain. |
| Joint reduction | Hold and release to balance traction, right-drag around the bone for rotation, and advance gently through the three joint-specific motions. Position is preserved when easing off. |
| Fracture support | Align each fragment and the support; right-drag around the tool for rotation, then click or press Space in the moving tension bar's green range. The rendered fragments and support rotate with the controls. |
| Irrigation | Sweep freely over one set of dirt. Hold left mouse or Space to push debris left, matching the nozzle; it clears after crossing the wound edge. Keep pressure green by holding and releasing. Pressure rises at 1.8 per second at First Aid 0 and 0.9 at 10; it falls at 2.1 per second on release. Both rise and fall are three times faster than before. Releasing all held rinse controls stops washing immediately. |
| Dressing | Position the pad, trace each wrap in order with overlap, then click or press Space in the moving tension bar's green range. Wrap accuracy contributes to quality. |
| Abscess drainage | Trace the incision, open the cavity and pulse gentle pressure to drain it. Then guide a narrow gauze wick into place. Excess pressure and inaccurate insertion reduce quality. |
| Colony preparation | Cut the full colony perimeter, lift the freed plug and follow the transfer route while avoiding contaminants and the receiving rim. Layouts remain fixed across retries. |
| Batch assay | Click or press Space when the moving reading reaches each batch-specific reference bracket. The position bracket remains usable without relying on color alone. |

The progress arc around a tension handle shows steadiness. Force gauges show safe traction, opening or drainage pressure; angle guides share the exact target used for scoring. Tremor remains visible and depends on the character's existing skill and condition modifiers. Surgical procedures require finer control than dressing and assay tasks.

### Alcohol and supply disinfection

Topical wound disinfection follows the native fluid rule: at least 40% alcohol (with the native rounding tolerance) and more than 0.15 L in a beverage container; each application spends 0.15 L and retains the bottle. Brandy, Curacao, Gin, Rum, Scotch, Tequila, Vodka and Whiskey qualify at their default vanilla strength. Refilling another container works too; current contents decide eligibility. Beer, cider, wine and lower-strength liqueurs do not qualify. Vanilla cologne and perfume also meet its alcohol-strength rule.

Supply preparation has one Disinfect menu with alcohol and hot-water methods. Clean reusable tools and dressings receive the same Disinfected state from either method. Alcohol uses 0.1 L of qualifying spirits, or the existing 0.05 L medical rubbing-alcohol dose. Hot water retains its 0.5 L clean, hot-water requirement, accessible crafting surface and longer action time. Used supplies must first be washed. Native alcohol bandages and alcohol-treated ripped sheets receive the same preparation benefit; treated rags retain normal rag absorbency and return as dirty rags when removed from a dressing.

Wound disinfection scales with alcohol strength and does not replace deep irrigation, drainage or antibiotics. Beverage alcohol is not added to deep irrigation or antibiotic-production ingredients. Vanilla alcohol-bandage and hot-water recipes retain their original behavior and outputs. No replacement item IDs or save migration are introduced.

### Cold packs

Vanilla Cold Packs can be applied from the body-part treatment menu, Mini Health, or inventory. One pack reduces normal muscle strain by up to 10 points per hour for four hours, including during activity. The option only appears for normal muscle strain; injury-related strain and remaining tourniquet strain exclude that region. Packs do not stack on the same region and are consumed on completed application.

### Medical clothing and preparation

Worn surgical gloves add 5 percentage points to preparation. A surgical mask,
cap, scrub top and scrub trousers each add 2.5 points, up to 15 points for the
complete outfit. Clothing must have no blood or holes, positive condition and
at most 10% dirtiness. Spare garments and multiple scrub tops do not stack.
These affect starting treatment quality within its existing cap; they do not
sterilize tools, supplies or the wound.

Hover Preparation to see the medical-clothing total and each worn item’s bonus.
Ineligible items show “Dirty or stained - no bonus” or “Torn - no bonus.”
