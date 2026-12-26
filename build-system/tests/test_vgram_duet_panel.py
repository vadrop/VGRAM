"""Regression guards for the floating shared-listening overlay routing.

The macOS preflight compiles the real Swift geometry/persistence tests.
These checks verify the actual UIKit target/action wiring on platforms
where an iOS simulator is unavailable.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
PANEL = (ROOT / "submodules/TelegramUI/Sources/VGDuetPanel.swift").read_text(encoding="utf-8")
WINDOW = (ROOT / "submodules/Display/Source/WindowContent.swift").read_text(encoding="utf-8")
ROOM = (ROOT / "submodules/TelegramUI/Sources/VGDuet.swift").read_text(encoding="utf-8")


class FloatingOverlayTests(unittest.TestCase):
    def test_registered_existing_window_and_passthrough(self):
        self.assertIn("mainWindow.presentInGlobalOverlay(controller)", PANEL)
        self.assertNotIn("window.addSubview(self)", PANEL)
        self.assertIn("panel.superview === self", PANEL)
        self.assertIn("panel.alpha > 0.01", PANEL)
        self.assertIn("!panel.isHidden", PANEL)
        self.assertIn("convert(point, to: panel)", PANEL)
        self.assertIn("panel.point(inside: point, with: event)", PANEL)
        self.assertIn("return panel.hitTest(point, with: event)", PANEL)
        self.assertIn("UIBezierPath(roundedRect: bounds, cornerRadius: cornerRadius).contains(point)", PANEL)
        self.assertIn("navigationController.presentOverlay(controller: controller, inGlobal: true)", WINDOW)

    def test_independent_controls_and_drag(self):
        self.assertIn('#selector(playPause)', PANEL)
        self.assertIn('#selector(togglePanel)', PANEL)
        self.assertIn('#selector(closeSession)', PANEL)
        self.assertIn('button.addTarget(self, action: action, for: .touchUpInside)', PANEL)
        self.assertIn('room?.requestEndConfirmation()', PANEL)
        self.assertNotIn('room?.leave()', PANEL)
        self.assertNotIn('UITapGestureRecognizer', PANEL)
        self.assertIn('compactPan.cancelsTouchesInView = true', PANEL)
        self.assertIn('#selector(restorePanel), for: .touchUpInside', PANEL)
        self.assertIn('case .cancelled, .failed:', PANEL)
        self.assertIn('anchor = startAnchor', PANEL)
        self.assertIn('VGDuetPanelLayout.saveAnchor(anchor, key: positionKey)', PANEL)
        self.assertIn('func adjustSeek()', PANEL)
        self.assertIn('if !seek.isTracking { scrub() }', PANEL)

    def test_playback_snapshot_and_dismiss(self):
        self.assertIn('let snapshot = room.panelPlaybackState', PANEL)
        self.assertIn('snapshot == .playing && !expandedPresentation', PANEL)
        self.assertIn('UIApplication.shared.applicationState == .active', PANEL)
        self.assertIn('!UIAccessibility.isReduceMotionEnabled', PANEL)
        self.assertIn('compactSymbol.layer.removeAnimation(forKey: "VGDuetGlyphPulse")', PANEL)
        self.assertIn('panel?.dismissPanel()', ROOM)
        self.assertIn('self.panel = nil', PANEL)
        self.assertIn('guard let panel, panel.superview != nil else', PANEL)


if __name__ == "__main__":
    unittest.main()
