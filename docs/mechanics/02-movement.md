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

## Air dash · decided: unlimited, like the original
- Same input in the air. **No air-dash counter**: a new dash may start as soon as
  the previous one ends (`dash_cooldown` = 0, tunable).
- Each dash zeroes vertical speed when it starts; gravity then applies normally.
  No hovering, so chaining dashes slows your fall but isn't flight.
- Slash → block cancels (K-style) make the chain faster and tighter than plain dashing.
- Item 3 sets the real dash duration. It's the main limit on how often you can dash.

All wall moves follow the reference: **you press Space to start them**
(touching a wall alone does nothing), and **they end in a jump-off**. After any
wall jump-off you **can't dash until you land** (a slash will break this rule once
slashes exist). Values are in `player.gd` → groups "Wall run", "Wall walk",
"Wall common", "Wall bounce". Poses and flips are in `player_visual.gd`.

## Item 4: Wall walk (straight up a wall) · `needs playtest`
- Start: **on the ground**, running at a wall (≥ 80 % run speed), facing it
  within **15°**, wall within 1.2 m, press **Space**.
- You run up at 3 m/s with no gravity. The body leans back, feet on the wall.
- Ends after 0.95 s, when your feet pass the top of the wall, at a ceiling,
  or on Space after 0.4 s:
  - **Not holding W → backflip**: 14 m/s up, 3 m/s away from the wall.
  - **Holding W at the top → pop onto the ledge**: 14 m/s up, 2 m/s toward it.
  - Holding W before the top: 14 m/s up, tiny drift away (reference).
- Acceptance:
  - [x] Running straight at a wall + Space starts a wall walk (automated)
  - [x] Letting go → backflip up and away (automated)
  - [x] Holding W pops you onto a 3 m ledge (automated)
  - [ ] Feels right by hand, including how forgiving the 15° is

## Item 5: Wall run (along a wall) · `needs playtest`
- Start: run at a wall at roughly **45°** holding W (anything 20°–60° counts),
  wall within 1 m to your side, ≥ 60 % run speed along it, at least 3 m of wall
  ahead, press **Space**. Also works in the air while not falling.
- You run along the wall at 7 m/s. From the ground you get a 3.5 m/s hop, rising
  with 10 % gravity, then **level** (zero gravity) once you stop rising.
- The body **tilts 60°** with its feet on the wall and follows angled walls.
- Ends **with an automatic jump-off** (+7 m/s away, +13 m/s up, with a cartwheel
  flip) after 1 s, when the wall ends, when something blocks you ahead, or on
  Space after 0.4 s.
- Acceptance:
  - [x] Space at ~35° starts it; it runs along the wall (automated)
  - [x] It ends with a jump-off away from the wall (automated)
  - [x] Bumping a wall mid-air without Space doesn't wall-run (automated)
  - [ ] Tilt and flip look right; entry window (20°–60°) feels fair

## Item 6: Wall jump (bounce) · `needs playtest`
- Press Space within **0.2 s** of touching a wall in the air, > 0.3 m above the
  floor, at most once per 0.5 s.
- Keeps your speed along the wall × 1.1, adds 3 m/s off the wall, sets vertical
  speed to **14 m/s**. Quick flip away from the wall.
- Chimney: alternate bounces between two facing walls to climb.
- Acceptance:
  - [x] Bounce goes up and away (automated)
  - [ ] You can climb the test chimney by hand

## Later (post-M2)
- Knockdown + get-up / recovery roll (when hit by a launcher)
- Ledge grab? **Probably not.** Keep movement fast, not parkour-sim.
