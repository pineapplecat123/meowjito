# meowjito 可兼容道具设计案（v0.0.3）

版本：0.0.3  
日期：2026-12-08（Asia/Shanghai）

权威数据：`data/design/item_catalog.json`（companion 表：`companion/props-table/`）

以撒泪效对照：[`docs/design/isaac-tear-flag-map.md`](isaac-tear-flag-map.md)

## 本版相对 0.0.2 的变化

- `cost` 中文副作用 → 可算 **`tradeoffs`**
- 每条素材加 **`params`** + **`tier`**；同 flag 叠层只累加 params
- 从 `haste` 拆出独立 **`homing`** flag（寻踪露 / 罗盘糖浆 / 锁定花蜜）
- 语义写清：ghost=穿墙、pierce=穿怪；freeze=硬直；sticky≠slow；light=判定变小（不抢弹速）
- **`drops`** 改为 quality 权重表（普通怪 Q1 权重 55，压 Q2）
- **`rules.patterns`** 写死 split3/dual/cone5：每发几弹、dmg 按弹结算（不均分）
- 杯 pattern × 素材 `split`：**乘算再裂**（`multiply_then_split`）
- 杯型纸面伤害写进 `params.volley_damage_units`；mortar 补 `aoe_radius`
- 单件 flag 均补 Q 变体（叠层好玩）；**创意 flag 全部保留，不因实现难 stub/删除**
- 规模：素材 **102** / flag **34** / 杯 **6**（v0.0.5：新增魅惑 `charm` + 3 个素材）

## 从以撒 / Noita 学到并落地的原则

### 以撒（Tear Effects）
- **正交 flag**：效果是互相独立的射击属性位，组合靠叠加，不靠「道具 A×道具 B」点名协同。
- **外形传达**：一 flag 一固定色层；多 flag 叠层可读；同 flag 叠档只加深该层。
- **代价与品质**：强效果绑可算 tradeoffs；品质 0–4 管掉落与强度预期。

### Noita（Modifier → Cast/Shot State）
- **杯子 ≈ 法杖**：决定 `shots` / `pattern` / 基础 dmg·射速·弹体。
- **素材 ≈ 修正**：写入同一 `shotState`；摇杯 `merge(flags)` 后整杯连射共用。
- **叠档**：同 flag 多次装入 = params 相加 / +tier。
- **Multicast**：杯 pattern 发射时齐射；素材 `split` 命中再裂——二者乘算。

## 核心规则（已定稿）

- 素材进背包 → 三通用槽装填 → 摇杯耗材 → `shotState = merge(flags)` → 按杯子连射**液体弹**。
- **禁止命名碰撞协同**；无硬互斥；对立 flag（grow/shrink、heavy/light）数值相加取净值。
- 杯子管发数/弹道；素材管 flags；不恢复分类标签。
- 掉落按 `rules.drops` 权重表。
- **设计优先级**：有趣有创意优先；实现难不难不砍表；实现侧自行决定进池。

### Pattern 语义（写死）

| pattern | 每发射弹数 | dmg 结算 | 说明 |
|---|---|---|---|
| `straight` | 1 | 每弹 = shaker.dmg | 默认直线 |
| `split3` | 3 | 每弹 = shaker.dmg（**不三等分**） | 发射时齐射；≠ 素材 flag `split` |
| `dual` | 2 | 每弹 = shaker.dmg | 左右双道 |
| `cone5` | 5 | 每弹 = shaker.dmg | 锥形五向 |

**杯 pattern × 素材 split**：`multiply_then_split`——先按杯生成 N 发母弹，命中后再各自按 `split_count` 裂变。

### 关键语义

- `ghost` = 穿墙/障碍；`pierce` = 穿怪
- `freeze` = 硬直/冻结（不改 move_speed）
- `slow` = move_speed_mul；`sticky` = stick_duration / stick_escape
- `haste` = bullet_speed_mul；`homing` = 追踪（正交）
- `light` = bullet_scale_mul / hitbox_mul（判定小）；不改弹速
- `trail` = 地面痕迹；`burn` = 敌人身上 DoT
- `charm` = 策反（打别的敌人）；`fear` = 逃离；`confuse` = 乱走。三者控场语义不同，可同杯叠。

## Flag 字典

| id | 名 | 色 | 摘要 | 叠档 |
|---|---|---|---|---|
| `pierce` | 穿透 | 冰白 | 穿过敌人继续飞行（不穿墙；穿墙见 ghost） | 穿怪数随档↑ |
| `split` | 分裂 | 莓紫 | 命中后分裂为子液体弹（与杯 pattern split3 不同：杯是发射时齐射，本 flag 是命中再裂） | 子弹数/子弹伤害比随档↑ |
| `aoe` | 爆溅 | 瓜绿 | 命中或寿命结束爆炸范围伤 | 爆炸半径/溅射伤比随档↑ |
| `burn` | 灼烧 | 椒橙 | 命中挂灼烧 DoT（与 poison 可同挂；与 trail 不同：burn 挂在敌人身上） | DoT/时长随档↑ |
| `slow` | 减速 | 霜蓝 | 降低敌人移速（纯 move_speed；黏着见 sticky；硬直冻结见 freeze） | 移速倍率更低/时长随档↑ |
| `haste` | 疾弹 | 气青 | 提高弹速（不含追踪；追踪见独立 flag homing） | 弹速倍率随档↑ |
| `homing` | 追踪 | 寻青 | 子弹轻微/中等追踪最近敌人（与 haste 正交，可同杯叠） | 转向力度/锁定角随档↑ |
| `sticky` | 黏着 | 蜜黄 | 命中附着：延长黏着时长并提高挣脱难度（不是单纯 move_speed↓；减速数值见 slow） | 黏着时长/挣脱难度随档↑ |
| `curve` | 弯轨 | 薄荷 | 弹道弯曲飞行 | 曲率随档↑ |
| `harvest` | 收割 | 星金 | 击杀提高素材掉落 | 击杀掉落加成随档↑ |
| `rage` | 狂化 | 黑红 | 自身低血时伤害↑ | 低血伤害倍率随档↑ |
| `ghost` | 幽灵 | 幽灵灰 | 穿过地形/障碍（不穿敌人；穿敌见 pierce） | 穿障稳定性随档↑ |
| `bounce` | 弹跳 | 弹黄 | 碰壁/碰敌反弹 | 可弹次数随档↑ |
| `poison` | 毒蚀 | 毒绿 | 命中挂中毒 DoT（与 burn 可同挂；毒偏持续、灼偏爆发） | 毒伤/时长随档↑ |
| `freeze` | 冻结 | 冻晶 | 短暂硬直/冻结（不是减速；不改 move_speed，敌人完全停住） | 冻结硬直时长随档↑ |
| `knock` | 击退 | 撞棕 | 命中强力击退 | 击退距离随档↑ |
| `grow` | 蓄势 | 煤褐 | 飞行越远伤害越高（与 shrink 对立，净值相加） | 越远伤害增益随档↑ |
| `shrink` | 褪势 | 退粉 | 出发伤害高，随飞行衰减（与 grow 对立，净值相加） | 初伤/衰减斜率随档变 |
| `orbit` | 环绕 | 轨紫 | 先绕猫短轨再外飞 | 环绕圈数/半径随档↑ |
| `hang` | 滞空 | 滞灰 | 先悬停再沿瞄准飞出 | 悬停时长随档↑ |
| `attract` | 吸引 | 吸紫 | 吸附附近敌人或掉落 | 吸引半径/力度随档↑ |
| `crit` | 暴击 | 暴金 | 概率暴击 | 暴击率/倍率随档↑ |
| `chain` | 连锁 | 链青 | 命中后跳电邻近敌人 | 跳跃次数/衰减随档↑ |
| `return` | 折返 | 返橙 | 飞出后折返回程 | 折返距离/次数随档↑ |
| `trail` | 余痕 | 痕橙 | 弹道留下地面伤害痕迹（铺地，不直接等于 burn） | 痕迹伤/时长随档↑ |
| `siphon` | 汲取 | 汲玫 | 命中微量回血 | 回血量随档↑ |
| `drill` | 钻击 | 钻灰 | 同一敌人可被该弹多次命中 | 同目标可命中次数随档↑ |
| `shock` | 感电 | 电黄 | 命中触电短暂眩晕 | 眩晕时长随档↑ |
| `fear` | 恐惧 | 惧黄 | 短时迫使敌人逃离 | 恐惧时长随档↑ |
| `confuse` | 混乱 | 惑粉 | 短时打乱敌人走位 | 混乱时长随档↑ |
| `charm` | 魅惑 | 魅粉 | 短时策反：命中的敌人转而攻击其他敌人（不是 fear 逃离，也不是 confuse 乱走） | 魅惑时长随档↑ |
| `heavy` | 重液 | 重棕 | 伤害↑、弹体↑；常伴弹速 tradeoff（与 light 对立取净值） | 伤害/体型增益随档↑ |
| `light` | 轻雾 | 轻雾 | 弹体与判定偏小（不抢 haste 的弹速；与 heavy 对立取净值） | 弹体/判定缩小随档↑ |
| `mark` | 烙印 | 印红 | 命中标记，后续液体弹对该目标伤害↑ | 标记时长/易伤随档↑ |

## 素材表

| id | 名 | flag | tier | tradeoffs | 品质 | 特殊 |
|---|---|---|---|---|---|---|
| `lemon` | 柠檬 | `pierce` | T1 | — | Q1 | 穿透 1 怪 |
| `glass_shard` | 碎璃片 | `pierce` | T2 | bullet_scale:-0.15 | Q2 | 穿透 2 怪；弹体变薄；弹体↓ |
| `needle_ice` | 冰针晶 | `pierce` | T3 | bullet_scale:-0.25, range:-0.05 | Q3 | 深穿透；弹极细；弹体↓↓；射程↓ |
| `blueberry` | 蓝莓 | `split` | T1 | — | Q1 | 命中二分裂 |
| `kiwi` | 猕猴桃 | `split` | T2 | — | Q2 | 命中三向分裂 |
| `pomegranate` | 石榴籽 | `split` | T3 | dmg:-0.05 | Q3 | 五向碎裂；单发略软；伤害↓ |
| `watermelon` | 西瓜 | `aoe` | T1 | bullet_speed:-0.15 | Q2 | 爆溅；弹速↓ |
| `coconut` | 椰子 | `aoe` | T2 | bullet_speed:-0.3 | Q3 | 大爆溅；弹明显变慢；弹速↓↓ |
| `grape_bomb` | 葡萄爆珠 | `aoe` | T1 | — | Q1 | 小爆溅 |
| `chili` | 辣椒 | `burn` | T1 | range:-0.1 | Q2 | 灼烧 DoT；射程↓ |
| `wasabi` | 芥末 | `burn` | T2 | range:-0.15 | Q3 | 强灼烧；射程缩短；射程↓ |
| `spark_salt` | 火花盐 | `burn` | T1 | — | Q1 | 轻灼烧 |
| `ice` | 冰块 | `slow` | T1 | — | Q1 | 降低移速 |
| `frost_syrup` | 霜糖浆 | `slow` | T2 | — | Q2 | 更久更狠的移速↓ |
| `glacier_tea` | 冰川茶 | `slow` | T3 | fire_rate:-0.05 | Q3 | 极寒移速↓；射速↓ |
| `soda` | 气泡水 | `haste` | T1 | — | Q1 | 弹速↑ |
| `ginger_ale` | 姜汁汽水 | `haste` | T2 | — | Q2 | 更高弹速 |
| `espresso` | 浓缩咖啡 | `haste` | T3 | range:-0.1 | Q3 | 高档疾弹；射程略↓；射程↓ |
| `seeker_dew` | 寻踪露 | `homing` | T1 | — | Q1 | 轻微追踪 |
| `compass_syrup` | 罗盘糖浆 | `homing` | T2 | — | Q2 | 中等追踪 |
| `lock_nectar` | 锁定花蜜 | `homing` | T3 | dmg:-0.05 | Q3 | 强追踪；单发略软；伤害↓ |
| `honey` | 蜂蜜 | `sticky` | T1 | — | Q2 | 黏着：附着更久、更难挣脱 |
| `molasses` | 糖蜜 | `sticky` | T2 | bullet_speed:-0.15 | Q3 | 重黏着；弹速↓ |
| `resin_drop` | 树脂滴 | `sticky` | T1 | — | Q1 | 轻黏着 |
| `basil` | 罗勒 | `curve` | T1 | — | Q1 | 轻弯弹道 |
| `mint` | 薄荷 | `curve` | T2 | — | Q2 | 弹道弯曲 |
| `spiral_zest` | 螺旋皮屑 | `curve` | T3 | range:-0.05 | Q3 | 大弯轨；射程↓ |
| `stardust` | 星砂 | `harvest` | T1 | — | Q3 | 击杀掉落↑ |
| `gold_leaf` | 金箔 | `harvest` | T2 | drop_weight:0.35 | Q4 | 击杀掉落大幅↑；稀有；掉落权↑ |
| `lucky_sugar` | 幸运糖霜 | `harvest` | T1 | — | Q2 | 小幅掉落↑ |
| `blacksugar` | 黑糖 | `rage` | T1 | condition_hp_below:0.3 | Q3 | 仅自身<30%血时伤害↑ |
| `dark_cocoa` | 黑巧碎 | `rage` | T2 | condition_hp_below:0.2 | Q4 | 极低血（<20%）时伤害暴增 |
| `ember_sugar` | 余烬糖 | `rage` | T1 | condition_hp_below:0.4 | Q2 | <40%血小幅狂化 |
| `mist` | 雾滴 | `ghost` | T1 | — | Q1 | 穿过障碍（不穿敌） |
| `ectoplasm` | 灵胶 | `ghost` | T2 | dmg:-0.1 | Q3 | 稳定穿障；单发伤害略↓；伤害↓ |
| `veil_foam` | 纱雾沫 | `ghost` | T2 | dmg:-0.05 | Q2 | 穿障；伤害微↓；伤害↓ |
| `rubber_bead` | 弹力珠 | `bounce` | T1 | — | Q2 | 碰壁/碰敌反弹 |
| `pingpong_candy` | 乒乓糖 | `bounce` | T2 | dmg:-0.1 | Q3 | 多次反弹；单次伤害↓ |
| `jelly_orb` | 果冻珠 | `bounce` | T1 | — | Q1 | 轻弹跳 |
| `nightshade` | 龙葵 | `poison` | T1 | — | Q2 | 中毒 DoT |
| `venom_melon` | 毒瓜丁 | `poison` | T2 | bullet_speed:-0.1 | Q3 | 强毒；弹速↓ |
| `bitter_leaf` | 苦叶 | `poison` | T1 | — | Q1 | 轻毒 |
| `dry_ice` | 干冰 | `freeze` | T1 | fire_rate:-0.1 | Q2 | 短暂冻结硬直；射速↓ |
| `absolute_zero` | 绝零晶 | `freeze` | T2 | fire_rate:-0.25 | Q4 | 较长冻结；射速明显↓；射速↓↓ |
| `frost_bead` | 霜珠 | `freeze` | T1 | — | Q1 | 极短冻结 |
| `peppercorn` | 胡椒粒 | `knock` | T1 | — | Q1 | 命中击退 |
| `anvil_sugar` | 砧糖 | `knock` | T2 | bullet_speed:-0.15 | Q3 | 强击退；弹速↓ |
| `push_candy` | 推糖 | `knock` | T1 | — | Q2 | 中等击退 |
| `coal_syrup` | 煤糖浆 | `grow` | T1 | — | Q2 | 飞行越远伤害越高 |
| `aged_spirit` | 陈酿液 | `grow` | T2 | near_dmg_mul:0.75 | Q3 | 远距高伤；近距偏弱；近距伤↓ |
| `dusk_brew` | 暮酿 | `grow` | T1 | — | Q1 | 轻蓄势 |
| `sherbet` | 冰沙 | `shrink` | T1 | tail_dmg_mul:0.55 | Q2 | 初段高伤，随后衰减；尾段伤低 |
| `balloon_gum` | 气球糖 | `shrink` | T2 | tail_dmg_mul:0.35 | Q3 | 初段暴打，远端很弱；尾段伤更低 |
| `soda_burst` | 汽爆破 | `shrink` | T1 | tail_dmg_mul:0.65 | Q1 | 轻褪势；尾段伤低 |
| `moon_sip` | 月啜 | `orbit` | T1 | — | Q1 | 半圈环绕再飞 |
| `planet_tea` | 行星茶 | `orbit` | T2 | — | Q2 | 先环绕再外飞 |
| `comet_milk` | 彗星奶 | `orbit` | T3 | range:-0.05 | Q3 | 双圈环绕；轨迹更疯；射程↓ |
| `pause_fizz` | 停顿汽 | `hang` | T1 | — | Q1 | 短悬停再飞出 |
| `gravity_jam` | 重力酱 | `hang` | T2 | release_delay:0.1 | Q2 | 先悬停再飞出；出手延迟 |
| `time_molasses` | 时滞蜜 | `hang` | T3 | release_delay:0.2 | Q3 | 长悬停；出手更慢；出手延迟 |
| `magnet_salt` | 磁盐 | `attract` | T1 | — | Q2 | 吸附附近敌人 |
| `iron_pollen` | 铁花粉 | `attract` | T2 | dmg:-0.05 | Q3 | 强吸附；伤害↓ |
| `pull_sugar` | 曳糖 | `attract` | T1 | — | Q1 | 轻吸附 |
| `lucky_clove` | 幸运丁香 | `crit` | T1 | — | Q2 | 提高暴击率 |
| `jackpot_zest` | 头奖皮 | `crit` | T2 | — | Q3 | 高暴击 |
| `spark_clove` | 星丁香 | `crit` | T1 | — | Q1 | 轻暴击 |
| `thunder_fruit` | 雷果 | `chain` | T1 | single_target_dmg_mul:0.9 | Q3 | 命中跳电邻怪；单目标伤略↓ |
| `static_berry` | 静电莓 | `chain` | T1 | — | Q2 | 一跳连锁 |
| `storm_pit` | 风暴核 | `chain` | T2 | single_target_dmg_mul:0.85, dmg:-0.05 | Q4 | 多跳狂链；伤害↓；单目标伤略↓ |
| `boomerang_peel` | 回旋皮 | `return` | T1 | — | Q2 | 飞出后折返 |
| `yo_yo_rind` | 悠悠皮 | `return` | T2 | dmg:-0.05 | Q3 | 双次折返；伤害↓ |
| `echo_zest` | 回声皮屑 | `return` | T1 | — | Q1 | 短距折返 |
| `chili_oil` | 辣油 | `trail` | T1 | — | Q2 | 弹道留下灼痕（铺地） |
| `tar_drip` | 焦油滴 | `trail` | T2 | bullet_speed:-0.1 | Q3 | 更长更烫的地痕；弹速↓ |
| `ember_line` | 烬线 | `trail` | T1 | — | Q1 | 短地痕 |
| `vampire_berry` | 吸血莓 | `siphon` | T1 | dmg:-0.08 | Q3 | 命中微量回血；伤害↓ |
| `life_tea` | 命茶 | `siphon` | T1 | dmg:-0.04 | Q2 | 极微量回血；伤害↓ |
| `crimson_nectar` | 绯红花蜜 | `siphon` | T2 | dmg:-0.12 | Q4 | 更强汲取；伤害↓ |
| `corkscrew` | 螺丝锥糖 | `drill` | T1 | — | Q2 | 同敌可再吃 1 次判定 |
| `auger_candy` | 螺旋钻糖 | `drill` | T2 | bullet_speed:-0.05 | Q3 | 同敌多次钻击；弹速↓ |
| `twist_sugar` | 拧糖 | `drill` | T1 | — | Q1 | 轻钻击 |
| `lemon_battery` | 柠檬电池 | `shock` | T1 | — | Q2 | 命中感电眩晕 |
| `volt_pickle` | 伏特泡菜 | `shock` | T2 | range:-0.05 | Q3 | 强感电；射程↓ |
| `zap_salt` | 电盐 | `shock` | T1 | — | Q1 | 轻感电 |
| `ghost_pepper` | 鬼椒 | `fear` | T1 | dmg:-0.1 | Q2 | 短时恐惧；伤害↓ |
| `panic_pollen` | 恐慌花粉 | `fear` | T2 | dmg:-0.12 | Q3 | 较长恐惧；伤害↓ |
| `scare_spice` | 唬人香料 | `fear` | T1 | dmg:-0.05 | Q1 | 轻恐惧；伤害↓ |
| `kaleido_syrup` | 万花糖浆 | `confuse` | T1 | — | Q2 | 短时混乱走位 |
| `prism_jam` | 棱镜酱 | `confuse` | T2 | — | Q3 | 更久混乱 |
| `dizzy_dew` | 晕露 | `confuse` | T1 | — | Q1 | 轻混乱 |
| `cupid_sugar` | 丘比特糖 | `charm` | T1 | — | Q1 | 轻魅惑 |
| `rose_syrup` | 玫瑰糖浆 | `charm` | T1 | dmg:-0.08 | Q2 | 短时策反；伤害↓ |
| `charm_nectar` | 魅惑花蜜 | `charm` | T2 | dmg:-0.12 | Q3 | 强魅惑；伤害↓ |
| `iron_honey` | 铁蜜 | `heavy` | T1 | bullet_speed:-0.2 | Q2 | 伤害↑弹体↑；弹速↓ |
| `lead_syrup` | 铅糖浆 | `heavy` | T2 | bullet_speed:-0.3 | Q3 | 更重更痛更慢；弹速↓↓ |
| `pebble_sugar` | 石子糖 | `heavy` | T1 | bullet_speed:-0.1 | Q1 | 轻量重液；弹速↓ |
| `cotton_candy` | 棉花糖 | `light` | T1 | dmg:-0.08 | Q1 | 弹体/判定偏小；伤害↓ |
| `silk_foam` | 丝雾 | `light` | T2 | dmg:-0.12 | Q2 | 更小判定；可钻缝；伤害↓ |
| `cloud_puff` | 云絮 | `light` | T3 | dmg:-0.15 | Q3 | 极细判定；伤害↓ |
| `brand_ink` | 烙印墨 | `mark` | T1 | — | Q3 | 命中烙印，后续弹易伤 |
| `seal_paste` | 印泥膏 | `mark` | T1 | — | Q2 | 短烙印 |
| `blood_stamp` | 血印 | `mark` | T2 | — | Q4 | 长烙印高易伤 |

## 杯子

| id | 名 | shots | pattern | dmg | fire_rate | scale | unlock | 特殊 |
|---|---|---|---|---|---|---|---|---|
| `tin` | 标准锡杯 | 10 | `straight` | 1.0 | 1.0 | 1.0 | start_pick | 开局三选一之一，10 发直线（纸面 10×1.0=10） |
| `wide` | 阔口杯 | 5 | `split3` | 0.85 | 1.0 | 1.0 | start_pick | 每发齐射 3 小弹（split3）；纸面 5×3×0.85=12.75，高于 tin |
| `flute` | 细颈瓶 | 16 | `straight` | 0.55 | 1.4 | 0.7 | start_pick | 16 发小快弹；纸面 16×0.55=8.8，靠射速补 |
| `twin` | 双联杯 | 8 | `dual` | 0.9 | 1.0 | 0.95 | elite_or_chest | 左右双道；纸面 8×2×0.9=14.4 |
| `mortar` | 研钵杯 | 3 | `straight` | 1.8 | 0.7 | 1.45 | boss_or_chest | 少发重弹；纸面直伤 3×1.8=5.4，但自带 aoe_radius=64（爆溅半径），打中群时总伤高于纸面 |
| `atomizer` | 喷雾壶 | 12 | `cone5` | 0.45 | 1.25 | 0.55 | elite_or_chest | 锥形五向；纸面 12×5×0.45=27（近中距），远端易空 |

> v0.0.4：开局调酒器三选一 = tin / wide / flute（`start_pick`，`start_offer: true`）；twin / mortar / atomizer 后置掉落。详见 `docs/design/start-shaker-pick.md`。

## 掉落权重（摘要）

- 普通怪：30% 掉 1；Q 权重 55/30/12/3（Q1–Q4）
- 精英：必掉 1 + 20% 额外；主权重偏 Q2–Q3
- Boss：必掉；偏 Q3–Q4 或稀有杯

## 兼容性

- 任意 1–3 个素材组合只产生 flag 多重集合；实现侧禁止 `if has_item` 点名。
- 硬互斥：无。
- 视觉：每个存在的 flag 画一层固定色；同 flag 多档加深该层。
