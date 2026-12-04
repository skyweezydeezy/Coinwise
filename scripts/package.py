"""Build the drag-and-drop install ZIP for this addon.

Every file in the addon folder goes into the ZIP under a single top-level
folder named after the addon, which is what the family installer expects.
The same script is used by Wayflare, RealmPulse and Coinwise.
"""
from pathlib import Path
import re
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

NAME = "Coinwise"
OUTPUT = "downloads/Coinwise-{version}.zip"  # relative to the repository root; {version} is filled in

root = Path(__file__).resolve().parents[1]
addon = root / NAME
manifest = (addon / f"{NAME}.toc").read_text(encoding="utf-8")
version = re.search(r"^## Version: (\d+\.\d+\.\d+)\s*$", manifest, re.MULTILINE).group(1)
destination = root / OUTPUT.format(version=version)
destination.parent.mkdir(parents=True, exist_ok=True)

files = sorted(p for p in addon.rglob("*") if p.is_file() and not p.name.startswith("."))
listed = {line.strip() for line in manifest.splitlines() if line.strip() and not line.startswith("#")}
missing = sorted(name for name in listed if not (addon / name).is_file())
if missing:
    raise SystemExit(f"{NAME}.toc lists files that do not exist: {', '.join(missing)}")

with ZipFile(destination, "w") as archive:
    for path in files:
        info = ZipInfo(f"{NAME}/{path.relative_to(addon).as_posix()}")
        archive.writestr(info, path.read_bytes(), compress_type=ZIP_DEFLATED)
print(destination)
