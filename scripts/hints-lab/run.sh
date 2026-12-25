#!/bin/bash
# Run on a dedicated Mac with Accessibility granted and no user input during the run.
set -euo pipefail
cd "$(dirname "$0")/../.."
lab="$PWD/scripts/hints-lab"
LAB_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hints.XXXXXXXX")"
export LAB_DIR
trap 'rm -r "$LAB_DIR"' EXIT
export LAB_CODE="${LAB_CODE:-$LAB_DIR/Visual Studio Code.app}"
if [[ ! -d "$LAB_CODE" ]]; then
    curl -fsSL https://update.code.visualstudio.com/latest/darwin-arm64/stable -o "$LAB_DIR/code.zip"
    ditto -xk "$LAB_DIR/code.zip" "$LAB_DIR"
fi
codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = UBF8T346G9' "$LAB_CODE"
mkdir -p "$LAB_DIR/portable/user-data/User"
echo '{"workbench.startupEditor":"none","telemetry.telemetryLevel":"off","update.mode":"none","chat.disableAIFeatures":true}' > "$LAB_DIR/portable/user-data/User/settings.json"
echo sample > "$LAB_DIR/a.txt"
make build SCHEME=uvim-scan CONFIG=Release SIGN=- >&2
swiftc "$lab/Window.swift" -o "$LAB_DIR/Window"
# An optional screen lease wraps only the part that drives apps.
status=0
"$@" "$lab/windows.sh" || status=$?
python3 "$lab/score.py" "$LAB_DIR" | tee build/hints-lab.txt
exit "$status"
