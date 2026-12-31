"""Build/validate VGRAM's ghost and orb SpringBoard icons before signing.

To regenerate from the approved original PNGs, place them in Black/01-Ghost.png
through Black/07-Moon.png, Black/08-White Orb.png and White/09-Black Orb.png in VGRAM-Avatars.zip, then run:
  python GhostIcons.py pack VGRAM-Avatars.zip VGRAMArtwork.vgi
  python GhostIcons.py refresh-source-assets VGRAMArtwork.vgi
Only offline asset preparation needs Pillow. The exported 1254px originals
are stored byte-for-byte; the compiler/phone artwork is resized from them.
"""
import hashlib
import io
from pathlib import Path
import plistlib
import re
import struct
import sys
from zipfile import ZipFile, ZipInfo, ZIP_STORED

PRIMARY = "VGRAMGhost"
BASE = "VGQuartz"
NAMED_PRIMARY = "VGPrimaryGhost"
LEGACY_PRIMARY_STEMS = ["AppIcon", "AppIconLLC"]
VISIBLE_IDS = [BASE, "VGShade1", "VGShade8", "VGShade2", "VGShade3", "VGShade6", "VGShade7", "VGOrbWhite", "VGOrbBlack"]
LEGACY_WHITE_IDS = ["VGShade4", "VGShade9", "VGShade5", "VGShade10", "VGShade11", "VGShade12", "VGShade13"]
# Earlier releases also declared these colored app icons. Keep their selected
# identifiers working without compiling or displaying any of the old art.
LEGACY_COLOR_IDS = [
    "VGBlue", "VGWhite", "VGNight", "VGRed", "VGCoral", "VGOrange", "VGAmber",
    "VGGold", "VGLemon", "VGLime", "VGGreen", "VGEmerald", "VGMint", "VGTeal",
    "VGCyan", "VGSky", "VGAzure", "VGIndigo", "VGViolet", "VGPurple", "VGOrchid",
    "VGMagenta", "VGPink", "VGRose", "VGBrown", "VGSunset", "VGOcean", "VGAurora",
    "VGPeach", "VGCandy", "VGLava", "VGForest", "VGTwilight", "VGBlackGold",
    "VGBlackRed", "VGBlackBlue", "VGBlackGreen", "VGBlackPurple", "VGBlackPink", "VGBlackOrange",
    "VGBlackSilver", "VGWhiteBlue", "VGWhiteRed", "VGWhitePurple", "VGWhiteGreen",
    "VGGraphite", "VGSilver", "VGMidnight", "VGWine",
]
# Physical fallback files also retain the previous ghost filenames. Older
# colored aliases reference the primary's new files rather than adding copies.
PHYSICAL_ALIASES = dict(zip(LEGACY_WHITE_IDS, VISIBLE_IDS))
PHYSICAL_ALIASES["SGDefault"] = BASE
# A newly named actual alternate gives SpringBoard a fresh identifier even
# if a sideloaded upgrade has kept the old default (airplane) icon cached.
PHYSICAL_ALIASES[NAMED_PRIMARY] = BASE
LEGACY_TELEGRAM_IDS = ["Black", "BlackClassic", "BlackFilled", "Blue", "BlueClassic",
                       "BlueFilled", "WhiteFilled", "New1", "New2"]
ALIASES = {**{name: BASE for name in LEGACY_COLOR_IDS + LEGACY_TELEGRAM_IDS}, **PHYSICAL_ALIASES}
CHARACTERS = ["Ghost", "Channel", "Chat", "Pilot", "Wink", "Beat", "Moon", "White Orb", "Black Orb"]
RUSSIAN = ["Призрак", "Канал", "Чат", "Пилот", "Миг", "Ритм", "Луна", "Белый шарик", "Чёрный шарик"]
SIZES = {"@2x": 120, "@3x": 180, "Pad76~ipad": 76, "Pad76@2x~ipad": 152, "Pad83@2x~ipad": 167}
ORIGINAL_SIZE = (1254, 1254)
# SHA-256 of the nine approved source files. Keeps
# older artwork from accidentally being used when regenerating the archive.
SOURCE_HASHES = {
    BASE: "91d67859a686ccc8f62f02c1cbe6c98b508e8f47edac23cb4e982c4808757554",
    "VGShade1": "bebe81f179a0643157a342656302282c2ff4919a0be1ec9d617fe97a095349a2",
    "VGShade8": "fce1276bcebb4560627c1f88f64641b9aa67bcc4da33999fe9925ab7c879e08b",
    "VGShade2": "8e767348a813c36d86494aab18f2433009efb738603f5fdc877885a01251ecb9",
    "VGShade3": "8129800349cf70063239a0d22cfae5d8cafc6f7f179d5231d09aeb43568af9a6",
    "VGShade6": "7f640cd7631359f0207a42044c34604b7922468d73e9cc184ed17caf4894fc1a",
    "VGShade7": "b4f4c338c87d73aa787901056a7e746c5c7363cc398aaad0ce4c9f8d057a3511",
    "VGOrbWhite": "5825e8542af816de1cc7603eab1ead678f71e83f4226a2051af395755067ac78",
    "VGOrbBlack": "eb0f467e02cebfded1f118013805ea3b7b32a61252b62b21bcd9880069daf1f6",
}
CATALOG = "VGRAMIcons/Catalog.plist"
ALIAS_CATALOG = "VGRAMIcons/Aliases.plist"
MANIFEST = "VGRAMIcons/Manifest.plist"


def ensure(value, message):
    if not value:
        raise ValueError(message)


def entries():
    for n, key in enumerate(VISIBLE_IDS):
        yield dict(id=key, name=CHARACTERS[n], ru=RUSSIAN[n], light=key == "VGOrbBlack"), "%s/%02d-%s.png" % ("White" if key == "VGOrbBlack" else "Black", n + 1, CHARACTERS[n])


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def size_of_png(data):
    ensure(data.startswith(b"\x89PNG\r\n\x1a\n") and data[12:16] == b"IHDR", "Expected standard PNG")
    return struct.unpack(">II", data[16:24])


def resized_png(raw, pixels):
    from PIL import Image
    with Image.open(io.BytesIO(raw)) as source:
        ensure(source.mode == "RGB", "Expected flattened RGB icon")
        stream = io.BytesIO()
        source.resize((pixels, pixels), Image.Resampling.LANCZOS).save(stream, format="PNG", optimize=True)
        return stream.getvalue()


def pack(source, destination):
    data = {
        CATALOG: plistlib.dumps([entry for entry, _ in entries()], fmt=plistlib.FMT_XML),
        ALIAS_CATALOG: plistlib.dumps(ALIASES, fmt=plistlib.FMT_XML),
    }
    with ZipFile(source) as supplied:
        for entry, original in entries():
            key = entry["id"]
            raw = supplied.read(original)
            ensure(size_of_png(raw) == ORIGINAL_SIZE, "Wrong original dimensions: " + original)
            ensure(sha256(raw) == SOURCE_HASHES[key], "Wrong approved source: " + original)
            data["VGRAMIcons/" + key + ".png"] = raw
            for suffix, pixels in SIZES.items():
                data[key + suffix + ".png"] = resized_png(raw, pixels)
    primary = data["VGRAMIcons/" + BASE + ".png"]
    data[MANIFEST] = plistlib.dumps({
        "originalSize": list(ORIGINAL_SIZE),
        "sourceSHA256": SOURCE_HASHES,
        "primary1024SHA256": sha256(resized_png(primary, 1024)),
        "settings512SHA256": sha256(resized_png(primary, 512)),
        "renderedSHA256": {key + suffix + ".png": sha256(data[key + suffix + ".png"])
                           for key in VISIBLE_IDS for suffix in SIZES},
    }, fmt=plistlib.FMT_XML)
    with ZipFile(destination, "w", compression=ZIP_STORED) as out:
        for name, raw in sorted(data.items()):
            out.writestr(ZipInfo(name, (2026, 1, 1, 0, 0, 0)), raw)


def artwork(path):
    with ZipFile(path) as z:
        result = {name: z.read(name) for name in (CATALOG, ALIAS_CATALOG, MANIFEST)}
        ensure(plistlib.loads(result[CATALOG]) == [e for e, _ in entries()], "Source catalog is out of sync")
        ensure(plistlib.loads(result[ALIAS_CATALOG]) == ALIASES, "Legacy icon map is out of sync")
        manifest = plistlib.loads(result[MANIFEST])
        ensure(manifest["originalSize"] == list(ORIGINAL_SIZE) and manifest["sourceSHA256"] == SOURCE_HASHES, "Wrong original provenance")
        for entry, _ in entries():
            key = entry["id"]
            original = "VGRAMIcons/" + key + ".png"
            blob = z.read(original)
            ensure(size_of_png(blob) == ORIGINAL_SIZE and sha256(blob) == SOURCE_HASHES[key], "Wrong original " + original)
            result[original] = blob
            for suffix, size in SIZES.items():
                name = key + suffix + ".png"
                blob = z.read(name)
                ensure(size_of_png(blob) == (size, size), "Bad size: " + name)
                ensure(sha256(blob) == manifest["renderedSHA256"][name], "Wrong rendered pixels: " + name)
                result[name] = blob
        ensure(set(result) == set(z.namelist()) and len(result) == len(z.infolist()), "Unexpected icon pack contents")
        for suffix in SIZES:
            ensure(len({result[key + suffix + ".png"] for key in VISIBLE_IDS}) == len(VISIBLE_IDS), "Repeated visible icon artwork")
    # Keep the previous 4099/4105 ghost aliases usable on upgrades. Every
    # duplicate is an exact copy of one of the nine visible images.
    for alias, canonical in PHYSICAL_ALIASES.items():
        for suffix in SIZES:
            result[alias + suffix + ".png"] = result[canonical + suffix + ".png"]
    # Some re-signers preserve old primary file stems while changing the
    # plist. All of these compatibility files use the identical ghost pixels.
    for stem in [PRIMARY] + LEGACY_PRIMARY_STEMS:
        for target, source in {
            "60x60@2x": "@2x", "60x60@3x": "@3x",
            "76x76~ipad": "Pad76~ipad", "76x76@2x~ipad": "Pad76@2x~ipad", "83.5x83.5@2x~ipad": "Pad83@2x~ipad"
        }.items():
            result[stem + target + ".png"] = result[BASE + source + ".png"]
    return result


def refresh_source_assets(archive):
    """Regenerate compiler/legacy/profile/watch resource inputs offline."""
    expected = artwork(archive)
    manifest = plistlib.loads(expected[MANIFEST])
    raw = expected["VGRAMIcons/" + BASE + ".png"]
    primary = resized_png(raw, 1024)
    settings = resized_png(raw, 512)
    ensure(sha256(primary) == manifest["primary1024SHA256"], "Wrong normalized primary")
    ensure(sha256(settings) == manifest["settings512SHA256"], "Wrong profile artwork")
    here = Path(__file__).resolve().parent
    root = here.parents[1]
    files = {
        here / "VGRAMGhost.icon/Assets/VadoGram.png": primary,
        here / "DefaultAppIcon.xcassets/AppIconLLC.appiconset/Swiftgram.png": primary,
        root / "Swiftgram/SGSettingsUI/Images.xcassets/SwiftgramSettings.imageset/VadoGram.png": settings,
        root / "Telegram/Watch/App/Assets.xcassets/AppIcon.appiconset/Swiftgram.png": primary,
        root / "Telegram/WatchApp/tgwatch Watch App/Assets.xcassets/AppIcon.appiconset/Swiftgram.png": primary,
    }
    # Root primary and old Shade4, plus the eight canonical compiled alternate
    # folders. The old Shade5 and SGDefault source files are compatibility
    # fallbacks only, not compiled as alternate choices.
    for key in [BASE, "VGShade4"]:
        for suffix in ("@2x", "@3x"):
            files[here / (key + suffix + ".png")] = expected[key + suffix + ".png"]
    for key in VISIBLE_IDS[1:] + [NAMED_PRIMARY, "VGShade5", "SGDefault"]:
        for suffix in ("@2x", "@3x"):
            files[here / (key + ".alticon") / (key + suffix + ".png")] = expected[key + suffix + ".png"]
    for path, blob in files.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(blob)


def app_directory(stage):
    stage = Path(stage)
    if stage.suffix == ".app" and (stage / "Info.plist").is_file():
        return stage
    apps = [p for base in (stage / "Payload", stage) for p in base.glob("*.app") if (p / "Info.plist").is_file()]
    ensure(len(apps) == 1, "Expected a single main app")
    return apps[0]


def primary_files(ipad):
    return [PRIMARY + "60x60"] + ([PRIMARY + "76x76", PRIMARY + "83.5x83.5"] if ipad else [])


def alternate_files(name, ipad):
    # The historical colored IDs refer to the new primary's files. The old
    # ghost/SGDefault file names remain on disk for cached/re-signed installs.
    resource = BASE if name in LEGACY_COLOR_IDS + LEGACY_TELEGRAM_IDS else name
    return [resource] + ([resource + "Pad76", resource + "Pad83"] if ipad else [])


def alternate_mapping(ipad):
    return {
        name: {"CFBundleIconFiles": alternate_files(name, ipad), "UIPrerenderedIcon": True}
        for name in VISIBLE_IDS + list(ALIASES)
    }


def verify(info, read, canonical):
    for key, ipad in (("CFBundleIcons", False), ("CFBundleIcons~ipad", True)):
        family = info[key]
        ensure(family["CFBundlePrimaryIcon"].get("CFBundleIconName") == PRIMARY, "Wrong compiled icon name in " + key)
        ensure(family["CFBundlePrimaryIcon"].get("CFBundleIconFiles") == primary_files(ipad), "Wrong primary fallback in " + key)
        ensure(family["CFBundleAlternateIcons"] == alternate_mapping(ipad), "Wrong/unexpected alternate icons in " + key)
    ensure(info.get("CFBundleIconFiles") == primary_files(False) and info.get("CFBundleIconFile") == PRIMARY + "60x60@2x.png", "Wrong top-level fallback")
    for path, expected in canonical.items():
        ensure(read(path) == expected, "Wrong/missing bundled icon: " + path)


def install(stage):
    app = app_directory(stage)
    path = app / "Info.plist"
    raw = path.read_bytes()
    info = plistlib.loads(raw)
    # Only trust a primary icon actually compiled from the .icon directory.
    ensure(info.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {}).get("CFBundleIconName") == PRIMARY, "actool did not compile " + PRIMARY)
    ensure((app / "Assets.car").is_file(), "Missing compiled asset catalog")
    archive = app / "VGRAMArtwork.vgi"
    expected = artwork(archive)
    for name, data in expected.items():
        file = app / name
        file.parent.mkdir(parents=True, exist_ok=True)
        # Bazel staging paths can be symlinks: replace locally, never write through a source link.
        tmp = file.with_name(file.name + ".vgram-tmp")
        tmp.write_bytes(data)
        tmp.replace(file)
    for key, ipad in (("CFBundleIcons", False), ("CFBundleIcons~ipad", True)):
        family = info.setdefault(key, {})
        primary = family.setdefault("CFBundlePrimaryIcon", {})
        primary.update(CFBundleIconName=PRIMARY, CFBundleIconFiles=primary_files(ipad), UIPrerenderedIcon=True)
        # Do not preserve actool's retired alternates. Every remaining
        # identifier is either one of the nine current choices or a
        # compatibility alias mapped to current artwork.
        family["CFBundleAlternateIcons"] = alternate_mapping(ipad)
    info["CFBundleIconFiles"] = primary_files(False)
    info["CFBundleIconFile"] = PRIMARY + "60x60@2x.png"
    tmp = path.with_name(".vgram-info.tmp")
    tmp.write_bytes(plistlib.dumps(info, fmt=plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML, sort_keys=False))
    tmp.replace(path)
    verify(plistlib.loads(path.read_bytes()), lambda f: (app / f).read_bytes(), expected)
    archive.unlink()
    print("VGRAM: nine approved original icons and legacy aliases installed and verified before signing")


def verify_ipa(filename):
    canonical = artwork(Path(__file__).with_name("VGRAMArtwork.vgi"))
    with ZipFile(filename) as z:
        candidates = [p for p in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist", p)]
        ensure(len(candidates) == 1, "Expected one IPA app")
        path = candidates[0]
        root = path[:-len("Info.plist")]
        ensure(root + "Assets.car" in z.namelist(), "Missing archived catalog")
        verify(plistlib.loads(z.read(path)), lambda n: z.read(root + n), canonical)
    print("Verified compiled primary, nine exact bundled originals, invisible upgrade aliases and iPhone/iPad artwork in final IPA")


if __name__ == "__main__":
    command, *args = sys.argv[1:]
    {"pack": pack, "refresh-source-assets": refresh_source_assets, "install": install, "verify-ipa": verify_ipa}[command](*args)
