#!/usr/bin/env python3
"""Build per-ABI bsdiff deltas between earlier releases and this build.

The app applies the delta to the APK it is installed from (see
``lib/services/apk_patch.dart``), so a Flutter rebuild that only changes a few
MB of a ~20 MB APK costs the user ~2 MB instead of the whole package.

One delta per previous release is published, so a user who skipped a version
still downloads a small patch instead of the full APK. Every ABI lists the
deltas that could be built; the app picks the one whose ``fromVersionCode``
matches the APK that is actually installed.

Usage (from the repo root, after ``flutter build apk`` has staged ``dist/``)::

    python3 scripts/make_deltas.py --prev v1.8.4 --prev v1.8.3 \
        --repo owner/repo --dist dist

Prints ``{abi: [{url, sha256, size, fromVersionCode}, ...]}`` as JSON on
stdout; newest base first. An ABI without a usable patch is simply absent, and
the app falls back to the full APK.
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
        with urllib.request.urlopen(req, timeout=180) as res:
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
    ap.add_argument("--prev", required=True, action="append",
                    metavar="TAG",
                    help="previous release tag, e.g. v1.8.4 (repeat for older bases)")
    ap.add_argument("--repo", required=True, help="owner/repo")
    ap.add_argument("--dist", default="dist")
    ap.add_argument("--aapt2", default=os.environ.get("AAPT2"))
    ap.add_argument("--latest-base", default=None,
                    help="base URL of the latest release assets")
    args = ap.parse_args()

    latest_base = args.latest_base or (
        f"https://github.com/{args.repo}/releases/latest/download")
    out: dict[str, list[dict]] = {}

    with tempfile.TemporaryDirectory() as tmp:
        for abi in ABIS:
            new_apk = os.path.join(args.dist, f"zavedown-{abi}.apk")
            if not os.path.exists(new_apk):
                continue
            apk_size = os.path.getsize(new_apk)
            patches: list[dict] = []
            seen_codes: set[int] = set()

            for prev in args.prev:
                prev_base = f"https://github.com/{args.repo}/releases/download/{prev}"
                prev_apk = os.path.join(tmp, f"prev-{prev}-{abi}.apk")
                if not download(f"{prev_base}/zavedown-{abi}.apk", prev_apk):
                    print(f"patch: no APK for {prev} {abi}", file=sys.stderr)
                    continue

                from_code = version_code(prev_apk, args.aapt2)
                if from_code <= 0:
                    # Without the base versionCode the app can never match the delta.
                    print(f"patch: no versionCode for {prev} {abi}, skipped",
                          file=sys.stderr)
                    continue
                if from_code in seen_codes:
                    continue

                # The filename carries the base code: several deltas per ABI
                # live in one release, and each is only valid from one build.
                name = f"zavedown-{abi}.from-{from_code}.bsdiff"
                delta = os.path.join(args.dist, name)
                if not bsdiff(prev_apk, new_apk, delta):
                    continue

                delta_size = os.path.getsize(delta)
                if delta_size > apk_size * MAX_RATIO:
                    print(f"patch: {prev} {abi} delta is {delta_size} B of "
                          f"{apk_size} B, dropped", file=sys.stderr)
                    os.unlink(delta)
                    continue

                # Prove the delta we are about to publish really rebuilds this
                # APK: a patch that applies to nothing is a 2 MB download that
                # ends in a SHA-256 mismatch on the phone, then a fallback to
                # the full APK anyway. Cheap here, invisible-expensive there.
                rebuilt = os.path.join(tmp, f"rebuilt-{prev}-{abi}.apk")
                try:
                    subprocess.run(["bspatch", prev_apk, rebuilt, delta],
                                   check=True, timeout=900, capture_output=True)
                    ok = (os.path.getsize(rebuilt) == apk_size
                          and sha256(rebuilt) == sha256(new_apk))
                except Exception as exc:  # bspatch missing / failed
                    print(f"patch: verifikasi {prev} {abi} gagal ({exc})",
                          file=sys.stderr)
                    ok = False
                finally:
                    if os.path.exists(rebuilt):
                        os.unlink(rebuilt)
                if not ok:
                    print(f"patch: {prev} {abi} tidak identik setelah "
                          f"dipatch, dropped", file=sys.stderr)
                    os.unlink(delta)
                    continue

                patches.append({
                    "url": f"{latest_base}/{name}",
                    "sha256": sha256(delta),
                    "size": delta_size,
                    "fromVersionCode": from_code,
                })
                seen_codes.add(from_code)
                print(f"patch: {prev} {abi} {apk_size // 1024} KB -> "
                      f"{delta_size // 1024} KB", file=sys.stderr)

            if patches:
                # Newest base first: the app scans the list, but a human reading
                # latest.json wants the common case (update from the last build).
                patches.sort(key=lambda p: p["fromVersionCode"], reverse=True)
                out[abi] = patches

    json.dump(out, sys.stdout, indent=2)
    print()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
