# Pract

A practice-based third-person action game: **skill beats level**.
Built with [Godot 4.8](https://godotengine.org/). See [docs/DESIGN.md](docs/DESIGN.md).

## Run
```bash
godot --path .            # play
godot --path . -e         # open in the editor
./run_tests.sh            # all headless test suites (movement, combat, animation)
```

## Docs
- [docs/DESIGN.md](docs/DESIGN.md): pillars, scope, milestones
- [docs/mechanics/](docs/mechanics/README.md): every mechanic as a testable rule, and the work order
- [docs/mechanics/controls.md](docs/mechanics/controls.md): **all controls**
- [docs/ANIMATION_CONTRACT.md](docs/ANIMATION_CONTRACT.md): **how to plug in the character model**

## Where things live
| Path | What |
|---|---|
| `scripts/player/player.gd` | Movement state machine (run, jump, tumble, walls) |
| `scripts/player/moves.gd` | **Every combat timing + the cancel table** |
| `scripts/player/combat.gd` | Combat actions, weapons, hits |
| `scripts/combat/weapon.gd` | Weapon data |
| `scripts/player/animation_contract.gd` | Gameplay state → animation name |
| `scripts/player/player_visual.gd` | Capsule placeholder or plugged-in model |
| `assets/characters/player.glb` | Drop the character model here |
