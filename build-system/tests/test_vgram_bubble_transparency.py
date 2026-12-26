"""Regression guard for transparent bubble rendering and account-switch caches.

These host tests check the actual production wiring and model the compositing
contract using synthetic pixels. UIKit raster/portal behavior is separately
covered by VGRAMBubbleTransparencyTests in the iOS XCTest target.
"""
from pathlib import Path
import math
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]
PRESENTATION = ROOT / "submodules/TelegramPresentationData/Sources"
BACKGROUND = ROOT / "submodules/ChatMessageBackground/Sources"
CHAT = ROOT / "submodules/TelegramUI/Components/Chat"


def source(path):
    return path.read_text(encoding="utf-8")


def shape_alpha(x, y, width, height, incoming, merge, tail):
    """A small analytic fixture with asymmetric grouped corners and a tail."""
    if incoming:
        x = width - 1 - x
    left, right, top, bottom = 1, width - 8, 1, height - 2
    radii = {
        "none": (8, 8, 8, 8),
        "top": (8, 8, 8, 3),
        "topside": (8, 8, 3, 3),
        "bottom": (8, 3, 8, 8),
        "both": (8, 3, 8, 3),
        "side": (8, 8, 3, 3),
        "extracted": (8, 8, 8, 8),
    }[merge]
    in_body = left <= x <= right and top <= y <= bottom
    if in_body:
        for cx, cy, radius, quadrant in [
            (left+radii[0], top+radii[0], radii[0], x < left+radii[0] and y < top+radii[0]),
            (right-radii[1], top+radii[1], radii[1], x > right-radii[1] and y < top+radii[1]),
            (left+radii[2], bottom-radii[2], radii[2], x < left+radii[2] and y > bottom-radii[2]),
            (right-radii[3], bottom-radii[3], radii[3], x > right-radii[3] and y > bottom-radii[3]),
        ]:
            if quadrant and math.hypot(x-cx, y-cy) > radius:
                in_body = False
    in_tail = tail and merge in ("none", "bottom") and right-4 <= x <= width-2 and bottom-4 <= y <= bottom and x-right <= y-(bottom-4)
    return int(in_body or in_tail)


def composite(wallpaper, fill, alpha):
    return tuple(round(a*alpha + b*(1-alpha)) for a,b in zip(fill, wallpaper))


class TransparentBubbleTests(unittest.TestCase):
    def test_replacing_chat_theme_keeps_other_presentation_settings(self):
        data = source(PRESENTATION / "ChatPresentationData.swift")
        copied = data.split("func withTheme(_ theme: ChatPresentationThemeData)", 1)[1].split("\n}", 1)[0]
        self.assertIn("theme: theme,", copied)
        self.assertIn("chatBubbleCorners: self.chatBubbleCorners,", copied)
        self.assertIn("vgUseNativeEditedMark: self.vgUseNativeEditedMark", copied)

    def test_rasterizer_clear_and_actual_shaped_fallback(self):
        images = source(PRESENTATION / "ChatMessageBubbleImages.swift")
        draw = images.split("let drawingContext = DrawingContext(size: imageSize)!", 1)[1]
        self.assertNotIn("UIColor(rgb: UInt32(color))", draw)
        self.assertIn("context.clear(CGRect(origin: CGPoint(), size: rawSize))", draw)
        self.assertIn("let drawWithClearColor = knockout && !onlyOutline", draw)
        self.assertIn("mask: formImage.cgImage!", draw)
        self.assertIn("mask: outlineImage.cgImage!", draw)
        graphics = source(PRESENTATION / "PresentationThemeEssentialGraphics.swift")
        self.assertIn("let incomingKnockout = false", graphics)
        self.assertIn("let outgoingKnockout = false", graphics)

    def test_portal_and_solid_fill_always_have_a_mask(self):
        code = source(BACKGROUND / "ChatMessageBackground.swift")
        self.assertIn("let maskMode = type != .none || (self.fixedMaskMode ?? inputMaskMode)", code)
        self.assertIn("self.view.mask = maskView", code)
        self.assertIn("self.overrideMask ? nil : bubbleMaskForType(type, graphics: essentialGraphics)", code)
        self.assertIn("self.backgroundContent != nil && self.maskView != nil", code)
        self.assertIn("let drawsBackdrop = self.backdropNode?.hasMaskedContent == true", code)
        self.assertEqual(code.count("if drawsBackdrop, !highlighted"), 2)
        self.assertIn("(!drawsBubble || self.backgroundContent != nil)", code)
        self.assertIn("host.mask = quartzMask", code)
        for direction in ("Incoming", "Outgoing"):
            for variant in ("", "MergedTop", "MergedTopSide", "MergedBottom", "MergedBoth", "MergedSide", "Extracted"):
                self.assertIn(f"graphics.chatMessageBackground{direction}{variant}MaskImage", code)

    def test_pair_order_and_account_cache(self):
        resources = source(PRESENTATION / "Resources/PresentationResourcesChat.swift")
        key = resources.split("static func principalGraphicsKey", 1)[1].split("public static func principalGraphics(", 1)[0]
        self.assertIn("flatWallpaper: !wallpaper.hasWallpaper", key)
        self.assertIn("defaultServiceColors: serviceMessageColorHasDefaultWallpaper(wallpaper)", key)
        paths = [
            CHAT / "ChatMessageBubbleItemNode/Sources/ChatMessageBubbleItemNode.swift",
            CHAT / "ChatMessagePollBubbleContentNode/Sources/ChatMessagePollBubbleContentNode.swift",
            CHAT / "ChatMessageTodoBubbleContentNode/Sources/ChatMessageTodoBubbleContentNode.swift",
            CHAT / "ChatMessageJoinedChannelBubbleContentNode/Sources/ChatMessageJoinedChannelBubbleContentNode.swift",
            ROOT / "submodules/MediaPickerUI/Sources/MediaPickerSelectedListNode.swift",
        ]
        for path in paths:
            with self.subTest(path=path.name):
                s = source(path)
                self.assertIn("backgroundNode.backdropNode =", s)
                self.assertNotRegex(s, r"backgroundNode\.setType\(type:[^\n]+\n\s*[^\n]*backgroundWallpaperNode\.setType\(type:")
        main = source(paths[0])
        self.assertLess(main.index("strongSelf.backgroundWallpaperNode.setType(type: backgroundType"), main.index("strongSelf.backgroundNode.setType(type: backgroundType"))
        self.assertLess(main.index("strongSelf.backgroundWallpaperNode.solidFill = bubbleFill"), main.index("strongSelf.backgroundWallpaperNode.setType(type: backgroundType"))

    def test_synthetic_contrasting_composition_across_accounts_and_themes(self):
        # A=plain AMOLED, B=photo, A again, C=gradient. No account should
        # paint the first wallpaper's pixel outside the current shape.
        wall = [(0,0,0), (238,37,169), (0,0,0), (56,196,214)]
        palettes = [(0,0,0), (26,32,43), (255,255,255), (120,72,186)]
        for w,h in [(64,22), (46,40)]:
            for incoming in [True, False]:
                for merge in ["none","top","topside","bottom","both","side","extracted"]:
                    for tail in [True, False]:
                        for fill in palettes:
                            for wallpaper in wall:
                                for x,y in [(0,0),(w-1,0),(0,h-1),(w-1,h-1)]:
                                    self.assertEqual(shape_alpha(x,y,w,h,incoming,merge,tail), 0)
                                    self.assertEqual(composite(wallpaper,fill,0), wallpaper)
                                self.assertEqual(shape_alpha(w//2,h//2,w,h,incoming,merge,tail), 1)
                                self.assertEqual(composite(wallpaper,fill,1), fill)
        # The original baked-in black corner is visibly wrong on the photo.
        self.assertNotEqual(composite(wall[1],wall[0],1), wall[1])


if __name__ == "__main__":
    unittest.main()
