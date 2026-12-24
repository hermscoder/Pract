# 04 · Action flow and techs

In the reference game, techs like K-style, butterfly and slash shot aren't
coded moves. They come out of how actions interrupt each other. Pract uses the
**same model**, so techs emerge the same way instead of being added one by one.

## Item 7: Action flow · `done`
Lives in **`scripts/player/moves.gd`**:
- **Busy states**: the current combat action (slash1…4, slash_return,
  jump_slash, guard, guard_end, uppercut, charge, massives, shoot, reload,
  switch) plus movement states (`tumble`, `wall`, `wall_walk`).
- **`BLOCKED_BY`**: for each input (dash, jump, slash, guard, uppercut, switch,
  shoot, reload), the busy states that block it. **Anything not listed is
  interrupted**: the new action starts and the old one ends.
- **Blocked inputs wait**: dash buffered 0.2 s, jump 0.3 s (ref), slash 0.4 s
  (ref), weapon switch reserved until allowed (ref). Each fires the moment
  nothing blocks it.
- **Hits**: slash 2–4 and the jump slash are **committed** when they start and
  land even if interrupted (ref). Slash 1, the uppercut and the massives only
  hit if still running (ref), which is why a guard 0.1 s into slash 1 erases it.
- A weapon change drops the queued click (ref).

The lists come from the reference's per-action checks. Highlights:

| Input | Blocked by | Not blocked by → techs |
|---|---|---|
| dash | tumble, wall, guard, charge, uppercut, ground slashes, massives | **jump slash** (light step), slash return, guns, guard *release* |
| slash | other slashes (queued), slash return, jump slash, uppercut, guard, massives | **tumble, wall run** (K-style 1) |
| guard | tumble, wall, guard, massives | **slashes, jump slash, uppercut** (K-style 2, butterfly). From a slash you need the guard key, both buttons together, or RMB within 0.1 s of slash 1 |
| switch | tumble, wall, ground slashes, slash return, uppercut, guard, shot animation, massives | **jump slash** (slash shot), charge, reload |
| shoot | reload, switch (draw), wall walk | tumble/roll |
| jump | tumble, ground slashes, slash return, uppercut, massives | guard, jump slash, guns |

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
Shoot → switch weapon (reserved until the 0.25 s shot animation ends; footage: a shot every 0.60 s) → drawn in
0.2 s → fire. Each gun keeps its own shot timer, so the new gun is ready at once.

## Slash shot and light step
- **Slash shot:** jump → (dash) → LMB → **2** → the shotgun fires. Hold LMB
  through the draw, or click again after it. A click **during** the 0.35 s draw
  is dropped, as in the reference (guide: "hold instead"). Pressing 2 during
  the dash switches right away (the dash carries on), so the click is a shot.
- **Light step:** jump → dash → LMB → dash. Dash isn't blocked by the jump
  slash, so no guard is needed.

## Half step (item 14) · `needs playtest`
Sword out: **dash** (e.g. left) → **2** during the dash → **dash back** while the
gun is still being drawn (0.35 s). The second dash is a **sword dash**, not a
roll, with the gun in hand. Rules (reference + footage + user tests):
- A switch goes through mid-dash; the dash in progress keeps its style.
- After a switch made during a sword dash, a dash started within **0.45 s** of
  the switch is a sword dash (footage showed it inside the 0.35 s draw; widened
  on request). Later, or after a switch from standing, it's a roll.
- Tip: press 2 late in the first dash. The second dash can't start until the
  first ends, so an early switch wastes the window.
- A dash pressed during a ground slash is lost: the slash holds you in place,
  and no dash comes after it. A ground slash can't be cut by a switch.
- Acceptance:
  - [x] Dash → 2 mid-dash → dash back = sword dash; standing switch → dash = roll;
        dash during a ground slash is lost (automated)
  - [ ] Playtest

## Wall chains (items 4–6)
Wall run → wall jump → air dash → wall run on another wall … Mastering walls
means you rarely touch the ground.

## Techs you might know that aren't listed yet
**Add them here.** You know the reference game better than I do. Anything missing
goes into this section, gets a rule and a row in the table, and joins the work order.
