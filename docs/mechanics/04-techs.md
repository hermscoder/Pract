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
| slash 1 | first 0.1 s | guard | K-style 2: erases the hit (ref) |
| uppercut | first 0.1 s | guard | (ref) |
| jump slash | any time | guard | air K-style (ref) |
| guard end | right away | tumble, slash, jump slash | K-style 3, double butterfly (guide: "tap and release") |
| jump slash | any time | weapon switch | slash shot (ref) |
| slash recovery | any time | tumble, guard | (ref) |
| shot, reload | any time | weapon switch | switch cancel (ref) |
| shot, reload, switch | any time | tumble/roll | guns don't lock movement (ref) |

## Item 9: K-style · `needs playtest`
**Ground:** tumble → **LMB** (the slash ends the tumble) → **RMB within 0.1 s**
while still holding LMB (guard cancels the slash before it hits) → release →
tumble in a new direction → …
- Measured in the automated test: **~0.31 s per cycle** vs 0.5 s for a plain
  tumble, zigzagging left/right.
- A dash pressed during the guard is buffered (0.2 s) and fires the moment the guard is released.

**Air:** tumble → **LMB** (a *jump slash* ends the tumble; no freeze, no
cooldown) → **RMB together with LMB**, or **Shift** → release → tumble again. This is
how you go left then right (then left…) in one jump.
- Acceptance:
  - [x] 6 chained ground cycles, alternating directions, faster than tumbles (automated)
  - [x] One jump: left → jump slash → guard → right (automated)
  - [x] A mistimed guard drops the chain (automated)
  - [ ] By hand: the rhythm feels learnable

## Item 10: Butterfly · `needs playtest`
Source: the community guide https://gunz.com.br/en/guides/butterfly (and
k-style-basics, double-butterfly, slash-shot), checked against the reference code.

**Butterfly (BF), an air tech:** jump (short) → *optional* dash → **LMB on the
way up** → **tap guard (Shift)** → land → jump → …
- Slash and guard are "nearly simultaneous". The guard erases the sword's
  return animation.
- **Why it hits:** a jump slash sends its damage on the click frame (ref), so
  the guard right after can't erase it. On the ground the first slash's hit is
  held back 0.1 s and a guard inside that window **erases it**. A ground
  slash → guard is the K-style cancel and deals no damage.
- Slashing on the way down, too low for a jump slash, drops the click (ref).

**Double butterfly (DBF):** jump → LMB → tap guard → LMB → tap guard: **two hits
in one jump**. The guard clears the air-slash lock instantly, and there's no
jump slash cooldown (ref).

**Slash shot (SS):** jump → hold LMB (jump slash) → **2** (switch cancels the
air slash) → the shotgun fires on its own while LMB stays held. Air slashes
don't lock switching; ground slashes do.

- Pract history: earlier Pract had a "ground butterfly" with a 0.15 s guard
  window. It was removed for the reference's 0.1 s.
- Acceptance:
  - [x] Ground slash → guard deals no damage (automated)
  - [x] 3 air butterflies, every slash hits (automated)
  - [x] Double butterfly: 2 hits in one jump (automated)
  - [x] Slash shot: air slash hits, switch goes through, shotgun auto-fires (automated)
  - [ ] By hand: the BF rhythm feels like the reference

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
