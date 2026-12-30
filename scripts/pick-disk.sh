#!/usr/bin/env bash
# Print the directory to work in on a throwaway hosted runner: the first of /mnt and /opt with room for iOS. When
# neither has it, remove preinstalled toolchains this job does not use, then look again.
set -euo pipefail
need=52
free() { df -Pk "$1" | awk 'NR==2 {printf "%d", $4/1048576}'; }
pick() { for d in /mnt /opt; do [ ! -d "$d" ] || [ "$(free "$d")" -lt $need ] || { echo "$d/x86sim-trial"; return 0; }; done; return 1; }
df -h / /mnt >&2 || true
if ! pick; then
	[ "${GITHUB_ACTIONS:-}" = true ] || { echo "not enough disk" >&2; exit 1; }
	sudo rm -rf /usr/local/lib/android /usr/share/dotnet /opt/ghc /usr/local/.ghcup /usr/share/swift /opt/hostedtoolcache/CodeQL
	df -h / /mnt >&2 || true
	pick || { echo "not enough disk" >&2; exit 1; }
fi
