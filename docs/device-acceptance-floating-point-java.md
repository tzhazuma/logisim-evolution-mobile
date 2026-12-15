# Java / Android 核心浮点器件验收记录（FPArithmetic 18 器件）

日期：2026-12-16

## 验收范围与方法

- 范围：`android/app/src/main/java/com/logisim/evolution/mobile/core` 下浮点相关实现
  - `FloatingPoint.java`
  - `FloatingPointFormat.java`
  - `FloatingPointComponents.java`
  - 依赖 `Value.java`、`ComponentNode.java`
- 器件来源：`android/app/src/main/assets/component-catalog.json` 中 `library="FPArithmetic"` 的全部 18 个器件，与 `FloatingPointComponents.supportedComponentNames()` 完全一致（18/18）。
- 方法：在仓库外编写临时 Java 验收集（`FpHarness.java`），使用 DevEco Studio 自带 JBR（OpenJDK 25.0.2）`javac` 针对 `C:/Android/Sdk/platforms/android-36/android.jar` 编译被测核心类与验收程序，然后在桌面 JVM 运行。验收结束后已删除全部临时源码与产物；未运行 Gradle / hvigor。
- 行为判定：直接构造 `FloatingPointComponents.create(...)`，读取 `Definition.ports()` 并对 `ComponentNode.evaluate(...)` 输入原始比特模式，检查输出端口比特模式与错误位。期望值由独立参考函数生成：8 位 1-4-3 mini-float 与 16 位 binary16 使用按 JDK `Float.float16ToFloat` / `Float.floatToFloat16` 及上游 `MiniFloat` 移植到验收集内的参考实现；32/64 位使用 Java `float`/`double` 运算与原始位。FMA 额外与 JDK `Math.fma` 做差分比对（仅桌面 JVM 运行期使用，被测 Android 代码未引入 `Math.fma`，因为 `Math.fma` 在 Android 需 API 33，高于本项目 minSdk 26）。

## 结果汇总

| 阶段 | 通过 | 失败 | 合计 |
|---|---:|---:|---:|
| 修复前基线 | 13052 | 13 | 13065 |
| 修复后 | 13065 | 0 | 13065 |

修复前 13 个失败全部来自同一个真实缺陷：浮点乘法器 FMA 模式在“有限非零乘积在 `double` 中上溢 + 第三个操作数为无穷”时错误返回 NaN（详见下文）。除该问题外，其余全部测试通过。

## 18 个 FPArithmetic 器件测试矩阵

四种格式宽度均按 8 / 16 / 32 / 64 位分别测试；所有器件均包含未定义输入（`X`/`E`）行为检查：任一输入含未定义位时，输出端口为对应宽度的全 `E`、`err` 为 `E`。

| # | 器件 | Java 实现入口 | 覆盖行为 | 宽度 | 结果 |
|---:|---|---|---|---|---|
| 1 | Floating Point Constant | `constant` | 0、-0、1.5、-2.25、0.1 常量编码；NaN、+Infinity；属性名大小写不敏感 | 8/16/32/64 | 通过 |
| 2 | Floating Point Adder | `adder` | 正常正数、正负相消、-0+-0、0.1+0.2、大数相消、上溢为 Inf；`err` 与 NaN 一致 | 8/16/32/64 | 通过 |
| 3 | Floating Point Subtractor | `subtractor` | 正常相减、相等得 +0、-0-0、0.1-0.2、大数相消 | 8/16/32/64 | 通过 |
| 4 | Floating Point Multiplier | `multiplier` | 普通乘法、符号、±0 符号、溢出、`err`；FMA 基本正确性、单精度精确 FMA、`double` 溢出特殊值矩阵、每宽度 1500 组随机差分 | 8/16/32/64 | 通过（修复后；修复前 FMA 特殊值失败） |
| 5 | Floating Point Divider | `divider` | 正常商与 IEEEremainder 余数、负数、±1/0 得 ±Inf、0/0 得 NaN、`err`；端口别名 `quotient`/`remainder` | 8/16/32/64 | 通过 |
| 6 | Floating Point Negator | `negator` | 正数、负数、+0/-0 符号翻转、大数、`err` | 8/16/32/64 | 通过 |
| 7 | Floating Point Exponentiator | `exponentiator` | `arb` 模式 `base^expo`（2^3、9^0.5、(-2)^2、0^0）；`exp`、`expm1` 模式 | 8/16/32/64 | 通过 |
| 8 | Floating Point Logarithm | `logarithm` | `logxy`（log2(8)、log2.5(6.25)）；`log`、`log10`、`log1p` | 8/16/32/64 | 通过 |
| 9 | Floating Point Square Root | `squareRoot` | √4、√2、√0、√(-0) | 8/16/32/64 | 通过 |
| 10 | Floating Point Absolute | `absolute` | 负数、正数、-0→+0、+0 | 8/16/32/64 | 通过 |
| 11 | Floating Point Comparator | `comparator` | >、<、=、-0==+0、负数比较、`gt/eq/lt/err` 四个 1 位输出 | 8/16/32/64 | 通过 |
| 12 | Floating Point Minimum and Maximum | `minMax` | 正数对、负数对、-0/+0；`min`/`max` 输出 | 8/16/32/64 | 通过 |
| 13 | Floating Point Round | `round` | `ceil`、`floor`、`round`、`rint`、`truncate` 五种模式 × 正负半整数/整数/±0 | 8/16/32/64 | 通过 |
| 14 | Floating Point Trigonometry | `trigonometry` | `trig`（sin/tan/cos）、`arc`（asin/atan/acos）、`hyp`（sinh/tanh/cosh），输入 0、±0.5 | 8/16/32/64 | 通过 |
| 15 | Floating Point Classificator | `classificator` | 每个宽度 10 个代表位模式：±0、±1、最小正规、最大有限、最小次正规、±Inf、NaN；检查 `negative/zero/subnormal/normal/infinite/quietNan` | 8/16/32/64 | 通过 |
| 16 | Floating Point Converter | `converter` | 4×4=16 种输入/输出宽度组合 × 8 个数值（±0、1.5、-2.25、0.1、65504、1e-7、1e30），含跨格式舍入/溢出/下溢 | 8/16/32/64 组合 | 通过 |
| 17 | Floating Point to Integer | `toInteger` | 5 种舍入模式 × 正负数/±0/半整数，16 位输出；额外验证 NaN→0 且 `err=1`、+Inf 按上游饱和到 `Long.MAX_VALUE` 低 16 位且 `err=0` | 8/16/32/64 | 通过 |
| 18 | Integer to Floating Point | `integerToFp` | 8 位有符号/无符号输入；额外验证 32 位无符号最大值、-1、16777217 单精度舍入、64 位 `2^53+3`、`uint64` 最大值 | 8/16/32/64 | 通过 |

## 编解码与核心 API 验收

| 项目 | 内容 | 结果 |
|---|---|---|
| mini-float 1-4-3 解码 | 全部 256 个位模式与参考实现逐位比对（含 ±0、次正规、Inf、NaN） | 通过 |
| mini-float 1-4-3 编码 | 50,000 个伪随机/全位型 float 样本与参考实现比对；边界：240、247、248→Inf、2^-6、最大次正规 7·2^-9、2^-10 半途舍入到 0、2^-10 略大→最小次正规、1+1/16 偶舍入、1.125+1/16→1.25 | 通过 |
| binary16 解码 | 全部 65,536 个位模式与独立算法参考实现比对 | 通过 |
| binary16 编码/往返 | 全部 65,536 个位模式先解码再编码比对；边界：65504、65519、65520→Inf、-65520→-Inf、2^-25→0、略大于 2^-25→最小次正规、1+2^-11 偶舍入、1+2^-10→下一值、±0、±Inf | 通过 |
| `FloatingPoint` 核心算术 | 32/64 位正常值、半途偶舍入、溢出、除零、负零取负/绝对值、NaN 比较无序、-0==+0；16/8 位对应手算位型 | 通过 |
| 非法配置 | 未知/空白器件名；非法 `fpwidth`（0/1/7/15/24/31/33/63/65/128/非数字）；非法 `fpwidthin/fpwidthout`；非法整数转换位宽；非法 `value`/`mode`/`multiplymode`/`type`；核心 API 对未定义/空值抛 `IllegalArgumentException` | 通过（全部按预期抛异常） |
| 目录与端口 | 18 个目录名称均可创建；库名均为 `FPArithmetic`；属性键大小写不敏感（`FPWidth`）；除法器端口别名可解析 | 通过 |

## 发现并修复的缺陷

### 1. 浮点乘法器 FMA 模式对特殊值处理错误（已修复）

- 位置：`android/app/src/main/java/com/logisim/evolution/mobile/core/FloatingPointComponents.java:318`（`fusedMultiplyAdd`）及其符号辅助函数 `signNegative`（:349）。
- 现象：修复前，当 `a`、`b` 为有限非零值且其数学乘积超出 `double` 范围、第三个操作数 `c` 为同号/异号无穷时，代码先因 `!Double.isFinite(c)` 回退到 `a * b + c`，其中 `a * b` 已在 `double` 中上溢为 `±Inf`，再与 `c` 相加可能得到 NaN。例如 `a=1e308, b=10, c=-Inf` 应得到 `-Inf`（与 IEEE 754 及 JDK `Math.fma`、上游使用 `Math.fma` 的行为一致），修复前返回 NaN（`0xfff8000000000000`）。
- 修复：重写 `fusedMultiplyAdd` 的特殊值分支，按 IEEE 754 FMA 语义处理 NaN、Inf×0、无穷乘积与无穷加数的符号抵消、有限乘积与无穷加数、零乘积与零加数的有符号零；对全部有限非零操作数继续使用 `BigDecimal` 精确乘加后一次舍入。未调用 `Math.fma`，保持 Android minSdk 26 兼容（`Math.fma` 在 Android 为 API 33）。
- 验证：修复前验收集 13,052 通过 / 13 失败，全部为上述 FMA 缺陷的表现（64 位特殊值矩阵 12 项 + 1 个定向用例）；修复后 13,065 通过 / 0 失败。单精度/半精度/8 位 FMA 随机与特殊值差分、以及 64 位随机差分均通过。

## 已知边界与未覆盖项

- 本次为**核心行为验收 + 边界/随机抽样验收**，不是完整的 IEEE 754 全量差分验证：没有对 2^32 个 binary32 或 2^64 个 binary64 位模式做穷举，也没有为 binary32/binary64 引入独立的高精度参考模型逐样本验证；算术期望值主要来自 Java `float`/`double` 语义和参考编解码器，FMA 额外对照了 JDK `Math.fma`。
- 8 位 1-4-3 mini-float 与 16 位 binary16 均**已实现并验证可用**（并非“不支持”），包括次正规、±0、±Inf、NaN、舍入与溢出。需注意它们遵循上游格式定义（mini-float 指数偏置 7、3 位有效数字；binary16 标准 IEEE 半精度），其“最近偶数”舍入已通过边界用例与全位型往返验证，但编码路径与上游参考实现算法同源，未做独立有理数舍入器的全量比对。
- 上游 Logisim-evolution 对未定义输入通常输出 NaN 位型并置 `err=1`；本 Java 核心按自身既有约定对未定义/含 `X`/`E` 输入输出全 `E` 数据端口与 `E` 错误位（源码 Javadoc 与本次测试均按此约定验收）。这是项目既有四态设计差异，本次未改动。
- 三角函数、指数、对数、平方根按 Java `Math` 的 `double` 结果再编码到目标格式，未与上游逐样本做 ULP 级全量差分；仅验证了所列代表性输入。
- 未验证通过电路文件/UI 的端到端冒烟流程（不在本次范围；已有 `docs/device-acceptance-java.md` 的 18/18 映射冒烟记录），未运行 Gradle / hvigor。
- 仅在桌面 JVM 上针对 `android.jar` 编译运行核心类，未在真实 Android 设备/ART 上执行。

## 改动文件

- `android/app/src/main/java/com/logisim/evolution/mobile/core/FloatingPointComponents.java`：修复 FMA 特殊值语义，API 与端口/属性定义保持不变。
- `docs/device-acceptance-floating-point-java.md`：本验收记录。

临时验收工具与编译产物已删除；未提交、未推送。
