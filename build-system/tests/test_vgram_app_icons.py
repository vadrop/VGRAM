"""Offline regression tests for the same pre-signing and final IPA paths used by Bazel/CI."""
import importlib.util
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "Telegram/Telegram-iOS"
spec = importlib.util.spec_from_file_location("ghost_icons", TOOLS / "GhostIcons.py")
icons = importlib.util.module_from_spec(spec)
spec.loader.exec_module(icons)


class GhostIconTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.app = self.root / "Payload/Swiftgram.app"
        self.app.mkdir(parents=True)
        self.info = self.app / "Info.plist"
        self.info.write_bytes(plistlib.dumps({
            "CFBundleIcons": {
                "CFBundlePrimaryIcon": {"CFBundleIconName": icons.PRIMARY},
                "CFBundleAlternateIcons": {
                    "VGBlue": {"CFBundleIconFiles": ["old-art"]},
                    "stale-icon": {"CFBundleIconFiles": ["not-in-collection"]}
                }
            },
            "CFBundleIdentifier": "app.vadrop.vgram"
        }, fmt=plistlib.FMT_BINARY))
        (self.app / "Assets.car").write_bytes(b"fixture: no real asset compilation")
        shutil.copyfile(TOOLS / "VGRAMArtwork.vgi", self.app / "VGRAMArtwork.vgi")

    def archive(self):
        out = self.root / "test.ipa"
        with ZipFile(out, "w") as z:
            for f in self.app.rglob("*"):
                if f.is_file():
                    z.write(f, f.relative_to(self.root))
        return out

    def test_full_install_and_corruption(self):
        icons.install(self.root)
        icons.verify_ipa(self.archive())
        self.assertFalse((self.app / "VGRAMArtwork.vgi").exists())
        self.assertNotEqual((self.app / "VGRAMIcons/VGShade1.png").read_bytes(),
                            (self.app / "VGRAMIcons/VGShade8.png").read_bytes())
        self.assertFalse((self.app / "VGRAMIcons/VGShade5.png").exists())
        (self.app / "VGRAMGhost60x60@2x.png").write_bytes((self.app / "VGShade8@2x.png").read_bytes())
        with self.assertRaisesRegex(ValueError, "Wrong/missing bundled icon"):
            icons.verify_ipa(self.archive())

    def test_upgrade_aliases_do_not_expose_old_art(self):
        icons.install(self.root)
        result = plistlib.loads(self.info.read_bytes())
        catalog = plistlib.loads((self.app / icons.CATALOG).read_bytes())
        self.assertEqual([e["id"] for e in catalog], icons.VISIBLE_IDS)
        self.assertTrue(all(not e["light"] for e in catalog))
        self.assertEqual(len(list((self.app / "VGRAMIcons").glob("*.png"))), 7)
        self.assertEqual(plistlib.loads((self.app / icons.ALIAS_CATALOG).read_bytes()), icons.ALIASES)
        for family, ipad in [("CFBundleIcons", False), ("CFBundleIcons~ipad", True)]:
            alternate = result[family]["CFBundleAlternateIcons"]
            self.assertEqual(alternate, icons.alternate_mapping(ipad))
            self.assertNotIn("stale-icon", alternate)
            for alias in icons.LEGACY_COLOR_IDS:
                self.assertEqual(alternate[alias], alternate[icons.BASE])
        for alias, target in icons.PHYSICAL_ALIASES.items():
            for suffix in icons.SIZES:
                self.assertEqual((self.app / (alias + suffix + ".png")).read_bytes(),
                                 (self.app / (target + suffix + ".png")).read_bytes())

    def test_reject_old_catalog(self):
        source = plistlib.loads(self.info.read_bytes())
        source["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"] = "Swiftgram"
        self.info.write_bytes(plistlib.dumps(source))
        with self.assertRaisesRegex(ValueError, "actool did not compile"):
            icons.install(self.root)

    @unittest.skipUnless(os.name == "posix" and shutil.which("bash"), "requires the release shell")
    def test_generated_bazel_shell_entrypoint(self):
        # Same concatenation and quoted heredoc as GenerateAddAlternateIcons.
        script = self.root / "AddAlternateIcons.sh"
        script.write_text((TOOLS / "AddAlternateIcons.sh").read_text() +
                          (TOOLS / "GhostIcons.py").read_text() + "VGRAM_PY\n",
                          encoding="utf-8")
        subprocess.run(["bash", str(script), str(self.root)], check=True)
        result = plistlib.loads(self.info.read_bytes())
        for family, ipad in [("CFBundleIcons", False), ("CFBundleIcons~ipad", True)]:
            self.assertEqual(result[family]["CFBundlePrimaryIcon"]["CFBundleIconName"], icons.PRIMARY)
            self.assertEqual(result[family]["CFBundleAlternateIcons"], icons.alternate_mapping(ipad))

    def test_exact_originals_and_normalized_compiler_inputs(self):
        artwork = icons.artwork(TOOLS / "VGRAMArtwork.vgi")
        manifest = plistlib.loads(artwork[icons.MANIFEST])
        for key in icons.VISIBLE_IDS:
            original = artwork["VGRAMIcons/" + key + ".png"]
            self.assertEqual(icons.sha256(original), icons.SOURCE_HASHES[key])
            self.assertEqual(icons.size_of_png(original), (1254, 1254))
            for suffix in ("@2x", "@3x"):
                name = key + suffix + ".png"
                path = TOOLS / name if key == icons.BASE else TOOLS / (key + ".alticon") / name
                self.assertEqual(path.read_bytes(), artwork[name])
        for path in [
            TOOLS / "VGRAMGhost.icon/Assets/VadoGram.png",
            TOOLS / "DefaultAppIcon.xcassets/AppIconLLC.appiconset/Swiftgram.png",
            ROOT / "Telegram/Watch/App/Assets.xcassets/AppIcon.appiconset/Swiftgram.png",
            ROOT / "Telegram/WatchApp/tgwatch Watch App/Assets.xcassets/AppIcon.appiconset/Swiftgram.png",
        ]:
            self.assertEqual(icons.size_of_png(path.read_bytes()), (1024, 1024))
            self.assertEqual(icons.sha256(path.read_bytes()), manifest["primary1024SHA256"])
        profile = ROOT / "Swiftgram/SGSettingsUI/Images.xcassets/SwiftgramSettings.imageset/VadoGram.png"
        self.assertEqual(icons.size_of_png(profile.read_bytes()), (512, 512))
        self.assertEqual(icons.sha256(profile.read_bytes()), manifest["settings512SHA256"])

    def test_build_and_menu_only_expose_new_collection(self):
        build = (ROOT / "Telegram/BUILD").read_text()
        alternates = re.search(r"(?m)^alternate_icon_folders = \[(.*?)^\]", build, re.S | re.M)
        self.assertIsNotNone(alternates)
        self.assertEqual(re.findall(r'"([^"]+)"', alternates.group(1)), icons.VISIBLE_IDS[1:])
        self.assertIn('composer_icon_folders = ["VGRAMGhost"]', build)
        self.assertNotIn('"Telegram-iOS/VGShade4@2x.png"', build)
        picker = (ROOT / "Swiftgram/SGSettingsUI/Sources/VGThemePickerController.swift").read_text()
        self.assertNotIn("for light in [false, true]", picker)
        self.assertIn("VGramGhostIcon.all.filter { $0.id != selected?.id }", picker)
        self.assertIn("copyItem(at: original, to: file)", picker)
        helper = (ROOT / "submodules/Display/Source/VGramGhostIcon.swift").read_text()
        self.assertIn('forResource: "Aliases"', helper)
        self.assertIn("let id = canonicalID(systemName)", helper)
        app = (ROOT / "submodules/TelegramUI/Sources/AppDelegate.swift").read_text()
        self.assertIn("VGramGhostIcon.canonicalID(application.alternateIconName)", app)
        self.assertIn("VGramGhostIcon.canonicalID(name)", app)


if __name__ == "__main__":
    unittest.main()
