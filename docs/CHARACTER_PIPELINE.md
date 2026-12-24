# Character pipeline

How Pract's characters, animations and equipment items are made. Everything is
scripted, so Claude can build and change it while you review in the viewer.
Pairs with [ANIMATION_CONTRACT.md](ANIMATION_CONTRACT.md), which says what the
game expects from the model.

## The rule that keeps everything compatible

**One standard humanoid skeleton** (Mixamo bone names, `mixamorig:Hips` …,
52 bones). The body, every clothing item and every animation are bound to it.
Any humanoid animation (Moveset, Mixamo, mocap, AI video-to-motion) can be
retargeted to it, and every item keeps working with every animation.

## Tools (installed once per machine, shared by all projects)

| Tool | What for | License of what we ship |
|---|---|---|
| Blender 5.3 (`snap install blender --classic`) | runs the build scripts headless | – |
| MPFB extension (Blender) | generates the body, skin, eyes, hair, clothes, skeleton | MakeHuman core assets and generated characters: CC0 |
| MakeHuman system asset pack | hair, eyebrows, eyelashes, clothes, shoes, skins, game-resolution body | CC0 |
| Moveset Free extension (Blender) | idle/run/strafe/jump/guard… baked onto our skeleton | baked animations are ours, no credit needed |
| Sculta (MCP) | rigid things: weapons, hats, props, level pieces | ours |

Other asset packs: only CC0 ones. MakeHuman's Hair 02/03 are CC-BY (credit needed).

## Files

| Path | What |
|---|---|
| `assets/characters/human.<name>.json` | MPFB preset: body shape, skin, hair, worn clothes, skeleton |
| `tools/blender/build_character.py` | builds a preset into GLBs |
| `assets/characters/<name>.glb` | the character: skeleton + meshes + animations |
| `assets/characters/items/*.glb` | equipment items: skeleton + item mesh only |
| `scripts/tools/model_viewer.gd` | viewer: plays animations, swaps items |

`assets/characters/player.glb` is what the **game** loads. Don't create it until
we decide the character goes in the game.

## Build

```
blender -b --factory-startup -P tools/blender/build_character.py -- \
    assets/characters/human.runner_f.json assets/characters/runner_f.glb \
    --anim idle=idle@brisk --anim run=walk@brisk \
    --item clothes/shoes06/shoes06.mhclo assets/characters/items/shoes06.glb
```

- `--anim <contract name>=<Moveset id>` bakes a clip in place (no root motion).
  Moveset Free ids include `idle@brisk`, `run`, `sprint`, `walk_back`,
  `strafe_left`, `strafe_right`, `jump_start`, `jump_rise`, `fall_loop`,
  `land_soft`, `guard`, `punch`, `kick`, `dodge`.
- `--item <mhclo> <out.glb>` fits a clothing asset to the same body and exports
  it alone, bound to the same skeleton.

## View

```
./tools/view.sh assets/characters/runner_f.glb
```

Characters: `runner_f` (lean, ponytail) and `fighter_f` (a clone of runner_f
with a fuller figure, round wide face, dark-brown ponytail, thick soft-arched
brows, dark-brown eyes, warm skin, freckles and moles on the face, neck and
chest, a black strappy tank top and black trousers, and tattoos: "roma" on the
left collarbone and a fine-line vine over the right shoulder and arm).
Build fighter_f the same way with `human.fighter_f.json` -> `fighter_f.glb`.
Both are 1.73 m: body shape and age change the height a `height` value gives,
so fighter_f uses 0.596 (runner_f 0.65). Keep new characters at 1.73 m.

**Look block.** A preset may carry a `look` block (MPFB ignores it; the build
applies it to copies of the textures and meshes, so presets without it are
unaffected; the full key list is at the top of the look section in
`build_character.py`):
- `recolor`: remap a layer's texture (by type, e.g. Hair, or by part of the
  object's name, e.g. a garment) from a dark to a light colour, keeping the
  detail. `recolor_saturated_only` limits it to coloured pixels (an iris).
- `skin_tint`; `freckles`: a list of dot layers (count, seed, colour, size,
  opacity, body regions by bone, how far they must face forward).
- `decals`: PNGs projected onto the skin from one side of a bone (tattoos).
  fighter_f's are drawn by `tools/blender/make_tattoos.py` into
  `assets/characters/looks/fighter_f/`.
- `trim`: cut a shirt into a strappy scoop-neck tank top (`TANK` shape). The
  mesh is split exactly along the shape and lifted 4 mm off the skin.
- `alpha_clip` (hard-edged alpha for thin layers, made matte, with no normal
  map: blending let the engine wash a brow out) and `alpha_boost`.

**Sword clips** (`slash1`-`slash4`, `slash_return`, `jump_slash`) are keyed
by hand in `SWORD_CLIPS` (build_character.py) from footage (ground combo and
jump slash, camera behind). Each key gives the sword wrist's place and the
blade's direction relative to the chest, the torso twist, lean, crouch, the
free hand and the feet (planted, or tucked in the air). The elbow is chosen so
the forearm crosses the blade, and the hand turns the least it can to point
the blade (forearm first, then a wrist bend up to 45 degrees), so the palm
follows from the grip. The elbow and wrist stay out of a torso capsule
(`TORSO_RADIUS`). Joins are exact: `slash1` starts on the sword idle's own
pose (an `idle` key weight), each combo hit starts on the previous hit's end
pose (`S1_END`...), and `slash_return` (the recovery the game plays when you
stop clicking, after any hit) ends on the idle pose; the build prints
`SWORD_JOIN` gaps. The game retimes each clip to its gameplay length; the
hit-time key is the contact pose. Jumps (`jump_up`, `fall`, `jump_up_gun`, `fall_gun`) use the same keys: an
upright air pose (right foot kicked up behind), the sword low and out, or the
shotgun held straight up at the shoulder. Clips ending in `_gun` aim the gun's
barrel, which is grip X (wrist to knuckles) and runs along the forearm, so the
elbow search prefers the forearm parallel to it. Guns follow the swords'
convention: handle +Y, barrel +X; `assets/models/shotgun.glb` (from
`shotgun.sculta`) is a test prop, cycled with W in the viewer.
Grips: the sword jumps (`jump_up`, `fall`) key `arm_idle: 1`, so the sword arm,
hand and fingers are exactly the idle's. Gun clips give `handle` (where the grip's top, toward the receiver, points) as
well as the barrel; `_arm_pose` tries elbows around the shoulder-wrist axis
(from rest, warm-started from the last frame) until the wrist (up to 70° for a
gun) lands the hand; an optional elbow preference keeps the pump elbow tucked
down by the body. The gun is two-handed (`two: 1`): level at the hip, ready to
fire, stock under the right arm, the free fist palm-up on the pump at
`GUN_PUMP` in the grip frame (from shotgun.sculta). Only the rolls are
one-handed. In the air the feet follow the shins with pointed toes. `idle_gun` / `run_gun` are
the sword idle and walk with `GUN_UP`'s hold on every frame. The build prints
`GUN_DIAG` (barrel/handle error, pump gap).
Gun rolls (`roll_forward/back/left/right`, 0.75 s) add whole-body keys:
`pitch` (somersault) and `roll` (sideways) turn the body about the chest, and
`drop` lowers it; legs and arms are placed in the turned body's frame. Forward:
dive, tucked somersault, up; back: hop back into a backward roll; sideways: a
horizontal dive, then over. The shotgun stays up along the body.
`SWORD_DIAG=1` prints blade error and chest
turn per key. Check a frame with `view.sh <glb> anim=slash1 at=0.1` (frozen,
ignores keys).

Space: next animation. I: cycle the items in `assets/characters/items/`
(each replaces the worn mesh of the same slot).

## Hands

Every clip gets one fixed hand shape, set in `tools/blender/build_character.py`:
a relaxed grip around an invisible handle about 3.2 cm across (`GRIP_RADIUS`). A
sword, knife or pistol handle placed along that axis fits without touching the
fingers. The handle runs diagonally along the knuckle line, like a real grip.
Finger angles are found by search, so changing `GRIP_RADIUS` and rebuilding is
the whole adjustment. Clips listed in `THUMB_UP_CLIPS` (the run) also turn the
forearms so the hands stand thumb-up.

`idle` is the **sword idle** (per the animation contract; a gun idle will be
`idle_gun`). It is Moveset's `idle@brisk` breathing with a ready stance layered
on top (`SWORD_IDLE_CLIPS`, constants next to it): knees bent with a gentle
bob, a small forward lean, feet planted wide (leg IK), the free hand floating
at the waist with a slow drift, and the sword hand low and out, palm toward the
floor, blade angled down and forward. The hand is turned the anatomical way: the
forearm does most of the palm-down twist (`FOREARM_TWIST_SHARE`) and the wrist
bend is capped (`WRIST_MAX_DEG`), so the wrist never folds; `BLADE_DIR` is aimed
as closely as that allows.

`run` is a **fast walk** (Moveset's `walk@brisk`): the game has no sprint, only
this walk and dashes. `sword_walk` (`SWORD_WALK_CLIPS`, `WALK_*` constants) holds
the sword arm out and slightly back, steady with a small sway per step, palm
toward the thigh, the blade leaning down and outward; the free arm keeps the
walk's swing (thumb-up fist).

Each hand has a non-deforming **grip bone** (`mixamorig:RightHandGrip`,
`…LeftHandGrip`) at the handle centre: +Y along the handle toward the index
finger (blade side), +X along the fingers (edge side). Weapons attach there
with their handle on +Y. Godot may rename `:` in bone names, so match the
name's ending. In the viewer, **W** cycles the test swords on that bone: off, `edgeline`
(`assets/models/sword.glb`), `katana` (`assets/models/katana.glb`); `weapon=N`
picks one from the command line.

To see the handle, build with `GRIP_PROBE=1` set and an output path outside the
repo: each hand gets a white test rod. Never commit a probe build.

## Equipment slots (shop items)

Slots: **head** (hats, hair), **upper** (tops), **lower** (pants), **feet**
(shoes), plus **weapons**.

- Clothing items (upper, lower, feet) are skinned meshes fitted to the base
  body and bound to the shared skeleton. In Godot an item mesh is parented to
  the character's `Skeleton3D`; bones match by name.
- Wearing an item hides what is under it: the body skin (MPFB delete groups)
  **and** lower clothing layers. Not done yet for clothing layers, see Known issues.
- Hats and weapons are rigid: attach to the head / hand bone
  (`BoneAttachment3D`). Sculta is fine for these.
- Many shop items can be recolours or texture swaps of one mesh.

## Known issues

- The system outfits (`female_casualsuit01` …) are one mesh for top and pants.
  Real upper/lower slots need separate tops and pants (CC0 packs "Shirts 01",
  "Pants 01") or splitting the suit.
- Hidden layers are deleted at build time (`hide_covered`): skin under clothes,
  and lower clothing layers (by mhclo `z_depth`) under higher ones. This bakes
  the outfit into the body, so an item that uncovers skin (e.g. a tank top over
  this body) needs body regions that are hidden per equipped item instead.
  Item builds (`--item`) are trimmed against the preset's outfit the same way.
- `female_casualsuit01`'s shirt print is the MakeHuman logo. Replace its texture
  with our own design before shipping.
- The GLB is ~20 MB, mostly textures. Consider Git LFS or smaller textures before
  adding many items.
