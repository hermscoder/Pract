# Mechanics Catalogue

Every control and technique Pract must support, written as **rules we can test**.
Reference: the skill-based duel games that inspired Pract. Community technique names
(K-style, butterfly…) are used here as shorthand so we understand each other;
in-game names can differ.

We tackle items **one at a time, in the order below**. Each item is done when its
acceptance criteria pass, in the automated test where possible and in a human
playtest always.

| File | Covers |
|---|---|
| [01-feel.md](01-feel.md) | Responsiveness baseline: what "crispy" means in numbers |
| [02-movement.md](02-movement.md) | Run, jump, tumble, air dash, wall run, wall walk, wall flip, wall jump |
| [03-combat.md](03-combat.md) | Sword (slash, block, charged slash, slam), guns, weapon switching |
| [04-techs.md](04-techs.md) | Cancel system and techs: K-style, butterfly, dash-jump, switch cancel… |
| [controls.md](controls.md) | **Every key and what it does** |
| [reference-notes.md](reference-notes.md) | **Exact rules and numbers from the original game's source.** These override guesses in the files above |

## Status legend
`todo` · `wip` · `needs playtest` (code done, waiting on your hands) · `done`

## Work order
| # | Item | File | Status |
|---|---|---|---|
| 1 | Crisp ground movement + jump + air control (reference model) | 01 | done |
| 2 | Input timing: 120 Hz, event-driven + buffered inputs, reliable double-tap | 01 | done |
| 3 | Tumble: 10 m/s for 0.35 s (measured), committed, tumble-jump via buffer | 02 | needs playtest |
| 4 | Wall walk (run straight up a wall you face) + wall flip off the top | 02 | done |
| 5 | Wall run (Space at ~45°, body tilt, automatic flip-off) | 02 | done |
| 6 | Wall jump (bounce off a wall mid-air) / chimney chains | 02 | done |
| 7 | Cancel system core (`scripts/player/moves.gd`: timings + cancel table) | 04 | done (automated) |
| 8 | Slash combo, jump slash, guard (+ training dummies) | 03 | needs playtest |
| 9 | **K-style** (tumble → slash → guard → tumble, ground and air) | 04 | needs playtest |
| 10 | Butterfly (air: jump → slash → guard), double butterfly, slash shot | 04 | needs playtest |
| 11 | Charge, massive (ground + air), uppercut, counter-charge | 03 | needs playtest |
| 12 | Guns (shotgun, revolver), switching, switch cancel, reload, gun roll | 03/04 | needs playtest |
| 13 | Run-up flip cancel and dash climb (no run-up in the air) | 02 | needs playtest |
| 14 | Half step: sword dash → switch mid-dash → dash during the draw stays a sword dash | 04 | needs playtest |

Items 7–12 overlap with M2 (combat). That's intended: K-style can't exist
without slash and block, so they come early as movement tools first.
