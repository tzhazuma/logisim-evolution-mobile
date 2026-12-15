# Memory 库双端行为验收记录

日期：2026-12-16

## 验收范围与方法

- 对象：Memory 库 11 个器件（D Flip-Flop、T Flip-Flop、J-K Flip-Flop、S-R Flip-Flop、Register、Counter、Shift Register、Random Generator、RAM、ROM、Dual Port RAM）。
- 对照实现：
  - Java / Android：`android/app/src/main/java/com/logisim/evolution/mobile/core/MemoryComponents.java`（依赖 `Value`、`ComponentNode`、`DFlipFlop`、`Sequential`、`Counter`、`ShiftRegister`、`RegisterFile`）。
  - ArkTS / HarmonyOS：`harmony/entry/src/main/ets/core/MemoryComponents.ets`（依赖 `Value`、`ComponentNode`、`DFlipFlop`、`Sequential`）。
  - 语义基准：上游 `logisim-evolution@0fbe8f3` 的 `std/memory` 源码（`AbstractFlipFlop`、`ClockState`、`Counter`、`Register`、`ShiftRegister`、`Random`、`Ram`、`DualRam`、`Rom`、`RamAppearance`、`RomAttributes`、`MemContents`、`Attributes.HexLongAttribute` 等）。
- 方法：
  - 在仓库外临时目录 `_memaccept_tmp` 构建共享向量测试器；Java 使用 DevEco JBR `javac` 与 `android.jar` 编译，ArkTS 使用 DevEco 自带 TypeScript 转译后由 Node 运行。测试结束已删除全部临时文件。
  - 共享向量 150 个（共 909 条命令）：由同一份向量的输入/输出按端口序号驱动两端器件并比较结果；输出、直接存储器读写、HEX 加载、清除和端口几何元数据均由同一脚本校验。
  - 除双端逐项 parity 检查外，另设 121 条独立语义断言（期望值来自上游语义或独立 BigInt xoshiro256++ 参考实现），不依赖“另一端结果正确”这一假设。
  - 计数口径：一条创建结果、一个器件实例的端口几何元数据、一次时序求值输出、一次直接读/写/HEX/清除均为一项 parity 检查；一条独立期望断言为一项语义断言。

## 总体结果

| 阶段 | 双端 parity 通过 | 失败 | 独立语义断言通过 | 失败 |
|---|---:|---:|---:|---:|
| 修复前 | 699 / 870 | 171 | 99 / 121 | 22 |
| 修复后 | 870 / 870 | 0 | 121 / 121 | 0 |

说明：

- 修复后两平台在共同支持的功能子集上 870/870 一致，121/121 独立期望断言在两端均通过。
- 另有 2 个“已知平台限制向量”未计入上述 870 项：`RAM databus=bidir` 与 `ROM v3.0 hex bytes`。这两项 Java 支持、ArkTS 按源码约定显式抛出不支持错误（见“已知限制”），因此为 Java 通过 / ArkTS 显式拒绝，未作为缺陷强行修改。

## 分器件测试矩阵与结果

| 器件 | 覆盖内容 | parity 检查数（修复前失败 → 修复后失败） | 独立语义断言（修复前失败 → 修复后失败） |
|---|---|---:|---:|
| D Flip-Flop | rising/falling/high/low 触发，reset/set 优先级，Q/Q̄，X 边沿数据，startupUnknown/MemStartUnknown，classic/evolution/默认端口几何，非法/数字 trigger | 61（10 → 0） | 11（1 → 0） |
| T Flip-Flop | rising/falling，T=0 保持/T=1 翻转/T=X 保持，reset/set 优先级，X 初态，高位/低位触发拒绝，端口几何 | 37（7 → 0） | 5（1 → 0） |
| J-K Flip-Flop | rising/falling，J/K 全组合与 X 输入保持，reset/set 优先级，高位/低位触发拒绝，端口几何 | 38（3 → 0） | 5（0 → 0） |
| S-R Flip-Flop | rising/high/low，S/R 置位复位保持、S=R=1 不更新、X 输入，reset/set 优先级，端口几何 | 37（4 → 0） | 5（0 → 0） |
| Register | width 1/4/8/16，rising/falling/high/low，enable=0/X，clear 优先与时钟无关，X/E 数据锁存，startupUnknown，端口几何，非法 width | 54（10 → 0） | 10（1 → 0） |
| Counter | width 1/4/8，rising/falling，高位/低位触发拒绝，load/clear/updown/enable/carry，up 回绕，down 下溢回绕，onGoal wrap/stay/load/continue，max 的十进制/0x/0b/八进制解析，X 控制/数据/初态，非法 ongoal/width | 195（45 → 0） | 18（3 → 0） |
| Shift Register | length 1/2/3/4/8、width 1/4、parallel true/false，load/shift/clear 优先级，并行 stageIn/stageOut 端口与顺序，falling，X 数据，classic/evolution/默认端口几何与 evolution stageOut 数量，非法 length | 80（49 → 0） | 9（7 → 0） |
| Random Generator | 固定 seed 确定性序列（seed 12345/42/7/-1/987654321），reset 重新播种，enable=0 保持，rising/falling，高位/低位触发拒绝，width 1/8/16/32，classic/evolution/默认端口几何，同 seed 两实例一致 | 75（7 → 0） | 11（0 → 0） |
| RAM | addrWidth 2/4/24 与非法 1/25，dataWidth 1/8/16 与非法 0/65，rising/falling/high/low，sync/async 写，asyncread，readbehav raw/war，OE 关闭保持，byteenables（16 位）与部分写，line dual/quad 及 misaligned，clearpin，memStartUnknown 部分字节写保留 X，HEX contents/init、直接读写与越界读，端口几何 | 181（10 → 0） | 27（4 → 0） |
| ROM | addrWidth/dataWidth 组合，classic/evolution/默认端口几何，line dual 多输出与 misaligned，v2.0 raw / v3.0 words addressed / 裸字列表，直接读/写/清空，X/E 地址，memStartUnknown，非法 addrWidth | 43（14 → 0） | 10（3 → 0） |
| Dual Port RAM | A/B 双端口读写，readbehav war，async 高位触发，clearpin，byteenables（16 位）与部分写，memStartUnknown 部分字节写保留 X，line 端口几何（classic/evolution/默认），X/E 地址，直接读写与越界读，非法 dataWidth | 69（12 → 0） | 10（2 → 0） |
| **合计** | | **870（171 → 0）** | **121（22 → 0）** |

附加的端口几何元数据结果：除 2 个平台限制向量外，125 个成功创建的共享器件实例全部逐端口比较了端口顺序、方向、位宽、`dx`、`dy`，修复后全部一致；修复前默认外观差异导致所有未显式指定 `appearance` 的实例几何不一致（Shift Register 的并行 stageOut 数量也不同）。端口名保持各平台既有约定不变（见“已知限制”）。

## 已修复缺陷

修改文件仅：

- `android/app/src/main/java/com/logisim/evolution/mobile/core/MemoryComponents.java`
- `harmony/entry/src/main/ets/core/MemoryComponents.ets`

未修改 `CircSimulationMapper`、`Buffers`、UI、Simulator、构建文件或其他器件核心；现有映射器白名单与端口按索引接线不需要额外改动。

1. **ArkTS 默认外观错误（连带端口几何与 Shift Register 端口数量）**
   - 上游默认外观为 `logisim_evolution`（非 classic），Java 默认也按演化外观处理；ArkTS `isEvolutionAppearance` 在缺少 `appearance` 属性时返回 false，默认成 classic。
   - 修复：缺失 `appearance` 时按演化外观处理，仅显式 `classic` 使用经典外观，与 Java/上游一致。修复后所有默认实例的端口坐标一致，Shift Register 默认并行 stageOut 数量由错误的 4 个（len）恢复为 3 个（len-1），与上游 `appearance != classic` 逻辑一致。

2. **startupUnknown 属性名两端不一致**
   - Java 只识别 `startupUnknown`（及 `memStartUnknown`/`MemStartUnknown`），不识别 `startUnknown`；ArkTS 只识别 `startUnknown`（及 `MemStartUnknown`），不识别 `startupUnknown`。同一属性在两端初始化状态不同（D/T/JK/SR、Register、Counter、Shift Register 初态出现 0 与 X 分歧）。
   - 修复：两端统一接受 `startupUnknown`、`startUnknown`、`memStartUnknown`/`MemStartUnknown`（大小写不敏感解析），优先级一致。修复后未知初态行为双向一致。

3. **ArkTS 触发器触发类型兼容性缺失**
   - Java 兼容数字触发值 `0=rising、1=falling、2=high、3=low` 及空白默认 rising；ArkTS 只接受字符串并拒绝 `trigger="1"`。
   - 修复：ArkTS `normalizeTrigger` 补齐 0..3 数字兼容与空白默认 rising，同时保持“仅允许边缘触发的器件拒绝 high/low”的上游约束。

4. **Java Counter `max` 解析进制错误**
   - 上游 `Attributes.forHexLong` 对无前缀数字按十进制解析（支持 `0x`、`0b`、前导 0 八进制），裸十六进制字母如 `a` 非法；Java 原 `hexLong` 将无前缀数字按十六进制解析，`max=10` 被当作 16 并与 4 位掩码相与为 0，导致计数器恒为 0/carry=1；`max=a` 被错误接受。
   - 修复：Java 新增与上游一致的 `parseCounterMax`（十进制默认、支持 0x/0b/前导 0 八进制、非法值抛错），`max=10` 现按十进制 10 计数，`max=a` 两端一致抛错。

5. **Java ROM 未支持 line 尺寸（dual/quad/octo）及 evolution 端口宽度偏差**
   - Java 的 `lineMode` 仅对非 ROM 生效，导致 ROM 配置 `line=dual/quad/octo` 时仍只有 1 个 dataOut，且未按多行做对齐错误判断；ArkTS 与上游 ROM 支持多行输出。
   - 修复：Java ROM 按 `lineFactor` 生成多 dataOut 端口（`nrLE` 保持 0），并修正 ROM 的 evolution 端口 `dx` 为上游 `Rom.getOffsetBounds` 的 240（原实现按分离总线算了 250）。修复后 ROM line dual/quad 行为与端口几何两端一致，misaligned 地址两端均返回 E。

6. **Java 存储器配置选项解析不严格/大小写处理与 ArkTS 不一致**
   - Java 原先对 `line`、`enables`、`byteenables`、`readbehav`、`databus` 的非法值静默落入默认分支，且 `databus` 大小写敏感导致 `bibuscontrolled` 语义与 ArkTS 不同。
   - 修复：Java 对上述选项做与 ArkTS/上游一致的去空白、大小写不敏感解析和非法值显式抛错；`bibusControlled`/`bibus_controlled`/`bibuscontrolled` 统一按受控输出处理。修复后非法 `line=bogus` 两端均拒绝。

7. **ArkTS 存储器直接读越界返回 E，Java/上游返回 0**
   - ArkTS `MemoryStore.read` 对越界地址返回全 E；Java `MemoryBank` 与上游 `MemContents.get` 返回 0。
   - 修复：ArkTS 直接读越界返回该数据宽度的全 0 值（`read` 与 `get` 越界语义一致），修复后 RAM/ROM/Dual Port RAM 越界直接读两端均为 0。

8. **ArkTS 字节使能部分写丢失 memStartUnknown 的未知位**
   - ArkTS RAM/Dual Port RAM 在 `byteenables=byteEnables` 且 `memStartUnknown=true` 时，部分字节写先把旧字经 `fullValueBits` 折叠为数值，未选通字节的 X 被当成 0；Java 通过 `unknownMasks` 保留未写字节为 X。
   - 修复：ArkTS 新增 `MemoryStore.setValue` 并将 `mergeByteEnables` 改为在 `Value` 上逐位保留旧位、仅覆盖选通字节，使未写字节的 X/E 保持不变；RAM 与 Dual Port RAM 单/双端口均修正。修复后 16 位部分字节写保留高字节 X 与两端及 Java 未知掩码语义一致。

9. **ArkTS Counter 未触发且状态未知时输出 EEEE，与上游/Java 不一致**
   - 上游 Counter 在未触发（无时钟边沿）时直接用 `oldVal.toLongValue()`（未知为 -1）生成新值，因此未知初态在首次无沿评估后变为宽内全 1，且 carry 按未掩码的 64 位值比较；ArkTS 原逻辑在 `!triggered` 分支对非完全定义状态直接返回 E。
   - 修复：ArkTS Counter 在 `!triggered` 时使用 `numericBits`（未知视为全 1）生成值，并按上游 64 位未掩码值计算 carry（仅 64 位且向上计数、max 全 1 的特殊边界为 1，其余为 0）；触发后的未知状态仍按上游返回 E。修复后 `startUnknown=true` 的 Counter 初态序列与 Java/上游一致（首次 1111/carry=0，下一上升沿 0000/carry=0）。

10. **HEX 初始化属性别名对齐**
    - Java 工厂除 `contents` 外还接受 `hex`、`init`；ArkTS 原先只接受 `contents`。
    - 修复：ArkTS `createRam`/`createRom`/`createDualRam` 统一通过 `initialHexText` 按 `contents` → `hex` → `init` 优先级读取，与 Java 一致（映射器属性白名单未变化，不影响既有 `.circ` 属性校验）。

## 已知限制与未覆盖边界

- **ArkTS 不支持 RAM/Dual Port RAM `databus=bidir`**：ArkTS 在 `parseDataBus` 中对 `bidir` 显式抛出 `not supported`，Java 则建模为 INOUT 双向总线（`ram_bidir` 向量为 Java 通过 / ArkTS 显式拒绝）。未实现该模式，以免改变 ArkTS 端口方向与 `CircSimulationMapper` 的 input/output 校验契约。
- **ArkTS 不支持 HEX v3.0 字节格式**：ArkTS HEX 解析器只支持 `v2.0 raw`、`v3.0 hex words plain/addressed`、`addr/data:` 与裸字列表，遇到 `v3.0 hex bytes ...` 抛错；Java 支持 big/little-endian 的 v3.0 字节格式（`rom_v3b` 向量 Java 读出 0x1234/0x5678，ArkTS 显式拒绝）。二进制/转义 ASCII HEX 两端均未实现（源码已声明）。
- **MemStartUnknown 语义为项目自定的未知初值**：上游偏好项 `MemStartUnknown=true` 是随机填充内存；本项目 Java/ArkTS 均按“初始内容为 X”建模（已在各自头注释声明）。本次未改为随机填充，仅确保两端对 `memStartUnknown`/`MemStartUnknown` 及部分字节写保留未知位的语义一致。
- **Random Generator seed=0 非确定**：两端 `seed=0` 都按系统时间重新播种（与上游一致），无法跨平台逐位比较；非零 seed 的确定性序列已与独立 BigInt xoshiro256++ 实现对照通过。同一实例 reset 仅在 reset 出现 0→1 时重新取种子，测试覆盖了固定 seed 的 reset 重播种与 enable/trigger 行为。
- **端口名不跨平台统一**：Java 使用小写/描述性名称（如 `d`、`clock`、`qbar`、`addr`、`dataOut`、`stageIn0`），ArkTS 使用上游标注风格名称（如 `D`、`CLK`、`Q_BAR`、`A`、`D_OUT`、`STAGE_IN_0`）。为保持两端公共 API 稳定及既有按名访问调用，本次只验证并修复端口顺序、方向、位宽、`dx`/`dy` 几何一致性，未重命名端口。映射器按端口序号接线，不受名称差异影响。
- **触发类型支持差异按上游约束**：Counter、Shift Register、Random Generator 仅支持 rising/falling（high/low 在两端均抛错）；D Flip-Flop、S-R Flip-Flop、Register、RAM/Dual/RAM ROM 相关模式支持 high/low 电平触发（其中 RAM 字节模式下电平触发无时钟端口，行为已覆盖）。
- **测试为无头核心级向量验收**：覆盖了 11 个器件的属性变体、时序/存储器状态交互、直接 API 与 HEX 文本，但不等于 UI/画布/`CircSimulationMapper` 端到端或超大地址/数据空间穷举；未运行 Gradle/hvigor 构建，未执行 commit/push。
- **临时工具清理**：仓库外 `_memaccept_tmp` 临时测试器、转译产物和基线产物已删除；本次仅保留两处核心修复和本报告。
