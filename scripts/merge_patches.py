#!/usr/bin/env python3
"""Splice the per-ABI deltas into the release manifest.

    python3 scripts/merge_patches.py dist/latest.json dist/patches.json

`make_deltas.py` decides which deltas are worth shipping (one per previous
release); this copies them into the matching ABI of `latest.json` as:

    "patches": [ {url, sha256, size, fromVersionCode}, ... ]   newest first
    "patch":   { ... }                  # first entry, for clients <= 1.8.5

The app picks the entry whose `fromVersionCode` equals the APK it is installed
from, so a user who skipped a release still gets a small download.
"""
from __future__ import annotations

import json
import sys


def entries(raw) -> list[dict]:
    """Accept both shapes: a list of patches, or the legacy single object."""
    if isinstance(raw, dict):
        raw = [raw]
    if not isinstance(raw, list):
        return []
    out = [e for e in raw if isinstance(e, dict)
           and e.get("url") and (e.get("size") or 0) > 0
           and (e.get("fromVersionCode") or 0) > 0]
    out.sort(key=lambda e: e["fromVersionCode"], reverse=True)
    return out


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
    for abi, raw in patches.items():
        if abi not in abis:
            continue
        list_ = entries(raw)
        if not list_:
            continue
        abis[abi]["patches"] = list_
        # Older clients only know `patch`; the newest base is the usual case.
        abis[abi]["patch"] = list_[0]
        applied[abi] = [e["size"] for e in list_]

    with open(manifest_path, "w") as fh:
        json.dump(manifest, fh, indent=2)
    print("patch: masuk ke manifest ->", applied or "tidak ada")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
