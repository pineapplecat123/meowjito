# 昼夜循环 + 塔防接口约定（给 Cylinder）

日期：2026-12-17  
仓库：`meowjito-sprites` / 分支 `sprite-props`  
主循环已由喵吉托替换为昼夜三段；沙盘模式（`sandbox_mode`）保持原逻辑不动。

## 1. 核心类路径

| 类 | 路径 | 职责 |
|---|---|---|
| `DayNightCycle` | `res://scripts/day_night/day_night_cycle.gd` | 白天/准备/夜晚状态机、7 天胜负、吧台酒瓶命 |
| `CampStorage` | `res://scripts/day_night/camp_storage.gd` | 杯材/道具仓库、金币、吧台商店、空杯合成、炮塔数据 |
| `LootDrop` | `res://scripts/day_night/loot_drop.gd` | 死亡掉落资源袋 |
| `BarZoneMarker` | `res://scripts/day_night/bar_zone_marker.gd` | 吧台区域占位圆（可替换） |
| `CombatRun` | `res://scripts/combat/combat_run.gd` | 主循环接线、HUD、吧台 UI、掉落/复活 |

`CombatRun` 公开字段：
- `day_night: DayNightCycle`
- `camp: CampStorage`
- `sandbox_mode: bool`（为 true 时昼夜系统 UI/tick 关闭）

---

## 2. DayNightCycle

### 枚举 / 常量
- `Phase { DAY, PREP, NIGHT, VICTORY, DEFEAT }`
- `MAX_DAYS = 7`
- 默认：`day_duration=90`、`night_duration=90`、`overtime_dps=6`、`bar_bottles=3`

### 状态
- `phase`, `day` (1..7), `phase_elapsed`, `is_overtime`, `player_in_bar`
- `bar_bottles`, `max_bottles`

### 方法
```
tick(delta: float) -> float          # 推进计时；返回本帧超时扣血量
set_player_in_bar(inside: bool) -> void
start_business() -> bool             # PREP → NIGHT
take_bottle() -> bool                # 恶魔抱走
return_bottle() -> bool              # 酒瓶捡回吧台
on_player_died() -> bool             # true=喝掉一瓶可复活；false=失败
clock_text() -> String               # 白天 05:00→17:00；夜晚 17:00→05:00
phase_name() -> String
is_terminal() -> bool
reset() -> void
```

### 信号
- `phase_changed(prev, next)`
- `day_changed(day)`
- `overtime_changed(active)`
- `bottles_changed(current, maximum)`
- `game_ended(victory)`

### 规则摘要
- 白天可自由进出酒吧；提前回家**不**进准备。
- 白天计时结束且在酒吧 → `PREP`；不在酒吧 → `is_overtime`，持续扣血直到进酒吧或死亡。
- `PREP` 无计时；点 `start_business()` → `NIGHT`。
- 第 7 天夜晚结束 → `VICTORY`。
- 酒瓶为 0 时再死 → `DEFEAT`。

---

## 3. CampStorage

### 资源
- 杯材：`carried_cup_materials` / `warehouse_cup_materials`
- 道具仓库：`warehouse_props: Array[String]`（无上限）
- 背包道具仍走 `AmmoDeck`（`bind_deck(deck)`）
- 金币：`gold`（不占背包、死亡不掉）
- 空杯：`empty_cups`
- 炮塔：`turrets[id] = { id, pos: Vector2, props: Array[String] }`

### 背包 ↔ 仓库
```
deposit_prop(prop_id) -> bool
withdraw_prop(prop_id) -> bool
deposit_material(amount=-1) -> int
deposit_all_materials() -> int
withdraw_material(amount=1) -> int
```

### 商店（PREP；夜晚也可调用，不暂停）
```
buy_shaker_slot_upgrade() -> bool   # 价 20/40/60…；deck.load_max += 1
buy_backpack_upgrade() -> bool      # 价 15/30/45…；deck.backpack_max += 2
buy_extra_enemies() -> bool         # 价 10；extra_enemy_tier += 1
```

### 合成与炮塔数据（实体表现归 Cylinder）
```
craft_empty_cup() -> bool
# 优先扣仓库杯材，否则扣随身；1 杯材 = 1 标准空锡杯

place_turret(pos: Vector2) -> String           # 耗 1 空杯，返回 turret_id；失败 ""
load_prop_into_turret(turret_id, prop_id, from_warehouse:=false) -> bool
unload_prop_from_turret(turret_id, prop_id) -> bool
# 卸下回背包，满则回仓库
reclaim_turret(turret_id) -> bool              # 材料不退；空杯+道具回包/仓
move_turret(turret_id, new_pos) -> bool
get_turret(turret_id) -> Dictionary
turret_ids() -> Array[String]
```

### 死亡掉落
```
take_death_loot_materials() -> int   # 清空并返回随身杯材
```
`CombatRun._spawn_death_loot_bag()` 会打包随身杯材 + 抽牌堆/弃牌/杯内道具为 `LootDrop`。

### 信号
`changed`, `gold_changed`, `materials_changed`, `cups_changed`, `turrets_changed`, `shop_changed`

---

## 4. CombatRun 钩子（Cylinder 直接用）

```
# 区域
is_player_in_bar() -> bool
bar_zone_center() -> Vector2          # 默认 (0, 280)
bar_zone_radius() -> float            # 默认 160
BAR_REVIVE_POS                        # 复活点，同吧台中心

# 阶段
start_business() -> bool
day_night / camp                      # 直接读写

# 掉落入口（占位已在 _try_drop 接上：白天+1杯材，夜晚+1金币）
grant_cup_material_drop(amount:=1)
grant_gold_drop(amount:=1)

# 酒瓶
day_night.take_bottle() / return_bottle()

# 玩家复活
Player.revive(at_pos=BAR_REVIVE_POS, fill_hp=true)
```

### UI（主玩法）
- 顶栏：`第 X/7 天`、时钟、阶段、`酒`、`金币`、`杯材`
- `开始营业`：仅 `PREP` 显示
- `吧台`：`PREP`/`NIGHT` 显示；`NIGHT` 打开不暂停
- 胜/负覆盖层 + R / 点击重开

### 沙盘
`enter_sandbox()` 会隐藏昼夜 UI，并停止对 `day_night.tick` 的调用。

---

## 5. Cylinder 建议接入顺序

1. **营地场景**：替换 `BarZoneMarker`；吧台 3 瓶酒可视化；大箱子；栅栏碰撞  
   - 白天：不挡玩家  
   - 准备：限制在栅栏内（可读 `day_night.phase == PREP`）  
   - 夜晚：先不挡死，方便追抱酒恶魔
2. **杯子炮塔实体**：读 `camp.turrets`；放置时调 `camp.place_turret` + 位置合法性；装填/取回调 `load/unload`；射击复用现有道具叠加逻辑（空杯不射）
3. **刷怪与恶魔**：白天野外掉杯材+道具（可继续调 `grant_cup_material_drop` / `spawn_ground_pickup`）；夜晚掉钱（`grant_gold_drop`）；恶魔抱酒用 `take_bottle`，打掉后地面酒瓶交互再 `return_bottle`

有字段/签名要对齐随时喊喵吉托。
