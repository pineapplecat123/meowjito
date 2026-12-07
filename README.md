# meowjito

2D 弹幕 / 类吸血鬼幸存者 / roguelike。Godot 4.7.2。

当前可玩：竖屏基础战斗循环（下方摇杆移动、自动射击、持续刷怪）。

## 本地运行

```bash
godot --path .
# 或打开 project.godot 后 F5
```

## 测试

```bash
godot --headless --import
godot --headless -s addons/gut/gut_cmdln.gd -gexit
bash tools/pre_push_check.sh
```

## 文档

- `docs/harness.md` — 项目规范
- `docs/design/item-effect-system.md` — 道具效果系统设计
- `docs/implemented-systems.md` — 已实现机制
