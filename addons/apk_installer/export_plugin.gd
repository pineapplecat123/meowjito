@tool
extends EditorExportPlugin

const PLUGIN_NAME := "ApkInstaller"
const DEBUG_AAR_REL := "apk_installer/bin/debug/apk_installer-debug.aar"
const RELEASE_AAR_REL := "apk_installer/bin/release/apk_installer-release.aar"


func _supports_platform(platform: EditorExportPlatform) -> bool:
	return platform is EditorExportPlatformAndroid


func _get_android_libraries(_platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
	var rel := DEBUG_AAR_REL if debug else RELEASE_AAR_REL
	if FileAccess.file_exists("res://addons/" + rel):
		return PackedStringArray([rel])
	return PackedStringArray()


func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
	return PackedStringArray(["androidx.core:core:1.13.1"])


func _get_name() -> String:
	return PLUGIN_NAME
