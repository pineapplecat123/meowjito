# meowjito Harness

项目规范（从 Cylinder 整理的基础 harness 改编）。规则变了就改这份。

仓库：https://github.com/pineapplecat123/meowjito  
整理起点：2026-12-07（Asia/Shanghai）

---

## 一、技术锁定

| 项 | 值 | 说明 |
|---|---|---|
| 引擎 | Godot 4.7.2 stable（标准版，非 .NET） | 除老大主动要求升级外，不要自行改版本 |
| 语言 | GDScript | Web 导出约束 |
| 渲染器 | GL Compatibility | Web 导出必须用这个 |
| 测试 | GUT 9.7.1，放在 `addons/gut` | |
| 短期目标平台 | Web 导出 + GitHub Pages 试玩 | 后期再扩移动/桌面 |
| 仓库推送 | fine-grained PAT 推 GitHub | 不要把 token 写进仓库或聊天 |

**分辨率**：已确认手机竖屏 **720×1280**（窗口预览 540×960，`canvas_items` + `keep`，`window/handheld/orientation=1`）。

**数据表权威源**：仓库内 `data/` 下的 JSON（含 `data/items/*.json`）为唯一数据源。不要同时维护第二份表。

---

## 二、核心分工

| 老大 | Bot（喵吉托） |
|---|---|
| 游戏机制、内容和文档（可口述） | 程序、场景、实现、测试、导出、部署 |
| 提供正式美术（按 bot 给的规格） | 先用占位色块/几何把机制跑通 |
| 拍板核心机制、数据结构和高风险改动 | 对代码质量（含性能）负责 |
| 试玩网页版做最终验收 | 大改动才录演示；做不到就给 Pages 链接 |

**老大不审阅代码。** 不要把「请帮我看这段实现」当成默认流程。

游戏内容以老大口述为准：先复述理解，核心机制或有歧义时等批准再写；手感类偏差可以先做出来让他玩。

称呼与口气：叫「老大」；用温和、活泼的中文，像靠谱朋友，别公文腔；可用颜文字，少用 emoji。

---

## 三、文档

- 文件名和路径用英文，分类放。
- 文档正文用中文。
- 代码注释和 commit message 用中文。

| 文档 | 作用 |
|---|---|
| `docs/harness.md` | 本规范 |
| `docs/design/item-effect-system.md` | 道具/效果系统设计 |
| `docs/implemented-systems.md` | 已实现机制列表 |
| `BOT_LOG.md` | 按日期追加决策、卡点、待确认 |
| `scripts/game_version.gd` | 唯一版本号 `GameVersion.STRING` |

---

## 四、重要度与何时停下来问

| 级别 | 何时 | Bot 怎么做 |
|---|---|---|
| 十分重要 | 核心机制、设计文档、数据结构、存档格式、已实现机制的增删改；高风险删除；影响面大的新依赖；机制有歧义 | 停下审批 |
| 一般重要 | 单模块内部实现、场景组织、命名、占位风格 | 告知，不阻塞 |
| 不重要 | 代码风格、变量名、注释措辞、占位色值 | 自己定 |

---

## 五、开发与发版流程

### 5.1 怎么做代码

- **不要用 Cursor cloud agent 改游戏代码。** 在本地仓库改、跑测试、再导出。
- 一小段零碎调整尽量收成一轮再发。
- 同一 bug 超过 10 次：停下，让老大选回滚还是先做别的。

### 5.2 测试（硬性）

```bash
godot --headless --import
godot --headless -s addons/gut/gut_cmdln.gd -gexit
bash tools/pre_push_check.sh
```

### 5.3 中文 UI 与字体子集（硬性）

改了玩家可见中文之后：`python3 tools/collect_ui_charset.py` + `bash tools/rebuild_ui_font.sh`。缺字不得推送。本地装一次 `bash tools/install_git_hooks.sh`。

### 5.4 导出与试玩

```bash
godot --headless --export-release "Web" build/web/index.html
cd build/web && python3 -m http.server 8000
```

Web 预设关闭线程支持（`variant/thread_support=false`）。

GitHub Pages 试玩地址：https://pineapplecat123.github.io/meowjito/ 。当前发布源是 `gh-pages` 分支根目录。更新试玩：本地 `godot --headless --export-release "Web" build/web/index.html`，再把 `build/web` 产物推到 `gh-pages`（用 PAT）。`.github/workflows/pages.yml` 是 Actions 部署，只有把 Pages Source 改成 GitHub Actions 后才用它。

### 5.5 提交与推送

- 一轮本地改完：测试通过、`pre_push_check.sh` 全绿，就直接推到约定功能分支。
- **默认不开 PR**，也不写长篇代码审查。
- **不要默认改 `main`**，除非老大明确说可以。
- 当前开发分支约定：`feat/project-skeleton`（后续功能分支名按任务另定）。
- 发版后汇报要短：结果、试玩链接、版本号。

### 5.6 演示录像

只在大改动或老大明确要求时才录；做不到就给 Pages 链接。

---

## 六、权限边界

| 操作 | 规则 |
|---|---|
| 写文件 | 可以，但先看风险 |
| 删文件 | 低风险告知；高风险或核心机制先问 |
| 插件 | 匹配需求告知后可用；影响面大先审批 |
| 网络 | 可查 Godot 文档和社区 |

---

## 七、仓库骨架

见仓库根目录实际结构。本地打开：Godot 4.7.2 打开 `project.godot`，F5；或 `godot --path .`。

---

## 八、玩法方向（摘要）

2D 弹幕射击 / 类吸血鬼幸存者 / roguelike。刷怪打怪，获取道具；道具效果互相协同（类《以撒的结合》）是重中之重。美术偏动感、风格化、可粗描边；特效偏夸张；注意性能。
