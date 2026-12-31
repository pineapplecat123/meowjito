# ApkInstaller Godot Android v2 Plugin

Implements the `ApkInstaller` singleton consumed by `scripts/core/hot_patcher.gd`:
- `getAppVersionCode() -> long`
- `canRequestPackageInstalls() -> boolean`
- `openUnknownSourcesSettings()`
- `installApk(absPath: String) -> boolean` (via `FileProvider` + `Intent.ACTION_VIEW` `application/vnd.android.package-archive`)

## Building the AAR
Requires Android SDK (`platforms;android-35`, `build-tools;35.0.0`) and Gradle (available on GitHub Actions `ubuntu-latest` or after installing Android cmdline-tools locally):
1. Build `apk_installer-release.aar` with Gradle.
2. Enable `gradle_build/use_gradle_build=true` in `export_presets.cfg` (or bundle the v2 plugin under `addons/apk_installer/`) and export the Android APK.
