#!/bin/zsh
# Builds the iPhone and the Mac app into Downloads, without an Apple signature.
# tools/pack.sh 0.45 test   a build to try out: Loop-0.45-test.ipa
# tools/pack.sh 0.45        the release: Loop-0.45.ipa
P=${0:A:h:h}; V=$1; N=Loop-$V${2:+-$2}; O=${TMPDIR%/}/loop-pack; cd $P; export PATH=$PATH:/opt/homebrew/bin; mkdir -p $O
[[ -n $V ]] && grep -q "version: \"$V\"" App/Screens/WhatsNew.swift || { echo "no changelog entry for $V"; exit 1; }
[[ -n $2 || $(git branch --show-current) == main ]] || { echo "a release is built from main"; exit 1; }
xcodegen generate >/dev/null || exit 1
xcodebuild -project Pulse.xcodeproj -scheme Pulse -configuration Release -destination 'generic/platform=iOS' -derivedDataPath $O/rel CODE_SIGNING_ALLOWED=NO build > $O/rel.txt 2>&1 || { grep error: $O/rel.txt | head; exit 1; }
xcodebuild -project Pulse.xcodeproj -scheme PulseMac -configuration Release -destination 'generic/platform=macOS' -derivedDataPath $O/mac build > $O/mac.txt 2>&1 || { grep error: $O/mac.txt | head; exit 1; }
rm -rf $O/ipa; mkdir -p $O/ipa/Payload; ditto $O/rel/Build/Products/Release-iphoneos/Pulse.app $O/ipa/Payload/Pulse.app; cd $O/ipa; A=Payload/Pulse.app
codesign --force --deep --sign - $A 2>/dev/null
for x in $A/PlugIns/*.appex; do codesign --force --sign - --entitlements $P/Widgets/Widgets.entitlements $x 2>/dev/null; done
codesign --force --sign - --entitlements $P/App/Pulse.entitlements $A 2>/dev/null
rm -f ~/Downloads/$N.ipa
codesign --verify --deep --strict $A && zip -qry ~/Downloads/$N.ipa Payload && unzip -tq ~/Downloads/$N.ipa || exit 1
ditto -c -k --keepParent $O/mac/Build/Products/Release/Loop.app ~/Downloads/$N-Mac.zip
plutil -p $A/Info.plist | grep -E 'ShortVersion|BundleVersion'; ls -la ~/Downloads/$N* | awk '{print $5,$NF}'
