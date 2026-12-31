#!/usr/bin/env bash
# Print the measurements, and half-size copies of the screenshots as base64 JPEG, so the log alone shows what happened.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$HERE/common.sh"

for f in "$EVIDENCE"/*.txt "$EVIDENCE"/timings.csv; do
	[ -f "$f" ] || continue
	echo "=== $(basename "$f")"
	head -c 20000 "$f"
	echo
done
for f in "$EVIDENCE"/*.png; do
	[ -f "$f" ] || continue
	echo "=== $(basename "$f") sha256 $(sha256sum "$f" | cut -d' ' -f1)"
	echo "JPEG-BEGIN $(basename "$f" .png)"
	ffmpeg -v error -i "$f" -vf scale=iw/2:-2 -q:v 4 -f mjpeg - < /dev/null | base64 -w 1000
	echo "JPEG-END"
done
exit 0
