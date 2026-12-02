#!/usr/bin/env python3
"""Build per-ABI bsdiff deltas between the previous release and this build.

The app applies the delta to the APK it is installed from (see
``lib/services/apk_patch.dart``), so a Flutter rebuild that only changes a few
MB of a ~20 MB APK costs the user ~2 MB instead of the whole package.

Usage (from the repo root, after ``flutter build apk`` has staged ``dist/``)::

    python3 scripts/make_deltas.py --prev v1.8.4 --repo owner/repo --dist dist

Prints ``{abi: {url, sha256, size, fromVersionCode}}`` as JSON on stdout; an ABI
without a usable patch is simply absent, and the app falls back to the full APK.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
import tempfile
import urllib.error
import urllib.request

ABIS = ("arm64-v8a", "armeabi-v7a", "x86_64")

# A delta that is not clearly smaller than the APK is not worth the risk.
MAX_RATIO = 0.6


def sha256(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, path: str) -> bool:
    """Fetch ``url`` into ``path``; False when it does not exist (404)."""
    req = urllib.request.Request(url, headers={"User-Agent": "zavedown-ci"})
    try:
        with urllib.request.urlopen(req, timeout=120) as res:
            with open(path, "wb") as out:
                shutil.copyfileobj(res, out)
        return True
    except urllib.error.HTTPError as exc:
        if exc.code == 404:
            return False
        raise
    except Exception as exc:  # network hiccup: a missing patch must not fail a release
        print(f"patch: skip {url} ({exc})", file=sys.stderr)
        return False


def version_code(apk: str, aapt2: str | None) -> int:
    """versionCode stamped into a split APK (base + ABI offset)."""
    if not aapt2 or not os.path.exists(aapt2):
        return 0
    try:
        out = subprocess.run([aapt2, "dump", "badging", apk],
                             capture_output=True, text=True, timeout=120).stdout
    except Exception:
        return 0
    for token in out.split():
        if token.startswith("versionCode='"):
            digits = token.split("'")[1]
            return int(digits) if digits.isdigit() else 0
    return 0


def bsdiff(old: str, new: str, out: str) -> bool:
    try:
        subprocess.run(["bsdiff", old, new, out], check=True, timeout=900)
        return True
    except Exception as exc:
        print(f"patch: bsdiff failed ({exc})", file=sys.stderr)
        return False


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--prev", required=True, help="previous release tag, e.g. v1.8.4")
    ap.add_argument("--repo", required=True, help="owner/repo")
    ap.add_argument("--dist", default="dist")
    ap.add_argument("--aapt2", default=os.environ.get("AAPT2"))
    ap.add_argument("--latest-base", default=None,
                    help="base URL of the latest release assets")
    args = ap.parse_args()

    latest_base = args.latest_base or (
        f"https://github.com/{args.repo}/releases/latest/download")
    prev_base = f"https://github.com/{args.repo}/releases/download/{args.prev}"
    out: dict[str, dict] = {}

    with tempfile.TemporaryDirectory() as tmp:
        for abi in ABIS:
            new_apk = os.path.join(args.dist, f"zavedown-{abi}.apk")
            if not os.path.exists(new_apk):
                continue

            prev_apk = os.path.join(tmp, f"prev-{abi}.apk")
            if not download(f"{prev_base}/zavedown-{abi}.apk", prev_apk):
                print(f"patch: no previous APK for {abi}", file=sys.stderr)
                continue

            from_code = version_code(prev_apk, args.aapt2)
            if from_code <= 0:
                # Without the base versionCode the app can never match the delta.
                print(f"patch: no versionCode for {abi}, skipped", file=sys.stderr)
                continue

            delta = os.path.join(args.dist, f"zavedown-{abi}.bsdiff")
            if not bsdiff(prev_apk, new_apk, delta):
                continue

            delta_size = os.path.getsize(delta)
            apk_size = os.path.getsize(new_apk)
            if delta_size > apk_size * MAX_RATIO:
                print(f"patch: {abi} delta is {delta_size} B of {apk_size} B, dropped",
                      file=sys.stderr)
                os.unlink(delta)
                continue

            out[abi] = {
                "url": f"{latest_base}/zavedown-{abi}.bsdiff",
                "sha256": sha256(delta),
                "size": delta_size,
                "fromVersionCode": from_code,
            }
            print(f"patch: {abi} {apk_size // 1024} KB -> {delta_size // 1024} KB",
                  file=sys.stderr)

    json.dump(out, sys.stdout, indent=2)
    print()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
