#!/usr/bin/env python3
"""Generate build/web/patch/version.json for Android native .pck hot-patching."""

import hashlib
import json
import os
import sys

def main() -> None:
    if len(sys.argv) < 3:
        sys.exit("Usage: gen_patch_manifest.py <version> <commit> [pck_path] [out_json]")
    ver = sys.argv[1]
    commit = sys.argv[2]
    pck = sys.argv[3] if len(sys.argv) > 3 else "build/web/patch/meowjito_patch.pck"
    out_json = sys.argv[4] if len(sys.argv) > 4 else "build/web/patch/version.json"

    h = hashlib.sha256()
    with open(pck, "rb") as fp:
        for chunk in iter(lambda: fp.read(65536), b""):
            h.update(chunk)

    meta = {
        "version": ver,
        "commit": commit,
        "sha256": h.hexdigest(),
        "size": os.path.getsize(pck),
        "pck_url": "https://pineapplecat123.github.io/meowjito/patch/meowjito_patch.pck",
    }
    os.makedirs(os.path.dirname(out_json), exist_ok=True)
    with open(out_json, "w", encoding="utf-8") as fp:
        json.dump(meta, fp, ensure_ascii=False, indent=2)
    print("Generated", out_json, meta)

if __name__ == "__main__":
    main()
