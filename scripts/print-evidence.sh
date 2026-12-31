#!/usr/bin/env bash
# Print the measurements, and half-size copies of the screenshots as base64 JPEG, so the log alone shows what happened.
set -uo pipefail
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=common.sh
. "$HERE/common.sh"

shopt -s nullglob
for f in "$EVIDENCE"/*.txt "$EVIDENCE"/timings.csv "$EVIDENCE"/*/*.txt; do
	[ -f "$f" ] || continue
	echo "=== ${f#"$EVIDENCE"/}"
	head -c 20000 "$f"
	echo
done
for f in "$EVIDENCE"/*.png "$EVIDENCE"/*/*.png; do
	[ -f "$f" ] || continue
	echo "=== ${f#"$EVIDENCE"/} sha256 $(sha256sum "$f" | cut -d' ' -f1)"
	name=${f#"$EVIDENCE"/}
	echo "JPEG-BEGIN $(tr / _ <<< "${name%.png}")"
	ffmpeg -v error -i "$f" -vf scale=iw/2:-2 -q:v 4 -f mjpeg - < /dev/null | base64 -w 1000
	echo "JPEG-END"
done
exit 0
