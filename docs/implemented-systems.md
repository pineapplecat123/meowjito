# 已实现机制

更新日期：2026-12-08

| 机制 | 状态 | 说明 |
|---|---|---|
| 工程骨架 | 已实现 | Godot 4.7.2、GUT、Web 导出预设、门禁脚本、CI |
| 显示分辨率 | 已确认 | 手机竖屏 720×1280（窗口预览 540×960，`canvas_items` + `keep`） |
| 版本号单一来源 | 已实现 | `scripts/game_version.gd` → `GameVersion.STRING` |
| 道具目录加载 | 已实现 | `ItemCatalog` 读 `data/items/*.json` |
| 属性管道 | 已实现 | add / multiply / override，稳定排序 |
| 事件钩子 | 已实现 | on_pickup/remove/fire/hit/kill/hurt/tick；骨架内置若干 action |
| 背包重建 | 已实现 | 拾取/移除后重算属性与钩子 |
| 主场景占位 | 已实现 | 竖屏色块 + 顶部信息标签，空格拾取示例道具 |
| 完整战斗 / 刷怪 / 关卡 | 未做 | 骨架阶段不做 |
| GitHub Pages 在线试玩 | 未启用 | 工作流已放好；仓库需在 Settings 打开 Pages |
