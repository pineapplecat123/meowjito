# BOT_LOG

## 2026-12-08（加载页清理缓存）

- 老大：加载页右下角小按钮清理缓存。自定义 Web shell `web/meowjito_shell.html`，导出预设指向它；清 Cache Storage / SW / IndexedDB / local+sessionStorage 后带 nocache 重载。

## 2026-12-08（Pages 自动部署）

- 老大：新版本自动推上 Pages。已手动刷线上为 **0.0.6**（`a7cd7e4`），含去标签 props 表。
- `pages.yml` 改为：`feat/cat-b-anims` push / `workflow_dispatch` → 导出 Web + 拷贝 `companion/props-table` → 用 `GITHUB_TOKEN` 推 `gh-pages`（保留分支发布 Source；PAT 改不了 Settings→Pages）。

## 2026-12-08

- 接入老大 GPT 透明底部件拼图：连通域切到 `assets/characters/parts/`，`CatVisual` 改为 Sprite2D 拼装（保留 IDLE/WALK/SHOW_AMMO/SHAKE API）。头用 sheet1 中性正脸；其余主用 sheet1。未更新 Pages。分支 `feat/cat-b-anims`。

## 2026-12-07

- 创建 meowjito 工程骨架（Godot 4.7.2 / GDScript / GL Compatibility / GUT 9.7.1）。
- 落地可组合道具/效果系统（属性管道 + 事件钩子 + 标签），示例道具与 GUT 组合测试。
- 功能分支：`feat/project-skeleton`；版本 `0.0.1`。
- 分辨率：当时骨架暂用 1280×720 横屏，**待确认**（已于 2026-12-08 确认改为竖屏 720×1280）。
- **待确认**：GitHub Pages 是否现在启用、预览路径习惯。
- 数据权威源暂定仓库内 `data/**/*.json`。

## 2026-12-08

- 老大确认分辨率：手机竖屏 720×1280。已改 `project.godot`、主场景占位排版与文档。窗口预览 540×960，拉伸仍为 `canvas_items` + `keep`。版本保持 0.0.1。
- **待确认**：GitHub Pages 是否现在启用、预览路径习惯。

## 2026-12-08（战斗循环）

- 实现类吸血鬼幸存者基础框架：固定下方虚拟摇杆、自动射击最近敌人、视野外持续刷怪、敌人靠近、子弹/接触伤害、摄像机跟随、阵亡停刷。
- 版本 bump 至 0.0.2。数值默认写在 `data/combat_defaults.json`，设计说明见 `docs/design/survivor-basic-loop.md`。
- 分支：`feat/survivor-basic-loop`。
- **待确认/可调手感**：摇杆左右位置（当前偏左）、刷怪密度、敌人移速与接触伤害、基础射程 420。
- **仍待确认**：GitHub Pages 是否启用、预览路径习惯。

## 2026-12-08（Pages）

- 老大说「上 page」：把 Pages 部署工作流的 push 触发从 `main` 改为可玩分支 `feat/survivor-basic-loop`。
- 预期试玩地址：https://pineapplecat123.github.io/meowjito/
- 未改默认分支。仓库没有 main。

## 2026-12-08（Pages 已上线）

- 推送 `gh-pages` 后 GitHub 自动启用 Pages。Source：`gh-pages` / 根目录，状态 built。
- 试玩地址：https://pineapplecat123.github.io/meowjito/
- 内容：`feat/survivor-basic-loop` 提交 `2e9df41` 的 Web 导出，version.txt 为 0.0.2。
- 用 PAT 调用启用 Pages 的 API 返回 403（需要 Pages 写权限）。没有改默认分支（仍是 `feat/project-skeleton`）。
- `.github/workflows/pages.yml` 的 Actions 部署在 Pages 未启用时失败过；已去掉功能分支 push 触发，避免以后每次推送都红。

## 2026-12-08（调酒器弹药）

- 实现小猫调酒器表现、背包弹药循环、橘子瓣伤害公式；摇杆改下方居中。
- 修复战斗 HUD 中文缺字：Label 改用 `assets/fonts/NotoSansSC-UI.ttf`。
- 版本 0.0.3；分支 `feat/shaker-ammo-deck`。未更新 gh-pages。

## 2026-12-08（定稿 B 动画）

- 采用设计稿 B：白猫光环 + 马甲；资产 `assets/characters/cat-b-approved.jpg`。
- 落地待机/走路/装弹一发一发展示→摇杯→射击；版本 0.0.4；分支 `feat/cat-b-anims`。
- 未更新 gh-pages。

## 2026-12-08（比例 + 关键帧待机/跑步）

- 老大：头大一点、杯子大一点、头离身体近一点，再 k 待机/跑步动画录视频。
- 头 ×1.30 并下移 3.5、画到身体后面露出领结；光环 ×1.30 跟随；调酒器 ×1.40。
- 待机/跑步改为关键帧表 + smoothstep 驱动；版本 0.0.5；分支 `feat/cat-b-anims`。未更新 gh-pages。

## 2026-12-08（去眨眼 + 连带二次运动）

- 老大：眨眼那一帧去掉；头、四肢、杯子、光环要有连带感（follow-through，身体先动附件惯性跟随）。
- 删除眨眼切换；`CatVisual` 加 `FollowSpring` 弹簧延迟跟随 + 待机相位滞后差分，关节枢轴旋转。
- 版本 0.0.6；分支 `feat/cat-b-anims`（在 Cylinder 的 99d60a7 之上新增提交）。未更新 gh-pages。

## 2026-12-08（子弹圆形拖尾）

- 老大：子弹改成圆形带拖尾。`bullet.gd` `_draw_liquid` 改为圆主体 + 后方渐隐圆拖尾；版本 0.0.8。

## 2026-12-08（装弹展示加强）

- 老大：装弹更明显。掏出更大、入杯弧更高并带溅点亮圈、入杯时杯子胀一下；三虚线圈改到头顶；有小图标的槽不再画虚线，图标加大；show_seconds 0.65→0.85。版本 0.0.9。

## 2026-12-08（射击朝向限速）

- 喵策划定案：逐发锁最近敌；枪口朝向有转速上限（默认 450 度/秒，可调）。子弹从当前枪口朝向飞出。版本 0.0.10。

## 2026-12-08（开局三选一杯 + catalog params 接线）

- 开局三选一：进局先弹「开局调酒器三选一」三张卡（tin/wide/flute，读 rules.start_shaker_pick.card_ui），点选即定为本局杯子，期间暂停刷怪/装填/摇杆；选定后开跑。
- 杯子掉落：boss 按 rules.drops.boss 的 shaker_rare 份额、elite 小概率掉杯；池 = 全部杯子去掉本局已装备（未选中的开局杯仍可掉，twin/mortar/atomizer 仍掉）。只记录解锁，v0 不中途换杯。
- catalog v0.0.3 结构化字段：ShotState 合并各件 params（加法类相加、*_mul 相乘）与 tradeoffs；pierce/split/aoe/burn/slow/haste/curve/harvest/rage 读 params；弹速/射程/射速/伤害/弹体读 tradeoffs；homing 独立于 haste；掉落读 rules.drops.quality_weights；未实装 flag 代码侧不进掉落池。版本 0.0.11。
