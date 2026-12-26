"""Offline regression tests for the same pre-signing and final IPA paths used by Bazel/CI."""
import importlib.util
import os
from pathlib import Path
import plistlib
import shutil
import subprocess
import tempfile
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
TOOLS = ROOT / "Telegram/Telegram-iOS"
spec = importlib.util.spec_from_file_location("ghost_icons", TOOLS/"GhostIcons.py")
icons = importlib.util.module_from_spec(spec)
spec.loader.exec_module(icons)

class GhostIconTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.app = self.root / "Payload/Swiftgram.app"
        self.app.mkdir(parents=True)
        self.info = self.app/"Info.plist"
        self.info.write_bytes(plistlib.dumps({
            "CFBundleIcons":{"CFBundlePrimaryIcon":{"CFBundleIconName":icons.PRIMARY}},
            "CFBundleIdentifier":"app.vadrop.vgram"
        }, fmt=plistlib.FMT_BINARY))
        (self.app/"Assets.car").write_bytes(b"fixture: no real asset compilation")
        shutil.copyfile(TOOLS/"VGRAMArtwork.vgi",self.app/"VGRAMArtwork.vgi")

    def test_full_install_and_corruption(self):
        icons.install(self.root)
        def archive():
            out=self.root/"test.ipa"
            with ZipFile(out,"w") as z:
                for f in self.app.rglob("*"):
                    if f.is_file(): z.write(f,f.relative_to(self.root))
            return out
        icons.verify_ipa(archive())
        self.assertEqual((self.app/"SGDefault@2x.png").read_bytes(),(self.app/"VGQuartz@2x.png").read_bytes())
        self.assertNotEqual((self.app/"VGRAMIcons/VGShade5.png").read_bytes(),(self.app/"VGRAMIcons/VGShade8.png").read_bytes())
        (self.app/"VGRAMGhost60x60@2x.png").write_bytes((self.app/"VGShade5@2x.png").read_bytes())
        with self.assertRaisesRegex(ValueError,"Wrong/missing bundled icon"):
            icons.verify_ipa(archive())

    def test_reject_old_catalog(self):
        source=plistlib.loads(self.info.read_bytes())
        source["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconName"]="Swiftgram"
        self.info.write_bytes(plistlib.dumps(source))
        with self.assertRaisesRegex(ValueError,"actool did not compile"):
            icons.install(self.root)

    @unittest.skipUnless(os.name == "posix" and shutil.which("bash"), "requires the release shell")
    def test_generated_bazel_shell_entrypoint(self):
        # Same concatenation and quoted heredoc as GenerateAddAlternateIcons;
        # normalize source checkout line endings for a release-host fixture.
        script = self.root / "AddAlternateIcons.sh"
        script.write_text((TOOLS / "AddAlternateIcons.sh").read_text() +
                          (TOOLS / "GhostIcons.py").read_text() + "VGRAM_PY\n",
                          encoding="utf-8")
        subprocess.run(["bash", str(script), str(self.root)], check=True)
        result = plistlib.loads(self.info.read_bytes())
        for family in ["CFBundleIcons", "CFBundleIcons~ipad"]:
            self.assertEqual(result[family]["CFBundlePrimaryIcon"]["CFBundleIconName"], icons.PRIMARY)
            # Older installs can still have VGQuartz or SGDefault selected.
            expected_ids = {e["id"] for e, _ in icons.entries()} | {"SGDefault"}
            self.assertEqual(set(result[family]["CFBundleAlternateIcons"]), expected_ids)

    def test_compiler_input_is_the_primary_original(self):
        with ZipFile(TOOLS/"VGRAMArtwork.vgi") as z:
            ghost=z.read("VGRAMIcons/VGQuartz.png")
        self.assertEqual(ghost,(TOOLS/"VGRAMGhost.icon/Assets/VadoGram.png").read_bytes())
        self.assertEqual(ghost,(TOOLS/"DefaultAppIcon.xcassets/AppIconLLC.appiconset/Swiftgram.png").read_bytes())

if __name__=="__main__":
    unittest.main()
