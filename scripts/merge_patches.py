#!/usr/bin/env python3
"""Splice the per-ABI deltas into the release manifest.

    python3 scripts/merge_patches.py dist/latest.json dist/patches.json

`make_deltas.py` decides which deltas are worth shipping; this only copies the
`patch` block into the matching ABI of `latest.json`, so the app can pick the
small download when it knows it is running the previous build.
"""
from __future__ import annotations

import json
import sys


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        print(__doc__, file=sys.stderr)
        return 2
    manifest_path, patches_path = argv[1], argv[2]
    with open(manifest_path) as fh:
        manifest = json.load(fh)
    try:
        with open(patches_path) as fh:
            patches = json.load(fh)
    except Exception as exc:
        print(f"patch: patches.json tidak terbaca ({exc})", file=sys.stderr)
        patches = {}

    abis = manifest.get("abis", {})
    applied = {}
    for abi, entry in patches.items():
        if abi in abis and entry.get("url") and entry.get("size"):
            abis[abi]["patch"] = entry
            applied[abi] = entry["size"]

    with open(manifest_path, "w") as fh:
        json.dump(manifest, fh, indent=2)
    print("patch: masuk ke manifest ->", applied or "tidak ada")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
