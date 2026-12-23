# 03 · Combat

Every action has **timing data**, measured in physics ticks at 120 Hz:
`startup` (before it hits) → `active` (hitbox live) → `recovery` (vulnerable,
locked) → plus **cancel windows** listing what may interrupt it and when.
See 04-techs.md for the cancel table.

## Item 8: Slash and block (no damage yet) · `todo`
### Slash: Left mouse
- Ground: light combo chain, up to 3–4 slashes, each press continues the chain.
- Air: one air slash per airtime (or more via cancels).
- **Dash-slash**: slashing during a tumble does a lunging slash in the dash direction.
- Recovery can be cancelled by **block** (butterfly) and by **dash** at specific points.

### Block: Right mouse (hold)
- Sword guard. Blocks melee and bullets from the front ~120°.
- Entering block cancels slash recovery. Block itself can be cancelled by dash (K-style).
- Block has a short minimum duration. Too much spamming opens a punish window (balance knob).

## Item 11: Charged slash and air slam · `todo`
- **Charged slash**: hold Left ~0.6 s, release → a heavy slash that **launches** the
  target into the air (setup for air follow-ups).
- **Air slam**: charged slash while airborne → drop straight down, area knockdown
  on landing. Big recovery = big punish if it misses.

## Item 12: Guns and switching · `todo`
- Slots: 1 = sword, 2 = primary gun, 3 = secondary. Mouse wheel / Q = quick switch.
- v1 has **one gun** (shotgun or revolver, to decide). More guns post-v1.
- Switching weapons is fast (~0.15 s) and **cancels reload and shot recovery**
  (switch cancel, see 04-techs.md).
- Hit detection: hitscan with server lag compensation (M3).

## Post-v1 ideas (not before M4)
- Rocket launcher (self-knockback mobility: rocket jump), grenades, more guns.
