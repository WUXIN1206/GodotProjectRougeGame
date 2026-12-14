# ProjectRouge

ProjectRouge 是一款面向 Windows PC 的单机 2D 俯视角动作 Roguelike，采用实时战斗，使用 Godot 4.7.2 和 GDScript 开发。

玩家在独立房间中闯关，击败敌人获得金币，可在商店或休息区域升级武器。可更换的武器、饰品和大回合开始时选取的海克斯强化共同组成单局构筑。敌人强度随单局进度提升，玩家可通过永久成长和内容解锁积累跨局进度。

## 当前工程

当前里程碑为 **M1 基础动作战斗**，技术方案版本为 **V0.2**。项目入口指向 [main.tscn](game/app/main.tscn)。M0 至 M1-D 已完成验收，M1-A 至 M1-D 已提交。M1-E 接入 Shift 冲刺、主动无敌帧和攻击衔接，人工验收及 Git 提交待确认。

1. 用 Godot 4.7.2 打开 [project.godot](project.godot)，运行项目进入主菜单。
2. 点选 `Start Prototype` 进入房间。用 WASD 移动，鼠标瞄准，左键单击或长按对木桩斩击。观察可击败目标血条与调试面板，等攻击就绪后用 `Reset Targets` 重置可击败目标。
3. 原型房间初始没有敌人。用 `Spawn Single Enemy` 生成一名普通敌人，`Spawn Enemy Group` 生成三名普通敌人，`Spawn Contact Enemy` 生成一名接触伤害变体。每次生成替换当前测试敌人，`Clear Enemies` 清除测试敌人。用 `Show Enemy Ranges` 切换感知与触发范围，前摇出现时走出扇形，观察敌人命中与玩家生命值。
4. 按一次 Shift 冲刺。按住 WASD 时沿移动输入冲刺，静止时沿鼠标瞄准。用 HUD 核对充能、被阻挡状态和免疫窗口。可以从敌人预警或地面圆形测试区验证免疫，再用长刀前摇和后摇测试冲刺取消。
5. 玩家死亡后可用 `Restart Prototype` 新建房间，或点选 `Back to Menu`。主菜单的 `Exit Game` 用于退出。
6. 修改工程或使用 Godot MCP 前，阅读 [AGENTS.md](AGENTS.md)。[现有联动测试场景](scenes/tests/integration_test.tscn)及其[脚本](scripts/tests/integration_test.gd)保留，可独立运行以验证工具链。

## 项目文档

| 文档 | 内容 |
|---|---|
| [GDD](docs/GDD.md) | 已确认的玩法方向、验证提案和待决定问题 |
| [GDD-01](docs/design/GDD-01_COMBAT.md) | 玩家控制、原型长刀、伤害结算、敌人及冲刺规则与测试参数 |
| [TDD](docs/TDD.md) | V0.2 技术方案、数据与战斗处理、验证方法 |
| [架构](docs/ARCHITECTURE.md) | V0.2 目录职责、场景组合和生命周期 |
| [路线图](docs/ROADMAP.md) | M0–M7 的交付范围和验收条件 |
