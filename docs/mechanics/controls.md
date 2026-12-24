# Controls

| Input | Sword out | Gun out |
|---|---|---|
| WASD | Move (camera-relative; you always face where you aim) | same |
| Mouse | Aim | same |
| Space | Jump · on a wall: jump off · near a wall: wall run / wall walk / wall jump | same |
| Double-tap a direction (no dash key, like the reference) | **Dash** (10 m/s lunge, no roll) | **Roll** (9 m/s) |
| LMB (or Ctrl) | Slash (4-hit combo) · in the air: jump slash · hold after the 1st slash: **charge** | Shoot (hold for auto) |
| LMB + RMB together, or RMB within 0.1 s of a slash | **Guard** (hold) | — |
| **Shift** (hold) | **Guard**: the reference default. For butterflies, tap it right after the slash | — |
| RMB alone, on the ground | **Uppercut** (launches) | — |
| 1 / 2 / 3 | Sword / shotgun / revolver | same |
| Q / E, or mouse wheel | Previous / next weapon | same |
| R | — | Reload |
| F5 | Respawn | same |
| F3 | Toggle debug HUD | same |
| (start) | Loadout menu: click or press 1-3 (sword + shotgun + revolver, sword + two shotguns, sword + two revolvers). M switches the model: Capsule or Fighter | same |
| F4 | Toggle the on-screen key display (keys held + last presses and moves, timed) | same |
| Esc | Free the mouse (click to recapture) | same |

Defaults match the reference game's default keymap. Bindings live in
`scripts/autoload/input_setup.gd` (`dash` and `quick_switch` exist with no key, ready to bind).
