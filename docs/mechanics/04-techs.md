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

## Item 9: K-style · `todo`
**Sequence:** tumble → slash → block → tumble (new direction) → slash → block → …
- Works on the **ground and in the air**. In the air it's how you dash
  left *then* right in the same jump, as many times as your execution allows.
- Fast, zigzagging movement that's hard to hit. Requires rhythm and timing.
- Balance knobs: each cycle in the air costs a little altitude; block→dash window size.
- Acceptance:
  - [ ] On the ground: 5+ chained tumbles in alternating directions with no forced pause
  - [ ] In one jump: dash left → slash → block → dash right works
  - [ ] Mistimed inputs drop the chain (it's a skill, not automatic)
  - [ ] Automated test performs the sequence via simulated inputs

## Item 10: Butterfly · `todo`
**Sequence:** slash → block → slash → block …
- Block cancels slash recovery, so you attack faster than a plain combo and stay
  guarded between swings.
- Acceptance:
  - [ ] Slash→block loop has a higher slash rate than mashing slash
  - [ ] You're blocking for part of each cycle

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
