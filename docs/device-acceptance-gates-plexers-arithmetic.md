# Gates / Plexers / Arithmetic 器件无头行为验收记录（Java 与 ArkTS）

日期：2026-12-16

## 验收范围与方法

- 范围：3 个库共 31 个目录器件（与 `android/.../assets/component-catalog.json`、`harmony/.../rawfile/component-catalog.json` 完全一致）：
  - Gates（13）：NOT Gate、Buffer、AND Gate、OR Gate、NAND Gate、NOR Gate、XOR Gate、XNOR Gate、Odd Parity、Even Parity、Controlled Buffer、Controlled Inverter、PLA。
  - Plexers（5）：Multiplexer、Demultiplexer、Decoder、Priority Encoder、Bit Selector。
  - Arithmetic（13）：Adder、Subtractor、Multiplier、Divider、Negator、Exponentiator、Square Root、Absolute、Comparator、Minimum and Maximum、Shifter、Bit Adder、Bit Finder。
- Java 侧：在仓库外临时目录，用 DevEco Studio 自带 JBR `javac` 针对 `android-36/android.jar` 编译核心类与验收程序，在桌面 JVM 运行。
- ArkTS 侧：将 `harmony/.../core/*.ets` 复制为 `.ts` 并用 DevEco TypeScript（`tsc --strict`）转译为 CommonJS 后由 Node 运行；另用同一 TypeScript 的 `transpileModule` 生成全套核心 JS，直接调用 `CircSimulationMapper.mapCircuit` 验证映射与端口几何。
- 共享向量：两侧使用完全相同的输入向量和测试 ID，输出按规范四位字符串（MSB 在前，`0/1/X/E`）逐项比对。
- 临时源码、转译产物与输出均在验收后删除；未运行 Gradle / hvigor，未提交或推送。

## 结果汇总

| 验收项 | Java | ArkTS（修复前） | ArkTS（修复后） |
|---|---:|---:|---:|
| 组件工厂共享行为向量 | 1553/1553 通过 | 1553/1553 通过 | 1553/1553 通过 |
| 31 器件映射与端口几何（方向/位宽/坐标） | 31/31 通过 | 31/31 通过 | 31/31 通过 |
| Plexer 映射行为（enable/tristate/unknown 共 13 例） | 13/13 通过 | 7/13（6 失败） | 13/13 通过 |

按库统计共享行为向量：

| 库 | 向量数 | Java 通过/失败 | ArkTS 通过/失败 |
|---|---:|---:|---:|
| Gates | 466 | 466 / 0 | 466 / 0 |
| Plexers | 134 | 134 / 0 | 134 / 0 |
| Arithmetic | 953 | 953 / 0 | 953 / 0 |
| **合计** | **1553** | **1553 / 0** | **1553 / 0** |

## 分器件覆盖与计数

| 库 | 器件 | 向量数 | 覆盖要点 | 结果（Java / ArkTS） |
|---|---|---:|---|---|
| Gates | NOT Gate | 10 | 1/4 位，含 X/E | 通过 / 通过 |
| Gates | Buffer | 6 | 4 位，含 X/E | 通过 / 通过 |
| Gates | AND Gate | 66 | 2/3/4 输入 × 1/4 位，含 X/E、negate 输入 | 通过 / 通过 |
| Gates | OR Gate | 33 | 2/3/4 输入 × 1/4 位，含 X/E | 通过 / 通过 |
| Gates | XOR Gate | 66 | 奇偶校验模式与逐位取反 | 通过 / 通过 |
| Gates | NAND Gate | 33 | 多输入、X/E | 通过 / 通过 |
| Gates | NOR Gate | 33 | 多输入、X/E | 通过 / 通过 |
| Gates | XNOR Gate | 99 | “恰一取反”与 odd 模式（含输入取反） | 通过 / 通过 |
| Gates | Odd Parity | 33 | 多输入异或折叠、取反输入 | 通过 / 通过 |
| Gates | Even Parity | 33 | 多输入偶校验 | 通过 / 通过 |
| Gates | Controlled Buffer | 24 | 4 位，control=0/1/X/E | 通过 / 通过 |
| Gates | Controlled Inverter | 24 | 4 位，control=0/1/X/E | 通过 / 通过 |
| Gates | PLA | 6 | 2 输入 2 输出表（含 x 无关项、优先行、无匹配、未知输入） | 通过 / 通过 |
| Plexers | Multiplexer | 16 | 2/4 路，全选择值与 X/E 选择；映射 enable/disabled 另测 | 通过 / 通过 |
| Plexers | Demultiplexer | 10 | 2/4 路，全选择值与 X/E 选择；映射 tristate/enable 另测 | 通过 / 通过 |
| Plexers | Decoder | 10 | 2/4 输出，全选择值与 X/E 选择；映射 enable/tristate 另测 | 通过 / 通过 |
| Plexers | Priority Encoder | 64 | select 宽度 1/2/3，disabled=0/Z，全/单/多输入、en=0/X/E、X 数据 | 通过 / 通过 |
| Plexers | Bit Selector | 34 | (8,1)(8,2)(8,3)(5,2)(4,4)(1,1) 数据/组宽，越界与 X/E 选择 | 通过 / 通过 |
| Arithmetic | Adder | 97 | 1/4 位值网格，含 X/E（ArkTS 取全加器低位和） | 通过 / 通过 |
| Arithmetic | Subtractor | 97 | 1/4 位值网格，含 X/E（ArkTS 取全减器低位差） | 通过 / 通过 |
| Arithmetic | Multiplier | 60 | unsigned / twosComplement / signedUnsigned，4 位 | 通过 / 通过 |
| Arithmetic | Divider | 104 | unsigned / twosComplement，余数与 upper 扩展输入（含 upper 全 X） | 通过 / 通过 |
| Arithmetic | Negator | 13 | 4 位值网格 + 1 位 X/E | 通过 / 通过 |
| Arithmetic | Exponentiator | 60 | unsigned / twosComplement，低位与高位输出 | 通过 / 通过 |
| Arithmetic | Square Root | 28 | 4 位低位与 upper 组合 | 通过 / 通过 |
| Arithmetic | Absolute | 7 | 正/负/最小值，overflow 标志 | 通过 / 通过 |
| Arithmetic | Comparator | 50 | unsigned / twosComplement，gt/eq/lt | 通过 / 通过 |
| Arithmetic | Minimum and Maximum | 72 | unsigned / twosComplement，min/max | 通过 / 通过 |
| Arithmetic | Shifter | 320 | ll/lr/ar/rl/rr × 4/5/8 位，多比特移位量（含 ≥ 宽度） | 通过 / 通过 |
| Arithmetic | Bit Adder | 17 | 1/2/3/4 输入、4 位；1 位 2/3 输入穷举 | 通过 / 通过 |
| Arithmetic | Bit Finder | 28 | low1/high1/low0/high0，含 X/E 与无匹配 | 通过 / 通过 |

### 映射端口几何核对

31 个器件在两侧默认属性下均成功映射，端口集合（方向、位宽、相对坐标）完全一致；各器件端口数与位宽均符合工厂定义，例如 Priority Encoder 默认 3 位选择 → 8 个数据输入 + en + out/en_out/gs，Bit Selector 默认 8/1 → 8 位数据 + 3 位选择 + 1 位输出，Shifter 8 位 → 3 位移位量输入。

## 发现并修复的缺陷

全部真实缺陷位于 ArkTS 映射器 `harmony/entry/src/main/ets/core/CircSimulationMapper.ets`；Java 核心及 ArkTS `StandardComponents.ets`、`PlexerComponents.ets`、`ArithmeticComponents.ets`、`StandardComponents.ets`、`Plexers.ets`、`Arithmetic.ets` 的 1553 个共享行为向量均未发现行为差异或错误。

1. **带 enable 的 Multiplexer / Demultiplexer 在零填充模式下抛出异常**
   - 位置：`CircSimulationMapper.ets` 的 `EnabledMuxEvaluator` / `EnabledDemuxEvaluator`。
   - 现象：`Value.known(width, [])` 被用于生成零值，但 `Value.known` 要求布尔数组长度严格等于 `width`，导致 Multiplexer（`enable=true, disabled=0` 且被禁用）以及 Demultiplexer（`tristate=false` 的默认路径、禁用或未选中输出）抛出 `Expected N boolean bits, got 0`，映射后的组件无法求值。
   - 修复：新增 `zeroValue(width)` 生成正确长度的全零 `Value`，替换上述三处空数组调用。

2. **Multiplexer 未启用 enable 时未知选择线输出 E 而非 X**
   - 现象：无 enable 的 Multiplexer 在 `sel` 含 X 时应输出同宽全 X（与 Java `muxNode` 一致），ArkTS 走 `StandardComponents.mux` 返回全 E。
   - 修复：映射器改用 `PlainMuxEvaluator`，按 Java 语义区分 E（输出全 E）与 X（输出全 X）。

3. **Demultiplexer 未启用 enable 时忽略 tristate 且 X 选择线输出全 E**
   - 现象：`tristate=true`、无 enable 时未选中输出应为全 X，ArkTS 返回全 0；`sel` 为 X 时未选中/全部输出应为全 X，ArkTS 返回全 E。
   - 修复：映射器改用 `PlainDemuxEvaluator`，按 Java 语义处理 tristate 填充及 X/E 选择线。

4. **Decoder 未启用 enable 时忽略 tristate 且 X 选择线输出全 E**
   - 现象：`tristate=true`、无 enable 时未选中输出应为 X；`sel` 为 X 时全部输出应为 X，ArkTS 返回 0 / E。
   - 修复：映射器改用 `PlainDecoderEvaluator`，按 Java 语义处理 tristate 填充及 X/E 选择线。

### 修复前后对比

- 组件工厂共享行为向量：Java 1553/1553，ArkTS 修复前后均 1553/1553（无回归）。
- Plexer 映射行为 13 例：修复前 7 通过 / 6 失败；修复后 13/13 通过，与 Java 结果逐项一致。
- 31 器件映射与端口几何：修复前后均 31/31，端口集合一致。

## 限制与边界

- 共享行为向量主要由组件工厂 API 直接驱动，覆盖四态取值、各模式与边界；映射级行为验证集中在 Plexers 的 enable/tristate/unknown 路径以及 31 个器件的映射与端口几何，未对 Gates/Arithmetic 的每个器件再构造独立电路做映射级行为向量（映射层已检查接线与工厂输出一致）。
- Adder/Subtractor 在 ArkTS 工厂采用三位全加/全减器（含进位/借位输入输出），与 Java 简化工厂（两输入单输出）API 形状不同；共享向量比较其低位和/差结果，进位输出另由映射端口核对覆盖。
- 未做 64 位全值域枚举/随机差分；Shifter 覆盖到 8 位与 5 位越界移位量，算术覆盖 1/4/8 位代表性值；Divider 未验证除零特殊语义（两侧实现一致，沿用项目既有将零除数视为 1 的行为）。
- 仅在桌面 JVM/Node 上验证转译后的核心代码，未在真实 Android/HarmonyOS 设备运行；未运行 Gradle/hvigor 构建。

## 改动文件

- `harmony/entry/src/main/ets/core/CircSimulationMapper.ets`：修复 Plexer 映射求值器（zeroValue、PlainMux/Demux/DecoderEvaluator），API/端口定义不变。
- `docs/device-acceptance-gates-plexers-arithmetic.md`：本验收记录。
