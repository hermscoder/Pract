# 01 · Feel: what "crispy" means

"Crispy" has to be numbers, or we can't tell when it's done.

## Targets
| Property | Target | Current (M1 first version) |
|---|---|---|
| Input → visible motion | Same physics tick as the key press (≤ 1 tick) | ✓ ≤ 8 ms (item 2) |
| Ground start to full speed | ~0.09 s (reference) | ✓ item 1 |
| Ground stop | ~0.2 s (reference) | ✓ item 1 |
| Direction reversal | ~0.18 s | ✓ item 1 |
| Physics tick rate | 120 Hz (8 ms) | ✓ item 2 |
| Jump | Committed arc, redirects momentum | ✓ item 1 |
| Dash startup | 0 ticks: moves on the press tick | 0 ticks ✓ |
| Double-tap window | 0.2 s, never fires by accident, never misses | ✓ event-driven (item 2) |
| Camera | No smoothing on aim. Follows the body exactly | ✓ |

## Item 1: Crisp ground movement · `done`
Matches the reference model (see reference-notes.md), all values tunable in `player.gd`:
- Forward (within 10° of facing): **6.3 m/s**. Strafe and backpedal: **4.5 m/s**.
- Accel 70 m/s² (full speed in ~0.09 s), stop 30 m/s² (~0.2 s), extra speed
  after a dash bleeds at 71 m/s².
- Jump: 9 m/s up, gravity 25. Keeps 50 % of speed plus 45 % redirected toward
  your input. Standing jumps go straight up.
- Air control: 5 % nudge, only below run speed. Jumps are committed arcs.
- Acceptance (automated ✓, hands pending):
  - [x] Forward reaches 6.3 m/s within 0.12 s
  - [x] Releasing keys stops within 0.23 s
  - [x] Strafe and backpedal capped at 4.5 m/s
  - [x] Back → forward reversal within 0.2 s
  - [x] Running jump = keep + redirect, standing jump straight up, air nudge only
  - [x] Playtested: feels fine (2026-12-23)

## Item 2: Input timing · `needs playtest`
- Physics at **120 Hz** (8 ms ticks). Rendering is interpolated, so the camera stays smooth.
- Presses (jump, dash, double-tap) are read as **input events** the moment they
  happen, not polled once per tick. Two taps inside one tick still count.
- **Buffers** (tunable in `player.gd` → Input): jump 0.3 s (the reference's queue),
  dash 0.1 s. A press made slightly early fires on the first tick it's legal:
  jump on landing, the next dash as the current one ends.
- Double-tap: press → release → press within **0.2 s** (reference).
- Timing uses simulation time, so it's deterministic (good for tests, replays and netcode).
- Acceptance:
  - [x] Physics at 120 Hz (automated)
  - [x] Double-tap inside a single tick still dashes; taps 0.3 s apart don't (automated)
  - [x] Jump pressed ~0.2 s before landing jumps on landing (automated)
  - [x] Dash pressed during a dash chains into the next one (automated)
  - [ ] By hand: double-tapping fast always dashes, and nothing fires by accident

## Reference check (see reference-notes.md)
- Reference ground accel is ~0.09 s to full speed, not literally instant. The
  crisp feel comes from instant tumbles and cancels. Item 1 still targets ≤ 1 tick
  start; we'll compare both by hand.
- Air control in the reference is tiny (5 %). Jumps are committed arcs.
  Pract will match: remove the generous air-strafing.
