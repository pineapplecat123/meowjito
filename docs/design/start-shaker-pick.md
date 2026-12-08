# 开局调酒器三选一（item_catalog v0.0.4）

日期：2026-12-08（Asia/Shanghai）
权威数据：`data/design/item_catalog.json` → `rules.start_shaker_pick` 与 `shakers[].unlock / start_offer`

## 定案

- 「武器」= 调酒器/杯子（shakers），不是素材。
- 开局三选一固定为已实装三杯：**tin 标准锡杯 / wide 阔口杯 / flute 细颈瓶**。
- **twin / mortar / atomizer** 仍后置掉落（精英/Boss/宝箱），**不在开局出现**。

## 流程

1. 进局
2. **先弹出选杯 UI**：三张卡三选一，**点选即定**，本局不可在开局屏改杯
3. 选定后开始刷怪 / 装填

中途换杯仍靠掉落解锁；**v0 可不做换杯**。

## 卡片 UI（每张卡显示）

| id | 中文名 | shots | pattern 一句 | 纸面手感 |
|---|---|---|---|---|
| `tin` | 标准锡杯 | 10 | 直线 1 弹 | 均衡 |
| `wide` | 阔口杯 | 5 | 每发齐射 3 小弹（spread 22°） | 齐射清杂 |
| `flute` | 细颈瓶 | 16 | 直线小快弹（射速 ×1.4，弹体 ×0.7） | 小快弹 |

## 表字段

- 杯：`unlock: "start_pick"` + `start_offer: true`（tin/wide/flute）；`start_card` 为卡面手感短词。
- 杯：twin/mortar/atomizer 保持原掉落 `unlock`，`start_offer: false`。
- `rules.start_shaker_pick`：`enabled`、`choices`、`count`、`flow`、`can_change_on_pick_screen`、`mid_run_swap`、`late_shakers`、`card_ui`。

## 给实现侧（Cylinder / 喵吉托）

- 只读数据，战斗代码由实现侧接；开局屏暂停刷怪与装填，点卡后把所选 shaker id 设为本局杯子再开跑。
- wide/flute 的 `unlock` 由 `elite_or_chest` 改为 `start_pick`：仅表示「开局可选」，**不代表局内不再掉**；未选中的开局杯是否进局内掉落池由实现侧决定。
