# 发布说明（Release Candidate）

日期：2026-12-16
Android 版本：`1.0.0`（`versionCode 2`）
HarmonyOS 版本：`0.1.0`（`versionCode 1000000`，见 `harmony/AppScope/app.json5`；本发布候选未修改该字段）

本说明是当前发布候选（Release Candidate）的功能与限制汇总，基于仓库根目录 `README.md`、`docs/remaining-tasks.md` 以及 `docs/` 下的验收与回归报告整理。当前版本的定位是：198 个目录器件全部建立双端仿真模型、核心编辑与工作台链条基本打通、外部语言与硬件流程仅提供受限核心/脚本生成，尚未完成全部真机交互与全功能版本验收。**请同时阅读 [`limitations.md`](limitations.md)**；`docs/remaining-tasks.md` 中仍标记为未完成的工作包不视为已交付。

## 功能概览

### 核心仿真与文件格式

- 原生读取、写出和仿真 Logisim Evolution `.circ` 工程；保留组件属性、库声明、未知 XML、注释/CDATA、`toolbar`/`options` 与 XML 顺序，拒绝 DTD 与外部实体；现有样例双次写出结构与语义稳定。
- 64 位四态信号（`0/1/X/E`）、确定性事件队列与传播、多比特总线、分线器、Tunnel、Power/Ground/Constant、三态、多驱动冲突与振荡检测。
- 时序与存储器件：D/T/J-K/S-R 触发器、Register、Counter、Shift Register、RAM/ROM/Dual RAM、Random Generator、Clock/POR 时间步进与状态化仿真。
- 器件库：13 个库共 198 个可放置器件均已接入两端映射器与默认模型。各库行为验收报告见 `docs/device-acceptance-*.md`（Wiring、Gates、Plexers、Arithmetic、Floating Point、Memory、I/O 与扩展 I/O、BFH、HDL-IP、TCL、TTL 85 器件、Soc）。
- 双端统一逐网络语料回归：18 个 `.circ` 电路用例、358 步输入/输出逐网络一致（见 `docs/corpus-per-net-regression.md`）。
- 旧版 `logisim-mobile` v1 JSON 迁移与兼容保留（不再作为新工程目标格式）；Markdown 之外的主要交换格式见下文“支持格式与工具”。
- 项目级仿真选项：`simlimit` 步数上限、未定义输入策略、随机种子/确定性、存储器初始未知值，写入 `.circ` 属性并在模拟器中生效。

### 编辑与项目工作流

- `.circ` 编辑器：放置/删除/移动/复制/粘贴/创建副本、旋转、标签、属性表（朝向、位宽、输入数）、选中与多选/框选、对齐/分布、批量属性编辑、Z-order（置顶/置底）、撤销/重做及历史列表跳转、清空历史。
- 导线编辑：绘制、选择、折点/拆分、节点合并、端点移动、导线删除、网络冲突与重叠诊断。
- 画布文本与图片注释；扩展 Poke 工具（Pin/Button/DipSwitch/Switch/TwoWaySwitch/Slider/Joystick/Keyboard/Keypad）及子电路实例/作用域 Poke。
- 分类器件箱与搜索、器件收藏、按主电路展开的电路依赖树、项目库管理（主电路标记/设置、库引用计数、安全删除）、多电路切换与子电路展开（独立实例状态）。
- 项目合并、子电路依赖收集、重名处理与独立子电路导出。
- 自动保存、脏标记、离线草稿/崩溃恢复、最近项目；Android SAF 与 HarmonyOS 系统文件选择器。
- 层次状态树导航与只读子电路检查、层次状态摘要；电路统计。
- 测试向量文件解析、组合/顺序执行与逐行通过/失败界面；RAM/ROM HEX 编辑（raw/addressed/bytes、加载/保存/写回）；PLA 表格编辑与 `.circ` 写回。
- 外观/布局切换、符号/引脚标签覆盖、默认外观重置、符号预览；自定义 `<appear>` 符号外观编辑（矩形/椭圆/线/折线/多边形/文本/anchor/port 的解析、编辑、校验、预览、往返与重置）。

### 分析、波形与导出

- 真值表生成、布尔表达式、Quine-McCluskey 最小化、Karnaugh 图（1–4 变量、输出切换、质蕴涵项分组与覆盖高亮）。
- Chronogram：波形分析、信号选择、过滤/搜索、缩放、游标、采样模式（step/real-time/clock）、时钟源/粒度/历史长度、CSV 导出与 WaveDrom JSON 导出；环形日志与视口裁剪优化。
- 真值表 CSV/TXT 导入、CSV/TXT/TeX 导出以及由表达式/真值表反向生成电路。
- 电路 PNG、JPEG、GIF（单电路静态帧）、单页 PDF、SVG 1.1、TikZ、批量 ZIP 导出，PNG 系统分享与系统打印（纸张/方向/缩放/灰度、打印预览）。
- 仿真器核心与画布/Chronogram 性能优化（核心 1.14–4.31×；绘制与信号日志 1.35–136×，详见 `docs/performance-report.md`、`docs/performance-drawing-log.md`）。

### 外部语言、FPGA 与 SoC

- VHDL：子集解析、校验、规范化/模板、仿真核心与编辑/图形化结构编辑工作台。
- Verilog：可综合子集解析、校验、规范化输出、四态仿真核心与编辑/仿真/导出工作台。
- BLIF：`.names` 组合模型、`.latch`/`.subckt`/`.clock`/`.gate`/`.mlatch` 解析与层次展开/顺序仿真，门合成、`.exdc` 最小化与 KISS FSM 提取/编码综合。
- Tcl：移动端受限解释器、控制台与受控执行服务（命令/递归/输出/脚本长度预算、危险命令禁用、历史环形缓冲；见 `docs/tcl-controlled-execution.md`）。
- FPGA：31 块板卡模型、引脚数据、自动引脚分配、约束编辑、DRC 与约束文本/CSV 导出、FPGA Commander 流程报告、自定义 FPGA 板卡编辑与保存；FPGA 网表映射与 VHDL/Verilog 导出（支持门、常量、分线器、Tunnel、DFF/Register）。
- FPGA 外部工具：Yosys/Questa/Vivado/Quartus 路径配置、脚本与约束占位生成/复制/导出工作台；自定义库清单与扩展名/魔数沙箱策略（见 `docs/custom-library-sandbox.md`）。
- SoC：RV32IM 参考 CPU 核心、汇编/反汇编/Listing 工作台、运行/单步/重置/寄存器查看、断点、内存/总线注入、总线追踪、下载到参考 CPU 内存与 HEX/BIN 导出。

### 平台与体验

- Android 原生 Java + View/Canvas（不依赖 Compose/AndroidX），`minSdk 26`，`targetSdk/compileSdk 36`；HarmonyOS 原生 ArkTS + ArkUI Canvas（Stage 模型，`entry` HAP）。
- 主题（浅色/深色/跟随系统）与语言（中文/英文/跟随系统）偏好；主界面、`.circ` 界面及全部工作台/分析面板的关键标题与标签覆盖（覆盖范围见 `docs/preferences-coverage.md`）；偏好设置持久化。
- 安全区适配、横屏/平板宽屏布局、大字体弹性布局、关键控件无障碍描述与 Android RTL start/end 布局（见 `docs/responsive-accessibility.md`）。
- 旧主界面通过 `LegacySimulationBridge` 接入新四态多比特内核；反馈环/不支持拓扑回退旧模拟器并提示。

## 支持格式与工具

| 类别 | 支持内容 | 说明 |
| --- | --- | --- |
| 主工程格式 | `.circ`（Logisim Evolution XML） | 无损保留未知 XML/属性/工具栏/选项；拒绝 DTD/外部实体 |
| 兼容格式 | `logisim-mobile` v1/v2 JSON | v1 通过迁移器迁移；旧版 JSON 仅兼容保留 |
| 存储/PLA 数据 | HEX（raw/addressed/bytes）、PLA 表格 | HEX/PLA 编辑器与 `.circ` 写回 |
| 测试向量 | CSV/TXT 文本向量文件 | 解析、组合/顺序执行、逐行结果 |
| 分析导出 | 真值表 CSV/TXT/TeX；Chronogram CSV/WaveDrom JSON | 部分导出选项按平台有差异 |
| 图像/文档导出 | PNG、JPEG、GIF（单电路静态帧）、PDF（单页）、SVG 1.1、TikZ、批量 ZIP | 系统打印/分享按平台接入 |
| HDL/网表 | BLIF、VHDL 子集、Verilog 可综合子集、FPGA 网表 VHDL/Verilog | 均为移动端受限子集，非完整桌面工具链 |
| 脚本 | 受限 Tcl 子集；外部工具脚本生成（Yosys/Questa/Vivado/Quartus） | 不执行外部进程，脚本由桌面工具链运行 |
| SoC | RV32IM 汇编/反汇编、HEX/Listing/BIN | 参考 CPU 内存下载，非真实硬件下载 |
| FPGA 板卡 | 31 块板卡模型、约束/DRC、金手指/引脚数据 | 硬件下载未验证，无 Vivado/Quartus 执行服务 |
| 自定义库 | 声明式清单与安全相对路径条目 | 禁止 JAR/class/可执行文件加载 |

## 发布构建与签名要点

- Android `release` 构建支持通过环境变量或 Gradle 属性提供 `LOGISIM_RELEASE_STORE_FILE`、`LOGISIM_RELEASE_STORE_PASSWORD`、`LOGISIM_RELEASE_KEY_ALIAS`、`LOGISIM_RELEASE_KEY_PASSWORD`；四项缺任意一项时回退使用 debug signingConfig，仍生成可安装的签名 APK，但不适合商店分发。
- HarmonyOS 签名 HAP 使用本机 `harmony/build-profile.json5` 的 `signingConfigs`，本机签名材料不得提交。
- 一键脚本 `scripts/build-release.sh` 依次执行 Android debug/release 构建与 lint、HarmonyOS 签名 release HAP 构建，并将产物与 `SHA256SUMS` 暂存到已忽略的 `dist/`。
- 详细步骤见 [`release-guide.md`](release-guide.md)。

## 已知限制与不支持项（摘要）

- **移动端外部进程/JAR 执行被禁用**：不启动 Yosys、ModelSim/Questa、Vivado、Quartus 等外部可执行程序；`EXTERNAL_EXECUTION_SUPPORTED = false`，`JAR_LOADING_ALLOWED_BY_DEFAULT = false`；外部工具工作台只做路径校验与脚本/约束生成和导出，自定义库仅接受声明式数据条目。
- **SoC 真实硬件下载适配器缺失**：仅支持下载到参考 CPU 内存与 BIN/HEX 导出，SoC 总线/VGA/JTAG 平台服务与 ELF/UI 工作流仍需完善。
- **语言与工具链均为子集**：Tcl 为带预算和命令白名单的受限子集；VHDL、Verilog、BLIF 均为移动端子集/核心，不等价于完整桌面语言实现与外部仿真/综合工具链。
- **自定义外观仅覆盖部分形状**：`<appear>` 的矩形/椭圆/线/折线/多边形/文本/anchor/port 可编辑；`path`/`curve`/`image` 等形状编辑、引脚位置覆盖渲染仍待实现；HarmonyOS 图片注释为占位渲染。
- **未完成的上游一致性与验收**：198 器件已完成映射与分库行为验收，但器件图形/端口位置/朝向/属性与上游一致性、跨库统一语料与逐属性变体收尾仍在进行；Telnet/Video/RTC 等平台服务器件需继续验收；FPGA 硬件下载未验证。
- **编辑器与界面收尾**：对话框/动态行/诊断字符串的完整多语言与主题未完成；部分偏好分类（外部工具路径、实验特性等）待收尾；自动多帧动画 GIF 采集界面与目录选择体验未完成。
- **HarmonyOS 验证与平台差异**：HarmonyOS 设备交互与余下界面交互待验证；HarmonyOS 未实现 RTL；响应式布局为有限改进；部分状态文本/诊断仍为中文；次要面板大字体/主题有遗留缺口；Android 无障碍与 RTL 也仅覆盖主要界面与关键控件。
- **发布验证**：Android 端 CI/实机矩阵与 HarmonyOS 真机安装交互验证尚未在本文档中声明为全部通过；发布前请按 `docs/release-guide.md` 的检查清单在本地完成构建、签名与安装验证。完整细节见 [`limitations.md`](limitations.md)。
