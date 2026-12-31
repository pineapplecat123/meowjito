#!/usr/bin/env python3
"""Generate build/web/patch/version.json for Android .pck hot-patching and optional full-APK updates."""

import argparse
import hashlib
import json
import os
import sys
from pathlib import Path

DEFAULT_PCK_URL = "https://pineapplecat123.github.io/meowjito/patch/meowjito_patch.pck"
DEFAULT_APK_META_PATH = Path(__file__).resolve().parent / "apk_release_meta.json"


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fp:
        for chunk in iter(lambda: fp.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def load_apk_meta(meta_path: str | None) -> dict:
    if not meta_path:
        return {}
    p = Path(meta_path)
    if not p.is_file():
        return {}
    with p.open("r", encoding="utf-8") as fp:
        data = json.load(fp)
    return data if isinstance(data, dict) else {}


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        description="Generate patch/version.json with .pck hot-patch and optional full-APK fields."
    )
    parser.add_argument("version", help="Game version string, e.g. 0.0.31")
    parser.add_argument("commit", help="Short git commit hash")
    parser.add_argument(
        "pck_path",
        nargs="?",
        default="build/web/patch/meowjito_patch.pck",
        help="Path to exported .pck file",
    )
    parser.add_argument(
        "out_json",
        nargs="?",
        default="build/web/patch/version.json",
        help="Output manifest JSON path",
    )
    parser.add_argument("--pck-url", default=DEFAULT_PCK_URL, help="Public URL for the .pck patch")
    parser.add_argument(
        "--apk-meta",
        default=str(DEFAULT_APK_META_PATH),
        help="Optional JSON file with full-APK release metadata (default: tools/apk_release_meta.json)",
    )
    parser.add_argument(
        "--no-apk-meta",
        action="store_true",
        help="Ignore tools/apk_release_meta.json",
    )
    parser.add_argument("--apk-version-code", type=int, default=None, help="Android versionCode for full APK")
    parser.add_argument("--apk-version-name", default=None, help="Display versionName for full APK")
    parser.add_argument("--apk-url", default=None, help="Direct download URL for full APK")
    parser.add_argument("--apk-sha256", default=None, help="Expected SHA256 hex digest of full APK")
    parser.add_argument("--apk-size", type=int, default=None, help="Byte size of full APK")
    parser.add_argument("--apk-notes", default=None, help="Short release notes for full APK")
    parser.add_argument(
        "--apk-file",
        default=None,
        help="Optional local APK file to auto-compute apk_sha256 and apk_size",
    )
    return parser


def main(argv: list[str] | None = None) -> None:
    parser = build_parser()
    args = parser.parse_args(argv)

    pck = args.pck_path
    out_json = args.out_json
    meta: dict = {
        "version": args.version,
        "commit": args.commit,
        "sha256": sha256_file(pck),
        "size": os.path.getsize(pck),
        "pck_url": args.pck_url,
    }

    apk_cfg = {} if args.no_apk_meta else load_apk_meta(args.apk_meta)
    apk_version_code = (
        args.apk_version_code
        if args.apk_version_code is not None
        else int(apk_cfg.get("apk_version_code", 0) or 0)
    )
    apk_version_name = (
        args.apk_version_name
        if args.apk_version_name is not None
        else str(apk_cfg.get("apk_version_name", "") or "").strip()
    )
    apk_url = (
        args.apk_url
        if args.apk_url is not None
        else str(apk_cfg.get("apk_url", "") or "").strip()
    )
    apk_sha256 = (
        args.apk_sha256
        if args.apk_sha256 is not None
        else str(apk_cfg.get("apk_sha256", "") or "").strip()
    )
    apk_size = (
        args.apk_size
        if args.apk_size is not None
        else int(apk_cfg.get("apk_size", 0) or 0)
    )
    apk_notes = (
        args.apk_notes
        if args.apk_notes is not None
        else str(apk_cfg.get("apk_notes", "") or "").strip()
    )

    if args.apk_file and os.path.isfile(args.apk_file):
        if not apk_sha256:
            apk_sha256 = sha256_file(args.apk_file)
        if apk_size <= 0:
            apk_size = os.path.getsize(args.apk_file)

    if apk_version_code > 0 and apk_url:
        meta["apk_version_code"] = int(apk_version_code)
        meta["apk_version_name"] = apk_version_name or args.version
        meta["apk_url"] = apk_url
        if apk_sha256:
            meta["apk_sha256"] = apk_sha256.lower()
        if apk_size > 0:
            meta["apk_size"] = int(apk_size)
        if apk_notes:
            meta["apk_notes"] = apk_notes

    out_dir = os.path.dirname(out_json)
    if out_dir:
        os.makedirs(out_dir, exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as fp:
        json.dump(meta, fp, ensure_ascii=False, indent=2)
    print("Generated", out_json, meta)


if __name__ == "__main__":
    main()
