# 04 · Cancel system and techs

In the reference games, techs like K-style and butterfly came from accidental
animation cancels. Pract makes them **explicit rules**: one cancel table that the
code reads. To add, remove, or rebalance a tech, change a row.

## Item 7: Cancel table · `done`
Lives in **`scripts/player/moves.gd`**: `ACTIONS` (timing of every combat action:
duration, hit window, freeze / no-move / no-jump / dash-ok flags) and `CANCELS`
(rows of "from X, between t0 and t1 seconds in, Y may start"). The combat code
asks `Moves.can_cancel(from, into, t)`; change a row to change a tech.

| From | Window | Into | Why |
|---|---|---|---|
| tumble | any time | slash / jump slash / uppercut | K-style 1 (ref) |
| slash 1 | first 0.1 s | guard | K-style 2, butterfly (ref) |
| uppercut | first 0.1 s | guard | (ref) |
| jump slash | any time | guard | air K-style (ref) |
| guard end | after 0.08 s | tumble | K-style 3 |
| slash recovery | any time | tumble, guard | (ref) |
| shot, reload | any time | weapon switch | switch cancel (ref) |
| shot, reload, switch | any time | tumble/roll | guns don't lock movement (ref) |

## Item 9: K-style · `needs playtest`
**Ground:** tumble → **LMB** (the slash ends the tumble) → **RMB within 0.1 s**
while still holding LMB (guard cancels the slash before it hits) → release →
tumble in a new direction → …
- Measured in the automated test: **~0.31 s per cycle** vs 0.5 s for a plain
  tumble, zigzagging left/right.
- A dash pressed during the guard is buffered (0.2 s) and fires as the guard ends.

**Air:** tumble → **LMB** (a *jump slash* ends the tumble; no freeze, 0.8 s
cooldown) → **RMB together with LMB**, or **E** → release → tumble again. This is
how you go left then right (then left…) in one jump.
- Acceptance:
  - [x] 6 chained ground cycles, alternating directions, faster than tumbles (automated)
  - [x] One jump: left → jump slash → guard → right (automated)
  - [x] A mistimed guard drops the chain (automated)
  - [ ] By hand: the rhythm feels learnable

## Item 10: Butterfly · `needs playtest`
**Sequence:** LMB → **RMB at 0.10–0.15 s** while holding LMB (the hit has landed)
→ release → LMB → …
- Pract change: the reference's guard window (0.1 s) ended exactly when the hit
  lands, so a guard always cancelled the hit. Pract extends it to 0.15 s:
  **guard early = K-style cancel, no damage; guard late = butterfly, damage + guard.**
- Measured: 4 hits in **0.97 s** vs **1.20 s** for the plain combo, guarding
  after every hit.
- Acceptance:
  - [x] Every butterfly slash hits, with a guard after each (automated)
  - [x] Faster than the plain combo (automated)
  - [ ] By hand: the 0.10–0.15 s timing feels fair

## Tumble-jump · item 3
Press jump during a tumble: it fires the instant the tumble ends and, holding
the direction, keeps ~9.5 m/s. There's no jump cancel; only a slash ends a tumble early.

## Switch cancel (part of item 12)
Shoot → switch weapon → instantly ready. Shoot → switch to sword → slash
(gun-sword combos).

## Wall chains (items 4–6)
Wall run → wall jump → air dash → wall run on another wall … Mastering walls
means you rarely touch the ground.

## Techs you might know that aren't listed yet
**Add them here.** You know the reference game better than I do. Anything missing
goes into this section, gets a rule and a row in the table, and joins the work order.
