#!/usr/bin/env python3
"""Deterministic shaderpack ZIP packager for Blacklight: Warfront Shader.

Reproducible baseline shader members:
  --source-dir  Shader tree to pack (must contain a 'shaders/' layout or be the
                'shaders' directory itself; e.g. a verified baseline extracted
                from a frozen pack, or a reconciled isolated source).
  --output      Output ZIP path. Defaults to dist/<name>. Refuses to overwrite
                an existing file unless --force is given, so verified artifacts
                are never clobbered.
  --name        Output file name when --output is omitted.
  --readme      README to embed at the archive root (defaults to the source's
                sibling README.md, then the project README.md).
  --no-sha256   Do not write a '<name>.sha256' sidecar next to the output.
  --force       Allow overwriting an existing output ZIP.
"""

from __future__ import annotations

import argparse
import hashlib
import pathlib
import sys
import zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
SHADERS_DIR = ROOT / "shaders"
DIST_DIR = ROOT / "dist"
PACK_NAME = "Blacklight-Warfront-Shader-R15-ClearDistance-WaterFix.zip"
ARCHIVE_PREFIX = "shaders"
FIXED_TIMESTAMP = (2026, 12, 1, 0, 0, 0)


def sha256_file(path: pathlib.Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def resolve_shaders_dir(source_dir: pathlib.Path) -> pathlib.Path:
    """Accept either a 'shaders' directory or a parent containing one."""
    source_dir = source_dir.resolve()
    if source_dir.name == ARCHIVE_PREFIX and source_dir.is_dir():
        return source_dir
    nested = source_dir / ARCHIVE_PREFIX
    if nested.is_dir():
        return nested
    return source_dir


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--source-dir", type=pathlib.Path, default=SHADERS_DIR,
                    help="Shader tree to pack (default: project shaders/).")
    ap.add_argument("--output", type=pathlib.Path, default=None,
                    help="Output ZIP path (default: dist/<name>).")
    ap.add_argument("--name", default=PACK_NAME, help="Output file name when --output is omitted.")
    ap.add_argument("--readme", type=pathlib.Path, default=None, help="README to embed at archive root.")
    ap.add_argument("--no-sha256", action="store_true", help="Do not write a .sha256 sidecar.")
    ap.add_argument("--force", action="store_true", help="Allow overwriting an existing output.")
    args = ap.parse_args(argv)

    source_root = args.source_dir.resolve()
    shaders_dir = resolve_shaders_dir(source_root)
    if not shaders_dir.is_dir():
        print(f"ERROR: shaders directory not found: {shaders_dir}", file=sys.stderr)
        return 1

    if args.output is not None:
        out_zip = args.output.resolve()
    else:
        DIST_DIR.mkdir(parents=True, exist_ok=True)
        out_zip = (DIST_DIR / args.name).resolve()

    if out_zip.exists() and not args.force:
        print(f"ERROR: refusing to overwrite existing output: {out_zip} (pass --force)", file=sys.stderr)
        return 1
    out_zip.parent.mkdir(parents=True, exist_ok=True)

    # Resolve README: explicit, then source sibling, then project README.
    readme = args.readme
    if readme is None:
        for cand in (shaders_dir.parent / "README.md", source_root / "README.md", ROOT / "README.md"):
            if cand.is_file():
                readme = cand
                break

    files = sorted(p for p in shaders_dir.rglob("*") if p.is_file())
    with zipfile.ZipFile(out_zip, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as zf:
        for p in files:
            arcname = f"{ARCHIVE_PREFIX}/{p.relative_to(shaders_dir).as_posix()}"
            info = zipfile.ZipInfo(arcname, date_time=FIXED_TIMESTAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(info, p.read_bytes())
        if readme is not None and readme.is_file():
            info = zipfile.ZipInfo("README.md", date_time=FIXED_TIMESTAMP)
            info.compress_type = zipfile.ZIP_DEFLATED
            zf.writestr(info, readme.read_bytes())

    digest = sha256_file(out_zip)
    entry_count = len(files) + (1 if readme is not None and readme.is_file() else 0)
    if not args.no_sha256:
        sidecar = out_zip.parent / (out_zip.name + ".sha256")
        sidecar.write_text(f"{digest}  {out_zip.name}\n", encoding="utf-8")
    print(f"Packaged: {out_zip} ({out_zip.stat().st_size} bytes, {entry_count} entries)")
    print(f"SHA-256:  {digest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
