#!/usr/bin/env python3
import re
import sys
from pathlib import Path


def main() -> None:
    if len(sys.argv) < 2 or not sys.argv[1]:
        raise SystemExit("Usage: bust_web_cache.py <cache_tag>")
    tag = sys.argv[1]
    idx = Path("build/web/index.html")
    html = idx.read_text(encoding="utf-8")
    # 1. Bust index.js script tag
    html = re.sub(r'src="index\.js(\?[^"]*)?"', f'src="index.js?v={tag}"', html)
    # 2. Inject mainPack with ?v=<tag> into GODOT_CONFIG so index.pck never serves stale cache
    if '"mainPack"' not in html:
        html = re.sub(
            r'("executable"\s*:\s*"index")',
            rf'\1,"mainPack":"index.pck?v={tag}"',
            html,
            count=1,
        )
    idx.write_text(html, encoding="utf-8")
    # 3. Also bust fetch() requests for index.pck / index.wasm inside index.js
    js_path = Path("build/web/index.js")
    if js_path.exists():
        js = js_path.read_text(encoding="utf-8")
        js = js.replace('`${loadPath}.wasm`', f'`${{loadPath}}.wasm?v={tag}`')
        js = js.replace('`${loadPath}.pck`', f'`${{loadPath}}.pck?v={tag}`')
        js = js.replace('`${executable}.wasm`', f'`${{executable}}.wasm?v={tag}`')
        js = js.replace('`${executable}.pck`', f'`${{executable}}.pck?v={tag}`')
        js_path.write_text(js, encoding="utf-8")
    print(f"Injected Web cache-busting tag ?v={tag}")


if __name__ == "__main__":
    main()
