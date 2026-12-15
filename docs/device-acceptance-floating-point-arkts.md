# ArkTS / HarmonyOS 核心浮点器件验收记录

日期：2026-12-16

## 验收范围与方法

- 对象：`harmony/entry/src/main/ets/core/FloatingPoint.ets`、`FloatingPointComponents.ets`，以及目录映射 `CircSimulationMapper.ets` 中 18 个 `FPArithmetic` 器件的工厂接线（只读核对，无需修改）。
- 方法：在仓库外临时目录复制 `Value.ets`、`ComponentNode.ets`、`FloatingPoint.ets`、`FloatingPointComponents.ets` 并改后缀为 `.ts`，使用 DevEco Studio 自带 TypeScript 6.0.3 转译（`--strict`）后在 Node v26.12.1 下运行独立验收程序；程序内用独立的 BigInt 精确舍入参考实现（不复用被测实现的编码/舍入辅助函数）计算期望位型与数值，对 18 个器件逐一调用 `createFloatingPointComponent(...).node.evaluate(...)`。测试结束后已删除全部临时文件。
- 判定基准：IEEE 754 / 上游 1-4-3 MiniFloat 与 binary16 编码语义、仓库 Android Java 参考实现（`android/.../core/FloatingPoint*.java`）及器件属性/位宽约定。
- 计数口径：一个断言为一项，共 872 项断言。

## 总体结果

| 阶段 | 通过 | 失败 | 总数 |
|---|---:|---:|---:|
| 修复前 | 868 | 4 | 872 |
| 修复后 | 872 | 0 | 872 |

修复前 4 项失败均为同一类真实缺陷：`Floating Point Negator` 与 `Floating Point Absolute` 通过宿主算术重新编码结果，导致 NaN 符号/负载丢失（见“已修复缺陷”）。其余 868 项（含全部 18 个器件及核心格式/编码/转换/舍入/特殊值/非法位宽检查）在修复前即已通过。

## 测试矩阵与结果

### 1. 核心格式与编码（189 项断言，全部通过）

| 范围 | 覆盖内容 | 结果 |
|---|---|---:|
| 位宽合法性 | 接受 8/16/32/64；`isValidWidth`、`fromNumber`、`fromBits`、`classify`、`convert`、异宽运算对非法/不匹配宽度抛错 | 通过 |
| 编码/解码 | 4 种位宽的 0、-0、±1、2.5、-3.75、0.125、127、-255 等数值与独立参考逐位一致 | 通过 |
| 特殊值与分类 | 4 种位宽的 ±0、次正规数、最小正规数、±Infinity、NaN 的 `classify`/`toNumber`/`isNegative` | 通过 |
| 舍入 | 8/16 位偶数舍入平局、最小次正规数平局、binary16 65519/65520 溢出边界、8 位 1.0625/1.1875/2.375 平局、次正规进位等 | 通过 |
| 随机差分 | 8/16 位各 1000 组随机 float32 编码 + 随机位型解码；32/64 位各 300 组随机位型解码及非 NaN 往返 | 通过 |
| 核心 API | `add` 未定义操作数全 E、`compare` NaN 无序与 +0 == -0、`negate`/`abs` 对 -0 与 NaN 符号的处理 | 通过 |

### 2. 18 个器件验收

| 器件 | 覆盖位宽/模式与行为 | 结果 |
|---|---|---:|
| Floating Point Constant | 8/16/32/64；小数、负数、`inf`/`-infinity`/`NaN`、默认值（32 位 0）、非法值与非法位宽抛错、64 位 0.1 精确位型 | 通过（9/9） |
| Floating Point Adder | 8/16/32/64 加减样本网格；+Inf + -Inf -> NaN、+0 + -0 -> +0、8 位 3+4；未定义输入 -> known NaN + err=1 | 通过（各宽度及特例共 11/11） |
| Floating Point Subtractor | 8/16/32/64 样本网格；NaN 传播、8 位 1-0.5；未定义输入行为 | 通过（7/7） |
| Floating Point Multiplier | 8/16/32/64 乘法样本；0*Inf -> NaN、16 位 -2*3；`fusedMultiplyAdd` 32 位精确性、未定义输入、非法 `multiplyMode` 抛错 | 通过（9/9） |
| Floating Point Divider | 8/16/32/64 商样本；IEEE 余数（5 rem 2、2.5 rem 1、-5 rem 2、3 rem 2、1 rem 2、8/16 位样本）；±1/0 得 ±Inf 且 err=1（因余数 NaN）、0/0 -> NaN、1/Inf -> 0、1 rem 0 -> NaN；非法输入行为 | 通过（20/20） |
| Floating Point Negator | 8/16/32/64 ±1、±0 符号翻转；NaN 符号位翻转（8 位 0x7c↔0xfc、16 位 0x7e00↔0xfe00、32 位 0x7fc00000↔0xffc00000）；未定义输入 | 通过（21/21，本次修复） |
| Floating Point Exponentiator | `arb` 2^3=8、4^0.5=2、`exp(1)`、16 位 `expm1(0)`、非法 `mode` 抛错 | 通过（7/7） |
| Floating Point Logarithm | `logxy` log₂8=3、`log`、`log10` 100=2、`log1p(0)`、ln(-1) -> NaN+err=1 | 通过（6/6） |
| Floating Point Square Root | 8/16/32/64 sqrt(4)=2、sqrt(2)、sqrt(-1) -> NaN+err=1 | 通过（17/17） |
| Floating Point Absolute | 8/16/32/64 abs(-1)=1、abs(-0)=+0；负 NaN 清符号并保留负载（32 位 0xffc01234 -> 0x7fc01234、16 位 0xfe01 -> 0x7e01）；未定义输入 | 通过（14/14，本次修复） |
| Floating Point Comparator | 8/16/32/64 的 >、=、<、+0 == -0、NaN 无序 err=1 | 通过（20/20） |
| Floating Point Minimum and Maximum | 8/16/32/64 min/max 数值与 NaN 传播 err=1 | 通过（16/16） |
| Floating Point Round | 32 位 `ceil`/`floor`/`round`/`rint`/`truncate` 含负数与半值平局；16 位 ceil/rint、8 位 truncate；NaN+err=1；非法 mode 抛错 | 通过（40/40） |
| Floating Point Trigonometry | 64 位 `trig` sin/tan/cos(π/6)、32 位 `arc` asin/atan/acos(0)、asin(2) NaN+err=1、64 位 `hyp` sinh/tanh/cosh(1) | 通过（11/11） |
| Floating Point Classificator | 8/16/32/64 的 ±0/±次正规/±正规/±Inf/±NaN 六个输出的全组合；未定义输入按既有约定输出 negative=1、nan=1、其余 0 | 通过（51/51） |
| Floating Point Converter | 4×4 共 16 种输入/输出位宽组合的多数值转换；Inf、NaN err=1、1000 由 32 位转 8 位溢出为 Inf、正负极小值下溢为 ±0；非法 `fpwidthin`/`fpwidthout` 抛错 | 通过（26/26） |
| Floating Point to Integer | 输入 8/16/32/64 × 输出 1/4/8/16/32/64 位 × 5 种模式（ceil/floor/round/rint/truncate）数值网格；NaN -> 0 err=1、±Inf -> Long.MAX/MIN、非法输入/输出位宽抛错 | 通过（129/129） |
| Integer to Floating Point | `twosComplement`/`unsigned` × 输入位宽 1/4/8/16/24/31/32/33/53/63/64 × 输出 8/16/32/64 位；-1、INT_MIN、uint32 最大值、uint64 最大值、16 位 2051 舍入等定点用例；未定义输入 err=1、非法 `width`/`fpwidth`/`mode` 抛错 | 通过（98/98） |

### 3. 工厂与接线（171 项断言，全部通过）

| 范围 | 覆盖内容 | 结果 |
|---|---|---:|
| 18 个器件实例化 | 全部 18 个名称可创建且输出端口/端口计数正常；未知名称抛错 | 通过 |
| 合法位宽 | 除 Converter/to-Integer/Int-to-FP 外每个器件均接受 8/16/32/64 | 通过 |
| 非法位宽 | 每个支持 `fpwidth` 的器件均拒绝 0/7/24/33/65/128 | 通过 |
| 属性别名 | Constant 的 `width` 回退别名（16 位）可用 | 通过 |
| 未定义输入约定 | Adder/Subtractor/Multiplier/Divider/Negator/SquareRoot/Absolute/Round/Converter 对 X/E 输入输出 known NaN 且 err=1 | 通过 |

`CircSimulationMapper.mapFloatingPoint` 已核对：白名单允许 `fpwidth/value/multiplymode/mode/type/fpwidthin/fpwidthout/width/label/labelfont`，将 `multiplymode` 规范为 `multiplyMode`，并映射 18 个上游名称及短名称；未发现需要修改的接线缺陷，故本次未改动该文件。

## 已修复缺陷

修复文件：`harmony/entry/src/main/ets/core/FloatingPointComponents.ets`（API 与端口保持稳定）。

1. **Floating Point Negator 丢失 NaN 符号/负载**
   - 修复前：`NegatorEvaluator` 用 `a = toDouble; result = a * -1; fromNumber(...)`，NaN 经宿主算术再编码后丢失符号位与负载；8 位 0x7c 取反得到 0x7c（应为 0xfc），16 位 0x7e00 得到 0x7e00（应为 0xfe00），32 位 0x7fc00000 得到 0x7fc00000（应为 0xffc00000）。
   - 修复：对完全定义输入改用核心 `FloatingPoint.negate(value)` 直接翻转符号位；未定义输入继续保持既有“known NaN + err=1”行为，err 由 `FloatingPoint.isNaN(result)` 给出。
2. **Floating Point Absolute 丢失 NaN 负载**
   - 修复前：`AbsoluteEvaluator` 用 `Math.abs` 后经宿主数值重编码，16 位负 NaN 0xfe01 的绝对值变为 0x7e00（负载位丢失），32 位负载同样被规范化。
   - 修复：对完全定义输入改用核心 `FloatingPoint.abs(value)` 清除符号位并保留其余位；未定义输入行为保持不变。

回归结果：修复前 868/872（4 项失败），修复后 872/872（全部通过）。

## 精确支持范围与已知限制

### 支持的格式与位宽

- 8 位：上游 1-4-3 MiniFloat（1 符号 + 4 指数 bias 7 + 3 尾数；指数全 1 表示 ±Inf/NaN；最大有限值 240，最小次正规数 2^-9）。不是 IEEE binary8 的其他变体。
- 16 位：IEEE binary16（1 + 5 指数 bias 15 + 10 尾数；最大有限值 65504，最小次正规数 2^-24）。
- 32 位：IEEE binary32；64 位：IEEE binary64。
- 其余位宽（如 7/12/24/33/65/128）在核心与工厂层一律显式抛错；`Floating Point to Integer` 的输出整数位宽支持 1..64，`Integer to Floating Point` 的输入整数位宽支持 1..64。
- 器件属性：`fpwidth`（Constant 及多数器件同时接受 `width` 别名）；Converter 使用 `fpwidthin`/`fpwidthout`；to-Integer 的 `width` 是输出整数位宽；Int-to-FP 的 `width` 是输入整数位宽。

### 未支持/受限行为（精确说明）

- **64 位 FMA 不是严格单次舍入的融合乘加**：`Floating Point Multiplier` 的 `fusedMultiplyAdd` 模式以宿主 binary64 计算 `a*b+c`。8/16/32 位操作数用例通过，但 64 位存在双重舍入/中间精度丢失：例如 a=1+2^-27、b=1-2^-27、c=-1 时精确融合结果应为 -2^-54，核心输出为 0。属源码头注释已声明的已知限制，本次未改。
- **NaN 负载/符号位并非在所有路径保留**：分类（`Classificator`/`isNaN`）对所有格式正确；`Negator`/`Absolute` 现按位保留或翻转；但 `Converter` 等经宿主数值往返的路径会把 8/16 位 NaN 规范化（实测 8→8: 0x79→0x7c；16→16: 0x7c01→0x7e00）。算术/超越函数产生的 NaN 符号及负载也依赖宿主运行时，不保证与 Java 参考实现逐位一致。
- **未定义（X/E）输入行为与 Android Java 参考实现不同**：ArkTS 的算术/函数器件按既有源码约定输出 known NaN + err=1（Classificator 为 negative=1、nan=1、其余 0），而 Android Java 参考实现输出全 E。该差异为既有 ArkTS 接口约定并有测试固化，本次未改动以避免破坏现有 API 行为。
- **除数为 0 时 Divider 的 err 置 1**：即使商为 ±Infinity，因 IEEE 余数为 NaN，`err` 输出 1；与 Java 参考实现一致。余数由宿主双精度加自定义 `javaRemainder` 近似实现，常规值、负数、平局偶数商样本均通过；极端数量级下的精确性与 JVM `Math.IEEEremainder` 未做穷举差分验证。
- **超越函数（exp/log/trig/sqrt）依赖宿主 libm**：已覆盖典型值，但未承诺与 JVM/特定设备 libm 逐 ulp 一致。
- **Constant 数值属性解析**：支持十进制/科学计数法字符串及 `nan`、`inf`、`infinity`（带符号）别名；不支持十六进制浮点字面量（如 `0x1.8p1`），非法字符串会抛错。
- **属性选项值大小写敏感**：`multiplyMode`、`mode`、`type` 的取值按声明字符串精确匹配（与 `.circ` 上游取值一致）；大小写变体不在支持范围内。
