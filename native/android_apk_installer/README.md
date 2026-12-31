# ApkInstaller Godot Android v2 Plugin

Implements the `ApkInstaller` singleton consumed by `scripts/core/hot_patcher.gd`:
- `getAppVersionCode() -> long`
- `canRequestPackageInstalls() -> boolean`
- `openUnknownSourcesSettings()`
- `installApk(absPath: String) -> boolean` (via `FileProvider` + `Intent.ACTION_VIEW` `application/vnd.android.package-archive`)

## Godot 4.7.2 Compatibility
- Matches Godot 4.7.2 `android_source.zip`: Gradle 8.11.1, AGP 8.6.1, Java 17, `compileSdk 36`, `targetSdk 36`, `minSdk 24`.
- Links `compileOnly files(...)` against `android/build/libs/release/godot-lib.template_release.aar` (or `-PgodotLibAar=<path>`), avoiding Maven Central version mismatches.
- Bundled into Gradle APK exports via the Godot Android v2 `EditorExportPlugin` at `addons/apk_installer/`.

## Cloud Build (GitHub Actions)
Run the manual workflow `.github/workflows/build-apk.yml` (`workflow_dispatch`) to compile the AAR, bundle it with Godot 4.7.2 Gradle export, sign the APK, verify `REQUEST_INSTALL_PACKAGES` + `FileProvider`, and optionally publish a GitHub Release.
