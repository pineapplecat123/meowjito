# 已实现机制

更新日期：2026-12-08

| 机制 | 状态 | 说明 |
|---|---|---|
| 工程骨架 | 已实现 | Godot 4.7.2、GUT、Web 导出预设、门禁脚本、CI |
| 显示分辨率 | 已确认 | 手机竖屏 720×1280（窗口预览 540×960，`canvas_items` + `keep`） |
| 版本号单一来源 | 已实现 | `scripts/game_version.gd` → `GameVersion.STRING`（当前 0.0.2） |
| 道具目录加载 | 已实现 | `ItemCatalog` 读 `data/items/*.json` |
| 属性管道 | 已实现 | add / multiply / override，稳定排序 |
| 事件钩子 | 已实现 | on_pickup/remove/fire/hit/kill/hurt/tick；骨架内置若干 action |
| 背包重建 | 已实现 | 拾取/移除后重算属性与钩子 |
| 幸存者基础循环 | 已实现 | 摇杆移动、自动射击最近敌人、持续刷怪靠近、接触/子弹伤害、阵亡提示 |
| 虚拟摇杆 | 已实现 | 画面下方偏左固定常显；鼠标 + 触屏 |
| 战斗数值表 | 已实现 | `data/combat_defaults.json` |
| 完整关卡 / 波次表 / 选道具 | 未做 | 本阶段不做 |
| 道具掉落与成长 UI | 未做 | 本阶段不做 |
| GitHub Pages 在线试玩 | 已启用 | 发布源是 `gh-pages` 分支根目录（legacy）。地址：https://pineapplecat123.github.io/meowjito/ 。内容来自 `feat/survivor-basic-loop` 的 Web 导出。`.github/workflows/pages.yml` 仍是 Actions 部署，当前 Source 不是 Actions，功能分支 push 不要自动跑它。 |
