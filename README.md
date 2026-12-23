# Pract

A practice-based third-person action game: **skill beats level**.
Built with [Godot 4.8](https://godotengine.org/). See [docs/DESIGN.md](docs/DESIGN.md).

## Run
```bash
godot --path .            # play
godot --path . -e         # open in the editor
godot --headless --path . -s tests/movement_test.gd   # movement tests
```

## Controls (M1 sandbox)
| Key | Action |
|---|---|
| WASD | Move |
| Space | Jump / wall jump |
| Shift or double-tap a direction | Dash |
| Space during a dash | Dash-jump (keeps speed) |
| Jump into a wall | Wall run (moving along it) / climb (facing it) |
| R | Respawn |
| F3 | Toggle debug HUD |
| Esc | Free the mouse |
