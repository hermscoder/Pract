# Reference notes: how the original duel game does it

Facts read from a public fork of the original game's source code (2026-12-23).
**Clean-room rule:** that code has no open-source license, so we take *rules and
numbers* from it (mechanics aren't copyrightable) and never copy code, assets or
data files into Pract. Pract's code is written from these notes.

Units are converted from the original's centimetres to metres. The character is
1.8 m tall with a 0.35 m radius, the same scale as Pract.

## Ground
| Value | Reference | Pract M1 first version |
|---|---|---|
| Run speed (forward / strafe) | **6.3 m/s** | 9.0 |
| Backpedal speed | **4.5 m/s** (slower than forward) | 9.0 |
| Hard speed cap | 10 m/s | none |
| Acceleration | 70 m/s² (≈ 0.09 s to full speed) | 80 |
| Stop (no input) | 30 m/s² (≈ 0.2 s) | 70 |
| Over-speed bleed | 71 m/s² down to run speed | — |

So the ground isn't literally instant. The snappiness comes from tumbles and
cancels being instant, not from running.

## Jump and air
- Gravity **25 m/s²**. Jump **9 m/s** up (≈ 1.6 m high, ≈ 0.72 s airtime).
- On jump, horizontal velocity = **50 %** of current + **45 %** of current speed
  in the input direction. Jumping *loses* half your momentum; you redirect.
- Air control: **5 %** of ground acceleration, and only while below run speed.
  **Jumps are committed arcs.** You change direction in the air with tumbles and walls.
- Jump input is buffered for 0.3 s.

## Tumble (dash)
- Double-tap: press → release → press, all within **0.2 s**.
- Sets velocity to **10 m/s** with a sword out (9 m/s with a gun) in that
  direction. Distance comes mostly from the tumble *animation's* root motion.
- No ground friction while tumbling. Ends when the tumble animation finishes.
- The tumble animation is flagged as *not* moving the body, so velocity alone
  moves you. The duration isn't in the repo (`TUMBLE_DELAY_TIME = 0.5 s` was a
  misleading hint). **Measured from footage: 0.34–0.36 s** over 3 dashes, so Pract
  uses 0.35 s (≈ 3.5 m).
- **No jumping and no movement input during a tumble.** A jump pressed during it
  stays queued (0.3 s) and fires when it ends.
- Horizontal speed is capped at **10 m/s** at all times (ground and air).
- Can't start while: already tumbling, guarding, slashing, wall running.
- **No ground check:** tumbles work in the air too.

## Slash (sword)
- **While slashing, velocity is forced to zero and gravity is off.** You freeze
  in place, even in mid-air. This is the key to air K-style.
- **Slashing instantly ends a tumble.** (Slash cancels tumble.)
- Ground combo up to 4 hits, next-hit press buffered 0.4 s.
- Slash airborne (rising or > 0.8 m off the floor) → jump slash instead.

## Guard (block)
- Pressing block **within 0.1 s of the first slash** (or both buttons together)
  enters guard and **instantly ends the slash.** (Block cancels slash.)
- The first slash's hit is only sent *after* that 0.1 s window, so a cancelled
  slash does no damage. Cancelling is for movement, not free hits.
- Guard lasts at most 2 s. Releasing it ends guard; then you can tumble again.

### → K-style, as the rules produce it
`tumble → slash (ends tumble, freezes you) → block within 0.1 s (ends slash) →
release → tumble again`. Each tumble is a fresh one, so you can zigzag forever.
In the air, the slash freeze stops gravity, so you can keep dashing left and right.

### → Butterfly
`slash → block within 0.1 s → release → slash → …`. Faster than the normal combo,
and you're guarding part of the time.

## Wall walk (straight up a wall)
- Trigger: **on the ground**, running toward a wall at ≥ 80 % run speed, facing
  it within **10°**, wall within 1.2 m (checked at 1.0 m and 1.8 m height), press jump.
- Velocity zeroed, gravity off; you move by animation (up the wall).
- Ends with an automatic flip at 0.95 s in the code (footage: 0.60–0.67 s, so Pract uses 0.65 s), or earlier when the wall ends above you
  or you reach the top.
- Flip: holding forward → +14 m/s up and 0.5 m/s back (pops you up and over a
  ledge). Not holding forward → +14 m/s up and 3 m/s away (backflip).

## Wall run (along a wall)
- Trigger: press jump while moving along a wall at ≥ 80 % run speed, wall within
  1 m to your side, facing 25°–55° away from the wall, and at least 3 m of wall ahead.
- On the ground it adds a 3.5 m/s hop. Gravity is 10 % while rising and **zero
  once falling**: you run horizontally.
- Second jump allowed after **0.4 s**: +7 m/s away from the wall, +13 m/s up.
- Auto-jumps off at 2.1 s, or when the wall ends or something blocks you ahead.

## Wall jump off any wall (in the air)
- Press jump within **0.2 s** of touching a wall while moving into it,
  > 0.3 m off the floor, 0.5 s cooldown between them.
- Velocity: remove the into-wall part, keep the rest × 1.1, add 3 m/s off the
  wall, set vertical to **14 m/s**.

## Community guides (behaviour, not code)
- https://gunz.com.br/en/guides/k-style-basics/ (index), plus `/butterfly`,
  `/double-butterfly` and `/slash-shot`. Inputs, cancel chains and common
  mistakes for K-style techs. They agree with the code where both cover the
  same thing: the slash ends the dash, the guard erases the slash return, a jump
  slash sends damage on the click (vanilla), there's no dash counter, the jump
  queue is 0.3 s, and the click buffer is 0.4 s.
- No frame counts or dash durations. Those came from animation files we don't have.

## Measured from reference footage (30 fps screen recordings)
- Jump airtime: 0.70–0.76 s over 21 jumps (code: 0.72 s). A jump slash doesn't change it.
- Jump slash: a fixed 0.6 s from the click; plays past landing.
- Ground combo, swing to swing: 0.46–0.50 / 0.27–0.34 / 0.33–0.46 s; slash 4 +
  recovery 0.57–0.63 s; full 4-hit combo 1.80–1.83 s.
- Sword dash: 0.34–0.36 s, with a blue glow on forward dashes.
- Single slash, click to idle: 0.54–0.60 s (slash 1 0.45 + recovery 0.15).
- Guard tap: 0.37–0.40 s of visible motion.
- Dash → slash → Shift (6 rounds): the slash cuts the dash about 0.2 s in.
  Shift cuts the slash at any point. At 0.07 s after the click the sword only
  loops (no hit); at 0.10–0.26 s the swing lands first. This matches slash 1's
  hit at 0.10 s and the uncommitted-hit rule.

## Wall climb (reference source + footage, 2026-12-24)
- The forward run up a wall needs the player to be **landed**. It can't start
  in mid-air, and there's no other limit on it.
- Landing = a floor surface within 1 unit below the feet while vertical speed
  is under 1. The surface's slope is never checked, so any surface under the
  feet counts. Touching a wall alone never counts as landing.
- Run-up end (backflip): +1400 up. Holding forward sets the horizontal speed to
  50 away from the wall; otherwise 300 away is added.
- An air slash during or after the backflip ends the flip with **no velocity
  change** and re-enables tumbling. Air steering stays on (0.05 of input, about
  3.5 m/s² max), so holding W toward the wall drifts you back into it.
- Guard is blocked during the run-up and the backflip, until an air slash,
  landing, or a wall hang clears it.
- Footage shows climbs made of repeated run-up → backflip → slash (→ guard)
  cycles about 1.2–1.5 s apart, with a still "running" moment against the wall
  between them. Per the user (2026-12-24), this works on **any** wall. Pract
  first modelled it as a "wall stand" that counted as landed; removed the same
  day: the user confirmed a straight run-up can't start in the air (only the
  wall bounce, or a side wall run). Climbing is the dash climb.

## Weapons (footage, 2026-12-24)
- Weapon switch: 0.30–0.40 s from switching to the first shot (7 measured,
  ground and air). The gun reaches its aim pose about 0.23 s in; the sword's
  draw settles in 0.30–0.40 s. Pract uses 0.35 s.
- Ground slash → switch: the switch waits for the swing (it can't cut a
  ground slash) but not for the recovery. The gun appeared 0.43 s after the
  click, right as slash 1 ended.
- Air slash → switch: cuts the jump slash right away (slash shot); the shot
  came 0.30–0.37 s after the gun appeared.
- Gun roll: 0.73–0.80 s (4 measured), a dive with a flip, about twice a sword
  dash.
- Shotgun alone: exactly 1.00 s between shots (5 measured).
- Shotgun → switch → second shotgun: a shot every 0.53–0.67 s (0.60 typical,
  9 measured). Pract: 0.25 s shot animation + 0.35 s draw.
- Air butterfly: 2 slash + guard cycles per 0.73 s jump, a slash every
  0.44–0.47 s, and the next jump 0.30–0.33 s after landing (the 0.3 s jump
  buffer). Reference: the guard stays on until its lowering animation
  finishes, and a new slash is refused meanwhile (Pract `guard_end` 0.20 s).
- Air K-style: one jump → slash + dash → guard cycle per jump (0.74 s).
- Jump during a ground sword slash: does nothing until the slash ends, then the
  0.3 s jump buffer fires it (a wall walk if facing a wall). The character is
  held in place during the slash. A slash in the air ends a wall walk with no
  backflip, so the climb stops short ("goes up a bit"). Pract does the same.
- Shotgun magazine: 6 (the 5-shot clip had one shot before it started).
- Switching weapons cancels a reload; an empty gun can't fire (user believes
  the reference does the same, 2026-12-24). Two shotguns keep the
  switch-shot combo going.

## Half step (source + footage + user tests, 2026-12-24)
- Source: the weapon change itself has no animation, slash or tumble check, and
  doesn't end a tumble in progress. Sword vs gun only sets the tumble speed
  (1000 vs 900); dash vs roll comes from the weapon's animation set (data not in
  the repo), so the exact cause of the half step can't be read from the code.
- A dash started during a ground slash plays out on the spot (the slash zeroes
  velocity every frame): the press is lost. User: "it won't dash after the slash".
- A ground slash can't be cut by a switch (user test); an air slash can.
- Switch from standing, then dash during the draw: roll (user test).
- Footage: sword dash → switch mid-dash (gun appears, lunge carries on) → dash
  back during the draw = sword lunge; a dash after the draw = 0.77 s roll.
