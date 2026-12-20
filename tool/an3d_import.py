"""Copy the An 3D sprite pack into assets/illustrations/an3d/.

Usage: python tool/an3d_import.py [--src DIR] [--dest DIR] [--no-masks]
Keeps manifest.json. The pack is ~42 MB with masks; --no-masks skips the
-skin/-outfit WebPs (the player does not use them yet). Add
`- assets/illustrations/an3d/` (and one line per clip/view folder, since
Flutter does not recurse) to pubspec.yaml only when the stage is wired in.
"""
import argparse
import shutil
from pathlib import Path

ap = argparse.ArgumentParser()
ap.add_argument("--src", default="F:/HandyDev/miyori-art/d3/compact")
ap.add_argument("--dest", default=str(Path(__file__).resolve().parents[1] / "assets/illustrations/an3d"))
ap.add_argument("--no-masks", action="store_true")
a = ap.parse_args()
src, dest = Path(a.src), Path(a.dest)
if not (src / "manifest.json").is_file():
    raise SystemExit(f"no manifest.json in {src}")
n = size = 0
for f in src.rglob("*"):
    if not f.is_file():
        continue
    if a.no_masks and f.stem.endswith(("-skin", "-outfit")):
        continue
    t = dest / f.relative_to(src)
    t.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(f, t)
    n += 1
    size += f.stat().st_size
folders = sorted({str(p.parent.relative_to(dest)).replace("\\", "/") for p in dest.rglob("*.webp")})
print(f"copied {n} files, {size/1e6:.1f} MB to {dest}")
print("pubspec asset entries:")
print("    - assets/illustrations/an3d/")
for d in folders:
    print(f"    - assets/illustrations/an3d/{d}/")
