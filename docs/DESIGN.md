# Pract: Design Doc

## Pitch
A third-person arena action game where **practice beats level**. A level 1 player
with good hands beats a level 99 player. Fast movement, sword and gun combat,
and deliberate animation-cancel tech. Inspired by the *mechanics* of classic
skill-based duel games; everything else (name, world, characters, art) is our own.

## Pillars
1. **Skill only.** Progression is cosmetic. No stat upgrades, ever.
2. **Movement is a weapon.** Being hard to hit is a learnable skill.
3. **Designed tech, not bugs.** Every cancel and combo is an explicit rule with
   timing values, so the skill ceiling is high *and* balanceable.
4. **Fair netcode.** The server has the final say, with client prediction and
   lag compensation. Hits must feel honest.

## Scope: v1 = M4
| Milestone | Content | Status |
|---|---|---|
| M1 | Movement sandbox (offline): run, jump, tumble, wall run, wall walk, wall jump | **done** (wall moves and feel playtested) |
| M2 | Combat vs dummy: sword (combo, guard, charge, massive, uppercut), guns, cancel system, K-style, butterfly | **mechanics done, needs playtest**; next: health, damage on players, blocking that stops hits |
| M3 | 1v1 online: server authority, prediction, lag compensation | |
| M4 | One arena, deathmatch, basic lobby → **v1 / Steam demo** | |

Nothing after M4 gets built until M4 ships.

## Movement (M1)
Full catalogue and work order: [mechanics/](mechanics/README.md). Values live in `scripts/player/player.gd`.

| Move | Input | Rule |
|---|---|---|
| Run | WASD | 6.3 m/s forward, 4.5 m/s strafe/back, camera-relative; the character always faces aim |
| Jump | Space | 9 m/s up, gravity 25, keeps 50 % speed + 45 % redirected to input, 0.1 s coyote, 0.3 s buffer |
| Air control | WASD in air | 5 % nudge below run speed only: committed arcs |
| Tumble (dash) | Double-tap dir | 10 m/s for 0.35 s (≈ 3.5 m, measured from footage), no steering or jumping during it. Unlimited air tumbles; each stops a fall but keeps a rise |
| Tumble-jump | Space during a tumble | Buffered; fires as the tumble ends, keeping ~9.5 m/s. Horizontal speed capped at 10 m/s everywhere |
| Wall run | Run at a wall ~45° + Space | 7 m/s along the wall, body tilted, ends in an automatic flip-off (+7 away, +13 up) |
| Wall walk | Run straight at a wall + Space | Run up 5.5 m/s for ≤ 0.65 s (measured), then backflip, or pop onto the ledge holding W |
| Dash climb | Jump → dash into the wall → Space (bounce) → slash the flip → repeat | Climbs any wall, about 4 m a cycle; no run-up in the air |
| Wall jump | Space ≤ 0.2 s after touching a wall mid-air | Keep speed along the wall ×1.1, +3 off it, 14 up. No dash until landing after any wall jump |

## Combat (M2): draft
- Sword: light slash chain, block, charged slash (launches enemies)
- Cancel rules: slash recovery → block or dash cancel; gun recoil → sword slash cancel
- Each move gets timing data: startup / active / recovery / cancel window

## Art direction
Stylized low-poly, bright readable silhouettes. Placeholder greybox until M4.
Sources: free (CC0) character packs and animation libraries, plus code-generated
props and shaders.
