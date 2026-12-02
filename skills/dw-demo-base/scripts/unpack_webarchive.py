#!/usr/bin/env python3
"""Unpack saved Safari web archives (.webarchive) into files, each mapped to its URL.

READ-ONLY by default: lists what it would write. WRITES: with --apply, the page HTML and
every subresource of each archive into --out (one folder per archive), plus urls.json
mapping each written file to its source URL and MIME type.

Owning reference: dw-demo-base/references/branded-demo-paths.md, "When the brand site
refuses automated clients".

Traps it encodes:
- A .webarchive is a binary property list, not a zip: WebMainResource holds the page,
  WebSubresources the images, fonts, CSS and SVG, WebSubframeArchives nested archives.
- File names come from URLs, which are untrusted: every name is reduced to a safe
  basename and made unique, so nothing is written outside --out.

Parameters:
  archives     one or more .webarchive files
  --out DIR    target folder; must not exist yet (it is created with --apply)
  --apply      write the files; without it the script only reports

Example:
  python3 -I scripts/unpack_webarchive.py home.webarchive listing.webarchive --out brand-capture --apply

Requires Python 3.12+, standard library only. Exit 0 on success, 1 on failure.
"""
import argparse
import hashlib
import json
import mimetypes
import plistlib
import re
import sys
from pathlib import Path
from urllib.parse import unquote, urlsplit

SAFE = re.compile(r"[^A-Za-z0-9._-]+")


def resources(archive: dict):
    """Yield (role, resource dict) for the main resource, subresources and subframes."""
    main = archive.get("WebMainResource")
    if main:
        yield "main", main
    for sub in archive.get("WebSubresources", []) or []:
        yield "subresource", sub
    for frame in archive.get("WebSubframeArchives", []) or []:
        for role, res in resources(frame):
            yield ("subframe-" + role if role == "main" else role), res


def file_name(url: str, mime: str, role: str, taken: set) -> str:
    path = unquote(urlsplit(url).path)
    base = SAFE.sub("_", Path(path).name).strip("._") or ("index" if role == "main" else "resource")
    if role == "main" and not base.lower().endswith((".html", ".htm")):
        base += ".html"
    if "." not in base:
        base += mimetypes.guess_extension(mime or "") or ""
    base = base[:120]
    name = base
    if name.lower() in taken:
        stem, dot, ext = base.rpartition(".")
        tag = hashlib.sha1(url.encode("utf-8")).hexdigest()[:8]
        name = f"{stem}-{tag}.{ext}" if dot else f"{base}-{tag}"
    taken.add(name.lower())
    return name


def plan(archive_path: Path) -> list:
    with archive_path.open("rb") as fh:
        archive = plistlib.load(fh)
    if not isinstance(archive, dict) or "WebMainResource" not in archive:
        raise ValueError(f"{archive_path}: no WebMainResource, not a web archive")
    taken: set = set()
    rows = []
    for role, res in resources(archive):
        url = str(res.get("WebResourceURL", ""))
        mime = str(res.get("WebResourceMIMEType", ""))
        data = res.get("WebResourceData", b"") or b""
        rows.append({"file": file_name(url, mime, role, taken), "url": url, "mime": mime,
                     "role": role, "bytes": len(data), "data": data})
    return rows


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("archives", nargs="+", type=Path)
    parser.add_argument("--out", required=True, type=Path)
    parser.add_argument("--apply", action="store_true")
    args = parser.parse_args()

    if args.out.exists():
        print(f"--out {args.out} exists; pass a new, empty folder", file=sys.stderr)
        return 1
    folders: set = set()
    plans = []
    for path in args.archives:
        try:
            rows = plan(path)
        except Exception as exc:  # noqa: BLE001 - report any unreadable archive and stop
            print(f"cannot read {path}: {exc}", file=sys.stderr)
            return 1
        folder = SAFE.sub("_", path.stem).strip("._") or "archive"
        while folder.lower() in folders:
            folder += "_"
        folders.add(folder.lower())
        plans.append((path, folder, rows))

    manifest = []
    for path, folder, rows in plans:
        print(f"{path}: {len(rows)} resources -> {args.out / folder}")
        for row in rows:
            manifest.append({"archive": path.name, "file": f"{folder}/{row['file']}", "url": row["url"],
                             "mime": row["mime"], "role": row["role"], "bytes": row["bytes"]})
            if args.apply:
                target = args.out / folder / row["file"]
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_bytes(row["data"])
    if args.apply:
        (args.out / "urls.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")
        print(f"wrote {len(manifest)} files and urls.json to {args.out}")
    else:
        print("dry run: nothing written; pass --apply to write")
    return 0


if __name__ == "__main__":
    sys.exit(main())
