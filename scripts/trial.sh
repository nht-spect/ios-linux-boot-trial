#!/usr/bin/env bash
# After setup.sh: boot iOS, then install and open the two versions of the sample app and measure frames.
#   BEFORE_APP=/path/BootTrial.app AFTER_APP=/path/BootTrial.app bash trial.sh
# Without the apps it stops after the iOS boot.
set -euo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$HERE/common.sh"

BUNDLE_ID=org.example.boottrial
BEFORE_APP=${BEFORE_APP:-}
AFTER_APP=${AFTER_APP:-}
DEV=

[ -x "$X86SIM_CI_DIR/bin/x86sim" ] || die "run setup.sh first"
mkdir -p "$EVIDENCE"
rm -f "$EVIDENCE/result.txt"
start_sampler trial

finish() {
	local rc=$?
	trap - EXIT
	[ $rc = 0 ] || tail -n 60 "$X86SIM_DATA/var/device-a64-$DEV/data/var/log/x86sim-openurl.log" > "$EVIDENCE/device-log.txt" 2>/dev/null || true
	"$CI" down >/dev/null 2>&1 || true
	stop_sampler
	report
	exit $rc
}
trap finish EXIT

verdict() { echo "$1: $2" | tee -a "$EVIDENCE/result.txt" >&2; }

report() {
	{
		echo "== timings (seconds)"; cat "$EVIDENCE/timings.csv" 2>/dev/null
		echo "== peaks"
		awk -F, '$2>c {c=$2} $3>m {m=$3} $4>d {d=$4} {s+=$2; n++} END {if (n) printf "cpu_peak=%d%% cpu_avg=%d%% ram_peak=%dMiB disk_peak=%dMiB\n", c, s/n, m, d}' "$EVIDENCE"/resources-*.csv
		echo "== frames"; cat "$EVIDENCE"/fps-*.txt 2>/dev/null
		echo "== result"; cat "$EVIDENCE/result.txt" 2>/dev/null
	} > "$EVIDENCE/report.txt" 2>/dev/null || true
	cat "$EVIDENCE/report.txt" >&2
}

launched() { grep -qF "$BUNDLE_ID" <<< "$(sim --phone "$DEV" ps 2>/dev/null)"; }

fps() { sim --phone "$DEV" fps 15 > "$EVIDENCE/fps-$1.txt" 2>&1 || true; }

# opened TEXT: the app shows TEXT, read from the accessibility tree (one read takes about 2 s)
opened() {
	local end=$((SECONDS + 180))
	while [ $SECONDS -lt $end ]; do
		if grep -q "$1" <<< "$(sim --phone "$DEV" snapshot 2>/dev/null)"; then return 0; fi
		sleep 0.5
	done
	return 1
}
open_app() { sim --phone "$DEV" launch "$BUNDLE_ID" && opened "$1"; }

# shot NAME APP TEXT: install that version, open it until TEXT shows, keep its picture and accessibility tree
shot() {
	sim --phone "$DEV" terminate "$BUNDLE_ID" >/dev/null 2>&1 || true
	step "$1-install" sim --phone "$DEV" install "$2" || return 1
	step "$1-open" open_app "$3" || return 1
	sim --phone "$DEV" wait still 60 || true
	sim --phone "$DEV" screenshot "$EVIDENCE/$1.png" || return 1
	sim --phone "$DEV" snapshot > "$EVIDENCE/$1.tree.txt" 2>&1 || true
	launched
}

# x86Sim refuses to boot while the 1-minute load is at or above twice the CPUs, and setup.sh has just kept them busy.
settle() {
	local end=$((SECONDS + 600))
	while [ $SECONDS -lt $end ]; do
		awk -v c="$(nproc)" '{exit !($1 < c / 2)}' /proc/loadavg && return 0
		sleep 5
	done
	say "load is still $(cut -d' ' -f1 /proc/loadavg)"
}
step settle settle
if step boot-ios "$CI" boot 1; then verdict 1-ios-boots PASS; else verdict 1-ios-boots FAIL; exit 1; fi
# A pool keeps its free devices frozen; taking one thaws it and keeps it ours for the TTL.
DEV=$(sim pool take --pool "$X86SIM_CI_POOL" --ttl 7200 | tail -1)
[ -n "$DEV" ] || die "no ready device"
# the home screen was frozen the moment it appeared: let it finish drawing its icons
sleep 20
sim --phone "$DEV" wait still 60 || true
sim --phone "$DEV" screenshot "$EVIDENCE/home.png"
sim --phone "$DEV" status_bar override --time 9:41 || true


if [ -z "$BEFORE_APP" ] || [ -z "$AFTER_APP" ]; then say "no sample app given: stopping after the iOS boot"; exit 0; fi
if step before shot before "$BEFORE_APP" "from BEFORE"; then verdict 2-app-opens PASS; else verdict 2-app-opens FAIL; exit 1; fi

# Frames are only drawn while something moves, so scroll the list during the measurement.
(
	end=$((SECONDS + 18))
	while [ $SECONDS -lt $end ]; do
		sim --phone "$DEV" swipe "200,650" "200,250" >/dev/null 2>&1 || true
		sim --phone "$DEV" swipe "200,250" "200,650" >/dev/null 2>&1 || true
	done
) &
mover=$!
fps scroll
wait "$mover" || true

if ! step after shot after "$AFTER_APP" "from AFTER"; then
	verdict 3-before-after FAIL
elif grep -q "from BEFORE" "$EVIDENCE/before.tree.txt" && grep -q "from AFTER" "$EVIDENCE/after.tree.txt" &&
	! cmp -s "$EVIDENCE/before.png" "$EVIDENCE/after.png"; then
	verdict 3-before-after PASS
else
	verdict 3-before-after "FAIL (the two screens do not show the change)"
fi
