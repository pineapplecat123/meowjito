extends RefCounted
class_name GameSettings

## 玩家设置：单独的 ConfigFile（user://settings.cfg），不改游戏存档。
## 配色（ThemePalette）保存在同一文件的 [palette] 段。

const DEFAULT_PATH := "user://settings.cfg"

## 测试用：换成测试路径，不碰玩家的设置。
static var path_override: String = ""


static func config_path() -> String:
	return path_override if path_override != "" else DEFAULT_PATH
