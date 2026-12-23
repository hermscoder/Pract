# 03 · Combat

Every action has **timing data**, measured in physics ticks at 120 Hz:
`startup` (before it hits) → `active` (hitbox live) → `recovery` (vulnerable,
locked) → plus **cancel windows** listing what may interrupt it and when.
See 04-techs.md for the cancel table.

## Item 8: Slash, jump slash, guard · `needs playtest`
Timings in `scripts/player/moves.gd`; damage in `scripts/combat/weapon.gd`.
- **Slash (LMB)** on the ground: up to a **4-hit combo**; the next press is
  remembered 0.4 s (ref). **Slashing freezes you**: no movement, no gravity,
  even slightly off the ground (ref). Hits land 0.10 / 0.15 / 0.20 / 0.25 s
  into each slash (ref). After the combo: a short recovery you can tumble out of.
- **Jump slash (LMB in the air)**, when rising or > 0.8 m up: no freeze,
  0.8 s cooldown (ref). Ends a wall run, and lets you tumble again after a
  wall jump (ref).
- **Guard**: hold **LMB + RMB**, pressed together, or **RMB within 0.1 s of the
  first slash** (which cancels that slash before it can hit), or hold **E**
  (ref: a dedicated guard key). You can walk and jump while guarding, but not
  wall-run. Ends on release (short 0.08 s exit) or after 2 s (ref). Not
  possible while tumbling, on a wall, or after a wall jump until landing (ref).
- **Training dummies** stand near the spawn: they flash, show damage, refill.
- Not yet: blocking actually stopping damage (needs opponents with attacks, M2/M3).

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
