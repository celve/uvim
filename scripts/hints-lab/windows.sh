#!/bin/bash
set -euo pipefail

if [[ $# == 3 ]]; then
    echo "$2" > "$LAB_DIR/$1.state"
    build/Build/Products/Release/uvim-scan lab --pid "$3" > "$LAB_DIR/$1.pending"
    mv "$LAB_DIR/$1.pending" "$LAB_DIR/$1.run"
    exit
fi

measure() {
    echo "Measuring $1" >&2
    "$LAB_DIR/Window" "$1" "$2" "${3:--}" "$0" || { echo "Measurement failed for $1" >&2; exit 1; }
}
measure calculator com.apple.calculator
measure finder com.apple.finder file:///System/Library/
measure settings com.apple.systempreferences x-apple.systempreferences:com.apple.Accessibility-Settings.extension
measure mail com.apple.mail
measure music com.apple.Music
measure notes com.apple.Notes
measure linear com.linear
measure notion notion.id
measure slack com.tinyspeck.slackmacgap
measure code com.microsoft.VSCode
for page in github=https://github.com/swiftlang/swift wiki=https://en.wikipedia.org/wiki/Keyboard_shortcut news=https://edition.cnn.com/; do
    measure "chrome-${page%%=*}" com.google.Chrome "${page#*=}"
    measure "safari-${page%%=*}" com.apple.Safari "${page#*=}"
done
measure canvas com.google.Chrome https://threejs.org/examples/webgl_geometry_cube.html
