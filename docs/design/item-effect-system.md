# 道具 / 效果系统设计

版本：0.0.1  
日期：2026-12-07

## 目标

道具效果必须互相兼容，且兼容未来尚未写出的道具。禁止在道具实现里写 `if has_item("xxx")` 两两耦合。协同来自：

1. **属性管道（Stat pipeline）**：分阶段修饰（add → multiply → override）。
2. **事件钩子（Event hooks）**：如 `on_hit`、`on_fire`、`on_kill` 等。
3. **标签（tags）**：钩子可按标签条件生效，仍不点名具体道具 id。

## 数据形状

`data/items/<id>.json`：

```json
{
  "id": "fang_blade",
  "name": "利齿刃",
  "description": "基础伤害 +5。",
  "tags": ["weapon", "melee"],
  "effects": [
    { "kind": "modify_stat", "stage": "add", "stat": "damage", "value": 5 }
  ]
}
```

钩子示例：

```json
{
  "kind": "hook",
  "hook": "on_hit",
  "action": "add_bonus_damage",
  "value": 3
}
```

## 扩展约定

- **新增道具**：只加 JSON（必要时加新的 hook action 注册），不要改核心管道去点名旧道具。
- **新增属性**：在 `StatIds` 登记，并放入默认 base stats。
- **新增钩子名**：在 `EffectHooks` 登记。
- **新增 hook action**：在 `Inventory._run_hook_action`（或后续独立注册表）增加分支；action 只读写 `EffectContext` / 当前属性，不查其他道具 id。
- 拾取/移除后 `Inventory` 会重建修饰栈与钩子列表，顺序稳定、可测。

## 示例道具（骨架）

| id | 作用 |
|---|---|
| fang_blade | damage +5 |
| rapid_coil | fire_rate ×1.25 |
| spark_tip | on_hit +3 bonus |
| wide_lens | range ×1.5 |
| echo_charm | on_hit 追加当前 damage ×20% |

GUT：`tests/test_item_composition.gd` 证明互不点名的效果可叠加。
