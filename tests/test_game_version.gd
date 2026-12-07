extends GutTest


func test_version_string_semver() -> void:
	assert_true(GameVersion.STRING.length() > 0)
	var parts := GameVersion.STRING.split(".")
	assert_eq(parts.size(), 3)
