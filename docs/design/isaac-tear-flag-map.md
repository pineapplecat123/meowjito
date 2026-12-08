# 以撒泪效 → meowjito flag 对照表

- 日期：2026-12-08
- 对照基准：`data/design/item_catalog.json` **v0.0.5**（素材 102 / flag **34** / 杯 6）
- 姊妹文档：`docs/design/item-compat-50.md`（道具设计案）
- 以撒来源：[Tear Effects（wiki.gg）](https://bindingofisaacrebirth.wiki.gg/wiki/Tear_Effects)；常见道具效果按 Repentance 道具描述整理

## 一句话

以撒把泪弹效果做成**互相独立的属性位**，我们学的是这个**方法**（正交 flag、叠层、一效果一色层），**不是**把名单 1:1 抄过来。我们有 34 个调酒主题 flag，其中一部分和以撒直接对上，一部分只是近似，还有一批是我们自己加的。

## 以撒那边的情况

- **核心泪效**：wiki「Tear Effects」页的 Effects 表只列 **4 种**。
  | 以撒核心泪效 | 说明（wiki 摘要） |
  |---|---|
  | Homing 追踪 | 偏离原路径去追附近敌人；追踪能飞多远由 range 决定 |
  | Piercing 穿怪 | 穿过敌人（不穿障碍）；同一目标/同一段已被打过就不会再受伤；穿透会去掉击退 |
  | Spectral 穿障 | 穿过障碍（不穿敌人）；和 Piercing 叠加后障碍和敌人都能穿 |
  | Bouncing 弹跳 | 碰墙/碰敌/碰环境物反弹；碰敌后方向随机，碰墙直接弹回；反弹后可以再打同一敌人 |
- **常见道具泪 / 敌人状态**：中毒、灼烧、恐惧、魅惑、混乱、减速、冻结、石化、分裂、爆炸、曲线/螺旋、绕身环绕、反重力悬停、击退、随距离衰减、跳电、地面液体、吸血、长大/缩小的泪、额外掉落、低血增益……这些分散在各道具里，wiki 没有把它们收进那张核心 4 种的表。

## 我们这边的情况

- **一个素材挂一个主 flag**，再带 `params`（强度）、`tier`（档位）、`quality`、`tradeoffs`。同 flag 一般有 3 档素材。
- 三槽装填 → 摇杯 → `shotState = merge(flags)`：**不同 flag 一起叠**；**同 flag 再装只 +1 tier**（只加 params）。
- **杯子不管 flag**，只管发数和弹道（straight / split3 / dual / cone5）。杯 pattern × 素材 `split` = 乘算再裂。
- 表里**没有**「实现难度」字段。设计原则：创意优先，不因为实现难就砍 flag；哪些进战斗池由实现侧决定。

## 对照表（覆盖全部 34 flag）

对齐程度的定义：

- **已对齐**：效果语义基本一样。
- **近似**：灵感来自以撒，但触发方式、作用对象或细节不一样。
- **我方扩展**：以撒里没有对应的泪效，是我们自己加的（以撒那边可能有相关的角色属性或掉落机制，但不是泪弹效果）。
- **未做**：以撒有、我们没有（见下一节）。

| # | 以撒概念（代表道具） | 我们 flag | 对齐程度 | 备注 |
|---|---|---|---|---|
| 1 | **Piercing 穿怪**（核心 4 种；Cupid's Arrow） | `pierce` 穿透 | 已对齐 | 穿敌不穿墙。我们表里写死 `ghost`=穿墙 / `pierce`=穿怪 |
| 2 | **Spectral 穿障**（核心 4 种；Ouija Board） | `ghost` 幽灵 | 已对齐 | 穿墙不穿敌 |
| 3 | **Homing 追踪**（核心 4 种；Spoon Bender、Sacred Heart） | `homing` 追踪 | 已对齐 | v0.0.3 从 `haste` 拆成独立 flag，可和疾弹同杯叠 |
| 4 | **Bouncing 弹跳**（核心 4 种；Rubber Cement） | `bounce` 弹跳 | 已对齐 | 碰壁/碰敌反弹 |
| 5 | 中毒泪（The Common Cold、Scorpio） | `poison` 毒蚀 | 已对齐 | 挂在敌人身上的 DoT；偏持续 |
| 6 | 灼烧（Hot Bombs、Bird's Eye 的火） | `burn` 灼烧 | 已对齐 | 挂在敌人身上的 DoT；偏爆发；可和 poison 同挂 |
| 7 | 恐惧泪（Mom's Perfume、2Spooky） | `fear` 恐惧 | 已对齐 | 敌人短时逃离 |
| 8 | 混乱（Iron Bar、Glaucoma） | `confuse` 混乱 | 已对齐 | 敌人短时乱走 |
| 9 | 魅惑 Charm（Mom's Eyeshadow 魅惑泪、Betrayal 受伤时全房魅惑） | `charm` 魅惑 | 已对齐 | 短时策反：命中的敌人转而攻击其他敌人；与 `fear`（逃离）、`confuse`（乱走）控场语义不同，可同杯叠（v0.0.5 新增） |
| 10 | 冻结/石化（Mom's Contacts、Uranus、Playdough Cookie） | `freeze` 冻结 | 已对齐 | 完全停住；**不是**减速 |
| 11 | 减速（Spider Bite、The Virus） | `slow` 减速 | 已对齐 | 只改敌人 move_speed |
| 12 | 黏住 DoT（Nose Goblin 鼻涕黏在敌人身上持续掉血） | `sticky` 黏着 | 近似 | 我们拆成「黏着时长 / 挣脱难度」，DoT 交给 poison/burn |
| 13 | 命中分裂（The Parasite、Compound Fracture、Cricket's Body） | `split` 分裂 | 已对齐 | 命中后再裂；和杯 pattern `split3`（发射时齐射）不是一回事 |
| 14 | 爆炸泪（Ipecac、Bob's Brain） | `aoe` 爆溅 | 已对齐 | 命中或寿命结束时范围伤 |
| 15 | 波动/曲线泪（Wiggle Worm、Ouroboros Worm 螺旋） | `curve` 弯轨 | 近似 | 我们是固定曲率弯曲飞行 |
| 16 | 绕身环绕（Tiny Planet：泪绕 Isaac 转） | `orbit` 环绕 | 近似 | 我们是先绕猫一圈短轨再往外飞，不是一直绕 |
| 17 | 反重力悬停（Anti-Gravity：泪停在空中，松手才飞） | `hang` 滞空 | 近似 | 我们没有「按住蓄」，是自动先悬停再沿瞄准方向飞出 |
| 18 | 回旋返程（My Reflection：泪会折回来） | `return` 折返 | 近似 | 飞出后折返回程 |
| 19 | 贯穿多段判定（Technology / Brimstone 激光、Drill 钻） | `drill` 钻击 | 近似 | 同一敌人可以被这一发多次命中 |
| 20 | 跳电（Jacob's Ladder） | `chain` 连锁 | 已对齐 | 命中后跳到邻近敌人 |
| 21 | 电击眩晕（120 Volt、Jacob's Ladder 的电） | `shock` 感电 | 近似 | 以撒的电主要是伤害，我们做成短暂眩晕 |
| 22 | 击退（Knockout Drops、Pisces） | `knock` 击退 | 已对齐 | 以撒里击退更像属性，我们做成泪弹 flag |
| 23 | 连续命中增伤（Dead Eye：连续打中伤害越来越高） | `grow` 蓄势 | 近似 | 我们按**飞行距离**增伤；与 `shrink` 对立，取净值 |
| 24 | 随距离衰减（Proptosis：越远伤害越低、泪越小） | `shrink` 褪势 | 近似 | 出发伤害高，随飞行衰减；与 `grow` 对立，取净值 |
| 25 | 吸引/吸附（Strange Attractor 把敌人吸向泪、Magneto 吸掉落物） | `attract` 吸引 | 近似 | 吸附近敌人或掉落 |
| 26 | 暴击（以撒没有泪弹暴击；Luck 只影响部分效果） | `crit` 暴击 | 我方扩展 | 概率暴击 |
| 27 | 额外掉落（以撒是角色/掉落机制，不是泪效） | `harvest` 收割 | 我方扩展 | 击杀提高素材掉落 |
| 28 | 低血增益（Whore of Babylon 低血变身增伤） | `rage` 狂化 | 近似 | 以撒是角色状态，我们写进液体弹：自身低血时伤害↑ |
| 29 | 吸血（Charm of the Vampire 击杀回血） | `siphon` 汲取 | 近似 | 以撒按击杀算，我们按命中微量回血 |
| 30 | 地面液体（Mysterious Liquid 留下伤害水洼） | `trail` 余痕 | 已对齐 | 弹道在地面留伤害痕迹；与 `burn` 不同：burn 挂在敌人身上 |
| 31 | 标记易伤（以撒泪弹没有直接对应） | `mark` 烙印 | 我方扩展 | 命中后挂标记，后续液体弹对该目标伤害↑ |
| 32 | 弹速（Shot Speed 属性；Soy Milk 高频小泪） | `haste` 疾弹 | 近似 | 只提弹速；不含追踪 |
| 33 | 小泪（Soy Milk 小而多的泪） | `light` 轻雾 | 近似 | 弹体和判定变小；不改弹速；与 `heavy` 对立，取净值 |
| 34 | 大泪（Polyphemus 大而慢的高伤泪） | `heavy` 重液 | 近似 | 伤害↑、弹体↑，常带弹速 tradeoff；与 `light` 对立，取净值 |

**统计**：已对齐 16 · 近似 15 · 我方扩展 3 · 合计 **34**。

## 以撒有、我们没做的

| 以撒概念（代表道具） | 我们 | 说明 |
|---|---|---|
| 连续性 Continuum（穿出屏幕从另一边回来） | 未做 | 我们房间是竖屏小场地，暂不需要 |
| 可控泪（Ludovico Technique） | 未做 | 玩家转向已有转速上限的逐发瞄准，暂不另做遥控泪 |
| 喂大的泪（Lachryphagy） | 未做 | 泪弹互相吞噬变大；可作以后的创意方向 |
| 激光/蓄力（Brimstone、Technology、Chocolate Milk） | 未做（部分由杯子承担） | 发射形态归杯子（mortar 重弹、atomizer 喷雾），不做成 flag |
| 齐射/多发（20/20、The Inner Eye、Mutant Spider） | 杯子 pattern | 由杯子 `split3` / `dual` / `cone5` 负责，不是素材 flag |

## 线上战斗实装情况

核对对象：已提交 `feat/cat-b-anims` = `08455c3`（v0.0.10，gh-pages 部署同一提交）；以及工作区**未提交**的战斗改动（别人的，本稿不动）。

| 状态 | flag | 依据 |
|---|---|---|
| **线上已实装**（原 10） | `pierce` `split` `aoe` `burn` `slow` `haste` `sticky` `curve` `harvest` `rage` | `08455c3` 的 `shot_state.gd` 里都有对应逻辑 |
| 追踪：**部分** | `homing` | 线上 `homing_strength()` 仍按 **haste 档**算（追踪还绑在疾弹上）；工作区未提交改动已改成读独立 `homing` flag |
| 数值管道**部分接** | `heavy` `light` | 线上 `shot_state.gd` 有 heavy/light 对立净值（伤害/弹速/弹体），注释写「未实装效果也先数值化」；没有独立表现 |
| 表有、战斗待接 | `ghost` `bounce` `poison` `freeze` `knock` `grow` `shrink` `orbit` `hang` `attract` `crit` `chain` `return` `trail` `siphon` `drill` `shock` `fear` `confuse` `charm` `mark` | 设计表里保留完整，实装时机由实现侧决定 |

工作区未提交的 `design_catalog.gd` 加了 `LIVE_FLAGS` = 原 10 + `homing`，掉落池按它过滤。这只影响掉落池，**不代表设计上砍掉**其余 flag。

## 结论

- **方法对齐了**：正交 flag、叠层加深、一 flag 一色层、强效果带可算代价。
- **名单没有 1:1 对齐，也不需要**：以撒核心 4 种我们全部有（pierce / ghost / homing / bounce）；常见状态大多对上或近似；`crit` `harvest` `mark` 是我们自己的扩展。
- 以撒的魅惑已加入（`charm`，v0.0.5）；Continuum、可控泪、喂大的泪这些我们还没有，可以当以后的创意储备。
