# shellcheck shell=bash
# Paths, timing and the CPU/RAM/disk sampler shared by setup.sh and trial.sh.
ROOT=${TRIAL_ROOT:-/opt/x86sim-trial}
EVIDENCE=${TRIAL_EVIDENCE:-$ROOT/evidence}
# shellcheck disable=SC2034 # used by the scripts that source this file
CI=$ROOT/x86sim-ci.sh
export X86SIM_DATA=$ROOT/data X86SIM_CACHE=$ROOT/cache X86SIM_CI_DIR=$ROOT/ci
export X86SIM_CI_RUNTIME=24B8117 X86SIM_CI_MODEL="iPhone 17 Pro" X86SIM_CI_POOL=${TRIAL_POOL:-trial} X86SIM_CI_BASE=trial-base
# 1x draws 402x874 (cheapest), fast draws 804x1748
export X86SIM_CI_FIDELITY=${FIDELITY:-fast}
SAMPLER_PID=

say() { printf '[trial] %s\n' "$*" >&2; }
die() { say "ERROR: $*"; exit 1; }
sim() { "$X86SIM_CI_DIR/bin/x86sim" "$@"; }
existing_parent() { local d=$1; while [ ! -d "$d" ]; do d=$(dirname "$d"); done; printf %s "$d"; }

# step NAME CMD...: run it, append NAME,seconds,exit code to timings.csv, keep its exit code
step() {
	local name=$1 t0 rc=0
	shift
	say "$name ..."
	t0=$(date +%s.%N)
	"$@" || rc=$?
	awk -v n="$name" -v a="$t0" -v b="$(date +%s.%N)" -v r="$rc" 'BEGIN {printf "%s,%.1f,%d\n", n, b-a, r}' >> "$EVIDENCE/timings.csv"
	return $rc
}

# every 2 s: epoch, CPU busy %, RAM used MiB, disk used MiB on ROOT's filesystem
start_sampler() {
	(
		trap - EXIT
		read -r _ u n s i w q sq st _ < /proc/stat
		pt=$((u + n + s + i + w + q + sq + st)) pi=$((i + w))
		while sleep 2; do
			read -r _ u n s i w q sq st _ < /proc/stat
			t=$((u + n + s + i + w + q + sq + st)) idle=$((i + w))
			[ $((t - pt)) -gt 0 ] || continue
			mem=$(awk '/^MemTotal/ {t=$2} /^MemAvailable/ {a=$2} END {printf "%d", (t-a)/1024}' /proc/meminfo)
			disk=$(df -Pm "$ROOT" | awk 'NR==2 {print $3}')
			echo "$(date +%s),$((100 * (t - pt - idle + pi) / (t - pt))),$mem,$disk"
			pt=$t pi=$idle
		done
	) > "$EVIDENCE/resources-$1.csv" &
	SAMPLER_PID=$!
}
stop_sampler() { [ -z "$SAMPLER_PID" ] || kill "$SAMPLER_PID" 2>/dev/null || true; SAMPLER_PID=; }
