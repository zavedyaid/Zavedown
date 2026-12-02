#!/usr/bin/env python3
"""Turn commit subjects into the update popup's "what changed" list.

Reads one commit subject per line on stdin and prints a JSON array of
``{"kind": ..., "text": ...}`` objects. ``kind`` is one of ``tampilan``, ``api``,
``fitur``, ``fix``, ``internal`` so the app can put a label (TAMPILAN / API / …)
in front of each line instead of showing raw commit titles.

Keep the keyword tables in sync with ``UpdateKind.infer`` in
``lib/services/updater.dart``: the app only falls back to its own copy of this
classification for manifests published before ``changes`` existed.
"""
import json
import re
import sys

# Conventional-commit types that are housekeeping, never user-visible.
INTERNAL_TYPES = {"ci", "docs", "chore", "test", "build", "refactor", "release", "revert"}

TAMPILAN = re.compile(
    r"\b(ui|ux|tampilan|desain|design|theme|tema|warna|font|animasi|logo|ikon|icon|"
    r"popup|layar|screen|widget|navbar|card|header|layout|style)\b",
    re.I,
)
API = re.compile(
    r"\b(api|endpoint|provider|scrape|scraper|parser|resolver|network|jaringan|http|"
    r"host|domain|headers|tiktok|youtube|facebook|twitter|instagram|pinterest|"
    r"terabox|audius|wikimedia|openverse|innertube|ytdl|downloader)\b",
    re.I,
)
FITUR = re.compile(
    r"\b(fitur|search|pencarian|player|upload|tambah|add|support|mode|quality|"
    r"resolusi|episode|status)\b",
    re.I,
)
INTERNAL = re.compile(
    r"\b(ci|chore|refactor|gradle|workflow)\b", re.I
)
PREFIX = re.compile(r"^[a-z]+(\([^)]*\))?!?:\s*", re.I)


def kind_of(subject):
    """Label a commit subject; first match wins so the specific beats the generic."""
    head = re.match(r"^([a-z]+)(?:\(([^)]*)\))?!?:", subject, re.I)
    ctype = head.group(1).lower() if head else ""
    scope = (head.group(2) or "").lower() if head else ""
    if ctype in INTERNAL_TYPES or scope in INTERNAL_TYPES:
        return "internal"
    # A release commit is a summary of the whole version, not a single change.
    if re.match(r"^zavedown\b", subject, re.I):
        return "fitur"
    if TAMPILAN.search(subject):
        return "tampilan"
    areas = sum(1 for rx in (API, FITUR) if rx.search(subject))
    # A change that touches both the API side and the feature side (or names
    # several platforms) is a feature release, not an "api" one.
    if areas >= 2:
        return "fitur"
    if API.search(subject):
        return "api"
    if FITUR.search(subject):
        return "fitur"
    if INTERNAL.search(subject):
        return "internal"
    if ctype == "fix":
        return "fix"
    return "fitur"


def clean(subject):
    text = PREFIX.sub("", subject.strip())
    text = re.sub(r"\s+", " ", text).strip()
    return text


def main():
    changes = []
    seen = set()
    for raw in sys.stdin:
        subject = raw.strip()
        if not subject or subject.lower().startswith("merge "):
            continue
        text = clean(subject)
        if not text or text.lower() in seen:
            continue
        seen.add(text.lower())
        changes.append({"kind": kind_of(subject), "text": text})
        if len(changes) == 12:
            break
    # Housekeeping commits (CI, tests, docs) are not what the popup should
    # advertise; keep them only as a last resort so the list is never empty.
    visible = [c for c in changes if c["kind"] != "internal"]
    print(json.dumps((visible or changes)[:6], ensure_ascii=False))


if __name__ == "__main__":
    main()
