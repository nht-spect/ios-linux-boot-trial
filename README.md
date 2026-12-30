# iOS boot trial

Checks whether [x86Sim](https://github.com/x86sim/x86sim) v0.23.0 boots an iOS simulator on an ordinary Linux machine without a GPU, and whether a script can take a before/after pair of a small sample app there.

- `sample-app/`: the app under test, in two versions that differ in one title
- `scripts/setup.sh`: installs x86Sim (pinned version) and downloads the iOS runtime from Apple
- `scripts/trial.sh`: boots iOS, opens both versions, takes the screenshots, measures time, CPU, RAM, disk and frame rate

Run it from the Actions tab (`iOS boot trial`). Results are in the run's summary and in its `evidence` artifact. No Apple file is stored in this repository, its artifacts or its caches.
