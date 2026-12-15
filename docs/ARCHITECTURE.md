# ProjectRouge 项目架构

**技术架构版本为 V0.2。** M1-F 在房间内分离战斗模拟与视听反馈。其余目标目录、模块和依赖为建议方案。战斗规则见 [GDD](GDD.md) 和 [GDD-01](design/GDD-01_COMBAT.md)，数据约定及验证方式见 [TDD](TDD.md)。

## 当前结构

| 现有路径 | 用途 |
|---|---|
| `project.godot` | 当前主场景为 `game/app/main.tscn`，包含原型输入映射和原有 MCP 配置 |
| `game/app/` | `Main` 持有 `ScreenHost` 并切换活动场景 |
| `game/ui/menus/` | 原型主菜单 |
| `game/world/rooms/` | 原型房间、物理边界、镜头、局部结算与调试界面，包含敌人测试位置及替换逻辑 |
| `game/actors/player/` | 玩家场景，协调移动、瞄准、武器与冲刺，负责死亡后的操作关闭 |
| `game/actors/player/abilities/` | `DashDefinition` 静态配置类型与 `DashController` 实例状态 |
| `game/actors/enemies/` | 敌人配置类型、独立状态机和近战追击敌人场景 |
| `game/actors/components/` | 可复用的浮点生命值、受击区域、接触伤害及按来源管理的伤害免疫 |
| `game/build/weapons/` | `WeaponController` 管理攻击输入、阶段和单次攻击实例 |
| `game/combat/attacks/`、`game/combat/hitboxes/` | 攻击配置类型和近战重叠查询 |
| `game/combat/damage/` | 房间局部结算器、伤害上下文和处理结果 |
| `game/combat/feedback/` | 表现配置类型、房间局部反馈协调与顿帧时钟 |
| `game/presentation/` | `vfx/` 程序化绘制与飘字、`camera/` 世界画面震动、`audio/` 战斗音效播放 |
| `game/ui/combat/` | 原型房间表现调节控件 |
| `game/ui/hud/` | 原型死亡界面及重开、返回入口 |
| `content/weapons/prototype_sword/` | 原型长刀普通攻击配置 |
| `content/abilities/` | 原型冲刺 Resource |
| `content/enemies/prototype_melee_chaser/` | 首个敌人普通版、接触变体及共享主动攻击资源 |
| `content/feedback/` | 长刀与敌人攻击引用的独立表现配置 |
| `assets/audio/sfx/prototype/`、`tools/generate_combat_sfx.gd` | 九个临时 WAV 文件、导入元数据与可复现生成工具 |
| `tests/combat/` | 命中计数木桩、可击败木桩、周期伤害区域及玩家和敌人验收夹具 |
| `addons/godot_mcp_local/` | 本地 Godot MCP 插件 |
| `scenes/tests/integration_test.tscn` | 联动测试画面与按钮 |
| `scripts/tests/integration_test.gd` | 联动测试的输入计数与日志 |
| `docs/` | 项目设计与开发文档 |

现有联动场景和脚本保留原位，可独立用于工具链验证。`ScreenHost` 容纳一个活动场景，菜单使用 `Control`，原型房间使用 `Node2D`。原型房间实例拥有敌人测试组、玩家、镜头、攻击控制器、木桩、伤害区、结算器和 `CanvasLayer`。玩家死亡后房间终止敌人及伤害区活动，重开时 `Main` 创建全新房间，释放原实例。持续单局场景与正式房间容器在 M2 引入。

## M1-F 房间内的表现与时间

```text
PrototypeRoom
├── CombatTimeController
├── DamageResolver
├── DamageZones
├── Player
│   └── FollowCamera
├── Enemies
├── CombatFeedbackController
│   ├── CombatEffects
│   ├── CombatAudioPlayer
│   └── CameraShakeController
└── Interface (CanvasLayer)
    ├── FeedbackSettings
    └── DeathPanel
```

上图仅列与反馈相关的节点。房间给玩家、区域和生成的敌人注入同一个时钟，敌人把时钟传给接触组件。房间通过 `bind_room()` 和 `bind_enemy()` 连接攻击、冲刺、结算和死亡信号。反馈协调器只读事件和配置，向时钟提出顿帧请求。结算器、生命组件和攻击检测器各自保留原有职责。

特效由独立的 `Node2D` 绘制，不复制实体。刀光用弱引用跟踪有效原点，粒子、文字、残影各自保存位置与所需视觉数据。预警、闪白、无敌轮廓和死亡淡出由持有真实状态的实体显示。节点释放后，独立位置上的飘字和粒子能按自己的时钟结束。

房间退出时解除冻结、回退世界画面偏移、断开绘制回调、停止音效并清除去重记录。表现节点及局部信号随房间释放。重开重新读取默认配置，复用静态资源和 `SFX` 总线。无新增 Autoload。

**后续扩展建议。** 先用现有纹理和音频字段替换占位素材。若需要逐帧角色动画或独立特效场景，可在表现层把同一组事件映射到 `SpriteFrames` 或 `PackedScene`，继续由战斗模拟决定有效判定、位置与时间。

## 目标目录与职责

随具体功能建立对应目录。功能场景、脚本和模块专属组件就近放置，供多个功能使用的素材置于 `assets/`。

| 目标路径 | 职责 |
|---|---|
| `addons/` | 第三方插件及现有 MCP 工具链 |
| `assets/` | 公共美术、音频、字体和 Shader |
| `game/app/` | 正式游戏入口，组装场景、模块和所需内容 |
| `game/run/` | 持续存在的单局场景、`RunState`、`Stage` 推进与奖励选择 |
| `game/actors/` | 玩家、敌人场景与实体组件，处理输入、AI、移动及表现 |
| `game/combat/` | 攻击与命中、伤害结算、战斗事件与攻击机制 |
| `game/build/` | 武器、饰品和海克斯配置类型，构筑状态、属性修正与效果请求 |
| `game/economy/` | 局内钱包、金币入账、价格校验、商店与消费 |
| `game/world/` | 房间场景、`RoomState`、生成点、出口及遭遇管理 |
| `game/meta/` | `PlayerProfile`、永久成长、解锁及存档 |
| `game/ui/` | HUD、奖励选取和升级界面，显示状态并提交请求 |
| `content/` | 具体武器、饰品、海克斯、敌人和遭遇的 `Resource` 配置实例 |
| `shared/` | 已被多个模块实际复用的通用组件与工具 |
| `tests/` | 今后新增的计算、流程与场景测试 |
| `docs/` | 游戏设计、技术设计、架构与路线图 |

## 流程所有权与依赖

| 层级 | 拥有的状态和职责 | 向外传递的信息 |
|---|---|---|
| `Run` | 持有 `RunState` 与当前阶段，切换房间，结束时统一清理 | 单局开始和结束、当前进程与可选奖励 |
| `Stage` | 组织房间次序和奖励检查点 | 可进入的房间、阶段进度与完成状态 |
| `Room` | 提供地图、出口与局部状态，按房间用途承载遭遇 | 房间完成条件及出口状态 |
| `Encounter` | 一场战斗的存活实体、生成和清除条件 | 遭遇完成状态，以及流程结算需要的数据 |

- `game/app/` 组装并注入依赖，`game/run/` 协调游戏流程。房间与遭遇报告局部状态，金币入账和奖励发放由单局流程分别交给 `economy` 和奖励逻辑。永久成长和解锁由 `meta` 持有，通过明确的结算结果与单局对接。
- 原型玩家为武器控制器提供攻击来源与瞄准原点。敌人状态机与玩家武器控制器共享扇形计算、攻击配置和房间结算器。玩家、敌人和木桩通过通用受击及生命值接口接入，分别拥有受击表现和死亡时序。伤害区与接触组件使用同一个房间结算器，来源按实例隔离。
- 房间向每个敌人传入玩家引用及局部数据。普通、群组、接触变体三个按钮替换测试组，清除调试实例不产生掉落或 Encounter 推进。房间重开时不继承敌人或来源冷却。
- `Player` 是实体位移的唯一执行者。`DashController` 提供时钟、位移意图与局部事件，`WeaponController` 提供阶段资格及暂停接口。`DamageResolver` 通过目标的 `DamageImmunityComponent` 查询来源资格。房间 HUD 消费实际状态和伤害事件，重开释放旧玩家的动作、免疫及输入状态。
- `content/` 中的 Resource 实例引用配置类型与素材。由 `app` 或流程组装入口选择具体内容，系统代码按配置和稳定 ID 读取所需数据。
- UI 通过局部信号观察状态，发送升级、购买或领取等意图。调用方校验余额、选项和当前流程，再执行状态变化。
- 场景依赖通过显式引用或初始化传递，跨节点通知使用局部信号。游戏状态放在有明确生命周期的节点或对象中。新增 Autoload 需要确实跨场景且无法由入口持有，现有 MCP Autoload 继续为工具链服务。

## 架构审查与取舍

| 风险 | V0.2 处理建议 |
|---|---|
| `Run`、`Stage`、`Room` 与 `Encounter` 同时推进流程，重复发放奖励 | 遭遇只决定战斗是否完成，房间管理出口，阶段组织房间，单局编排奖励与结算。M1 用单场遭遇验证战斗，M2 再接入动态房间 |
| 构筑与战斗互相引用，导致每种武器都绕开共享规则 | 统一属性读取、伤害结算与效果请求，首个机制保持简单，出现实际共用需求再抽取接口 |
| 配置资源与运行状态混放，导致多实例或重开串状态 | `Resource` 只持有配置，武器等级、临时修正、触发计数和金币由实例持有 |
| 过早实现全局事件总线、通用效果语言或完整回放 | 使用 Godot 原生节点、信号和少量 GDScript 类。等多个机制暴露了具体需求再扩展，目前只追踪关键随机流程 |
| 把现有联动场景当作正式游戏入口扩建 | 正式入口位于 `game/app/`，现有联动场景可单独启动。按 [AGENTS.md](../AGENTS.md) 检查文件完整性 |
