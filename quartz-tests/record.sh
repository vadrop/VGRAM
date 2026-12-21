set -euo pipefail
mkdir -p Quartz.app
# Only the shared overlay is needed, without ASDisplayNode's list adapter.
echo 'let vgIslandLabelChangedNotification = Notification.Name("test.island")' > Overlay.swift
sed '/^import AsyncDisplayKit/d; /^\/\/ Used by conventional/,$d' submodules/Display/Source/VGQuartz.swift >> Overlay.swift
sed -n '/^public enum VadoGramListRow/,/^private final class VadoGramListArguments/{ /^private final class VadoGramListArguments/!p; }' Swiftgram/SGSettingsUI/Sources/VadoGramList.swift >> Overlay.swift
sed '/^import AccountContext/d; /^import Display/d; /^import TelegramPresentationData/d' Swiftgram/SGSettingsUI/Sources/VGGradientSettings.swift >> Overlay.swift
xcrun -sdk iphonesimulator swiftc -warnings-as-errors -target "$(uname -m)-apple-ios17.0-simulator" -swift-version 5 -parse-as-library Overlay.swift quartz-tests/App.swift -o Quartz.app/Quartz
cat > Quartz.app/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.vgram.QuartzPreview</string>
<key>CFBundleName</key><string>Quartz</string>
<key>CFBundleExecutable</key><string>Quartz</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>UILaunchScreen</key><dict/>
</dict></plist>
PLIST
codesign --force -s - Quartz.app
device=$(xcrun simctl list devices available -j | python3 -c 'import json,sys;print([d["udid"] for k,ds in json.load(sys.stdin)["devices"].items() if "iOS" in k for d in ds if d["name"].startswith("iPhone")][-1])')
xcrun simctl bootstatus "$device" -b
xcrun simctl install "$device" Quartz.app
xcrun simctl launch --stdout=/tmp/qout --stderr=/tmp/qerr "$device" com.vgram.QuartzPreview
sleep 4
xcrun simctl io "$device" recordVideo --codec=h264 --force quartz.mp4 >capture.log 2>&1 &
rec=$!
for i in {1..50}; do grep -q 'Recording started' capture.log && break; sleep 0.1; done
sleep 24
kill -INT "$rec"
wait "$rec" || test -s quartz.mp4
cat capture.log

root=$(xcrun simctl get_app_container "$device" com.vgram.QuartzPreview data)
tail -60 /tmp/qerr || true
tail -10 /tmp/qout || true
grep -q PASS "$root/Documents/result.txt"
echo "Applied speed, style and all three presets"
