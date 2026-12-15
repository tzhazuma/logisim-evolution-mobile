# 移动核心架构与信号约定

## 分层

Android 与 HarmonyOS 各自维护原生 UI，仿真语义、`.circ` 模型和回归语料保持一致：

1. **电路与文件模型**：`CircProject`、`CircXmlReader/Writer` 表示 `.circ` 的电路、组件、导线、库和未知 XML；旧版 JSON 编辑器保留 `Circuit`/`CircuitDocument` 模型与迁移器。
2. **映射与编辑**：几何网络映射到组件节点与网络；子电路展开连接父网络与独立实例；不可变项目编辑、合并、依赖收集和独立导出。
3. **仿真内核**：64 位四态 `Value`、确定性事件队列、组合传播、时序存储、Clock/POR、`Simulator` 与 `TimedSimulation`。
4. **器件与外部模型**：198 个目录器件、13 类器件库模型、8/16/32/64 位浮点、命令式 HDL/Tcl 受限模型、BLIF `.names` 和 SoC 状态。
5. **原生交互层**：Android View/Canvas、HarmonyOS ArkUI Canvas，处理触控编辑、仿真控制、真值表、K 图、Chronogram、测试向量、HEX 和文件导出。
6. **平台服务**：SAF/DocumentViewPicker、PNG/PDF/CSV/WaveDrom 导出、分享、自动保存与恢复。

## 信号

`Value` 表示 1–64 位信号，每一位为 `FALSE (0)`、`TRUE (1)`、`UNKNOWN (X)` 或 `ERROR (E)`。未连接输入为 `X`，两个不同确定驱动同时作用于一条网络产生 `E`。运算按位或按整字传播，错误和未知不会静默变成确定值。

单比特门保持 Logisim 语义，例如 AND 在任一确定 `0` 输入时输出 `0`，OR 在任一确定 `1` 输入时输出 `1`；其余未知或冲突组合产生 `E`。NOT 对 `0/1` 取反，对 `X/E` 返回 `E`。NAND、NOR 分别在 AND、OR 后取反。

## 网络与传播

- `.circ` 导线读取后按几何连接形成网络，组件端口映射到上游端口偏移；Tunnel、Splitter、总线、三态和多驱动在映射时解析。
- 组合求值基于确定性事件批次传播，输出稳定后停止；达到批次上限仍有待处理网络则报告振荡。
- 时序状态由状态化组件节点和事件队列维护；Clock 与 POR 使用时间步进，支持单步、半周期和重置。
- 子电路按实例前缀分离组件 ID 与状态，保持多个实例独立；嵌套、循环和多输出依赖在展开/合并时校验。
- 编辑后重建映射和仿真，按 ID/标签恢复输入 Pin；无法安全恢复时显示明确失败信息。

## 持久化与兼容

`.circ` 是主要交换格式。读写器保留组件属性、其他电路、库声明、未知属性/节点、注释、CDATA、toolbar/options 和 XML 顺序，并拒绝 DTD 与外部实体。旧 v1 JSON 通过迁移器转入 `.circ`，不再作为新工程的目标格式。

器件图形与属性操作保留未知字段，编辑器、合并器和子电路导出器传递这些元数据。README 与 [`remaining-tasks.md`](remaining-tasks.md) 记录当前支持和仍有缺口的功能。

## 构建与平台

- `android/`：JDK 17、Android SDK 36、Gradle；APK 使用标准 Android View/Canvas 和 SAF/FileProvider。
- `harmony/`：DevEco SDK、ArkTS、ArkUI、hvigor；HAP 使用系统 picker、离屏 Canvas、图像编码和 Stage 权限模型。
- 本机签名材料仅保存在本地 HarmonyOS 构建配置，不进入版本控制。
