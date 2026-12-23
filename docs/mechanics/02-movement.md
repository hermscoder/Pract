# 02 · Movement

## Run · see 01 item 1
Camera-relative WASD. The character always faces the aim direction (strafe-style).

## Jump
- Space. Fixed height (~2.2 m), 0.1 s coyote time, buffered.
- No double jump. Extra air mobility comes from dashes and walls.

## Item 3: Tumble (ground dash) · `todo`
The core dodge. Double-tap a direction (or Shift + direction).
- Short, fast, **committed** burst: ~4–5 m in ~0.2 s, then a short recovery.
- Recovery is where techs live: during recovery you can't dash again *unless*
  you cancel it (slash → see K-style). Jump can cancel the dash after 0.08 s (dash-jump).
- Any of 8 directions (W/A/S/D and diagonals via Shift).
- Acceptance:
  - [ ] Tumble distance and duration match the table in `player.gd`
  - [ ] Without a cancel, a second tumble is impossible until recovery ends
  - [ ] Dash-jump keeps tumble speed

## Air dash
- Same input in the air. Holds altitude during the dash.
- Reference: no air-dash counter. A tumble just can't start while another is
  still running. Air K-style works because a slash ends the tumble and freezes you
  (no gravity), and block ends the slash.
- **Decision for you:** keep a limit on *plain* air tumbles (e.g. 1 per jump)
  while cancels stay unlimited? Or match the reference exactly?

## Item 4: Wall walk (facing a wall) · `todo`
Run *straight up* a wall you're facing.
- Trigger (reference): **on the ground**, running at a wall facing it within 10°,
  press jump within ~1.2 m of it. Pract: same, but forgiving up to ~20° (to tune).
- You run up for ~0.5 s (~3 m), decelerating.
- During or at the end of the wall walk:
  - **Space → wall flip**: backflip away from the wall (high arc, refreshes air dash).
  - Reach the top edge → you **pop over onto the ledge** (small mantle boost).
  - Nothing pressed → slide off and fall.
- Acceptance:
  - [ ] Jumping at a wall while holding W always starts a wall walk (no misses at ≤ 35°)
  - [ ] Wall walking onto a ledge ≤ 3 m high lands you on top
  - [ ] Space during wall walk flips you away and up

## Item 5: Wall run (along a wall) · `todo`
- Trigger: airborne, touching a wall, input has a component along the wall
  (> 35° off straight-in).
- Runs horizontally along the wall for ~0.9 s with a slight rise then drop,
  following the wall's angle.
- Exit: Space → wall jump away; time out → drop off; dash → air dash away.
- Can't re-grab the same wall until landing or touching a different wall.
- Acceptance:
  - [ ] Entering at shallow and steep angles both work
  - [ ] The camera never fights you during a wall run

## Item 6: Wall jump and chimney · `todo`
- Space while touching any wall (wall run, wall walk, or plain contact in the air).
- Push off along the wall normal + up. Holding a direction adds sideways drift.
- Chimney: two facing walls 3–6 m apart, alternate wall jumps to climb.
- Acceptance:
  - [ ] You can climb the test chimney to the ledge without touching the ground

## Later (post-M2)
- Knockdown + get-up / recovery roll (when hit by a launcher)
- Ledge grab? **Probably not.** Keep movement fast, not parkour-sim.
