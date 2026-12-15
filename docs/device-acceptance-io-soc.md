# I/O、扩展 I/O、BFH、HDL-IP、TCL、Soc 共 39 器件无头行为验收记录（Java / Android 与 ArkTS / HarmonyOS）

日期：2026-12-16

## 范围与对象

- 器件集合：I/O 17 个、Input/Output-Extra 8 个、BFH-Praktika 2 个、HDL-IP 2 个、TCL 2 个、Soc 8 个，共 **39 个器件**，两端逐器件覆盖。
- 被测核心文件：
  - Java / Android：`android/app/src/main/java/com/logisim/evolution/mobile/core/IoComponents.java`、`AdvancedIoComponents.java`、`HdlTclComponents.java`、`SocComponents.java`、`Value.java`、`ComponentNode.java`、`BlifModel.java`（后三者只读依赖，未修改）。
  - ArkTS / HarmonyOS：`harmony/entry/src/main/ets/core/IoComponents.ets`、`AdvancedIoComponents.ets`、`HdlTclComponents.ets`、`SocComponents.ets`、`Value.ets`、`ComponentNode.ets`、`BlifModel.ets`（后三者只读依赖，未修改）。
  - 同时核对了两端 `CircSimulationMapper` 的器件名称归一化、属性白名单与端口接线逻辑；映射器未在本次修改。
- 未修改 UI、Simulator、Gates/Plexers/Arithmetic/FP/Memory/TTL 核心、构建文件，也未触碰工作区中其他并行改动；未运行 Gradle / hvigor；未提交或推送。

## 验收方法

1. **两端同源无头测试程序**
   - 在仓库外临时目录编写 Java 与 TypeScript(ArkTS 源码转译) 测试程序。
   - Java 使用 DevEco Studio 自带 JBR `javac/java`，仅编译被测核心类与测试程序；ArkTS 将 `Value.ets`、`ComponentNode.ets`、`BlifModel.ets`、`IoComponents.ets`、`AdvancedIoComponents.ets`、`HdlTclComponents.ets`、`SocComponents.ets` 拷贝为 `.ts` 后用 DevEco 自带 TypeScript 转译为 CommonJS，在 Node 下运行。
   - 所有临时源码、转译产物和脚本位于仓库外并在验收结束后删除。
2. **端口与工厂校验**：对 39 个器件的规范名称逐一构造，检查节点输入/输出非空、端口名不重复、端口宽度与方向、默认属性行为；对 `Button`、`Dip switch`、`LED`、`Buzzer`、`7-Segment Display` 等还验证了默认属性及代表性属性变体。
3. **确定性行为向量**
   - 使用同一组确定性输入/操作序列驱动两端，比较每一步输出、状态与 4 态值（`0/1/X/E`）：
     - I/O 与扩展 I/O：按键/开关/摇杆/键盘缓冲与时钟出队、LED/RGB/7 段/十六进制显示、LED Bar 列/行、TTY 屏幕与清屏、Port I/O 三态/方向、Telnet 收发生成与时钟沿、RTC 注入固定时钟、矩阵键盘、RGB Video 像素写入与复位、PLA 内容解码、数字示波器采样、NE555 注入单调时钟后的稳态/单稳态。
     - BFH：Binary to BCD 对 0/1/9/10/99/255/511/512/未知输入；BCD to seven segment 对 0..9/非法码 10/未知输入。
     - HDL-IP：VHDL Entity 默认模板与自定义组合实体加载/端口；BLIF Component 默认模板与自定义 `.names` 网络（XOR 与 AND 输出）。
     - TCL：TCL REDS console 默认端口与无脚本输出、受限 Tcl 控制台 `set/expr` 与 `exec` 拒绝；TCL generic 默认接口与输入变化下输出保持未知。
     - Soc：总线事务路由/错误码/轨迹与复位清轨迹；Memory 字/半字/字节读写与越界无响应；PIO 输入/输出方向、寄存器读写错误码与引脚输出；VGA 模式寄存器、软切换模式、帧缓冲写入；DMA 寄存器配置、时钟触发突发拷贝与 IRQ；JTAG UART FIFO、控制寄存器、总线读写、复位与时钟沿输出；RV32IM 加载真实 RV32IM 程序（addi/add/sw/lw/mul/jal）并验证取指、执行、访存、写回与自循环；Nios2 复位与无总线取指出错冒烟。
4. **共享向量结果**
   - Java 与 ArkTS 的代表性行为输出（I/O+Extra+BFH 99 行、HDL/TCL 28 行、Soc 48 行测试记录）在扣除平台绑定差异、端口名称/排列差异与错误消息措辞后逐行一致。
   - 无崩溃、无未预期异常。Reptar 无适配器时 Java 抛出 `UnsupportedOperationException`，ArkTS 返回全 `X`，属于平台适配器契约差异；两端注入适配器后结果一致。
   - 另运行两端的 HDL/TCL 内置自检：Java `HdlTclComponents.selfCheck()` 通过（9/9），ArkTS `runHdlTclSelfCheck()` 通过（10/10）。

## 按库/器件结果（修复后）

| 库 | 器件数 | Java 通过/失败 | ArkTS 通过/失败 | 主要覆盖内容与说明 |
|---|---:|---:|---:|---|
| I/O | 17 | 17/0 | 17/0 | Button、Dip switch、Joystick、Keyboard、LED、LED Bar、RGB LED、7-Segment Display、Hex Digit Display、LED Matrix、TTY、Port I/O、Telnet、Real-Time Clock、Matrix Keypad、RGB Video、Reptar Local Bus；Reptar 见平台适配器限制 |
| Input/Output-Extra | 8 | 8/0 | 8/0 | Switch、Buzzer、Slider、Digital oscilloscope、PLA、Two-Way Switch、2-Pin LED、NE555（含稳定/单稳态注入时钟） |
| BFH-Praktika | 2 | 2/0 | 2/0 | Binary to BCD（0..512/未知）、BCD to seven segment（0..9/10/未知） |
| HDL-IP | 2 | 2/0 | 2/0 | VHDL Entity 加载/端口/默认求值（Java 额外验证组合求值，ArkTS 按外部 VhdlSimulationService 契约保持未知）；BLIF Component 默认与自定义网络真值表 |
| TCL | 2 | 2/0 | 2/0 | TCL REDS console（42 端口、sysclk_i、无脚本未知输出、受限命令白名单）；TCL generic 默认接口与求值 |
| Soc | 8 | 8/0 | 8/0 | Risc V IM、Nios2s、SoC bus、Memory、PIO、VGA、DMA、JTAG UART；RV32IM 实程序执行、总线/内存/寄存器/突变/中断/串口行为 |
| **合计** | **39** | **39/0** | **39/0** | 两端均无核心失败项；已知限制见下 |

## 发现并修复的缺陷（含修复前后）

### 1. ArkTS `SocMemory` 未初始化字返回伪随机值（已修复）

- 位置：`harmony/entry/src/main/ets/core/SocComponents.ets`（`SocMemoryState.getStoredWord`）。
- 问题：读取从未写入的字时，ArkTS 使用内置 xorshift 随机序列返回数值；Java `SocMemoryState.readWord` 对未写入字返回 `0`。同一程序在两端读取未初始化内存会产生不同结果，且同一实例的读取结果依赖读取顺序。
- 修复前：Java `soc.bus.read0=err=0 data=0`、`soc.mem.cleared=0,0`；ArkTS `soc.bus.read0=err=0 data=40aec71f`、`soc.mem.cleared=0,91e00c19`。
- 修复：删除 `randomState`/`nextRandom()`，未写入字固定返回 `0`；已写入字仍按 `>>> 0` 返回，读写 API 不变。
- 修复后：两端均为 `soc.bus.read0=err=0 data=0`、`soc.mem.cleared=0,0`；内存读写、总线事务、CPU 取指/访存其余向量全部一致。

### 2. 两端 BLIF Component 默认模板功能不一致（已修复）

- 位置：`android/app/src/main/java/com/logisim/evolution/mobile/core/HdlTclComponents.java`（`BLIF_TEMPLATE`）。
- 问题：同一默认 `BLIF Component` 在 Java 中模板是 `light_out = button AND NOT reset`，在 ArkTS 中模板是 `light_inv = NOT button; light_out = light_inv AND NOT reset`（含中间网络）。默认器件的真值表在两端不同。
- 修复前（输入 `button,reset` 为 00/01/10/11）：
  - Java 输出 `light_out`：`0/0/1/0`。
  - ArkTS 输出 `light_out`：`1/0/0/0`。
- 修复：将 Java `BLIF_TEMPLATE` 对齐为 ArkTS/共享模板（包含 `light_inv` 的完整 `.names` 示例），保持组件名称、默认端口 `button/reset/light_out`、端口宽度与 BLIF 求值 API 不变。
- 修复后：两端默认模板输出均为 `1/0/0/0`，Java 自检仍通过（9/9），自定义 BLIF 网络真值表两端一致。

### 3. ArkTS 7-Segment Display 忽略上游 `input` 属性（已修复）

- 位置：`harmony/entry/src/main/ets/core/IoComponents.ets`（`makeSevenSegment`）。
- 问题：Java 核心与上游属性为 `input`（`separate`/`bus`），ArkTS 只读取 `inputmode`。带 `input=bus` 的单总线 7 段显示在 ArkTS 被当成独立段引脚，导致端口数量、位置和总线位映射错误。
- 修复前：Java `input=bus` 得到单输入 `in`（宽 8）、驱动 0x83 时段码掩码 `0x83`；ArkTS `input=bus` 得到 8 个独立段输入引脚且掩码为 `0`。
- 修复：`makeSevenSegment` 优先读取 `input`，缺省回退读取 `inputmode`，兼容旧调用；错误消息同步使用 `invalid input`。
- 修复后：ArkTS `input=bus` 得到单输入端口、掩码 `0x83` 与 Java 一致；`inputmode=bus` 仍可用。

### 4. ArkTS `selectloc` 属性别名未兼容，LED Matrix / Buzzer 布局与 Java 不一致（已修复）

- 位置：`harmony/entry/src/main/ets/core/IoComponents.ets`（`readSelectLoc`）、`harmony/entry/src/main/ets/core/AdvancedIoComponents.ets`（`readSelectLocAttr`）。
- 问题：Java 核心与上游 LED Matrix、Buzzer 使用 `selectloc` 属性，ArkTS 只读取 `selloc`；传入 `selectloc=tr` 时被静默忽略为默认 `bl`，端口几何位置与 Java 不一致（影响按端口几何接线的 `.circ` 映射）。
- 修复前（`selectloc=tr`）：
  - Java LED Matrix 的 `col*` 端口位于 `y=-70`、`Buzzer` 的 `pw` 位于 `(20,-20)`；
  - ArkTS 忽略该属性，分别落到默认 `bl` 布局（如 `Buzzer` 的 `pw` 位于 `(20,20)`）。
- 修复：两端 ArkTS 辅助读取函数优先 `selectloc`、回退 `selloc`，兼容两套属性名；布局算法本身未变。
- 修复后（`selectloc=tr`）：ArkTS LED Matrix `col0@0,-70;...`、Buzzer `pw@20,-20` 与 Java 完全一致；使用旧 `selloc` 仍保持原行为。

## 跨平台差异与已知限制（如实说明）

1. **平台适配器/外部服务差异（按设计保留，未改公共 API）**
   - Reptar Local Bus：Java 无适配器时在求值中抛出 `UnsupportedOperationException`；ArkTS 无适配器时返回全 `X` 输出。两端注入适配器后的 `nCS3/nADV_ALE/RE_nOE/nWE/addrDataOut/addrLbOut` 驱动路径均已验证；Java 的适配器接口是 `evaluate(Map)`，ArkTS 是 `drive(ReptarBusInputs)`。
   - VHDL Entity：Java 核心内置了 VHDL 组合求值器（自定义实体 `y <= a and b(0); z <= b` 可得到 `0;0000` / `1;1011`）；ArkTS 遵循上游外部仿真器委托设计，无 `VhdlSimulationService` 时返回未知并置 `vhdlSimulationNotEnabled`。两端模板解析、端口名/宽度/方向、默认求值（全未知）与 `requiresGlobalClock` 行为一致；ArkTS 外部服务协议路径未在本次用真实外部仿真器验证。
2. **Soc CPU 仿真运行态 API 差异（未改公共 API）**
   - ArkTS `Rv32imState`/`Nios2State` 复位后处于 STOPPED（`isHalted()` 为 true），需调用 `startCpu()`/`simButtonPressed()` 后时钟沿才执行指令；Java 对应 state 复位后 `halted=false`，时钟沿/`step()` 直接执行。测试在 ArkTS 端复位后调用 `startCpu()` 对齐后，RV32IM 程序执行结果（`pc=0x18`、寄存器 `5,12,17,12,60`、内存字 `0xc`、自循环 `pc=0x18`）与 Java 完全一致；Nios2 无总线取指出错后两端均 halted 且 pc 保持在复位向量。Java 未实现运行/停止按钮状态，属于两端 API 对齐边界。
3. **端口名称/顺序差异（语义与几何已验证一致，未改公共端口名）**
   - 两端节点端口的功能和求值结果一致，但部分端口标签或声明顺序不同，例如：Dip switch `out0..` / `sw_1..`；RGB LED `red/green/blue` / `RED/GREEN/BLUE`；7-Segment `a..g,dp` / `Segment_A..DecimalPoint`；Buzzer 顺序 `freq,vol,enable,pw` / `freq,enable,vol,pw`；Port I/O `enable/out0/in` / `oe/outputs/inputs`；RTC `time` / `out`；PLA `in/cs/out` / `in/out/sel`；Digital oscilloscope `clk/in1..` / `clock/in0..`；Telnet 端口声明顺序；Soc 端口大小写与 JTAG `readEnable/clearKeyboard/dataIn...` / `read_enable/clear_keyboard/data_in...`；Binary to BCD 输出命名与大小端顺序不同（Java `bcd100,bcd10,bcd1` 从高位到低位，ArkTS `1,10,100` 低位在前，十进制数值映射两端均正确）。
   - 这些差异在按名称访问端口的代码或跨平台序列化中需注意；本次未重命名端口以避免破坏既有公共 API。
4. **属性别名与映射器白名单**
   - 本次在核心工厂中已兼容 `input`/`inputmode`、`selectloc`/`selloc`。但两端 `CircSimulationMapper` 的属性白名单来自不同版本命名（例如 ArkTS 当前对 7-Segment 使用 `inputmode`、对部分器件使用 `selloc`/`selectloc` 的集合与 Java 不完全一致），本次按文件归属未修改映射器；若 `.circ` 文件经映射器加载时使用另一端的属性名，可能需要后续在映射器白名单中补齐别名。
   - 其他非阻断别名差异仍存在（如 LED Bar 的 `separated/onewire/one_wire` 仅在 Java 接受；Port I/O `inout` 方向别名仅 Java 完整接受；Matrix Keypad `pmod` 模式别名接受范围略有不同等），本次仅验证并修复了已定位的实际行为/布局不一致项。
5. **验证深度边界**
   - 本次为核心器件级确定性行为验收，不是完整 `.circ` 工程/UI 回归；未运行 Gradle/hvigor，未做完整 Android/Harmony 应用构建。
   - RGB Video 验证了像素写入、最后坐标、异步复位/清屏与默认色彩模型路径，未穷举全部颜色模型/分辨率/视频 sink 渲染；Telnet 验证了内存本地后端，未建立真实 TCP 连接；NE555 使用注入单调时钟验证 0s/2s/4s 的稳态相位与单稳态触发，未做完整脉宽扫描；Digital oscilloscope 验证了采样单元、时钟编号与保持更新，未穷举 `frontlines` 全部模式；PLA 验证了内容解码与选中/未选中输出，未穷举全部矩阵交叉点组合；BLIF/VHDL 仅验证了代表组合网络与接口装载，未覆盖完整 VHDL/BLIF 子集与错误恢复。
   - TCL 受限解释器两端均拒绝 `exec`，安全表达式 `set x 4; expr {$x * 2 + 1}` 均得 `9`；错误消息文本两端措辞不同但 `ok=false` 语义一致；TCL 内联 `script` 属性完整行为和外部服务适配器未做端到端进程集成验证。
   - Soc 的 VGA/DMA/JTAG/CPU 使用默认属性和代表配置验证；未覆盖全部 VGA 软模式/异常地址组合、DMA 各固定源/目的与 8 种突发大小组合、JTAG 满 FIFO/平台串口适配器全路径、RV32IM 全部指令/CSR/异常/PLIC 边界。Soc Bus 轨迹上限 10000、隐藏事务过滤等按既有实现未逐一压力测试。

## 修改文件清单

- `android/app/src/main/java/com/logisim/evolution/mobile/core/HdlTclComponents.java`：BLIF 默认模板对齐 ArkTS/共享示例。
- `harmony/entry/src/main/ets/core/IoComponents.ets`：7-Segment `input` 属性支持（回退 `inputmode`）；`selectloc` 属性支持（回退 `selloc`）。
- `harmony/entry/src/main/ets/core/AdvancedIoComponents.ets`：`selectloc` 属性支持（回退 `selloc`）。
- `harmony/entry/src/main/ets/core/SocComponents.ets`：`SocMemoryState` 未初始化字返回 0，移除伪随机读数。
- `docs/device-acceptance-io-soc.md`：本报告。
