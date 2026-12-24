# Animation contract: plugging in the character model

Gameplay never depends on animations. The model only has to **look** right;
timing, hitboxes and movement come from code. This page lists what the model
should provide.

## Drop-in steps
1. Export the character as **glTF 2.0** (`.glb`) and save it as
   **`assets/characters/player.glb`** (`.gltf` or a `.tscn` wrapper also work).
2. Run the game. The capsule disappears and your model plays animations by
   name. Missing clips fall back gracefully (see the tables), so you can add
   them one at a time.
3. To use a different path, set `model_scene` on the Player (Inspector).

## Model requirements
| What | Requirement |
|---|---|
| Scale | Metres. Character about **1.8 m** tall (collision capsule: 1.8 m × 0.4 m radius) |
| Origin | **At the feet**, centred |
| Facing | glTF default (**+Z** forward) is turned around automatically. A model already facing −Z: untick `model_faces_plus_z` on PlayerVisual |
| Animations | In the model's **AnimationPlayer**, named as below (case-sensitive) |
| Root motion | **None**. Keep clips in place: code moves the character |
| Weapons | Optional. Without them, the placeholder sword/gun attach to a hand bone named one of: `hand_r`, `hand.R`, `RightHand`, `mixamorig:RightHand`, `Hand_R` |

**Retiming:** one-shot clips are sped up or slowed down to match the gameplay
duration below, so the exact clip length doesn't matter. The pose at
**hit time** should be the moment of contact. Loops play at natural speed.

## Movement clips
| Clip | When | Loop | Gameplay length | Falls back to |
|---|---|---|---|---|
| `idle` | Standing still | ✓ | | (required) |
| `run` | Running forward | ✓ | | `idle` |
| `run_back`, `run_left`, `run_right` | Backpedal / strafe | ✓ | | `run` |
| `jump_up` | Rising in the air | | natural | `fall` |
| `fall` | Falling | ✓ | | `jump_up` |
| `dash_forward/back/left/right` | Dash with the **sword** out: a fast lunge/slide, **no roll** | | 0.35 s | `dash_forward` |
| `roll_forward/back/left/right` | Dash with a **gun** out: a **roll** | | 0.75 s (measured) | `roll_forward`, then `dash_*` |
| `wall_run_left`, `wall_run_right` | Wall run, wall on that side. Body tilted ~60°, feet on the wall | ✓ | up to 1 s | `wall_run` |
| `wall_walk` | Running straight up a wall | ✓ | up to 0.65 s (measured) | |
| `wall_stand` | Standing against a wall mid-climb (footage: a running pose) | ✓ | while W held | `run` |
| `wall_flip_left`, `wall_flip_right` | Cartwheel off the end of a wall run (wall on that side) | | natural | `jump_up` |
| `wall_flip_back` | Backflip off a wall walk | | natural | `jump_up` |
| `wall_pop` | Popping up onto a ledge from a wall walk | | natural | `jump_up` |
| `wall_bounce` | Wall jump off any wall mid-air | | natural | `jump_up` |

With a gun out, `idle_gun`, `run_gun`, `run_left_gun`, `jump_up_gun`, `fall_gun`, …
are used first if they exist (any movement clip + `_gun`).

## Combat clips (full body for now)
| Clip | When | Loop | Gameplay length | Hit at | Falls back to |
|---|---|---|---|---|---|
| `slash1` … `slash4` | Ground combo hits | | 0.45 / 0.30 / 0.40 / 0.40 s | 0.10 / 0.15 / 0.20 / 0.25 s | `slash1` |
| `slash_return` | Recovery after a combo | | 0.15 s | | `idle` |
| `jump_slash` | Slash in the air (see notes below) | | 0.60 s | 0 s (on the click) | `slash1` |
| `guard` | Holding guard | ✓ | | | |
| `guard_end` | Lowering guard | | 0.20 s (no slash meanwhile) | | `idle` |
| `uppercut` | Launcher | | 0.55 s | 0.18 s | `slash1` |
| `charge` | Charging (holding LMB) | ✓ | | | `guard` |
| `charged_slash` | Ground massive | | 0.75 s | 0.30 s | `slash4` |
| `air_massive` | Air massive, until landing | | natural | 0.20 s | `jump_slash` |
| `air_massive_land` | Landing after an air massive | | 0.37 s | | `idle` |
| `shoot_shotgun`, `shoot_revolver` | Firing | | 0.25 s (holds the switch) | on frame 0 | `shoot` |
| `reload_shotgun`, `reload_revolver` | Reloading | | 1.8 s / 1.5 s | | `reload` |
| `switch_sword`, `switch_shotgun`, `switch_revolver` | Drawing that weapon | | 0.35 s (measured) | | `switch` |

Exact numbers live in `scripts/player/moves.gd` (combat) and `player.gd`
(movement); this table mirrors them. If you change one there, the clip is
retimed automatically.

## Reference notes from footage
**`jump_slash`** (measured at 30 fps over 3 jumps, times from the click): sword
raised on the click; **wide horizontal sweep** at +0.07 to +0.25 s, with the
torso **twisting round toward the camera** and the legs tucked (one knee up);
the follow-through is held with the arms spread; a **finishing overhead
diagonal swing** at +0.47 to +0.57 s; idle at +0.6 s. It always plays the full
0.6 s: landing mid-slash keeps the tucked air pose on the ground until it ends.

**Ground combo** (4 combos measured): slash 1 a diagonal downward cut with a
short crouch, slash 2 a low horizontal sweep, slash 3 a rising cut, slash 4 a
low sweep, then the recovery raises the sword overhead and lowers it to the
side. A single slash holds its follow-through briefly, then recovers.

**Guard tap** (Shift tapped, 4 measured): 0.37–0.40 s of motion. The sword
goes vertical, sweeps down into a horizontal block in front of the chest,
then rises and lowers back to the side. Gameplay-wise the guard ends on
release, then `guard_end` (0.20 s) lowers it. A dash may cut that; a slash
may not (reference).

**Slash recovery**: a single slash, click to idle, is 0.54–0.60 s (5
measured), so `slash_return` is 0.15 s.

**Wall walk → backflip** (3 measured): the run-up lasts 0.60–0.67 s (one arm
raised, feet on the wall). The flip (curl, upside down, upright) takes
0.30–0.40 s. Then an upright fall with the arms out until landing, which comes
1.33–1.40 s after the flip starts.

**Jumps** (21 measured): 0.70 to 0.76 s in the air, the same with or without a
slash. That matches Pract's 0.72 s.

## Limits for now
- **One animation layer.** Combat clips play full-body. Shoot/reload/switch are
  skipped while moving, so the legs keep running. When the model arrives we'll add an
  upper/lower body split (AnimationTree with a spine bone mask) so you can
  shoot and slash while the legs run, like the reference.
- The capsule's procedural lean, flips and rolls switch off when a model is
  loaded (`procedural_poses`). The clips above should carry those motions.

The mapping lives in `scripts/player/animation_contract.gd`.
