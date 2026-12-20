set -euo pipefail
cd Swiftgram/SGSettingsUI/Sources
xcrun swiftc -frontend -parse VGFavorite.swift VadoGramList.swift VadoGramHub.swift SGSettingsController.swift VGThemePickerController.swift VGGradientSettings.swift VGMoreFeatures.swift AyuGram{BioNowPlayingScreen,FakeGiftsScreen,FakeLocationController,FloatingSettingsController,NotificationRulesController,VoiceEffectsController}.swift
tmp=$(mktemp -d)
echo 'import Foundation' > "$tmp/main.swift"
sed -n '/^struct VGFavorite {/,/^    func toggle(in view: UIView/{ /func toggle(in view: UIView/!p; }' VGFavorite.swift >> "$tmp/main.swift"
cat >> "$tmp/main.swift" <<'SWIFT'
}
func vgCheckpoint() {}
func vadoGramNotifySettingsChanged() {}
let old = "pin/appearance/slider(stickerSize)"
UserDefaults.standard.set([old],forKey:"vadogram.quickPins")
let a = VGFavorite("detail/voice/30","Эквалайзер","Голос")
let b = VGFavorite("list/gradient/animation","Переливы","Градиент")
precondition(a.toggle())
precondition(b.toggle())
precondition(VGFavorite.ids == [b.id,a.id,old])
precondition(VGFavorite.saved(a.id)?.title == a.title)
precondition(!a.toggle())
precondition(VGFavorite.ids == [b.id,old])
precondition(VGFavorite.saved(a.id) == nil)
precondition(a.toggle())
precondition(VGFavorite.ids == [a.id,b.id,old])
print("Favorite persistence, removal, insertion order, legacy pins OK")
SWIFT
xcrun swift "$tmp/main.swift"
cat > "$tmp/Press.swift" <<'SWIFT'
import UIKit
func vgCheckpoint() {}
func vadoGramNotifySettingsChanged() {}
SWIFT
sed -n '/^struct VGFavorite {/,/^final class VGFavoriteList {/{ /^final class VGFavoriteList {/!p; }' VGFavorite.swift >> "$tmp/Press.swift"
xcrun -sdk iphonesimulator swiftc -warnings-as-errors -swift-version 5 -typecheck -target "$(uname -m)-apple-ios17.0-simulator" "$tmp/Press.swift"
