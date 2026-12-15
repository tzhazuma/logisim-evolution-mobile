# ArkTS / HarmonyOS 核心器件目录验收记录

日期：2026-12-16

## 验收范围

本次验收为无头（headless）核心级冒烟测试，覆盖 HarmonyOS 版 `harmony/entry/src/main/ets/core` 的器件映射与仿真链路，镜像已完成的 Java 版 198 器件验收（见 `docs/device-acceptance-java.md`）。

- 数据源：`harmony/entry/src/main/resources/rawfile/component-catalog.json`，共 198 个器件、13 个库。
- 临时测试程序：在仓库外临时目录中使用 DevEco Studio 自带 TypeScript（`plugins/codelinter/node_modules/typescript/lib/typescript.js`）将 `core/*.ets` 转译为 CommonJS，逐个器件构造单器件 `CircCircuit`（`lib` 为目录中的规范库名，`name` 为目录中的器件名），调用 `CircSimulationMapper.mapCircuit`，再构造 `new Simulator(mapped.nets, mapped.nodes()).run()`，断言无异常且返回的 `SimulationResult` 含有效 `values`。
- 仅对需要属性才能映射的器件补充最小默认值：`Splitter`（`fanout=2,incoming=2`）、`Pull Resistor`（`pull=0`）、`Constant`（`value=0x0`）；`PLA` 使用缺省空表即可映射。
- 测试结束后已删除临时转译产物与测试脚本，未修改仓库内 ArkTS 核心代码。

## 结果（198/198 通过）

| 库 | 通过/总数 |
|---|---:|
| Gates | 13/13 |
| Wiring | 14/14 |
| Plexers | 5/5 |
| Arithmetic | 13/13 |
| FPArithmetic | 18/18 |
| Memory | 11/11 |
| I/O | 17/17 |
| Input/Output-Extra | 8/8 |
| TTL | 85/85 |
| BFH-Praktika | 2/2 |
| HDL-IP | 2/2 |
| TCL | 2/2 |
| Soc | 8/8 |
| **合计** | **198/198** |

## 失败项说明

最终无失败项。

首轮运行曾为 196/198：`Gates / PLA` 与 `Input/Output-Extra / PLA` 报 `unknown attribute "or"`。原因是临时测试脚本误给 `PLA` 添加了 `and`/`or` 默认属性，触发高级 PLA（`isAdvancedPla`）属性校验，而该属性集合不属于高级 PLA 定义；移除测试脚本的这两个属性后两项均通过。这是测试脚本配置问题，不是 ArkTS 核心缺陷。

与 Java 版 197/198 的差异：Java 版 `I/O / Reptar Local Bus` 抛出 `Reptar Local Bus simulation requires a ReptarLocalBusAdapter`；ArkTS 版 `ReptarLocalBusState` 在无适配器时按设计输出未知值，仍可完成映射与仿真并产生结果，因此计入通过。

## 修复的缺陷

无。本轮 198 器件冒烟验收未发现需要修改 ArkTS 核心文件的真实缺陷，`harmony/entry/src/main/ets/core/**` 未改动。

## 结论与边界

- 198 个目录器件均可通过 `CircSimulationMapper` 映射并由 `Simulator.run()` 产生仿真结果，无崩溃/异常。
- 本验收属于“实例化 + 映射 + 一次仿真”的冒烟验收，不等同于逐器件、逐属性变体的行为正确性验收；例如 TTL 85 个器件的真值表/时序、浮点 8/16 位全变体、存储器和 I/O 的状态交互、SoC 平台服务等仍需后续专项验证。
- Reptar Local Bus 仅验证了无适配器时的缺省未知输出行为，外部 `ReptarBusAdapter` 注入路径未在本轮覆盖。
