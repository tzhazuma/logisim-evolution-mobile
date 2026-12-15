# 198 器件跨库统一语料与属性变体/端口几何一致性验收（Java / ArkTS）

日期：2026-12-16

## 范围与方法

本次验收针对 `shared/component-catalog.json` 的全部 198 个目录器件，在 Java（Android core）与 ArkTS（HarmonyOS core）两侧做统一的跨库语料映射、属性变体实例化、端口/图形几何元数据对比及基础求值对比，并修复发现的核心映射/器件缺陷。未修改 UI、构建文件，未运行 Gradle/hvigor，未提交或推送。

- **统一语料**：由同一份临时生成器从 `shared/component-catalog.json` 生成
  - 615 个单器件 `.circ` 变体（198 个默认属性实例 + 417 个属性变体），13 个库全覆盖；
  - 13 个“整库语料” `.circ` 工程（每个库一个电路，放入该库全部目录器件，共 198 个器件），用于映射 + `Simulator` 冒烟；
  - 属性变体覆盖：Wiring（Pin facing/width/type/behavior、Splitter fanout/incoming/facing/appear/spacing/bitmap、Bit Extender 类型、Constant、Pull、Tunnel、Clock/POR/Transistor/Transmission Gate/Do not connect）；Gates（inputs/width/facing/negate/size/xor/out、PLA 表）；Plexers（select/width/facing/size/selloc/disabled/enable/tristate）；Arithmetic（width/mode/shift/type/inputs）；FPArithmetic（18 器件 × fpwidth 16/64、8 位常量、mode/multiplymode/type/宽度转换）；Memory（width/trigger/startupunknown/classic/parallel/max/ongoal/seed/RAM/ROM 总线与控制属性）；I/O 与 Input/Output-Extra（输入/显示模式、朝向、矩阵规模、波特/缓冲区、NE555、PLA 等）；TTL（7400/7404/7474/74123/74381 的 `VccGndPorts` 与 label）；BFH、HDL-IP、TCL、Soc（label 与代表性模式属性）。
- **Java 侧**：使用 DevEco Studio 自带 JBR `javac` 编译非 Android 依赖的 `core` Java 源码（临时排除 `CircFileStore`/`ComponentFavoritesStore`/`ExternalToolService`/`LegacyCircMigrator`，并为 `CircXmlReader` 提供 `android.util.Xml` + `org.xmlpull.v1.XmlPullParserException` 的 kxml2 桌面 shim），在桌面 JVM 运行临时 harness：`CircXmlReader.read` → `CircSimulationMapper.map(project, circuit)` → 读取组件端口元数据与 `ComponentNode.evaluate` 结果；整库语料另运行 `new Simulator(...).simulate()`。
- **ArkTS 侧**：使用 DevEco Studio 自带 TypeScript 将 `harmony/entry/src/main/ets/core/*.ets`（88 个文件，严格转译 0 诊断）转译为 CommonJS，在 Node 下运行同构 harness：`CircXmlReader.read` → `CircSimulationMapper.mapProject(project, circuit)` → 读取 `MappedComponent`/`MappedPort`/`ComponentNode.evaluate` 结果；整库语料另运行 `new Simulator(nets, nodes).run()`。
- 端口对比口径：端口数量、端口方向、端口位宽、相对器件原点的 `(dx,dy)`（按多重集合做顺序无关比较），以及 `ComponentNode` 输入/输出位宽多重集合和顺序；求值对比对每个器件使用 3 组确定性输入模式（全 0、全 1、按端口/位交替）。`VccGndPorts` 变体在两侧都把末尾 GND/VCC 输入分别驱动为 0/1 以验证显式电源引脚路径。
- 临时 harness、生成器、转译产物均位于仓库外临时目录，验收结束后已删除。未执行上游常量几何对比（仓库内没有可直接引用的上游 `Bounds`/端口常量夹具）；几何一致性以两端映射元数据互比为据。

## 变体统计与映射结果

| 库 | 总变体 | 有效映射（两侧均成功） | 默认实例 | 有效属性变体 | 两侧共同拒绝（无效属性组合） |
|---|---:|---:|---:|---:|---:|
| Gates | 128 | 125 | 13 | 112 | 3 |
| Wiring | 70 | 70 | 14 | 56 | 0 |
| Plexers | 41 | 41 | 5 | 36 | 0 |
| Arithmetic | 43 | 43 | 13 | 30 | 0 |
| FPArithmetic | 70 | 67 | 18 | 49 | 3 |
| Memory | 57 | 52 | 11 | 41 | 5 |
| I/O | 57 | 55 | 17 | 38 | 2 |
| Input/Output-Extra | 24 | 23 | 8 | 15 | 1 |
| TTL | 95 | 95 | 85 | 10 | 0 |
| BFH-Praktika | 3 | 3 | 2 | 1 | 0 |
| HDL-IP | 4 | 4 | 2 | 2 | 0 |
| TCL | 4 | 4 | 2 | 2 | 0 |
| Soc | 19 | 19 | 8 | 11 | 0 |
| **合计** | **615** | **601** | **198** | **403** | **14** |

- 198/198 默认器件实例在 Java 与 ArkTS 两侧全部映射成功；403 个有效属性变体两侧全部映射成功；0 个单侧失败（修复后）。
- 14 个共同拒绝项为测试语料中刻意构造的非法/不支持属性值（如 NOT `out=0z`、Buffer `size`、`multiplymode=fma`、`mode=ln`、`trigger=low`、`max=f`、`size=small`、`c1=0.001` 等），两侧均给出明确校验错误，不作为映射失败。

### 整库语料映射 + 仿真冒烟

每个库一个电路、合计 198 个目录器件，两侧 `Simulator` 冒烟结果：

- **12/13 库完全一致**（Gates 13c/36n/36p、Wiring 14c/22n/22p、Plexers 5c/27n/27p、Arithmetic 13c/50n/50p、FPArithmetic 18c/70n/70p、Memory 11c/84n/84p、Input/Output-Extra 8c/22n/22p、TTL 85c/1146n/1146p、BFH 2c/12n/12p、HDL-IP 2c/7n/7p、TCL 2c/46n/46p、Soc 8c/31n/32p）；组件数、网络数、端口数、仿真值数全部一致，无崩溃。
- **I/O**：两侧映射均为 17 组件 / 81 端口；Java `Simulator.simulate()` 因 `Reptar Local Bus` 缺少 `ReptarLocalBusAdapter` 抛出已知平台服务异常（映射本身成功），ArkTS 在无适配器时按设计输出未知值并完成仿真。这是既有已知差异，不是本轮回归。

## 端口/几何与基础求值一致性结果（修复后）

- **端口/几何一致性：601/601（100%）**。所有有效变体两侧组件数、端口数、每个端口的位宽与相对坐标 `(dx,dy)` 多重集合、`ComponentNode` 输入/输出位宽多重集合完全一致；未发现坐标、位宽、端口数量类几何缺陷。
- **基础求值逐项完全一致：551/601**。其余 50 项差异均已分类，见下方“已知差异/限制”；其中绝大多数为平台 API 表示/顺序差异或时间/适配器相关，不是本轮引入的回归。
- **方向表示差异（26 项：Wiring 22 + TTL 4）**：几何与位宽一致，但双向/INOUT 端口的布尔方向字段编码不同——Java `PortPlacement.input=false`（作为驱动侧记录）而 ArkTS `MappedPort.isOutput=false`；涉及 Splitter、Transistor、Transmission Gate、Pull Resistor、Do not connect 以及 TTL 7447/74245/74299/74640 的 INOUT 引脚。属于既有平台 API 编码差异，为避免破坏公开 API 未改动。
- **端口顺序差异（14 项）**：端口集合与坐标/位宽一致，但 `ComponentNode` 输入或输出顺序数组不同——TTY、Buzzer 的输入定义顺序；Splitter/TTL 等双向端口节点索引布局；以及 Do not connect/Pull Resistor 的内部节点端口集合（见下）。均已在两侧映射器内自洽（网络端点按各自定义的端口索引连接），列为已知 API 顺序差异。

按库求值完全一致数（其余见下方差异分类）：

| 库 | 有效变体 | 几何/位宽一致 | 求值逐项一致 | 说明 |
|---|---:|---:|---:|---|
| Gates | 125 | 125 | 125 | — |
| Wiring | 70 | 70 | 53 | Splitter 孤立求值、Pull/Do not connect 内部节点表示 |
| Plexers | 41 | 41 | 41 | — |
| Arithmetic | 43 | 43 | 40 | Minimum and Maximum 输出顺序 |
| FPArithmetic | 67 | 67 | 46 | NaN 符号/负载编码差异 |
| Memory | 52 | 52 | 49 | Random Generator 默认 seed=0 墙钟种子 |
| I/O | 55 | 55 | 51 | Reptar 适配器、Real-Time Clock 墙钟 |
| Input/Output-Extra | 23 | 23 | 23 | —（修复 PLA 后一致） |
| TTL | 95 | 95 | 95 | —（含 VccGndPorts 正确供电） |
| BFH-Praktika | 3 | 3 | 1 | Binary to BCD 输出顺序/命名 |
| HDL-IP | 4 | 4 | 4 | — |
| TCL | 4 | 4 | 4 | — |
| Soc | 19 | 19 | 19 | —（修复 JTAG UART 时钟跟踪后一致） |

## 发现并修复的真实缺陷

1. **ArkTS 映射器未按工程库表解析数字库 ID，且 `Input/Output-Extra` 的 PLA 被误映射为简单 PLA（Gates 版）**
   - 文件：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`
   - 修复前：`mapProject` 直接调用 `mapCircuit`，`MappedComponent.lib` 保留原始数字 ID（`"0"`…`"12"`），Java 侧为规范库名；且 `mapComponent` 只凭 `isAdvancedPla(attributes)` 判断高级 PLA，默认属性（无 `inputs/outputs/and/...`）的 `Input/Output-Extra / PLA` 被错误映射成 2 输入 2 输出简单 PLA（端口 2 个、坐标 `(0,0)/(50,0)`），与 Java 侧 4 输入 + `cs` + 4 输出高级 PLA（端口 3 个、坐标 `(0,0)/(30,30)/(60,0)`）不一致。
   - 修复：`mapProject` 根据 `project.libraries` 的 `desc` 解析规范库名，对组件做浅拷贝后交给 `mapCircuit`（不修改调用方工程对象，公开 `mapCircuit` API 不变）；`PLA` 在 `Input/Output-Extra` 库中优先按高级 PLA 映射；`mapCircuit` 直接以规范库名调用时同样生效。
   - 验证：修复后两侧 `lib` 元数据 601/601 一致（修复前全部 570 个已映射项均为数字 ID 与规范名不一致）；`Input/Output-Extra / PLA` 默认与属性变体几何/求值/端口数均与 Java 一致；整库 Input/Output-Extra 端口数从 21（仅 ArkTS）变为 22，两侧均为 8c/22n/22p。

2. **Java Shift Register 在 `parallel=false` 时暴露幽灵 `stageOut0..N-2` 输出**
   - 文件：`android/app/src/main/java/com/logisim/evolution/mobile/core/MemoryComponents.java`
   - 修复前：`ComponentNode` 输出列表与求值结果在非并行模式下仍添加 `stageOut0..2`（4 个输出），但端口定义只有 `out`；ArkTS 与上游非并行模式只有 1 个输出 `out`。
   - 修复：仅在 `parallel=true` 时添加/返回 `stageOut` 输出。修复后 `Shift Register#parallel-false` 节点输出数与求值结果与 ArkTS 完全一致。

3. **ArkTS 内存器件属性白名单缺失 `startupunknown`，导致合法 `.circ` 属性被拒绝**
   - 文件：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`
   - 修复前：D/T/J-K/S-R Flip-Flop、Register、Counter、Shift Register、RAM/ROM/Dual Port RAM 的 `memoryAttributeNames` 未包含 `startupunknown`（Java 与器件工厂/文档支持），对应变体在 ArkTS 报 `unknown attribute "startupunknown"`。
   - 修复：将 `startupunknown` 加入上述内存器件的白名单（保留原有 `startunknown`/`memstartunknown` 别名）。修复后相关变体两侧一致通过。

4. **ArkTS I/O 与显示器件白名单与尺寸别名校验比 Java 严格**
   - 文件：`harmony/entry/src/main/ets/core/CircSimulationMapper.ets`
   - 修复前：`7-Segment Display` 缺少 `input`（总线模式）和 `facing`，`Hex Digit Display` 缺少 `facing`，`Clock` 和 `Do not connect` 缺少 `facing`；`size` 只接受数字，Java 还接受 `narrow`/`normal`/`wide` 名称别名。
   - 修复：补齐白名单并在 `readGateSize`/`readNotSize`/`readPlexerSize` 中支持对应名称别名（保持原有数字取值与报错语义）。修复后相关 20+ 变体两侧一致通过。

5. **ArkTS Transistor 类型别名校验过严**
   - 文件：`harmony/entry/src/main/ets/core/WiringStateComponents.ets`
   - 修复前：仅接受 `p`/`n`，Java 还接受 `pmos`/`ptype`/`nmos`/`ntype`；`Transistor#nmos` 在 ArkTS 失败而 Java 映射成功。
   - 修复：接受与 Java 一致的别名并归一化为 `p`/`n`。修复后该变体两侧几何/求值一致。

6. **ArkTS JTAG UART 在复位期间未更新时钟跟踪，复位释放时产生虚假时钟沿**
   - 文件：`harmony/entry/src/main/ets/core/SocComponents.ets`
   - 修复前：`evaluate` 中复位为高时跳过时钟分支且不更新 `lastClock`，若复位期间时钟已拉高，则复位释放后的首次求值被误判为上升沿并置位 `readEnable`；Java 侧在复位分支仍更新 `lastClock`，同一输入序列下无虚假沿。表现为 `JTAG UART` 默认/label/writefifo32 变体第 2 组输入求值 `readEnable` 不一致。
   - 修复：复位为高时同样执行 `lastClock = curClock`，与 Java 保持一致。修复后 JTAG UART 全部变体求值逐项一致。

修复前旧语料首轮为 570/625 变体双端映射成功（含较多测试语料本身非法值）；清理语料并修复上述缺陷后为 **601/615 双端映射成功、14 项双方明确拒绝、0 项单侧失败**，601/601 端口几何一致，551/601 求值逐项一致。

## 已知平台 API 差异与未修复项（按要求不破坏现有 API）

- **MinMax 输出顺序（3 项）**：两侧端口名与坐标一致（`min` 在 `(0,-10)`、`max` 在 `(0,10)`），但 `ComponentNode` 输出顺序不同：Java 为 `[min, max]`，ArkTS 为 `[max, min]`。各自映射器按自身节点顺序接线，功能一致，仅直接 `evaluate` 的数组顺序不同；为避免破坏现有调用方未调整。
- **Binary to BCD 输出顺序与命名（2 项）**：两侧端口坐标与位宽一致（`x=0/60/120`，4 位输出），但 Java 端口名为 `bcd1/bcd10/bcd100`、输出索引从高位到低位，ArkTS 端口名为 `1/10/100`、输出索引从低位到高位；语义一致，仅顺序/命名 API 差异。
- **TTL `VccGndPorts` 求值语义**：两侧端口集合、坐标、位宽一致；ArkTS 在显式 VCC/GND 输入不为 `1/0` 时强制输出未知，Java 同样实现该检查。通用 3 组输入模式未专门驱动电源时会得到全 X，本轮在 harness 中按真实电源约束驱动后 95/95 TTL 变体求值一致。
- **Wiring 内部节点表示差异**：`Pull Resistor` 在 Java 节点中保留一个双向输入/输出端口并直接求值，ArkTS 以空节点 + `PullKind`/`PulledNet` 实现；`Do not connect` Java 节点多一个不驱动态（`evaluate` 返回空 map）的输出针，ArkTS 节点仅一个输入针。映射端口坐标/宽度一致，仿真通过网络侧处理；保留现有内部节点 API 未改动。
- **Splitter 孤立节点直接求值（10 项）**：真实电路经 `Simulator` 的 SplitterNet/PulledNet 路径在两端口语料中已验证一致；但直接对未连线的孤立 Splitter `ComponentNode.evaluate` 时，Java 节点使用映射阶段按网络方向实时定向的 `bitDirections`（孤立时无力向 → 全 X），ArkTS 直接返回按输入组合的分支结果；属内部求值器语义差异，不影响连线电路。
- **浮点 NaN 符号/负载编码（21 项）**：如 32 位全 1 输入（NaN）经 Divider/Exponentiator/Logarithm/MinMax 等运算后，Java 可能保留/传播输入 NaN 符号位或全 1 形态，ArkTS 输出规范 NaN（如 `0x7FC00000`；16 位全 1 NaN 路径亦存在位型差异）。该差异已在 `docs/device-acceptance-floating-point-arkts.md` 记录为“NaN 负载/符号位并非在所有路径保证与 Java 逐位一致”的既有已知限制；本轮未改动浮点核心。
- **墙钟输入（6 项）**：`Random Generator` 默认 `seed=0` 时两侧使用各自系统时间生成种子（Java `System.currentTimeMillis()` / ArkTS `Date.now()`，且时刻不同），`seed=42` 变体两侧一致；`Real-Time Clock` 直接读取当前系统时间，运行时刻不同导致输出位不同。属预期非确定性，不作为缺陷。
- **Reptar Local Bus（1 项）**：Java 在无适配器时求值/仿真抛出 `Reptar Local Bus simulation requires a ReptarLocalBusAdapter`，ArkTS 无适配器时输出未知值；为既有平台服务适配差异，见 `docs/device-acceptance-java.md`。
- **其余 14 个双方拒绝的无效变体**：测试语料中的非法属性值，不应映射成功。

## 结论与边界

- 198 个目录器件在两侧统一 `.circ` 解析、库解析、映射、端口/几何元数据与基础求值上达到 **601/601 有效变体端口几何/宽度一致**，**198/198 默认器件整库映射+仿真冒烟（除已知 Reptar 适配器平台异常）通过**。
- 本轮修复 6 类真实核心缺陷：ArkTS 库表/高级 PLA 映射、Java Shift Register 幽灵输出、ArkTS 内存/显示/朝向/尺寸校验白名单、ArkTS Transistor 别名、ArkTS JTAG UART 复位时钟跟踪。
- 未覆盖：上游常量级几何比对（仓库无上游常量夹具）、8/16 位浮点全变体的 NaN 位型一致性、时间/平台服务类器件在真实设备上的交互验证、UI 与构建系统回归（本轮按约束未运行 Gradle/hvigor）。
- 本轮修改文件：
  - `harmony/entry/src/main/ets/core/CircSimulationMapper.ets`
  - `harmony/entry/src/main/ets/core/SocComponents.ets`
  - `harmony/entry/src/main/ets/core/WiringStateComponents.ets`
  - `android/app/src/main/java/com/logisim/evolution/mobile/core/MemoryComponents.java`
  - 新增本报告 `docs/device-acceptance-unified-corpus.md`
- 临时 harness 与转译/编译产物已从仓库外临时目录删除。
