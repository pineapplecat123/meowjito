# meowjito 可兼容道具设计案（约 50 素材）

版本：0.0.2  
日期：2026-12-08（Asia/Shanghai）

权威数据：`data/design/item_catalog.json`（companion 表：`companion/props-table/`）

## 从以撒 / Noita 学到并落地的原则

### 以撒（Tear Effects）
- **正交 flag**：效果是互相独立的射击属性位，组合靠叠加，不靠「道具 A×道具 B」点名协同。
- **外形传达**：一 flag 一固定色层；多 flag 叠层可读；同 flag 叠档只加深该层。
- **代价与品质**：强效果绑代价（弹速/射程/射速/条件）；品质 0–4 管掉落与强度预期。
- **不照搬**：不使用其道具名与设定文案，只迁移「正交 tear flag + 可读外观」结构。

### Noita（Modifier → Cast/Shot State）
- **杯子 ≈ 法杖**：决定 `shots` / `pattern` / 基础 dmg·射速·弹体。
- **素材 ≈ 修正**：写入同一 `shotState`；摇杯 `merge(flags)` 后整杯连射共用。
- **叠档**：同 flag 多次装入 = +1 档，对应 Noita 同修正多次写入同一 cast state。
- **Multicast / 触发**：本版用杯子 pattern（dual/cone5/split3）表达多发；触发弹留给后续。

## 核心规则（已定稿）

- 素材进背包 → 三通用槽装填（不限类型）→ 摇杯耗材 → `shotState = merge(flags)` → 按杯子连射**液体弹**。
- **禁止命名碰撞协同**；无硬互斥表；对立 flag（grow/shrink、heavy/light）走数值相加取净值。
- 杯子管发数/弹道；素材管 flags；不恢复 base/mod/catalyst 槽类型或分类标签。
- 掉落按品质权重，不绑旧分类名。

## 规模

- 素材（ingredients）：**50**（含原 10 个并扩展）
- flag：**32**（原 10 + 新增 22）
- 杯子（shakers）：**6**（原 3 + 新增 3；杯子另计，不计入「约 50 道具」）

### 新增 flag

`ghost`, `bounce`, `poison`, `freeze`, `knock`, `grow`, `shrink`, `orbit`, `hang`, `attract`, `crit`, `chain`, `return`, `trail`, `siphon`, `drill`, `shock`, `fear`, `confuse`, `heavy`, `light`, `mark`

## Flag 字典

| id | 名 | 色 | 摘要 | 叠档 |
|---|---|---|---|---|
| `pierce` | 穿透 | 冰白 | 弹体穿过敌人继续飞行 | 穿怪数/穿透深度随档↑ |
| `split` | 分裂 | 莓紫 | 命中后分裂为子液体弹 | 分裂数/子弹伤害占比随档↑ |
| `aoe` | 爆溅 | 瓜绿 | 命中或寿命结束爆炸范围伤 | 爆炸半径/溅射伤随档↑ |
| `burn` | 灼烧 | 椒橙 | 命中挂灼烧 DoT | DoT 强度/时长随档↑ |
| `slow` | 减速 | 霜蓝 | 命中降低敌人移速 | 减速幅度/时长随档↑ |
| `haste` | 疾弹 | 气青 | 弹速↑，带轻微追踪 | 弹速/轻追强度随档↑ |
| `sticky` | 黏着 | 蜜黄 | 更重、更久的黏着减速 | 黏着时长/减速强度随档↑ |
| `curve` | 弯轨 | 薄荷 | 弹道弯曲飞行 | 曲率随档↑ |
| `harvest` | 收割 | 星金 | 击杀提高素材掉落 | 击杀掉落加成随档↑ |
| `rage` | 狂化 | 黑红 | 自身低血时伤害↑ | 低血伤害倍率随档↑ |
| `ghost` | 幽灵 | 幽灵灰 | 穿过障碍物（不穿敌） | 穿障稳定性随档↑ |
| `bounce` | 弹跳 | 弹黄 | 碰壁/碰敌反弹 | 可弹次数随档↑ |
| `poison` | 毒蚀 | 毒绿 | 命中挂中毒 DoT（与灼烧可同挂） | 毒伤/时长随档↑ |
| `freeze` | 冻结 | 冻晶 | 短暂硬控冻结（强于减速） | 冻结时长随档↑ |
| `knock` | 击退 | 撞棕 | 命中强力击退 | 击退距离随档↑ |
| `grow` | 蓄势 | 煤褐 | 飞行越远伤害越高 | 越远伤害增益随档↑ |
| `shrink` | 褪势 | 退粉 | 出发伤害高，随飞行衰减 | 初伤/衰减斜率随档变 |
| `orbit` | 环绕 | 轨紫 | 先绕猫短轨再外飞 | 环绕圈数/半径随档↑ |
| `hang` | 滞空 | 滞灰 | 先悬停再沿瞄准飞出 | 悬停时长随档↑ |
| `attract` | 吸引 | 吸紫 | 吸附附近敌人或掉落 | 吸引半径/力度随档↑ |
| `crit` | 暴击 | 暴金 | 概率暴击 | 暴击率/倍率随档↑ |
| `chain` | 连锁 | 链青 | 命中后跳电邻近敌人 | 跳跃次数/衰减随档↑ |
| `return` | 折返 | 返橙 | 飞出后折返回程 | 折返距离/次数随档↑ |
| `trail` | 余痕 | 痕橙 | 弹道留下短暂伤害痕迹 | 痕迹伤/时长随档↑ |
| `siphon` | 汲取 | 汲玫 | 命中微量回血 | 回血量随档↑ |
| `drill` | 钻击 | 钻灰 | 同一敌人可被该弹多次命中 | 同目标可命中次数随档↑ |
| `shock` | 感电 | 电黄 | 命中触电短暂眩晕 | 眩晕时长随档↑ |
| `fear` | 恐惧 | 惧黄 | 短时迫使敌人逃离 | 恐惧时长随档↑ |
| `confuse` | 混乱 | 惑粉 | 短时打乱敌人走位 | 混乱时长随档↑ |
| `heavy` | 重液 | 重棕 | 伤害↑、弹体↑、弹速↓ | 伤害体型增益随档↑ |
| `light` | 轻雾 | 轻雾 | 弹速↑、伤害略↓ | 弹速增益随档↑ |
| `mark` | 烙印 | 印红 | 命中标记，后续液体弹对该目标伤害↑ | 标记时长/易伤随档↑ |

## 素材表

| id | 名 | flag | 代价 | 品质 | 特殊 |
|---|---|---|---|---|---|
| `lemon` | 柠檬 | `pierce` | — | Q1 | 穿透，可穿怪 |
| `blueberry` | 蓝莓 | `split` | — | Q1 | 命中分裂 |
| `watermelon` | 西瓜 | `aoe` | 弹速↓ | Q2 | 爆炸范围伤；弹速↓ |
| `chili` | 辣椒 | `burn` | 射程↓ | Q2 | 灼烧 DoT；射程↓ |
| `ice` | 冰块 | `slow` | — | Q1 | 减速 |
| `soda` | 气泡水 | `haste` | — | Q1 | 弹速↑，轻微追踪 |
| `honey` | 蜂蜜 | `sticky` | — | Q2 | 黏着减速（更重/更久） |
| `mint` | 薄荷 | `curve` | — | Q2 | 弹道弯曲 |
| `stardust` | 星砂 | `harvest` | — | Q3 | 击杀掉落↑ |
| `blacksugar` | 黑糖 | `rage` | 仅<30%血生效 | Q3 | 仅自身<30%血时伤害↑ |
| `glass_shard` | 碎璃片 | `pierce` | 弹体↓ | Q2 | 更高档穿透；弹体变薄 |
| `kiwi` | 猕猴桃 | `split` | — | Q2 | 命中三向分裂 |
| `coconut` | 椰子 | `aoe` | 弹速↓↓ | Q3 | 大爆溅；弹明显变慢 |
| `wasabi` | 芥末 | `burn` | 射程↓ | Q3 | 强灼烧；射程缩短 |
| `frost_syrup` | 霜糖浆 | `slow` | — | Q2 | 更久的减速 |
| `ginger_ale` | 姜汁汽水 | `haste` | — | Q2 | 弹速↑+中等追踪 |
| `molasses` | 糖蜜 | `sticky` | 弹速↓ | Q3 | 重黏着；弹速↓ |
| `basil` | 罗勒 | `curve` | — | Q1 | 轻弯弹道 |
| `gold_leaf` | 金箔 | `harvest` | 稀有掉落 | Q4 | 击杀掉落大幅↑ |
| `dark_cocoa` | 黑巧碎 | `rage` | 仅<20%血生效 | Q4 | 极低血时伤害暴增 |
| `mist` | 雾滴 | `ghost` | — | Q1 | 穿过障碍 |
| `ectoplasm` | 灵胶 | `ghost` | 伤害↓ | Q3 | 稳定穿障；单发伤害略↓ |
| `rubber_bead` | 弹力珠 | `bounce` | — | Q2 | 碰壁/碰敌反弹 |
| `pingpong_candy` | 乒乓糖 | `bounce` | 伤害↓ | Q3 | 多次反弹；单次伤害↓ |
| `nightshade` | 龙葵 | `poison` | — | Q2 | 中毒 DoT |
| `venom_melon` | 毒瓜丁 | `poison` | 弹速↓ | Q3 | 强毒；弹速↓ |
| `dry_ice` | 干冰 | `freeze` | 射速↓ | Q2 | 短暂冻结；射速↓ |
| `absolute_zero` | 绝零晶 | `freeze` | 射速↓↓ | Q4 | 较长冻结；射速明显↓ |
| `peppercorn` | 胡椒粒 | `knock` | — | Q1 | 命中击退 |
| `anvil_sugar` | 砧糖 | `knock` | 弹速↓ | Q3 | 强击退；弹速↓ |
| `coal_syrup` | 煤糖浆 | `grow` | — | Q2 | 飞行越远伤害越高 |
| `aged_spirit` | 陈酿液 | `grow` | 近距伤↓ | Q3 | 远距高伤；近距偏弱 |
| `sherbet` | 冰沙 | `shrink` | 尾段伤低 | Q2 | 初段高伤，随后衰减 |
| `balloon_gum` | 气球糖 | `shrink` | 尾段伤更低 | Q3 | 初段暴打，远端很弱 |
| `planet_tea` | 行星茶 | `orbit` | 初段难控 | Q2 | 先环绕再外飞 |
| `gravity_jam` | 重力酱 | `hang` | 出手延迟 | Q2 | 先悬停再飞出 |
| `magnet_salt` | 磁盐 | `attract` | — | Q2 | 吸附附近敌人 |
| `lucky_clove` | 幸运丁香 | `crit` | — | Q2 | 提高暴击率 |
| `thunder_fruit` | 雷果 | `chain` | 单目标伤略↓ | Q3 | 命中跳电邻怪 |
| `boomerang_peel` | 回旋皮 | `return` | — | Q2 | 飞出后折返 |
| `chili_oil` | 辣油 | `trail` | — | Q2 | 弹道留下灼痕 |
| `vampire_berry` | 吸血莓 | `siphon` | 基础伤略↓ | Q3 | 命中微量回血 |
| `corkscrew` | 螺丝锥糖 | `drill` | — | Q2 | 同一敌人可被该弹多次命中 |
| `lemon_battery` | 柠檬电池 | `shock` | — | Q2 | 命中感电眩晕 |
| `ghost_pepper` | 鬼椒 | `fear` | 伤害↓ | Q2 | 短时恐惧；伤害↓ |
| `kaleido_syrup` | 万花糖浆 | `confuse` | — | Q2 | 短时混乱走位 |
| `iron_honey` | 铁蜜 | `heavy` | 弹速↓ | Q2 | 伤害↑弹体↑；弹速↓ |
| `cotton_candy` | 棉花糖 | `light` | 伤害↓ | Q1 | 弹速↑；伤害↓ |
| `brand_ink` | 烙印墨 | `mark` | — | Q3 | 命中烙印，后续弹对该目标易伤 |
| `espresso` | 浓缩咖啡 | `haste` | 射程↓ | Q3 | 高档疾弹；射程略↓ |

## 杯子

| id | 名 | shots | pattern | dmg | fire_rate | scale | unlock | 特殊 |
|---|---|---|---|---|---|---|---|---|
| `tin` | 标准锡杯 | 10 | `straight` | 1.0 | 1.0 | 1.0 | start | 开局默认，10 发直线 |
| `wide` | 阔口杯 | 5 | `split3` | 0.85 | 1.0 | 1.0 | elite_or_chest | 每发再劈成 3 小弹（split3） |
| `flute` | 细颈瓶 | 16 | `straight` | 0.55 | 1.4 | 0.7 | elite_or_chest | 16 发小快弹，单发伤害低 |
| `twin` | 双联杯 | 8 | `dual` | 0.9 | 1.0 | 0.95 | elite_or_chest | 左右双道各发，覆盖更宽 |
| `mortar` | 研钵杯 | 3 | `straight` | 1.8 | 0.7 | 1.45 | boss_or_chest | 少发重弹，单发伤害高 |
| `atomizer` | 喷雾壶 | 12 | `cone5` | 0.45 | 1.25 | 0.55 | elite_or_chest | 锥形五向喷雾，适合近中距清杂 |

## 与现有 10 素材对照

原 lemon / blueberry / watermelon / chili / ice / soda / honey / mint / stardust / blacksugar **全部保留**，flag 与色层不变；本版在其旁增加同 flag 高档变体与全新 flag 素材。

## 兼容性

- 任意 1–3 个素材组合只产生 flag 多重集合；实现侧禁止 `if has_item` 点名。
- 硬互斥：无。
- 视觉：每个存在的 flag 画一层固定色；同 flag 多档加深该层。

