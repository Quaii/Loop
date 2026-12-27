#!/bin/zsh
# Builds the app for the simulator. The output goes to a folder outside of the project.
cd "${0:A:h}/.."; O=${1:-$TMPDIR/loop-build}; mkdir -p $O; export PATH=/opt/homebrew/bin:$PATH
xcodegen -q
xcodebuild -project Pulse.xcodeproj -scheme Pulse -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath $O/dd ARCHS=arm64 build > $O/build.txt 2>&1
grep -E "^/.*error:|^\*\* BUILD" $O/build.txt | sort -u | cut -c1-260 | head -30
