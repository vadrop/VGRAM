"""Build/validate VGRAM's pre-signing SpringBoard icons; no third-party deps at build time.

To regenerate the bundled archive: python GhostIcons.py pack VGRAM-14-Avatars.zip VGRAMArtwork.vgi
Only the offline 'pack' operation uses Pillow. The exported 1024px originals are kept byte-for-byte.
"""
import io
import os
from pathlib import Path
import plistlib
import re
import shutil
import struct
import sys
from zipfile import ZipFile, ZipInfo, ZIP_STORED

PRIMARY = "VGRAMGhost"
BASE = "VGQuartz"
# Preserve every previously selectable identifier for upgrades from 4099.
ROWS = [
    ("Black", [BASE, "VGShade1", "VGShade8", "VGShade2", "VGShade3", "VGShade6", "VGShade7"]),
    ("White", ["VGShade4", "VGShade9", "VGShade5", "VGShade10", "VGShade11", "VGShade12", "VGShade13"]),
]
CHARACTERS = ["Ghost", "Channel", "Chat", "Pilot", "Wink", "Beat", "Moon"]
RUSSIAN = ["Призрак", "Канал", "Чат", "Пилот", "Миг", "Ритм", "Луна"]
SIZES = {"@2x": 120, "@3x": 180, "Pad76~ipad": 76, "Pad76@2x~ipad": 152, "Pad83@2x~ipad": 167}
CATALOG = "VGRAMIcons/Catalog.plist"

def ensure(value, message):
    if not value:
        raise ValueError(message)

def entries():
    for background, ids in ROWS:
        for n, key in enumerate(ids):
            yield dict(id=key, name=CHARACTERS[n], ru=RUSSIAN[n], light=(background=="White")), "%s/%02d-%s.png" % (background, n+1, CHARACTERS[n])

def size_of_png(data):
    ensure(data.startswith(b"\x89PNG\r\n\x1a\n") and data[12:16] == b"IHDR", "Expected standard PNG")
    return struct.unpack(">II", data[16:24])

def pack(source, destination):
    from PIL import Image
    data = {CATALOG: plistlib.dumps([entry for entry, _ in entries()], fmt=plistlib.FMT_XML)}
    with ZipFile(source) as supplied:
        for entry, original in entries():
            key = entry["id"]
            raw = supplied.read(original)
            ensure(size_of_png(raw) == (1024, 1024), "Wrong original: "+original)
            data["VGRAMIcons/"+key+".png"] = raw
            image = Image.open(io.BytesIO(raw))
            ensure(image.mode=="RGB", "Expected flattened original "+original)
            for suffix, pixels in SIZES.items():
                stream = io.BytesIO()
                image.resize((pixels,pixels),Image.Resampling.LANCZOS).save(stream, format="PNG", optimize=True)
                data[key+suffix+".png"] = stream.getvalue()
    with ZipFile(destination,"w",compression=ZIP_STORED) as out:
        for name, raw in sorted(data.items()):
            out.writestr(ZipInfo(name, (2026,1,1,0,0,0)),raw)

def artwork(path):
    with ZipFile(path) as z:
        result = {}
        result[CATALOG] = z.read(CATALOG)
        ensure(plistlib.loads(result[CATALOG]) == [e for e,_ in entries()], "Source catalog is out of sync")
        for entry, _ in entries():
            key = entry["id"]
            for name, size in [("VGRAMIcons/"+key+".png", 1024)]+[(key+x+".png",s) for x,s in SIZES.items()]:
                blob = z.read(name)
                ensure(size_of_png(blob) == (size,size), "Bad size: "+name)
                result[name]=blob
        ensure(set(result)==set(z.namelist()) and len(result)==len(z.infolist()),"Unexpected icon pack contents")
        for suffix in ["@2x","@3x","Pad76@2x~ipad","Pad83@2x~ipad"]:
            ensure(len({result[e["id"]+suffix+".png"] for e,_ in entries()})==14,"Repeated icon artwork")
    # Re-signers can keep a legacy name/file or dismiss the catalog. Supply identical primary pixels.
    for suffix in SIZES:
        result["SGDefault"+suffix+".png"] = result[BASE+suffix+".png"]
    for target, source in {
        "60x60@2x":"@2x", "60x60@3x":"@3x",
        "76x76~ipad":"Pad76~ipad", "76x76@2x~ipad":"Pad76@2x~ipad", "83.5x83.5@2x~ipad":"Pad83@2x~ipad"
    }.items():
        result[PRIMARY+target+".png"] = result[BASE+source+".png"]
    return result

def app_directory(stage):
    stage = Path(stage)
    if stage.suffix==".app" and (stage/"Info.plist").is_file():
        return stage
    apps = [p for base in (stage/"Payload",stage) for p in base.glob("*.app") if (p/"Info.plist").is_file()]
    ensure(len(apps)==1,"Expected a single main app")
    return apps[0]

def primary_files(ipad):
    return [PRIMARY+"60x60"]+([PRIMARY+"76x76",PRIMARY+"83.5x83.5"] if ipad else [])

def alternate_files(name, ipad):
    return [name]+([name+"Pad76",name+"Pad83"] if ipad else [])

def verify(info, read, canonical):
    for key,ipad in (("CFBundleIcons",False),("CFBundleIcons~ipad",True)):
        family=info[key]
        ensure(family["CFBundlePrimaryIcon"].get("CFBundleIconName")==PRIMARY,"Wrong compiled icon name in "+key)
        ensure(family["CFBundlePrimaryIcon"].get("CFBundleIconFiles")==primary_files(ipad),"Wrong primary fallback in "+key)
        for icon in [e["id"] for e,_ in entries()]+["SGDefault"]:
            ensure(family["CFBundleAlternateIcons"][icon]["CFBundleIconFiles"]==alternate_files(icon,ipad),"Missing/wrong "+key+" "+icon)
    ensure(info.get("CFBundleIconFiles")==primary_files(False) and info.get("CFBundleIconFile")==PRIMARY+"60x60@2x.png","Wrong top-level fallback")
    for path, expected in canonical.items():
        ensure(read(path)==expected,"Wrong/missing bundled icon: "+path)

def install(stage):
    app=app_directory(stage); path=app/"Info.plist"; raw=path.read_bytes(); info=plistlib.loads(raw)
    # Only trust a primary icon which was actually compiled from our NEW .icon directory.
    ensure(info.get("CFBundleIcons",{}).get("CFBundlePrimaryIcon",{}).get("CFBundleIconName")==PRIMARY,"actool did not compile "+PRIMARY)
    ensure((app/"Assets.car").is_file(),"Missing compiled asset catalog")
    archive=app/"VGRAMArtwork.vgi"; expected=artwork(archive)
    for name, data in expected.items():
        file=app/name; file.parent.mkdir(parents=True, exist_ok=True)
        # Bazel staging paths can be symlinks: replace locally, never write through a source link.
        tmp=file.with_name(file.name+".vgram-tmp"); tmp.write_bytes(data); tmp.replace(file)
    for key,ipad in (("CFBundleIcons",False),("CFBundleIcons~ipad",True)):
        family=info.setdefault(key,{})
        primary=family.setdefault("CFBundlePrimaryIcon",{})
        primary.update(CFBundleIconName=PRIMARY,CFBundleIconFiles=primary_files(ipad))
        alternates=family.setdefault("CFBundleAlternateIcons",{})
        for name in [e["id"] for e,_ in entries()]+["SGDefault"]:
            alternates[name]={"CFBundleIconFiles":alternate_files(name,ipad),"UIPrerenderedIcon":True}
    info["CFBundleIconFiles"]=primary_files(False)
    info["CFBundleIconFile"]=PRIMARY+"60x60@2x.png"
    tmp=path.with_name(".vgram-info.tmp"); tmp.write_bytes(plistlib.dumps(info,fmt=plistlib.FMT_BINARY if raw.startswith(b"bplist") else plistlib.FMT_XML,sort_keys=False)); tmp.replace(path)
    verify(plistlib.loads(path.read_bytes()), lambda f:(app/f).read_bytes(), expected)
    archive.unlink()
    print("VGRAM: 14 original icons installed and verified before signing")

def verify_ipa(filename):
    canonical=artwork(Path(__file__).with_name("VGRAMArtwork.vgi"))
    with ZipFile(filename) as z:
        candidates=[p for p in z.namelist() if re.fullmatch(r"Payload/[^/]+\.app/Info\.plist",p)]
        ensure(len(candidates)==1,"Expected one IPA app")
        path=candidates[0]; root=path[:-len("Info.plist")]
        ensure(root+"Assets.car" in z.namelist(),"Missing archived catalog")
        verify(plistlib.loads(z.read(path)),lambda n:z.read(root+n),canonical)
    print("Verified compiled primary, all 14 unique bundled ghost originals and iPhone/iPad artwork in final IPA")

if __name__=="__main__":
    command,*args=sys.argv[1:]
    {"pack":pack,"install":install,"verify-ipa":verify_ipa}[command](*args)
