#!/bin/bash
set -euo pipefail
# Bazel calls the IPA processor before signing, with a bundle staging directory.
python3 - "$1" "$0.runfiles" <<'PY'
import plistlib, shutil, sys, os
from pathlib import Path
root = Path(sys.argv[1])
apps = [app for base in (root / "Payload", root) for app in base.glob("*.app") if (app / "Info.plist").is_file()]
if root.suffix == ".app" and (root / "Info.plist").exists():
    apps = [root]
if len(apps) != 1:
    raise RuntimeError("Expected one main VGRAM app, got %d" % len(apps))
app = apps[0]
info = app / "Info.plist"
raw = info.read_bytes()
manifest = plistlib.loads(raw)
runfiles = Path(os.environ.get("RUNFILES_DIR",sys.argv[2]))
names = ["VGQuartz"] + ["VGShade%d" % n for n in (1,2,3,4,5,6,7)]
for name in names:
    for scale in (2,3):
        file = "%s@%dx.png" % (name,scale)
        target = app / file
        if not target.is_file():
            options = [app / (name+".alticon") / file]
            options.extend(runfiles.glob("*/Telegram/Telegram-iOS/"+file))
            options.extend(runfiles.glob("*/Telegram/Telegram-iOS/%s.alticon/%s" % (name,file)))
            original = next((p for p in options if p.is_file()),None)
            if original is None:
                raise RuntimeError("Missing icon resource: " + file)
            shutil.copyfile(original,target)
        if target.stat().st_size < 256:
            raise RuntimeError("Empty icon: " + file)
for key in ("CFBundleIcons","CFBundleIcons~ipad"):
    family = manifest.setdefault(key,{})
    if "CFBundlePrimaryIcon" not in family and "CFBundlePrimaryIcon" in manifest["CFBundleIcons"]:
        family["CFBundlePrimaryIcon"] = manifest["CFBundleIcons"]["CFBundlePrimaryIcon"]
    primary = family.setdefault("CFBundlePrimaryIcon", {})
    # Keep the Icon Composer name and matching files supplied by actool.
    # A loose PNG fallback is required when a re-signer strips the catalog name.
    if not primary.get("CFBundleIconFiles"):
        primary["CFBundleIconFiles"] = ["VGQuartz"]
    icons = family.setdefault("CFBundleAlternateIcons",{})
    for name in names:
        icons[name] = {"CFBundleIconFiles":[name],"UIPrerenderedIcon":True}
new = plistlib.dumps(manifest,fmt=plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML,sort_keys=False)
temp = app / ".vgram-icons.tmp"
temp.write_bytes(new)
temp.replace(info)
check = plistlib.loads(info.read_bytes())
for key in ("CFBundleIcons","CFBundleIcons~ipad"):
    assert check[key]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
    for name in names:
        assert check[key]["CFBundleAlternateIcons"][name]["CFBundleIconFiles"] == [name]
print("VGRAM: primary fallback and seven alternate icon declarations verified for phone and tablet")
PY
