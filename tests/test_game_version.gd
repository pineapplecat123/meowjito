extends GutTest


func test_version_string_semver() -> void:
	assert_true(GameVersion.STRING.length() > 0)
	var parts := GameVersion.STRING.split(".")
	assert_eq(parts.size(), 3)


func test_version_is_013() -> void:
	assert_eq(GameVersion.STRING.naturalnocasecmp_to("0.0.13"), 0)
