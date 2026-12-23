# Developing Prune

Requires macOS 26, Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen). No third-party
dependencies, not sandboxed, ad-hoc signed.

## Build, test, run

```sh
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
xcodegen generate
xcodebuild -project Prune.xcodeproj -scheme Prune -configuration Debug -derivedDataPath build build
xcodebuild -project Prune.xcodeproj -scheme Prune -configuration Debug -derivedDataPath build test
open build/Build/Products/Debug/Prune.app
```

Every push to `main` and every pull request is built and tested by GitHub Actions. Pushing a tag
such as `v1.0.1` builds the release app and publishes it as a GitHub release.

## Timing the scan

A read-only benchmark times the two slow scanners against this Mac's real folders. It is skipped
unless you pass an output file:

```sh
TEST_RUNNER_PRUNE_BENCH=/tmp/bench.txt xcodebuild -project Prune.xcodeproj -scheme Prune \
  -derivedDataPath build test -only-testing:PruneTests/ScanBenchmark
```

## Icon and brand

`sh Tools/make_icons.sh` regenerates every icon size from `docs/brand/icon.svg`. The logo, colours and
voice are described in [BRAND.md](BRAND.md). The design is written up in [DESIGN.md](DESIGN.md), and
every removal command is listed in [WHAT-PRUNE-REMOVES.md](WHAT-PRUNE-REMOVES.md).
