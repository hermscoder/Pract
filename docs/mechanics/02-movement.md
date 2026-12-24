# 02 · Movement

## Run · see 01 item 1
Camera-relative WASD. The character always faces the aim direction (strafe-style).

## Jump
- Space. Fixed height (~2.2 m), 0.1 s coyote time, buffered.
- No double jump. Extra air mobility comes from dashes and walls.

## Item 3: Tumble (dash) · `needs playtest`
Double-tap a direction (no dash key by default, like the reference). Matches the reference:
- **10 m/s for 0.35 s (≈ 3.5 m)**, measured from footage (0.34–0.36 s). Moved by velocity only (the reference's tumble
  animation doesn't move the body). 9 m/s with a gun, once weapons exist.
- **Committed**: no steering, no friction, and **no jumping** during it.
- **Tumble-jump**: a jump pressed during the tumble is buffered (0.3 s) and fires
  the instant it ends. Holding the direction keeps ~95 % of the speed (9.5 m/s).
  This replaces the earlier "dash-jump cancel", which the reference doesn't have.
- After a tumble the speed is kept: it bleeds back to run speed on the ground and
  carries on in the air.
- Horizontal speed is capped at **10 m/s everywhere** (reference).
- The *only* way to end a tumble early will be a **slash** (K-style, item 9).
- Acceptance:
  - [x] 10 m/s, ≈ 5 m, no steering, jump doesn't cancel it (automated)
  - [x] Buffered jump fires as it ends and keeps ~9.5 m/s (automated)
  - [x] A dash pressed near the end chains into the next one (automated)
  - [ ] By hand: feels snappy and committed; 0.5 s isn't too long

## Air dash · decided: unlimited, like the original
- Same input in the air. **No air-dash counter**: a new dash may start as soon as
  the previous one ends (`dash_cooldown` = 0, tunable).
- Each dash **cancels falling but keeps upward speed** when it starts; gravity
  then applies normally. So one jump fits a tumble left and then right, and
  chaining dashes slows your fall but isn't flight. (Pract choice, playtest
  2026-12-23: with the reference's full reset you landed before the second dash.)
- A dash pressed up to 0.2 s early is remembered and fires as soon as it can.
- Slash → block cancels (K-style) make the chain faster and tighter than plain dashing.
- The tumble's 0.35 s duration is what limits how often you can dash.

All wall moves follow the reference: **you press Space to start them**
(touching a wall alone does nothing), and **they end in a jump-off**. After any
wall jump-off you **can't dash until you land** (a slash will break this rule once
slashes exist). Values are in `player.gd` → groups "Wall run", "Wall walk",
"Wall common", "Wall bounce". Poses and flips are in `player_visual.gd`.

## Item 4: Wall walk (straight up a wall) · `done`
- Start: **on the ground**, running at a wall (≥ 80 % run speed), facing it
  within **15°**, wall within 1.2 m, press **Space**.
- You run up at 5.5 m/s with no gravity. The body leans back, feet on the wall.
- Ends after 0.65 s (measured: 0.60–0.67 s, top ≈ 3.5–4.9 m), when your feet pass the top of the wall, at a ceiling,
  or on Space after 0.4 s:
  - **Not holding W → backflip**: 14 m/s up, 3 m/s away from the wall.
  - **Holding W at the top → pop onto the ledge**: 14 m/s up, 2 m/s toward it.
  - Holding W before the top: **still a backflip** (footage), 14 m/s up but only 0.5 m/s away (reference), so you stay close for the climb.
- Acceptance:
  - [x] Running straight at a wall + Space starts a wall walk (automated)
  - [x] Letting go → backflip up and away (automated)
  - [x] Holding W pops you onto a 3 m ledge (automated)
  - [x] Playtested: looks great (2026-12-23)

## Item 5: Wall run (along a wall) · `done`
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
  - [x] Playtested: looks great (2026-12-23)

## Wall climb (any wall) · `needs playtest`
The reference technique for climbing walls of any height:
1. Wall walk (run up), keep holding **W**. The flip-off comes with almost no push away.
2. **Slash** during the flip: it ends the flip with no speed change (reference).
3. Once you stop rising, if you're still holding W into the wall (within 30°,
   0.9 m), you **stand against it**: no gravity, running pose. The reference
   counts this as landed. It lasts as long as W is held.
4. **Space** from the stand starts a fresh run-up. No run-in speed is needed.
   Repeat.
- Releasing W, or losing the wall, drops you. Without the slash the flip
  plays out and you fall.
- Each cycle gains about 7.5 m (run-up 3.6 m + flip rise 3.9 m).
- Values: `player.gd` → group "Wall climb".
- Acceptance:
  - [x] Run up → flip → slash → stand → run up again reaches the top of a 12 m wall (automated)
  - [x] No slash → no stand (automated)
  - [ ] Playtest: feels like the reference climb

## Dash climb · `needs playtest`
Jump → **dash into the wall** → **Space** (wall bounce, a backflip off it) →
**slash** cancels the flip → dash into the wall again → … Each cycle climbs
about 4 m. A dash that hits a wall head-on in the air **stops at the wall**, so
a jump pressed on contact bounces at once. Sliding along a wall keeps the
dash. With a gun out, clicking just fires: only the sword's air slash cancels
the flip. A slash that started up to 0.2 s **before** the flip (Space and click
on the same frame, or a click while the dash is still flying you to the wall)
cancels it too. Playtest key log showed both cases leaving the flip uncancelled.
- Acceptance:
  - [x] Two cycles, each flip cancelled, each one higher (automated)
  - [x] Same-frame and click-first-by-0.07 s both cancel; a 0.3 s old slash doesn't (automated)
  - [ ] Playtest

## Item 6: Wall jump (bounce) · `done`
- Press Space within **0.2 s** of touching a wall in the air, > 0.3 m above the
  floor, at most once per 0.5 s.
- Keeps your speed along the wall × 1.1, adds 3 m/s off the wall, sets vertical
  speed to **14 m/s**. Quick flip away from the wall.
- Chimney: alternate bounces between two facing walls to climb.
- Acceptance:
  - [x] Bounce goes up and away (automated)
  - [x] Playtested (2026-12-23)

## Later (post-M2)
- Knockdown + get-up / recovery roll (when hit by a launcher)
- Ledge grab? **Probably not.** Keep movement fast, not parkour-sim.
