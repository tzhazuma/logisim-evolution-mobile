# Logisim Evolution Mobile

将 [Logisim Evolution](https://github.com/logisim-evolution/logisim-evolution) 的核心数字电路设计与模拟体验迁移到原生 Android 和 HarmonyOS。

当前原生版本以 `0fbe8f35fdbc5f5eed3912439974052b9d721d69` 上游源码为行为参考，采用各平台原生 UI 和独立的移动电路模型。桌面版依赖 Swing/AWT 的界面不能直接运行于移动端，因此本项目按层迁移信号语义、模拟器和编辑交互。

## 当前范围

- 输入、输出、AND、OR、XOR、NOT、NAND、NOR 组件
- `0`、`1`、`X`（未连接/未知）、`E`（冲突/错误）信号
- 实时迭代传播、振荡检测和多驱动冲突检测
- 半加器示例、触控切换输入、组件编辑与连线
- 电路移动、缩放、保存和恢复
- Android 与 HarmonyOS 共用 JSON 电路格式

共享格式见 [`shared/circuit-schema.json`](shared/circuit-schema.json)，示例见 [`shared/circuits/half-adder.json`](shared/circuits/half-adder.json)。

## 工程

- `android/`：原生 Java、Android View/Canvas、AGP 工程
- `harmony/`：ArkTS、ArkUI Canvas、Stage 模型工程

各目录包含对应平台的构建与操作说明。完整桌面器件库、子电路、时序器件、VHDL、Chronogram 和硬件板卡支持将在核心移动版本稳定后逐步迁移。

## 许可

本项目采用 GNU General Public License v3.0，与上游一致。详见 [`LICENSE.md`](LICENSE.md)。
