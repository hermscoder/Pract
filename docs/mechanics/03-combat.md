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
  **no cooldown**: the reference sets a 0.8 s timer but only checks it for
  guns, so guard → jump slash chains freely (air K-style). Ends a wall run, and lets you tumble again after a
  wall jump (ref).
- **Guard**: hold **LMB + RMB**, pressed together, or **RMB within 0.1 s of the
  first slash** (which cancels that slash before it can hit), or hold **Shift**
  (ref: a dedicated guard key). You can walk and jump while guarding, but not
  wall-run. Ends on release (you can dash or slash again immediately) or after 2 s (ref). Not
  possible while tumbling, on a wall, or after a wall jump until landing (ref).
- **Training dummies** stand near the spawn: they flash, show damage, refill.
- Not yet: blocking actually stopping damage (needs opponents with attacks, M2/M3).

## Item 11: Charge, massive, uppercut · `needs playtest`
- **Charge**: keep holding **LMB** after the first slash. After **1.7 s** (ref)
  you're **charged** for **15 s** (ref); the blade glows. Let go early: nothing.
  You can't move while charging, but you can move freely once charged.
- **Massive**: while charged, **LMB** does an area attack around you (radius 3 m,
  knocks everything outward and up):
  - on the ground: a charged slash, hit at 0.3 s, you're frozen (ref);
  - in the air: the air massive, hit at 0.2 s, lasts until you land, then a
    0.37 s landing recovery (ref).
- **Uppercut**: **RMB alone, sword out, on the ground** (ref). Hit at 0.18 s
  launches the target (9 m/s up). Works straight out of a tumble. LMB within
  0.1 s turns it into a guard (ref).
- **Counter-charge**: when your guard blocks a melee hit, the guard drops and
  you're charged for **1 s** (ref): punish with a massive. (Hooked up, waiting
  for opponents that attack: `combat.on_melee_blocked()`.)
- Acceptance: charge / early release / ground and air massive / uppercut (also
  out of a tumble) / counter-charge, all automated. [ ] By hand.

## Item 12: Guns and switching · `needs playtest`
Data in `scripts/combat/weapon.gd` (placeholder balance).
- Loadout: **1 sword · 2 shotgun · 3 revolver**. Wheel = next/previous,
  **Q = quick switch** to the last weapon. A switch takes 0.35 s (measured). A ground slash can't be cut by a switch, but its recovery can.
- **Shoot: LMB** (hold to keep firing). Hitscan from the camera through the
  crosshair; tracers show each pellet. Shotgun: 8 pellets, 6° spread, 30 m,
  1 shot/s, 6 shells. Revolver: precise, 100 m, 0.45 s, 6 rounds.
- **Each gun has its own shot timer** (ref), so **switch cancel** works: fire the
  shotgun, swap to the revolver, fire at once; swap back and the shotgun's own
  timer still applies. Switching also interrupts a reload (ref).
- **Reload: R**, or automatically when you pull the trigger on empty.
- **Gun out, the dash is a roll at 9 m/s** (sword out: a 10 m/s tumble) (ref).
  Guns never lock movement: you can roll, shoot while rolling, and shoot during
  side wall runs, but not while running up a wall (ref).
- Acceptance: all automated (switch, fire rate, pellets, switch cancel, own
  timers, reload + interrupt, roll speed). [ ] By hand.

## Post-v1 ideas (not before M4)
- Rocket launcher (self-knockback mobility: rocket jump), grenades, more guns.
