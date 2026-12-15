# Wiring 库 14 器件双端行为验收记录（Java / Android 与 ArkTS / HarmonyOS）

日期：2026-12-16

## 验收范围

- 器件集合：Wiring 库 14 个器件——Power、Ground、Do not connect、Transistor、Transmission Gate、Bit Extender、Splitter、Pin、Probe、Tunnel、Pull Resistor、Clock、POR、Constant。
- 被测核心文件：
  - Java：`android/app/src/main/java/com/logisim/evolution/mobile/core/StandardComponents.java`、`WiringComponents.java`、`WiringStateComponents.java`、`CircSimulationMapper.java`（Wiring 相关映射分支）、`Net.java`、`Value.java`、`Simulator.java`、`TimedSimulation.java`、`CircProject.java`。
  - ArkTS：`harmony/entry/src/main/ets/core/StandardComponents.ets`、`WiringComponents.ets`、`WiringStateComponents.ets`、`CircSimulationMapper.ets`（Wiring 相关映射分支）、`Net.ets`、`Value.ets`、`Simulator.ets`、`TimedSimulation.ets`、`CircProject.ets`。
- 本次只修改了 Wiring 相关的两端 `CircSimulationMapper.*` 与 Java `WiringStateComponents.java`；未修改 UI、Simulator、其他器件库、构建文件；未运行 Gradle / hvigor；未提交或推送。工作区中存在其他并行任务对 UI / HdlTcl / Base 注解等文件的改动，本报告不涉及也不改动这些内容。

## 验收方法

1. **临时无头测试程序（仓库外，验收后已删除）**
   - Java：使用 DevEco Studio 自带 JBR `javac/java` 编译被测核心类与临时测试类（同包 `com.logisim.evolution.mobile.core`，直接构造 `CircProject.Circuit/Component/Wire`，经 `CircSimulationMapper.map` + `Simulator.simulate()` / `TimedSimulation` 观察结果）。
   - ArkTS：将 `harmony/entry/src/main/ets/core/*.ets`（排除依赖平台 `@kit.*` 的 `CircFileStore.ets`、`ExternalToolService.ets`）用 DevEco 自带 TypeScript（`plugins/codegenie-plugin/linter-cli/node_modules/typescript/lib/typescript.js`）转译为 CommonJS，在 Node 下运行与 Java 同构的电路向量；两端输出逐行比较。
   - 临时文件均位于仓库外（系统临时目录），验收结束后删除。
2. **测试形态**
   - 工厂/映射：规范名称、别名（PowerOnReset / Do not connect 等）、必需/默认属性、非法属性与非法值拒绝、端口宽度与几何位置（Splitter combined/end 宽度与偏移、Bit Extender out/in/ext、Transistor/Transmission Gate 双向端口等）。
   - 行为向量：通过真实映射电路 + Pin/Constant 驱动 + Probe 观察 + `Simulator` 收敛后的 4 态值（`0/1/X/E`），并对 Clock/POR 额外使用 `TimedSimulation` 逐时间步验证；同时直接调用组件节点/状态 API 覆盖门控、扩展模式、拆分分发等边界输入。
3. **共享向量规模与结果**
   - 共 89 条共享向量（其中 7 条为非法输入/越界等负向用例，两端均按预期抛错），逐行比较：
     - 87/89 条输出字面完全一致；
     - 其余 2 条为命名/表示差异，语义一致：`nc.alias`（Java 工厂名 `NoConnect` vs ArkTS `Do not connect`）与 `split.ports`（同一端口宽度/坐标集合的不同字符串格式）。
   - 归一化后两端一致率 89/89（100%），无崩溃、无未预期异常。

## 按器件结果（两端均通过，14/14）

| 器件 | 共享向量数 | Java | ArkTS | 覆盖内容 |
|---|---:|---|---|---|
| Power | 3 | 通过 | 通过 | 默认 1、宽度 4 全 1、非法属性拒绝（修复后 ArkTS 与 Java 一致） |
| Ground | 2 | 通过 | 通过 | 默认 0、宽度 4 全 0 |
| Do not connect | 3 | 通过 | 通过 | 单独悬空为 X、与驱动同网不覆盖驱动、`NoConnect` 别名端口宽度 |
| Transistor | 10 | 通过 | 通过 | P/N 型、导通/截止、双向导通、P 掩码 0→X、N 掩码 1→X、4 位掩码、未知栅极 E/X 行为 |
| Transmission Gate | 8 | 通过 | 通过 | gate0=0/gate1=1 双向导通、截止 X、00/11 非法组合 E、4 位透传、gate0/gate1 未知 E |
| Bit Extender | 12 | 通过 | 通过 | zero/one/sign/input 四种扩展、8→16 与 1→4、符号位 0/1、input 扩展位 0/1、8→4 截断、4→4、默认属性 sign 8→16、非法 type 拒绝 |
| Splitter | 12 | 通过 | 通过 | 默认分发、4 位→2×2 位宽度与位序、bit 属性自定义 none 映射、分支→合并反向路由、fanout=1、fanout>bits、非法 bit 拒绝、端口宽度/坐标、双端同时驱动冲突在合并端与分支端一致传播 |
| Pin | 7 | 通过 | 通过 | 输入默认/初始值、poke 修改位、输出引脚读回、tristate 默认值、behavior=pullup/pulldown（修复后 ArkTS 支持） |
| Probe | 2 | 通过 | 通过 | 显式宽度 4 读回；省略 width 时作为不限制宽度的探针读取 4 位总线（修复后 ArkTS 支持） |
| Tunnel | 4 | 通过 | 通过 | 同名标签（含首尾空白）合并、不同标签隔离、多驱动冲突 E、同标签宽度不一致拒绝 |
| Pull Resistor | 8 | 通过 | 通过 | pull=0/1/x 单独悬空、被驱动时保留驱动值（上拉遇 0、下拉遇 1）、上下拉同时存在冲突 E、4 位总线部分拉高、非法 pull 值拒绝 |
| Clock | 5 | 通过 | 通过 | 默认波形 0,1,0,1、自定义高低时长与相位公式、advance 返回值与状态、非法 highDuration 拒绝、映射后经 TimedSimulation 逐 tick 输出 |
| POR | 5 | 通过 | 通过 | 默认高→低在 2000ms 切换、lowtohigh 1s 切换、映射后 TimedSimulation 逐毫秒序列、PorHighDuration 越界拒绝、时间重置回 0 后恢复起始值（修复后两端一致） |
| Constant | 8 | 通过 | 通过 | 默认 1、width=4 默认全 1、十六进制、高位截断、0、负数、二进制、与 Ground 同网冲突 E |
| **合计** | **89** | **14/14** | **14/14** | 7 条负向拒绝用例两端均抛错 |

## 发现并修复的缺陷（含修复前后）

### 1. ArkTS 省略 width 的 Probe 被固定为 1 位，接多位数总线时报宽度冲突

- 位置：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`（`mapProbe`）。
- 问题：Java/上游将未声明 `width` 的 Probe 视为宽度不约束（`fixedWidth=0`），读取连接网络的实际宽度；ArkTS 之前默认创建 `width=1` 的固定端口，接 4 位网络直接抛 `Net width conflict`。
- 修复前：`probe.flexOn4` Java=`1011`，ArkTS=`ERR`（`port c0.0 has width 4 but port c1.0 (Probe "p") has width 1`）。
- 修复：`mapProbe` 判断是否存在 `width` 属性；缺失时端口使用 `width=0` + `flexibleWidth=true`（映射后端口宽度取所在 net 宽度），保留 `ProbeBinding` 默认宽度 1 作为未连接回退；同时补充 Probe 属性白名单与 facing 校验。
- 修复后：两端均为 `1011`；显式宽度 Probe 行为不变。

### 2. ArkTS 不支持 Pin 的 pullup/pulldown 行为及 pull 属性

- 位置：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`（`mapPin`）。
- 问题：Java 支持 Pin `behavior=simple/tristate/pullup/pulldown` 与旧式 `pull=up/down` 属性；ArkTS 对 `behavior=pullup/pulldown` 直接抛 “not supported”，且忽略 `pull` 属性、未校验 Pin 属性集合/facing，tristate 引脚忽略初始值。
- 修复前：`pin.pullup`/`pin.pulldown` Java=`0`，ArkTS=`ERR`；带未知属性/非法 facing 的 Pin 行为两端不一致。
- 修复：接受 `pullup`/`pulldown` 及 `pull=up/down`（在 ArkTS 现有布尔 Pin 状态下按非三态处理），统一按初始值初始化输入引脚（含 tristate），并补充 Pin 属性白名单与 facing 校验。
- 修复后：`pin.pullup`/`pin.pulldown` 两端均为 `0`；非法属性/类型两端均拒绝；其余 Pin 向量一致。

### 3. ArkTS Power/Ground/Constant 未校验未知属性与 facing

- 位置：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`（`mapConstantSource`）。
- 问题：Java 对 Power/Ground/Constant 拒绝未知属性并校验 facing；ArkTS 静默忽略任意未知属性及非法 facing。
- 修复前：`power.badattr` Java=`ERR`，ArkTS=`OK`。
- 修复：按器件分别校验属性白名单（Power/Ground：`facing,width`；Constant：`facing,width,value`），并按 Java 默认朝向校验 `facing`。
- 修复后：`power.badattr` 两端均 `ERR`；默认/宽度/数值向量保持不变。

### 4. Java Splitter 同一 bit 线程多驱动冲突未传播到合并端

- 位置：`android/app/src/main/java/com/logisim/evolution/mobile/core/CircSimulationMapper.java`（`orientSplitters`）。
- 问题：Splitter 本质是导线，同一 bit 线程上多个驱动（例如 combined 端 Pin=0 与分支端 Pin=1）应让合并端与分支端都得到冲突 `E`。Java 方向定向逻辑在单方向传播时只让分支端得到 `E`，合并端仍保留自身局部驱动值 `0`。
- 修复前：`split.conflictBoth` Java=`00,E`，ArkTS=`0E,E`（合并端 bit0 应为 `E`）；`split.conflictMulti` 同样不一致。
- 修复：在 `orientSplitters` 统计同一 bit-thread 连通分量内的驱动源数量；当源数量 > 1 时将该分量涉及的所有 splitter bit 方向设为双向（3），使各端都参与网络冲突合并，同时保持单源时原有的定向优化逻辑不变。
- 修复后：`split.conflictBoth` 两端均为 `0E,E`；`split.conflictMulti` 两端一致；单源/无冲突 splitter 向量（默认分发、自定义 bit 映射、分支→合并、fanout 边界等）结果不变。

### 5. Java POR 在仿真时间重置/回退后不恢复起始值

- 位置：`android/app/src/main/java/com/logisim/evolution/mobile/core/WiringStateComponents.java`（`PorState.tick`）。
- 问题：Java `PorState.tick(millis)` 只在到时时把 `active` 置 false，之后即使 `TimedSimulation.resetTime()` 将时间设回 0 也不会重新进入上电延时状态；ArkTS 的 POR 按已过时间重新计算触发状态，重置后会回到起始值。
- 修复前：`por.resetTime`（先 setTime(0,3000) 再 resetTime()）Java=`0,0`，ArkTS=`0,1`。
- 修复：`tick(millis)` 每次按 `millis - startMillis < durationMillis` 重新计算 `active`，保留 `trigger()`/`trigger(long)` 语义；单调向前计时行为完全不变。
- 修复后：两端均为 `0,1`；默认切换时刻（1999/2000ms）、lowtohigh 1s、映射 TimedSimulation 序列均保持一致。

## 两端差异、限制与未覆盖项

- **ArkTS Pin 三态未知值限制**：ArkTS `PinBinding` 状态为 `boolean[]`，没有 Java `MappingResult.setPin(id, Value)` 的 4 态（X/E）写入接口，因此 tristate 引脚的 X 输入以及 pullup/pulldown 对 X 位实际拉高/拉低的行为在 ArkTS 当前 API 下无法表达；本次修复使 pullup/pulldown 映射不再报错并对已知位行为与 Java 一致，但真正的 Z/上拉电阻语义仍受该 API 限制（已在报告中列明，未改动 PinBinding 公共接口）。
- **ArkTS 省略 width 的 Probe 内部状态**：修复后映射与 4 态网络读取（`readSimulatedProbe` / `TimedSimulation.output`）正确；但由于端口宽度在映射时未知，该探针不注册 net sink，`ProbeBinding.state/bit()/value()` 不会随多位网络更新。显式声明 `width` 的 Probe 不受影响。
- **命名/端口名平台差异（非功能缺陷，未改 API）**：Clock/POR 的 1 位输出在 Java `WiringStateComponents` 端口名称为 `out`，ArkTS 为 `output`（均按 upstreamIndex/索引映射，仿真接线一致）；`NoConnect` 别名在 Java 工厂定义 `componentName` 为 `NoConnect`，ArkTS 为 `Do not connect`；错误消息措辞不同但拒绝条件一致。
- **POR 直接 API 差异**：Java `PorState` 提供 `trigger()`/`trigger(long)`，`tick(millis)` 解释为绝对毫秒并带 `startMillis`；ArkTS `PorState` 提供 `reset()`，`tick` 参数语义为自启动以来的经过毫秒且无 `trigger` API。经 `TimedSimulation` 正向计时与 `resetTime()` 两条主路径的行为已对齐；直接调用 `trigger()` 的 Java 专属能力未在 ArkTS 提供。
- **属性校验强度差异**：本轮补齐了 Power/Ground/Constant、Pin、Probe 的属性白名单；Tunnel/Bit Extender/Splitter/Pull Resistor/时序器件原有校验已核对。仅验证了代表性/边界属性组合，未穷举所有上游属性别名与全部 64 位宽度组合。
- **Splitter 复杂拓扑**：已覆盖默认分发、自定义 bit 映射、none、fanout 边界、反向路由、多驱动冲突与带 Pull Resistor 的组合；多级 splitter 串联与跨多级反馈网络未逐一穷举。
- **未运行构建系统**：按要求未运行 Gradle/hvigor；Java 依赖核心子集在 JBR javac 下编译运行通过，ArkTS 核心经 TypeScript 转译后在 Node 下运行通过。临时测试程序与转译产物已从系统临时目录删除。
