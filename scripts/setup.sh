#!/usr/bin/env bash
# Install x86Sim v0.23.0 and Apple's iOS 27.2 simulator runtime on a throwaway Ubuntu 24.04 x86-64 VM.
# Run as an ordinary user with passwordless sudo (not as root). No Apple ID is needed.
#   bash setup.sh           install, fetch iOS, boot one base device and keep it as a saved state
#   bash setup.sh --check   only check that this machine is big enough; changes nothing
set -euo pipefail

TAG=v0.23.0
CI_SHA256=8dcd04236a934381b683703d343ae8c610a5ffb83f19ed7ef3f9aee2f444d4cd
APPIMAGE_URL=https://github.com/x86sim/x86sim/releases/download/$TAG/x86sim-${TAG#v}-x86_64.AppImage
APPIMAGE_BYTES=244201976
# Set this from the first run's versions.txt so later installs must match it byte for byte.
APPIMAGE_SHA256=${APPIMAGE_SHA256:-}

HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$HERE/common.sh"

check_host() {
	local bad=0 mem disk cpus
	[ "$(uname -m)" = x86_64 ] || { say "FAIL: x86-64 needed"; bad=1; }
	[ "$(id -u)" != 0 ] || { say "FAIL: run as an ordinary user, not root"; bad=1; }
	cpus=$(nproc)
	mem=$(awk '/^MemTotal/ {printf "%d", $2/1048576}' /proc/meminfo)
	disk=$(df -Pk "$(existing_parent "$ROOT")" | awk 'NR==2 {printf "%d", $4/1048576}')
	say "host: $cpus vCPU, $mem GiB RAM, $disk GiB free for $ROOT, kernel $(uname -r)"
	[ "$cpus" -ge 4 ] || { say "FAIL: at least 4 vCPU"; bad=1; }
	[ "$mem" -ge 14 ] || { say "FAIL: a 16 GB machine is the smallest this trial covers"; bad=1; }
	# x86Sim asks for 45 GB free while it unpacks iOS; the rest is for x86Sim itself and the evidence
	[ -d "$X86SIM_DATA/runtimes" ] || [ "$disk" -ge 50 ] || { say "FAIL: 50 GiB free needed"; bad=1; }
	return $bad
}

check_host || exit 1
[ "${1:-}" != --check ] || exit 0

if ! mkdir -p "$ROOT" 2>/dev/null || [ ! -w "$ROOT" ]; then
	sudo -n install -d -o "$(id -u)" -g "$(id -g)" "$ROOT"
fi
mkdir -p "$X86SIM_CI_DIR" "$EVIDENCE"
start_sampler setup
trap stop_sampler EXIT

step packages sudo -n env DEBIAN_FRONTEND=noninteractive sh -c \
	'apt-get update -qq && apt-get install -y -qq curl jq ca-certificates uidmap fuse-overlayfs ffmpeg >/dev/null'

curl -fsSL --retry 3 -o "$CI" "https://raw.githubusercontent.com/x86sim/x86sim/$TAG/ci/x86sim-ci.sh"
echo "$CI_SHA256  $CI" | sha256sum -c --quiet - || die "x86sim-ci.sh is not the reviewed $TAG file"
chmod +x "$CI"

img=$ROOT/x86sim-$TAG.AppImage
[ -f "$img" ] || step download-x86sim curl -fsSL --retry 3 -o "$img" "$APPIMAGE_URL"
[ "$(stat -c %s "$img")" = "$APPIMAGE_BYTES" ] || die "$img has an unexpected size"
sum=$(sha256sum "$img" | cut -d' ' -f1)
[ -z "$APPIMAGE_SHA256" ] || [ "$sum" = "$APPIMAGE_SHA256" ] || die "AppImage sha256 $sum is not $APPIMAGE_SHA256"
printf 'x86sim=%s\nappimage_sha256=%s\nios_runtime=%s\nkernel=%s\ncpu=%s\n' "$TAG" "$sum" "$X86SIM_CI_RUNTIME" \
	"$(uname -r)" "$(awk -F': ' '/^model name/ {print $2; exit}' /proc/cpuinfo)" > "$EVIDENCE/versions.txt"

step install-x86sim "$CI" install "$img"
# About 8 GB from Apple, unpacked to about 30 GB, then one boot to the home screen that is kept as a saved state.
step prepare-ios "$CI" prepare
# Informational only: the install keeps a few directories only root can read, so a partial total must not stop the trial.
# shellcheck disable=SC2024 # the report file belongs to the ordinary user
sudo -n du -sm "$X86SIM_DATA" "$X86SIM_CACHE" "$X86SIM_CI_DIR" > "$EVIDENCE/disk-after-setup-mb.txt" || true
say "setup done; timings in $EVIDENCE/timings.csv"
