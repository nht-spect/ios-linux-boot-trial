#!/usr/bin/env bash
# On macOS: build the two versions of the sample app for the arm64 iOS simulator into OUT/before and OUT/after.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
out=${1:?build.sh OUT}
for v in before after; do
	app=$out/$v/BootTrial.app
	mkdir -p "$app"
	flags=()
	[ "$v" = before ] || flags=(-D AFTER)
	xcrun -sdk iphonesimulator swiftc -O -swift-version 5 -target arm64-apple-ios17.0-simulator \
		${flags[@]+"${flags[@]}"} -o "$app/BootTrial" "$here/main.swift"
	cp "$here/Info.plist" "$app/"
	codesign --force --sign - "$app"
done
