# 角色定稿 B 与动画

版本：0.0.4  
日期：2026-12-08  
定稿参考：`assets/characters/cat-b-approved.jpg`（白猫光环 + 马甲）

## 外形

- 奶油/白色二头身猫，粗描边
- 头上细光环，大杏仁黑眼
- 米色马甲 + 小领结，短四肢，有尾巴
- 双手持银色调酒器

实现：`CatVisual` 用 `assets/characters/parts/` 切好的部件 sprite 拼装（头取 sheet1 中性正脸；其余以 sheet1 为主），一眼对应定稿 B。

## 动画状态

| 状态 | 触发 | 表现 |
|---|---|---|
| 待机 | 未移动且非装弹/摇杯 | 轻呼吸起伏 + 光环微颤 |
| 走路 | 摇杆移动 | 夸张弹跳 + 挤压拉伸 |
| 装弹展示 | 抽到弹药后 | **一发一发**举起展示再丢进调酒器 |
| 摇杯 | 全部入杯后 | 调酒器快速摇摆一次 |
| 射击 | 摇完 | 装几发打几发（规则不变） |

## 射击循环（与弹药规则）

`ReloadCycle`：`SHOWING → SHAKING → FIRING`  
打完立刻下一轮装填。橘子瓣伤害仍为「本轮装填数量」。

时序默认见 `data/combat_defaults.json`：`shaker.show_seconds` / `shaker.shake_seconds`。
