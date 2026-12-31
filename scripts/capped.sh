#!/usr/bin/env bash
# Run a command, and every process x86Sim starts for it, inside a cgroup with fewer CPUs and less memory, without swap.
#   capped.sh NAME CPUS MEMORY CMD...     e.g. capped.sh 2cpu-4gb 0-1 4G bash scripts/trial.sh
# x86Sim puts its devices in x86sim.slice of the user's systemd manager, so the limit goes on the slice above that manager
# and the command itself runs as a service of the same manager. What was applied and what was used goes to $EVIDENCE/NAME.
set -uo pipefail
NAME=$1 CPUS=$2 MEMORY=$3
shift 3
OUT=${TRIAL_EVIDENCE:?}/$NAME
SLICE=user-$(id -u).slice
CG=/sys/fs/cgroup/user.slice/$SLICE
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
mkdir -p "$OUT"

sudo -n loginctl enable-linger "$(id -un)"
systemctl --user start default.target 2>/dev/null || true
sudo -n swapoff -a
sync
echo 3 | sudo -n tee /proc/sys/vm/drop_caches > /dev/null
sudo -n systemctl set-property --runtime "$SLICE" AllowedCPUs="$CPUS" MemoryMax="$MEMORY" MemorySwapMax=0 || exit 1
sleep 2

applied() {
	echo "cgroup=$CG"
	echo "cpus=$(cat "$CG/cpuset.cpus.effective")"
	echo "memory.max=$(cat "$CG/memory.max")"
	echo "memory.swap.max=$(cat "$CG/memory.swap.max")"
	echo "host swap total: $(awk '/^SwapTotal/ {print $2}' /proc/meminfo) kB"
}
applied | tee "$OUT/cap.txt"
cp "$CG/memory.events" "$OUT/.events0"
since=$(date '+%F %T')

big_outside() { # processes over 30 MB that are not under the limited slice
	ps -eo rss=,pid=,comm=,cgroup= | awk -v s="/$SLICE/" '$1 > 30720 && index($0, s) == 0 {print $3}' | sort -u
}
big_outside > "$OUT/.outside0"
(
	n=0
	echo "epoch,used_mb,anon_mb,shmem_mb,file_mb,oom_kills,refaults,mem_stall_us,procs"
	while sleep 1; do
		read -r cur < "$CG/memory.current"
		stat=$(awk '/^(anon|shmem|file) /{v[$1]=int($2/1048576)} /^workingset_refault_file /{r=$2} END {printf "%d,%d,%d,%s", v["anon"], v["shmem"], v["file"], r}' "$CG/memory.stat")
		kills=$(awk '/^oom_kill /{print $2}' "$CG/memory.events")
		stall=$(awk '/^full/{sub("total=","",$5); print $5}' "$CG/memory.pressure" 2>/dev/null)
		echo "$(date +%s),$((cur / 1048576)),${stat%,*},$kills,${stat##*,},$stall,$(cat "$CG/pids.current" 2>/dev/null)"
		n=$((n + 1))
		if [ $((n % 10)) = 0 ]; then
			big_outside >> "$OUT/.outside1"
			{
				echo "--- $(date -u +%T) largest processes in the limited group: rss_kB cpus command cgroup"
				# shellcheck disable=SC2009 # pgrep cannot print the memory
				ps -eo rss=,pid=,comm=,cgroup= | grep -F "/$SLICE/" | sort -rn | head -8 | while read -r rss pid comm cg; do
					echo "$rss $(awk '/^Cpus_allowed_list/ {print $2}' "/proc/$pid/status" 2>/dev/null) $comm ${cg##*service/}"
				done
			} > "$OUT/processes-now.txt"
			# keep the picture taken while a device's scope was there
			if grep -q 'x86sim.slice' "$OUT/processes-now.txt"; then cp "$OUT/processes-now.txt" "$OUT/processes.txt"; fi
		fi
	done
) > "$OUT/cgroup.csv" &
sampler=$!

envs=()
for v in PATH HOME XDG_RUNTIME_DIR TRIAL_ROOT BEFORE_APP AFTER_APP TRIAL_POOL MIN_CPUS DBUS_SESSION_BUS_ADDRESS; do
	[ -z "${!v:-}" ] || envs+=(--setenv="$v=${!v}")
done
systemd-run --user --pipe --wait --collect --quiet -p OOMPolicy=continue --unit="trial-$NAME" --working-directory="$PWD" \
	"${envs[@]}" --setenv=TRIAL_EVIDENCE="$OUT" "$@"
rc=$?

kill "$sampler" 2>/dev/null
wait "$sampler" 2>/dev/null
{
	applied
	echo "exit code of the command: $rc"
	echo "== memory events, before | after"
	paste -d'|' "$OUT/.events0" "$CG/memory.events"
	echo "== peaks"
	awk -F, 'NR>1 {if ($2>u) u=$2; if ($3+$4>a) a=$3+$4} END {printf "used incl. file cache=%d MB, anonymous+shared=%d MB\n", u, a}' "$OUT/cgroup.csv"
	awk -F, 'NR==2 {r=$7; s=$8} END {printf "file pages read back after eviction=%d, time everything waited for memory=%.1f s\n", $7-r, ($8-s)/1000000}' "$OUT/cgroup.csv"
	echo "== new processes over 30 MB outside the limited group (expected: none of x86Sim's)"
	sort -u "$OUT/.outside1" 2>/dev/null | comm -13 "$OUT/.outside0" -
	echo "== kernel out-of-memory messages"
	sudo -n journalctl -k --since "$since" --no-pager 2>/dev/null | grep -iE 'oom|out of memory|killed process' | cut -c1-260 | tail -25
} > "$OUT/cap-result.txt" 2>&1
rm -f "$OUT/processes-now.txt"
cat "$OUT/cap-result.txt" "$OUT/processes.txt" 2>/dev/null
exit $rc
