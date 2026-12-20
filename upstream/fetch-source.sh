#!/usr/bin/env bash
# Fetch the exact upstream version (including its own pinned Git submodules).
# Upstream retains its original GPL licence and contributor history.
set -euo pipefail
dir="${1:-x86sim-source}"
[[ ! -e "$dir" ]] || { echo "Destination already exists: $dir" >&2; exit 1; }
git clone --branch v0.18.0 --recurse-submodules https://github.com/x86sim/x86sim.git "$dir"
test "$(git -C "$dir" rev-parse HEAD)" = 629d26c87fa292bdafedea2974c3fece9ad1e837
git -C "$dir" submodule status --recursive
