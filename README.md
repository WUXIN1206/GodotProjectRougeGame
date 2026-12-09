# ProjectRouge

ProjectRouge 是一款面向 Windows PC 的单机 2D 俯视角动作 Roguelike，采用实时战斗，使用 Godot 4.7.2 和 GDScript 开发。

玩家在独立房间中闯关，击败敌人获得金币，可在商店或休息区域升级武器。可更换的武器、饰品和大回合开始时选取的海克斯强化共同组成单局构筑。敌人强度随单局进度提升，玩家可通过永久成长和内容解锁积累跨局进度。

## 当前工程

当前为 **M0 基础工程骨架**，技术方案版本为 **V0.2**。项目入口指向 [main.tscn](game/app/main.tscn)。原型提供主菜单、独立测试房间、返回与退出操作，正式玩法在后续里程碑实现。

1. 用 Godot 4.7.2 打开 [project.godot](project.godot)，运行项目进入主菜单。
2. 点选 `Start Prototype` 进入房间，点选 `Back to Menu` 返回。主菜单中的 `Exit Game` 用于退出。
3. 修改工程或使用 Godot MCP 前，阅读 [AGENTS.md](AGENTS.md)。[现有联动测试场景](scenes/tests/integration_test.tscn)及其[脚本](scripts/tests/integration_test.gd)保留，可独立运行以验证工具链。

## 项目文档

| 文档 | 内容 |
|---|---|
| [GDD](docs/GDD.md) | 已确认的玩法方向、验证提案和待决定问题 |
| [TDD](docs/TDD.md) | V0.2 技术方案、数据与战斗处理、验证方法 |
| [架构](docs/ARCHITECTURE.md) | V0.2 目录职责、场景组合和生命周期 |
| [路线图](docs/ROADMAP.md) | M0–M7 的交付范围和验收条件 |
