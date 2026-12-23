#!/usr/bin/env bash
# Open a model in the Pract model viewer.
#   ./tools/view.sh            -> sword
#   ./tools/view.sh sword      -> assets/models/sword.glb
#   ./tools/view.sh path/to/x.glb
# The viewer reloads the file automatically when it changes on disk.
set -euo pipefail
cd "$(dirname "$0")/.."
GODOT="${GODOT:-$(command -v godot || command -v godot4)}"
exec "$GODOT" --path . res://scenes/model_viewer.tscn -- "${1:-sword}"
