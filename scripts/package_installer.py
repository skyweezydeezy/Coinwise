"""Build Update-WoW-AddOns.zip: the updater plus bundled copies of Coinwise, Wayflare and RealmPulse.

Usage: python scripts/package_installer.py <path to Wayflare checkout> <path to RealmPulse checkout>
"""
from pathlib import Path
import re
import sys
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
wayflare, realmpulse = (Path(p).resolve() for p in sys.argv[1:3])


def toc_version(text):
    return re.search(r"^## Version: (\d+\.\d+\.\d+)\s*$", text, re.MULTILINE).group(1)


def zip_version(path, name):
    with ZipFile(path) as archive:
        return toc_version(archive.read(f"{name}/{name}.toc").decode("utf-8"))


coinwise_version = toc_version((root / "Coinwise" / "Coinwise.toc").read_text(encoding="utf-8"))
wayflare_version = toc_version((wayflare / "Wayflare" / "Wayflare.toc").read_text(encoding="utf-8"))
bundles = {
    "Coinwise": root / "downloads" / f"Coinwise-{coinwise_version}.zip",
    "Wayflare": wayflare / "downloads" / f"Wayflare-{wayflare_version}.zip",
    "RealmPulse": realmpulse / "RealmPulse.zip",
}

destination = root / "downloads" / "Update-WoW-AddOns.zip"
with ZipFile(destination, "w") as archive:
    for name in ["Update WoW AddOns.cmd", "Update-WoWAddOns.ps1", "README.txt"]:
        archive.writestr(ZipInfo(name), (root / "installer" / name).read_bytes(), compress_type=ZIP_DEFLATED)
    for name, path in bundles.items():
        version = zip_version(path, name)
        archive.writestr(ZipInfo(f"addons/{name}-{version}.zip"), path.read_bytes(), compress_type=ZIP_DEFLATED)
        print(f"bundled {name} {version}")
print(destination)
