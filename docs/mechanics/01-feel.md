# 01 · Feel: what "crispy" means

"Crispy" has to be numbers, or we can't tell when it's done.

## Targets
| Property | Target | Current (M1 first version) |
|---|---|---|
| Input → visible motion | Same physics tick as the key press (≤ 1 tick) | 1 tick, but 60 Hz |
| Ground start to full speed | **Instant** (0–1 tick) | ~0.11 s ramp (accel 80) feels floaty |
| Ground stop | **Instant** on key release | ~0.13 s slide |
| Direction reversal | Instant, no slide-through | Slides through zero |
| Physics tick rate | 120 Hz (8 ms) | 60 Hz |
| Jump | Fixed arc, fast rise, slightly faster fall | Symmetric arc |
| Dash startup | 0 ticks: moves on the press tick | 0 ticks ✓ |
| Double-tap window | ~0.2 s, never fires by accident, never misses | 0.22 s, untested by hand |
| Camera | No smoothing on aim. Follows the body exactly | ✓ |

## Item 1: Crisp ground movement · `todo`
- Velocity on the ground = input direction × run speed, set directly (no acceleration).
  Exception: momentum *above* run speed (dash-jump landing) bleeds off over ~0.1 s
  so landings don't feel like hitting glue.
- Acceptance:
  - [ ] Pressing W reaches 9 m/s within 1 tick
  - [ ] Releasing all keys stops within 1 tick
  - [ ] A → D reversal changes direction within 1 tick

## Item 2: Input timing · `todo`
- Physics at 120 Hz. Rendering is interpolated, so the camera stays smooth.
- All action presses (jump, dash, slash, block) are **buffered** for ~0.1 s:
  pressing slightly early during another action still fires on its first legal tick.
  This is what makes cancel chains (K-style) feel reliable instead of random.
- Double-tap detection reads raw key events (not polled per tick), so fast taps
  between ticks are never lost.
- Acceptance:
  - [ ] Double-tapping as fast as possible always dashes
  - [ ] A jump pressed 0.08 s before landing still jumps on landing

## Reference check (see reference-notes.md)
- Reference ground accel is ~0.09 s to full speed, not literally instant. The
  crisp feel comes from instant tumbles and cancels. Item 1 still targets ≤ 1 tick
  start; we'll compare both by hand.
- Air control in the reference is tiny (5 %). Jumps are committed arcs.
  Pract will match: remove the generous air-strafing.
