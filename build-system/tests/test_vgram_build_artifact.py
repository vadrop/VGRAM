"""Run the IPA selector for real with stubbed Xcode-only Mach-O inspections."""
import os
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "build-system" / "Make"))
try:
    import VGRAMArtifactCheck as check
finally:
    sys.path.pop(0)


class BuildArtifactTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(tmp.name)
        self.ipa = Path("bazel-bin/Telegram/Swiftgram.ipa")
        self.ipa.parent.mkdir(parents=True)
        # Stale upstream-name IPA should never be selected, even if it's the only file.
        self.ipa.with_name("Telegram.ipa").touch()
        icu = patch.object(check.ICUImportCheck, "run", return_value=0)
        jsc = patch.object(check.JSCImportCheck, "run", return_value=0)
        self.icu, self.jsc = icu.start(), jsc.start()
        self.addCleanup(icu.stop)
        self.addCleanup(jsc.stop)

    def test_inspect_same_app_ipa_that_will_be_exported(self):
        self.ipa.touch()
        for target in (None, "Telegram/Swiftgram", "//Telegram:Swiftgram"):
            with self.subTest(target=target):
                actual = check.validate_built_ipa("release_arm64", target, True)
                self.assertEqual(Path(actual), self.ipa)
                self.icu.assert_called_with([actual])
                self.jsc.assert_called_with("release_arm64", [actual])

    def test_missing_or_stale_artifacts_do_not_publish(self):
        with self.assertRaises(FileNotFoundError):
            check.validate_built_ipa("release_arm64", None, True)
        self.ipa.touch()
        self.assertIsNone(check.validate_built_ipa("debug_arm64", "//submodules/Display:Display"))
        with self.assertRaises(ValueError):
            check.validate_built_ipa("release_arm64", "//submodules/Display:Display", True)
        self.icu.assert_not_called()
        self.jsc.assert_not_called()

    def test_either_existing_validation_failure_blocks_publication(self):
        self.ipa.touch()
        self.icu.return_value = 1
        with self.assertRaisesRegex(RuntimeError, "ICU"):
            check.validate_built_ipa("release_arm64", None, True)
        self.jsc.assert_not_called()
        self.icu.return_value = 0
        self.jsc.return_value = 1
        with self.assertRaisesRegex(RuntimeError, "JSC"):
            check.validate_built_ipa("release_arm64", None, True)
