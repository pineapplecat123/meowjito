#!/usr/bin/env python3
"""CI helper for Godot 4.7.2 Android Gradle APK builds (.github/workflows/build-apk.yml)."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys
from pathlib import Path


def _gd_escape(value: str) -> str:
    return value.replace("\\", "\\\\").replace('"', '\\"')


def configure_editor_settings(
    settings_path: Path,
    android_sdk: str,
    java_sdk: str,
    debug_keystore: str = "",
    debug_keystore_pass: str = "android",
) -> None:
    settings_path.parent.mkdir(parents=True, exist_ok=True)
    entries = {
        "export/android/android_sdk_path": f'"{_gd_escape(android_sdk)}"',
        "export/android/java_sdk_path": f'"{_gd_escape(java_sdk)}"',
    }
    if debug_keystore:
        entries["export/android/debug_keystore"] = f'"{_gd_escape(debug_keystore)}"'
        entries["export/android/debug_keystore_pass"] = f'"{_gd_escape(debug_keystore_pass)}"'

    if settings_path.is_file():
        lines = settings_path.read_text(encoding="utf-8").splitlines()
    else:
        lines = ["[gd_resource type=\"EditorSettings\" format=3]", "", "[resource]"]

    seen: set[str] = set()
    out: list[str] = []
    for line in lines:
        matched_key = None
        for key in entries:
            if line.startswith(f"{key} =") or line.startswith(f"{key}="):
                matched_key = key
                break
        if matched_key is not None:
            out.append(f"{matched_key} = {entries[matched_key]}")
            seen.add(matched_key)
        else:
            out.append(line)

    for key, val in entries.items():
        if key not in seen:
            out.append(f"{key} = {val}")

    settings_path.write_text("\n".join(out) + "\n", encoding="utf-8")


def _find_android_preset_index(lines: list[str]) -> str:
    current_preset = None
    header_re = re.compile(r"^\[preset\.(\d+)\]$")
    for line in lines:
        stripped = line.strip()
        m = header_re.match(stripped)
        if m:
            current_preset = m.group(1)
            continue
        if current_preset is not None and stripped == 'platform="Android"':
            return current_preset
    raise ValueError('No preset with platform="Android" found in export_presets.cfg')


def patch_export_presets(
    presets_path: Path,
    version_code: int,
    version_name: str,
    release_keystore: str = "",
    release_alias: str = "",
    release_password: str = "",
) -> None:
    lines = presets_path.read_text(encoding="utf-8").splitlines()
    preset_idx = _find_android_preset_index(lines)
    target_section = f"[preset.{preset_idx}.options]"

    updates: dict[str, str] = {
        "gradle_build/use_gradle_build": "true",
        "version/code": str(int(version_code)),
        "version/name": f'"{_gd_escape(version_name)}"',
    }
    if release_keystore:
        updates["keystore/release"] = f'"{_gd_escape(release_keystore)}"'
        updates["keystore/release_user"] = f'"{_gd_escape(release_alias)}"'
        updates["keystore/release_password"] = f'"{_gd_escape(release_password)}"'

    in_section = False
    found_section = False
    seen: set[str] = set()
    out: list[str] = []

    def flush_missing() -> None:
        for key, val in updates.items():
            if key not in seen:
                out.append(f"{key}={val}")
                seen.add(key)

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_section:
                flush_missing()
                in_section = False
            if stripped == target_section:
                in_section = True
                found_section = True
            out.append(line)
            continue

        if in_section and "=" in line:
            key = line.split("=", 1)[0].strip()
            if key in updates:
                out.append(f"{key}={updates[key]}")
                seen.add(key)
                continue
        out.append(line)

    if in_section:
        flush_missing()

    if not found_section:
        raise ValueError(f"Section {target_section} not found in {presets_path}")

    presets_path.write_text("\n".join(out) + "\n", encoding="utf-8")


def patch_gradle_key_password(build_gradle_path: Path) -> bool:
    text = build_gradle_path.read_text(encoding="utf-8")
    old = "keyPassword getReleaseKeystorePassword()"
    new = 'keyPassword (System.getenv("ANDROID_KEY_PASSWORD") ?: getReleaseKeystorePassword())'
    if new in text:
        return True
    if old not in text:
        return False
    build_gradle_path.write_text(text.replace(old, new, 1), encoding="utf-8")
    return True


def compute_apk_metrics(apk_path: Path) -> tuple[str, int]:
    h = hashlib.sha256()
    size = 0
    with apk_path.open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
            size += len(chunk)
    return h.hexdigest(), size


def write_summary(
    apk_path: Path,
    version_code: int,
    version_name: str,
    release_tag: str,
    repo: str,
    signing_mode: str,
    published: bool,
    github_output: str = "",
    github_summary: str = "",
) -> dict[str, object]:
    sha256, size = compute_apk_metrics(apk_path)
    apk_name = apk_path.name
    release_url = f"https://github.com/{repo}/releases/tag/{release_tag}" if published else ""
    apk_url = (
        f"https://github.com/{repo}/releases/download/{release_tag}/{apk_name}"
        if published
        else ""
    )
    meta = {
        "apk_version_code": int(version_code),
        "apk_version_name": version_name,
        "apk_url": apk_url,
        "apk_sha256": sha256,
        "apk_size": size,
        "apk_notes": f"v{version_name} (versionCode {version_code}) built via GitHub Actions ({signing_mode} signing)",
    }

    if github_output:
        with open(github_output, "a", encoding="utf-8") as f:
            f.write(f"apk_sha256={sha256}\n")
            f.write(f"apk_size={size}\n")
            f.write(f"apk_url={apk_url}\n")
            f.write(f"release_url={release_url}\n")

    lines = [
        "## Android APK Cloud Build Summary",
        "",
        f"- **Artifact**: `{apk_name}` ({size:,} bytes / {size / (1024 * 1024):.2f} MB)",
        f"- **Version**: `{version_name}` (`versionCode={version_code}`)",
        f"- **Signing Mode**: `{signing_mode}`",
        f"- **SHA-256**: `{sha256}`",
    ]
    if published:
        lines.append(f"- **Release URL**: {release_url}")
        lines.append(f"- **Direct APK URL**: {apk_url}")
    else:
        lines.append("- **Release**: Skipped (`publish_release=false`); download APK from workflow Artifacts.")

    if signing_mode != "release":
        lines.append("")
        lines.append("> **Warning**: Built with temporary debug signing because release keystore secrets were not configured. Debug-signed APKs cannot overwrite-install a release-signed APK without uninstalling first.")

    lines.extend([
        "",
        "### Ready-to-paste `tools/apk_release_meta.json`",
        "```json",
        json.dumps(meta, indent=2, ensure_ascii=False),
        "```",
        "",
    ])
    summary_md = "\n".join(lines)
    if github_summary:
        with open(github_summary, "a", encoding="utf-8") as f:
            f.write(summary_md)
    else:
        print(summary_md)
    return meta


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="CI helper for Godot 4.7.2 Android APK builds")
    sub = parser.add_subparsers(dest="cmd", required=True)

    p_ed = sub.add_parser("configure-editor-settings")
    p_ed.add_argument("--settings-path", required=True)
    p_ed.add_argument("--android-sdk", required=True)
    p_ed.add_argument("--java-sdk", required=True)
    p_ed.add_argument("--debug-keystore", default="")
    p_ed.add_argument("--debug-keystore-pass", default="android")

    p_pr = sub.add_parser("patch-export-presets")
    p_pr.add_argument("--presets-path", default="export_presets.cfg")
    p_pr.add_argument("--version-code", type=int, required=True)
    p_pr.add_argument("--version-name", required=True)
    p_pr.add_argument("--release-keystore", default="")
    p_pr.add_argument("--release-alias", default="")
    p_pr.add_argument("--release-password-env", default="")

    p_gr = sub.add_parser("patch-gradle-key-password")
    p_gr.add_argument("--build-gradle", default="android/build/build.gradle")

    p_sum = sub.add_parser("write-summary")
    p_sum.add_argument("--apk-path", required=True)
    p_sum.add_argument("--version-code", type=int, required=True)
    p_sum.add_argument("--version-name", required=True)
    p_sum.add_argument("--release-tag", required=True)
    p_sum.add_argument("--repo", required=True)
    p_sum.add_argument("--signing-mode", required=True)
    p_sum.add_argument("--published", choices=("true", "false"), required=True)
    p_sum.add_argument("--github-output", default=os.environ.get("GITHUB_OUTPUT", ""))
    p_sum.add_argument("--github-summary", default=os.environ.get("GITHUB_STEP_SUMMARY", ""))

    args = parser.parse_args(argv)
    if args.cmd == "configure-editor-settings":
        configure_editor_settings(
            Path(args.settings_path),
            args.android_sdk,
            args.java_sdk,
            args.debug_keystore,
            args.debug_keystore_pass,
        )
    elif args.cmd == "patch-export-presets":
        rel_pw = os.environ.get(args.release_password_env, "") if args.release_password_env else ""
        patch_export_presets(
            Path(args.presets_path),
            args.version_code,
            args.version_name,
            args.release_keystore,
            args.release_alias,
            rel_pw,
        )
    elif args.cmd == "patch-gradle-key-password":
        ok = patch_gradle_key_password(Path(args.build_gradle))
        if not ok:
            print("::warning::Could not find keyPassword getReleaseKeystorePassword() in build.gradle", file=sys.stderr)
    elif args.cmd == "write-summary":
        write_summary(
            Path(args.apk_path),
            args.version_code,
            args.version_name,
            args.release_tag,
            args.repo,
            args.signing_mode,
            args.published == "true",
            args.github_output,
            args.github_summary,
        )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
