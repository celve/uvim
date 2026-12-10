#!/bin/bash
# Prints the version of the next beta of project.yml's MARKETING_VERSION, numbered one past the highest
# of its betas tagged on origin, which `make publish CHANNEL=beta` tags.
set -euo pipefail
die() { echo "error: $*" >&2; exit 1; }

base=$(sed -n 's/^ *MARKETING_VERSION: *"\([^"]*\)".*/\1/p' "$(dirname "$0")/../project.yml")
case $base in '' | *[!0-9.]*) die "project.yml's MARKETING_VERSION is not a plain version: '$base'" ;; esac
tags=$(git ls-remote --tags --refs origin "v$base" "v$base-beta.*") || die "could not read origin's tags"
! grep -qx "[0-9a-f]*[[:space:]]refs/tags/v${base//./\\.}" <<<"$tags" ||
    die "v$base is released: bump MARKETING_VERSION in project.yml for the next beta"
last=$(sed -n "s|.*refs/tags/v${base//./\\.}-beta\.\([0-9][0-9]*\)$|\1|p" <<<"$tags" | sort -n | tail -1)
echo "$base-beta.$((${last:-0} + 1))"
