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
| [reference-notes.md](reference-notes.md) | **Exact rules and numbers from the original game's source.** These override guesses in the files above |

## Status legend
`todo` · `wip` · `needs playtest` (code done, waiting on your hands) · `done`

## Work order
| # | Item | File | Status |
|---|---|---|---|
| 1 | Crisp ground movement + jump + air control (reference model) | 01 | done |
| 2 | Input timing: higher tick rate, buffered inputs, double-tap reliability | 01 | todo |
| 3 | Tumble rework: short, snappy, committed dodge with exact timing | 02 | todo |
| 4 | Wall walk (run straight up a wall you face) + wall flip off the top | 02 | needs playtest |
| 5 | Wall run (Space at ~45°, body tilt, automatic flip-off) | 02 | needs playtest |
| 6 | Wall jump (bounce off a wall mid-air) / chimney chains | 02 | needs playtest |
| 7 | Cancel system core (action timing + cancel windows table) | 04 | todo |
| 8 | Slash + block as actions (animation and timing only, no damage) | 03 | todo |
| 9 | **K-style** (dash → slash → block → dash, ground and air) | 04 | todo |
| 10 | Butterfly (slash ↔ block loop) | 04 | todo |
| 11 | Charged slash + air slam | 03 | todo |
| 12 | Gun + quick switch + switch cancel | 03/04 | todo |

Items 7–12 overlap with M2 (combat). That's intended: K-style can't exist
without slash and block, so they come early as movement tools first.
