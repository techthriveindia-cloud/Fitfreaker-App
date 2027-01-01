#!/bin/bash
# Binary assets are not in git yet (snapshot push is UTF-8 only).
# CI restores them: exercise media from open-exercises-3d v1.2.0
# (CC BY-SA 4.0, see assets/exercises/ATTRIBUTION.md) via jsDelivr,
# brand images from base64 text copies in tools/ci/brand-b64/.
# No-op for files already present (e.g. once binaries are committed).
set -euo pipefail
cd "$(dirname "$0")/../.."

mkdir -p assets/brand
for b64 in tools/ci/brand-b64/*.b64; do
  out="assets/brand/$(basename "$b64" .b64)"
  [ -f "$out" ] || base64 -d < "$b64" > "$out"
done

python3 - <<'PY'
import os, sys, urllib.request
from concurrent.futures import ThreadPoolExecutor

rows = []
for line in open("tools/ci/assets-manifest.tsv"):
    path, url = line.rstrip("\n").split("\t")
    if not os.path.exists(path):
        rows.append((path, url))
print(f"fetching {len(rows)} exercise media files")

def fetch(item):
    path, url = item
    os.makedirs(os.path.dirname(path), exist_ok=True)
    tmp = path + ".part"
    urllib.request.urlretrieve(url, tmp)
    if open(tmp, "rb").read(4) != b"RIFF":
        raise RuntimeError(f"not WebP: {url}")
    os.replace(tmp, path)

with ThreadPoolExecutor(max_workers=16) as pool:
    list(pool.map(fetch, rows))
print("assets ready")
PY
