#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$PROJECT_DIR"
PORT="${PORT:-3000}"
DIST_DIR="$PROJECT_DIR/dist"
OUTPUT_FILE="/home/runner/work/_temp/omgithub-web/deployment-output.json"

# This is a dependency-free static project; copying the entry point is its build.
/usr/bin/time -p mkdir -p "$DIST_DIR"
/usr/bin/time -p cp "$PROJECT_DIR/index.html" "$DIST_DIR/index.html"
/usr/bin/time -p mkdir -p "$(dirname "$OUTPUT_FILE")"
/usr/bin/time -p python3 - "$PROJECT_DIR" "$DIST_DIR" "$OUTPUT_FILE" <<'PY'
import json, os, sys
project, directory, output = map(os.path.realpath, sys.argv[1:])
if os.path.commonpath((project, directory)) != project or not os.path.isfile(os.path.join(directory, "index.html")):
    raise SystemExit("Built static directory must be inside the project and contain index.html")
with open(output, "w", encoding="utf-8") as f:
    json.dump({"project": project, "directory": directory}, f)
PY

# Keep the static server in the foreground for the controller-owned tmux session.
exec /usr/bin/time -p python3 -m http.server "$PORT" --bind 0.0.0.0 --directory "$DIST_DIR"
