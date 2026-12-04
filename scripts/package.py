"""Build the drag-and-drop Coinwise install ZIP."""
from pathlib import Path
import re
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
addon = root / "Coinwise"
toc = addon / "Coinwise.toc"
manifest = toc.read_text(encoding="utf-8")
version = re.search(r"^## Version: (\d+\.\d+\.\d+)$", manifest, re.MULTILINE).group(1)
destination = root / "downloads" / f"Coinwise-{version}.zip"
destination.parent.mkdir(exist_ok=True)
files = [toc.name, *(line for line in manifest.splitlines() if line and not line.startswith("#"))]

with ZipFile(destination, "w") as archive:
    for name in files:
        info = ZipInfo(f"Coinwise/{name}")
        archive.writestr(info, (addon / name).read_bytes(), compress_type=ZIP_DEFLATED)
print(destination)
