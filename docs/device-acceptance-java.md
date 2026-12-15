# Java / Android 核心器件验收记录

日期：2026-12-16

## 验收范围

本次验收为无头（headless）核心级测试，覆盖 Java 版 `android/app/src/main/java/com/logisim/evolution/mobile/core`，使用临时独立测试程序在桌面 JVM 上运行（Android JDK 17 + `android.jar` 编译，测试结束后删除临时工具）。

### 1. 时序器件与存储器行为验收（31/31 通过）

| 器件 | 覆盖内容 | 结果 |
|---|---|---|
| D Flip-Flop | 初始 0、上升沿采样、下降沿保持、复位/置位、Q/Q̄ | 通过 |
| T Flip-Flop | T=1 翻转（0→1→0）、T=0 保持（本次修复：`Sequential.TFlipFlop` 之前忽略 T=0 而翻转） | 通过 |
| J-K Flip-Flop | J=1 置位、K=1 复位、J=K=1 翻转、保持 | 通过 |
| S-R Flip-Flop | S 置位、R 复位、保持 | 通过 |
| Register (4-bit) | 上升沿锁存、enable=0 保持、clear 清零 | 通过 |
| Counter (4-bit) | 初始值、连续上升沿计数、并行 load | 通过 |
| Shift Register | 创建与定义态输出 | 通过 |
| RAM | 直接读写字、经由 addr/oe/we/clock 的同步总线读（上升沿后输出 0x5A） | 通过 |
| ROM | v2.0 HEX 加载与按地址读取 | 通过 |
| Dual Port RAM | 创建、写入与读取 | 通过 |
| Random Generator | 相同 seed 的两个实例输出一致 | 通过 |

发现并修复的真实缺陷：`Sequential.TFlipFlop.update` 在 T=0 时仍执行翻转（为保持逻辑时调用了 `toggle(state)`），已改为 T=0 保持、T=1 翻转、T 未知返回错误。ArkTS 版 `TFlipFlop` 经核对已按该语义实现，无需修改。

### 2. 198 个目录器件实例化与仿真冒烟（197/198 通过）

从 `android/app/src/main/assets/component-catalog.json` 读取全部 198 个器件，逐个构造单器件 `.circ` 模型、调用 `CircSimulationMapper.map` 并运行 `Simulator.simulate()`：

| 库 | 通过/总数 |
|---|---:|
| Gates | 13/13 |
| Wiring | 14/14 |
| Plexers | 5/5 |
| Arithmetic | 13/13 |
| FPArithmetic | 18/18 |
| Memory | 11/11 |
| I/O | 16/17 |
| Input/Output-Extra | 8/8 |
| TTL | 85/85 |
| BFH-Praktika | 2/2 |
| HDL-IP | 2/2 |
| TCL | 2/2 |
| Soc | 8/8 |
| **合计** | **197/198** |

唯一未通过项：`I/O / Reptar Local Bus` 抛出 `UnsupportedOperationException: Reptar Local Bus simulation requires a ReptarLocalBusAdapter`。这是依赖外部 Reptar 板级适配器的平台服务限制，不是映射/构建崩溃。

## 结论与边界

- 时序基础、寄存器/计数器/移位寄存器、三类存储器和随机源的确定性基本行为已通过核心验证，并修复了 T 触发器保持缺陷。
- 198 个器件的工厂/映射/一次仿真均无异常（除依赖外部适配器的 Reptar Local Bus）。
- 本记录属于“基础行为验收/冒烟验收”，不等同于上游逐器件、逐属性变体的全量差分验收；8/16 位浮点全量变体、SoC 平台服务、TTL 全部变体等仍按 `docs/remaining-tasks.md` 继续推进。
