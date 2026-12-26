extends RefCounted
class_name GameSettings

## 玩家设置：单独的 ConfigFile（user://settings.cfg），不改游戏存档。
## 以后加新开关时，在同一文件里加 key 即可。

const DEFAULT_PATH := "user://settings.cfg"
const SECTION := "effects"
const KEY_CLOUD_EFFECT := "cloud_effect"

## 测试用：换成测试路径，不碰玩家的设置。
static var path_override: String = ""


static func config_path() -> String:
	return path_override if path_override != "" else DEFAULT_PATH


static func load_cloud_effect() -> bool:
	var cfg := ConfigFile.new()
	# 默认关闭模拟云：地面改用四方连续云彩贴图；设置里仍可重新打开。
	if cfg.load(config_path()) != OK:
		return false
	return bool(cfg.get_value(SECTION, KEY_CLOUD_EFFECT, false))


static func save_cloud_effect(enabled: bool) -> Error:
	var cfg := ConfigFile.new()
	# 保留文件里其它设置项。
	cfg.load(config_path())
	cfg.set_value(SECTION, KEY_CLOUD_EFFECT, enabled)
	return cfg.save(config_path())
