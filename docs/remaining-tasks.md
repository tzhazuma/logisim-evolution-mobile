# 全功能移植剩余任务与执行路线

本清单以 2026-12-15 当前仓库为准。`[x]` 表示已有生产实现并至少通过对应平台编译；`[ ]` 表示未完成。编译通过不等于完整功能验收。

## 路线总览

1. 原生应用与核心基线
2. 新内核接入 `.circ` 和真实应用
3. 时序、存储和基础器件
4. 编辑器与项目工作流
5. 完整器件库
6. 分析与工作台
7. 外部语言、FPGA 和板卡
8. 全量验证与发布

前一层未完成时，后续模块只开发可独立验证的部分，不把未集成的代码计为完整功能。

## 进度流程图

```mermaid
flowchart TD
  A["原生工具链与 APK/HAP 构建"] --> B["64 位四态 Value / 事件队列 / 时序内核"]
  B --> C[".circ 无损读写 / 几何网络映射 / 子电路展开"]
  C --> D["198 个器件默认映射与 13 类库模型"]
  C --> E["真值表 / 最小化表达式 / K 图"]
  C --> F["Chronogram / 过滤游标 / CSV / WaveDrom"]
  C --> G["测试向量 / HEX 编辑器"]
  C --> H["结构编辑器：放置、移动、旋转、属性、历史、仿真控制"]
  C --> I["项目合并 / 独立子电路导出 / PNG 导出"]
  D --> J["8/16/32/64 位浮点与 BLIF .names 四态模型"]

  K["自动保存 / 崩溃恢复 / 最近项目"]:::done
  L["真值表 CSV/TXT/TeX 与反向生成电路"]:::done
  M["PDF 导出 / PNG 系统分享"]:::done
  N["31 板卡解析 / 引脚约束 / DRC"]:::done
  O2["PLA 表格编辑器与 .circ 写回"]:::done
  O3["K 图分组 / SVG 与 TikZ 导出 / FPGA Commander"]:::done

  H --> K
  E --> L
  E --> O2
  E --> O3
  D --> O3
  I --> O3
  D --> O2
  I --> M
  D --> N

  O["项目仿真选项 / 库管理 / 完整往返 / 替换旧内核"]:::todo
  P["多选 / 导线编辑 / 外观 / 层级调试 / 偏好与无障碍"]:::todo
  Q["全器件行为验收 / SoC 调试 / FPGA UI 与外部工具"]:::todo
  R["VHDL / Tcl / Verilog / 打印 / 更多导出 / 发布与设备安装验证"]:::todo
  K --> O
  L --> Q
  M --> Q
  N --> Q
  O2 --> Q
  O3 --> Q
  O --> P
  P --> R
  Q --> R

  classDef done fill:#16a34a,color:#052e16,stroke:#15803d;
  classDef todo fill:#334155,color:#e2e8f0,stroke:#475569;
  class A,B,C,D,E,F,G,H,I,J,K,L,M,N,O2,O3 done;
```

图中绿色节点表示已实现并通过构建或实机验收的功能；灰色为剩余未完成工作。当前进度：111 项完成，5 项未完成，共 116 个工作包。

### 当前完成度表

| 功能领域 | 已完成 | 未完成 | 当前开发中 |
|---|---:|---:|---|
| 原生应用与核心基线 | 9 | 0 | — |
| `.circ` 与项目兼容 | 13 | 0 | — |
| 时序、存储与基础器件 | 11 | 0 | — |
| 编辑器与项目工作流 | 27 | 0 | — |
| 完整器件库验收 | 4 | 0 | — |
| 分析、Chronogram 与导出 | 18 | 0 | — |
| 外部语言、FPGA 与板卡 | 20 | 4 | 外部执行服务、SoC 硬件下载等 |
| 验证与发布 | 9 | 1 | HarmonyOS 真机安装交互（无设备） |
| **合计** | **111** | **5** | 共 **116** 个工作包 |

另有只读上游功能审计已完成，新增或拆分 15 个独立工作包；项目合并、外观编辑、测试向量、HEX 编辑、PLA 编辑、SoC 调试和导出格式等已纳入清单。

## 1. 原生应用与核心基线

- [x] Android SDK/JDK/Gradle 环境和 APK 构建
- [x] HarmonyOS DevEco 环境和签名 HAP 构建
- [x] Android 模拟器安装、启动、半加器交互和保存恢复
- [x] 64 位四态 Value、网络、确定性事件和事件队列
- [x] 多比特算术、复用器、D/T/JK/SR 触发器
- [x] 分层状态、时钟、同步寄存器文件
- [x] 全图事件传播器及 Android 半加器/振荡检查
- [x] `.circ` 基础读写、198 器件目录、31 板卡目录
- [x] 标准组件工厂和 Chronogram 信号轨迹内核

## 2. 新内核接入与项目兼容

- [x] Android `.circ` 几何网络到仿真模型的映射
- [x] HarmonyOS `.circ` 几何网络到仿真模型的映射
- [x] Android SAF 文件导入导出
- [x] HarmonyOS Picker 文件导入导出
- [x] `.circ` 写出后重新读取的结构与语义回归（两端现有样例双次写出稳定，鸿蒙 11 样例及未知 XML 合成语料通过）
- [x] 旧 v1 JSON 到 v2 网络模型迁移
- [x] 工程内多电路切换、主电路和库管理（电路树切换、主电路标记/设置、库列表与引用计数、添加/安全删除库）
- [x] 子电路实例、端口映射和独立实例状态接入传播器（专用 PulledNet/SplitterNet 展平与自定义外观仍需完善）
- [x] 分线器、总线、Tunnel、Power/Ground/Constant、位扩展与上拉/下拉
- [x] 完整 `.circ` 属性和未知库的无损往返（组件、库、主电路、根注释与未知属性保留；双次写出稳定）
- [x] 新内核替换旧应用的单比特组合模拟器（Android 旧主界面经 `LegacySimulationBridge` 使用四态多比特核心，反馈环/不支持拓扑回退旧模拟器并提示）
- [x] 项目合并、子电路依赖收集、重名处理与独立子电路导出（内部子电路；外部 VHDL/BLIF 文件依赖保留原引用）
- [x] 项目级仿真选项：`simlimit` 步数上限、未定义输入策略、随机种子/确定性、存储器初始未知值（两端核心、Simulator/TimedSimulation 语义、`.circ` 属性持久化与 `.circ` 页面选项对话框均已接入）

## 3. 时序、存储与基础器件

- [x] Counter、Up/Down Counter、Shift Register、Register
- [x] RAM、ROM、Dual RAM、地址/数据位宽和 HEX 内容
- [x] Clock 器件接入真实编辑器和传播器
- [x] 可控缓冲/反相器、三态与多驱动冲突
- [x] 可配置门输入数、负输入、门尺寸、朝向和位宽
- [x] Plexers 全部变体：Mux/Demux/Decoder/BitSelector/PriorityEncoder
- [x] Arithmetic 全部变体：Adder/Subtractor/Multiplier/Divider/Negator/Comparator/BitAdder/BitFinder/Shift
- [x] Floating Point 8/16 位格式、编码转换、舍入和特殊值语义（两端核心自检与构建通过）
- [x] Floating Point 18 个器件的统一行为验收（8/16/32/64 位；Java 13065 项与 ArkTS 872 项核心检查通过，修复 Java FMA 无穷符号与 ArkTS Negator/Absolute NaN 负载缺陷；报告见 `docs/device-acceptance-floating-point-*.md`）
- [x] BFH 两个器件的基础映射
- [x] RAM/ROM HEX 内容编辑、清除、加载、保存和地址跳转（raw/addressed/bytes；Android 已实测 RAM 字写回）

## 4. 编辑器与项目工作流

- [x] 新内核接入 Android Canvas 编辑器（放置/选择/移动/旋转/属性/撤销重做已实测）
- [x] 新内核接入 HarmonyOS ArkUI Canvas 编辑器（核心 74 项自检与签名 HAP 构建通过）
- [x] 撤销/重做命令接入全部现有编辑操作（添加、删除、移动、连线、清空、重置；Android 已实测，HarmonyOS 核心自检通过）
- [x] 组件添加/删除/移动/复制/粘贴/创建副本（两端已接入撤销/重做，Android 已实测）
- [x] 组件旋转（`.circ` 编辑器写入 facing；Android 已实测，HarmonyOS 核心自检通过）
- [x] 框选、多选、对齐、分布和属性批量编辑（两端 `CircSelectionOps` 核心与画布多选/对齐工具接入，支持批量删除/旋转/移动与撤销）
- [x] 导线绘制、选择、折点/拆分、节点合并、网络冲突与重叠诊断和导线删除（两端 `WireEdit`/编辑器核心与画布工具接入，支持撤销）
- [x] 组件标签编辑（Android 已实测撤销/重做，HarmonyOS 核心自检通过）
- [x] 组件属性表、朝向、位宽和输入数编辑（两端 `.circ` 编辑器；Android 已实测）
- [x] 分类器件箱和搜索（两端 198 器件目录，Android 放置已实测）
- [x] 器件收藏和电路树（收藏持久化、目录收藏过滤/置顶；按主电路根展开依赖树并标记主/当前/循环引用）
- [x] 仿真开始/暂停/单步/时钟半周期/重置/速度控制（Android 已实测，HarmonyOS Clock/POR 核心自检通过）
- [x] 自动保存、脏标记、崩溃恢复和最近项目（两端旧编辑器与 `.circ` 页面均已接入，核心自检与构建通过）
- [x] 横屏、平板、系统安全区、无障碍、大字体和 RTL（主界面与 `.circ` 界面：安全区/旋转配置、accessibility 描述与关键控件、大字体弹性布局、平板宽屏布局、Android RTL start/end；其余次要面板限制见 `docs/responsive-accessibility.md`）
- [x] 偏好设置界面与持久化存储（语言、主题、默认仿真速度、引脚/导线数值显示、外部工具路径占位、实验特性）
- [x] 主题与关键语言标签应用到主界面、`.circ` 界面及全部工作台/分析面板（Android/Harmony 主题调色板与英中关键标签；见 `docs/preferences-coverage.md`）
- [x] 对话框、动态行与关键诊断字符串主题/英中双语收尾（两端主题对话框构建器/调色板令牌、CircDocument 与主要工作台对话框及默认按钮本地化；见 `docs/preferences-coverage.md`）
- [x] 剩余工作台状态/报告细节文本与动态行主题刷新（两端 FPGA Commander/Board Editor 状态/验证/完整流程报告与对话框标签、K 图面板配色及 Preferences 浅/深一致性、Android 受限次级界面静态布局/对话框/生成报告行的英文资源与语言上下文切换均已完成；核心算法内部产生的诊断/错误详情文本保持原文并以外层本地化前缀包裹，作为接受的限制）
- [x] 外部工具路径、实验特性门控与其余偏好分类（显示网格/吸附/网格尺寸/自动保存间隔、实验功能入口门控、关于信息与恢复默认；两端设置界面与主画布应用）
- [x] 布局/外观切换、符号标签与引脚标签/位置覆盖、默认外观重置与符号预览（两端 `.circ` 界面；保留已有 `<appear>` XML）
- [x] 自定义图形符号外观编辑（`<appear>` 矩形/椭圆/线/折线/多边形/文本/anchor/port 解析、编辑、校验、预览、往返与重置；两端）
- [x] 引脚位置覆盖渲染/命中测试应用与 `path`/`curve`/`image` 形状编辑（两端外观工作区；图片预览为占位，曲线保存为 path）
- [x] 画布 Text/Image 注释（上游 Base 组件 XML）、扩展 Poke 工具（Pin/Button/DipSwitch/Switch/TwoWaySwitch/Slider/Joystick/Keyboard/Keypad）与子电路实例/作用域 Poke 交互（两端；Harmony 图片注释为占位渲染）
- [x] 组件 Z-order（置顶/置底）、撤销/重做历史列表（逐步跳转）与清空历史（两端）
- [x] 电路统计（两端当前电路/工程组件、库与类型、引脚、估算线网、存储/时钟、子电路实例）
- [x] 层次状态树导航与进入/退出子电路状态（两端树形路径、只读子电路检查、实时值摘要、循环/缺失保护）
- [x] 测试向量文件解析、组合/顺序执行及逐行通过/失败界面（Android 半加器 4/4 PASS 已实测，两端核心自检通过）

## 5. 完整器件库

统计口径：上游 `shared/component-catalog.json` 共 198 个可放置器件；“已接入”指两端 `.circ` 映射器均可建立仿真模型且器件版本已通过对应平台编译，不表示全部属性变体和实机场景已验收。当前已接入 **198/198（100% 器件映射）**，映射器剩余 **0 个**；两端各 198 个默认实例的真实映射器无头冒烟检查均通过。器件之外的完整功能按工作包统计：当前 **46 项已完成、41 项未完成，共 87 项**；后续集成和验收会更新该数字。

| 库 | 总数 | 已接入 | 剩余 | 未完成器件或说明 |
|---|---:|---:|---:|---|
| Wiring | 14 | 14 | 0 | 已全部接入；Clock/POR 已接入时间步进，双向电气场景仍需继续验收 |
| Gates | 13 | 13 | 0 | 已全部接入，包括 PLA 和输入取反 |
| Plexers | 5 | 5 | 0 | 已全部接入，包括 enable、disabled 和 tristate 变体 |
| Arithmetic | 13 | 13 | 0 | 已全部接入，包括符号模式、移位方式、多输入计数和 Bit Finder 类型 |
| FPArithmetic | 18 | 18 | 0 | 已全部接入 32/64 位格式；上游 8/16 位格式仍未实现 |
| Memory | 11 | 11 | 0 | 已全部接入；时序、HEX 和跨仿真状态场景仍需进一步验收 |
| I/O | 17 | 17 | 0 | 已全部接入；Telnet、Video、RTC 等平台适配需继续验收 |
| Input/Output-Extra | 8 | 8 | 0 | 已全部接入，包括示波器与 NE555 |
| TTL | 85 | 85 | 0 | 已全部接入，仍需逐个器件的统一语料与行为验收 |
| BFH-Praktika | 2 | 2 | 0 | Binary to BCD、BCD to seven segment 已接入 |
| HDL-IP | 2 | 2 | 0 | VHDL Entity、BLIF Component 已接入受限内核，完整语言与外部工具仍未完成 |
| TCL | 2 | 2 | 0 | TCL REDS console、TCL generic 已接入受限内核，完整解释器仍未完成 |
| Soc | 8 | 8 | 0 | 8 个器件均已建立模型；总线、VGA/JTAG 平台服务和 ELF/UI 工作流仍需完善 |
| **合计** | **198** | **198** | **0** | 器件映射完成度 **100%**，逐器件行为验收继续执行 |

- [x] Gates/Plexers/Arithmetic/Memory/Wiring/IO 主要器件族的图形、端口位置、朝向旋转、标签/数值与自动几何命中渲染（两端；TTL/FP/SoC/HDL/高级 IO 仍走回退方框）
- [x] TTL/FP/SoC/HDL/TCL/高级 IO/BFH 扩展图形与端口几何（两端：DIP 芯片/运算符/SoC/终端/PLA/示波器/555/BCD 等特征块、端口标签与朝向边界；非像素级一致）
- [x] 198 个器件的两端逐个行为验收（按库全部完成：Wiring 14、Gates 13、Plexers 5、Arithmetic 13、FP 18、Memory 11、I/O 17、IO-Extra 8、TTL 85、BFH 2、HDL-IP 2、TCL 2、Soc 8；报告见 `docs/device-acceptance-*.md`）
- [x] 198 器件跨库统一语料与逐属性变体收尾（615 个 `.circ` 变体，601 个成功映射，端口/几何 601/601 两端一致；修复 ArkTS 库 ID 解析/PLA、Java Shift Register、Soc JTAG 时钟等缺陷；见 `docs/device-acceptance-unified-corpus.md`）

器件之外的完整编辑器、组合分析、Chronogram、VHDL/BLIF/Tcl、FPGA 下载和板卡工作流仍按第 4、6、7 节执行，不能按 198 个已映射器件推算整体完成度。

### 正在集成与验收的工作

- Android 真值表、Chronogram 和子电路已接入真实 `.circ` 页面；半加器与真实子电路四种输入、波形单步/暂停和 CSV 导出已在模拟器验证；11 个现有样例的展开与事件仿真无头回归全部通过。
- HarmonyOS 真值表、Chronogram 和子电路适配已接入 `.circ` 页面，签名 HAP 全量构建通过；11 个现有样例的读取、展开和事件仿真全部通过，半加器/子电路四种输入与浮点 3.75 断言通过；设备交互仍待验证。
- 两端 `.circ` 未知 XML、toolbar 和 options 的无损往返代码已完成，Android 现有样例双次往返稳定；两端统一结构/语义回归继续执行。
- 两端 PLA 表格编辑器已接入 `.circ` 页面：可扫描当前电路中的标准 PLA、编辑乘积项表格与输入/输出取反、查看标准/LaTeX 形式，并在返回时写回 `.circ` 并重新映射仿真。
- 自动保存/草稿恢复、真值表 CSV/TXT/TeX 导入导出与反向生成电路、PDF 导出与 PNG 分享、31 块 FPGA 板卡模型/约束/DRC 核心均已实现并通过两端构建。
- K 图分组选择、SVG/TikZ 矢量导出、FPGA Commander 界面（板卡选择、自动引脚分配、约束编辑、DRC 与导出）已接入两端并通过 APK lint 与签名 HAP 构建。
- 项目仿真选项（`simlimit`、未定义输入策略、随机种子、存储器初始未知值）已从两端 `.circ` 页面的“仿真选项”对话框写入电路属性并应用到 Simulator/TimedSimulation。
- 偏好设置界面与持久化存储已接入两端首页（Android `PreferencesActivity`、HarmonyOS `PreferencesPanel`）。
- 两端画布已接入多选/框选/对齐/分布、导线绘制/拆分/合并/端点移动/诊断；JPEG/GIF/批量 ZIP 导出与 FPGA VHDL/Verilog 导出已接入界面。
- BLIF 核心已支持 `.latch`、`.subckt`、层次展平与顺序仿真，并解析 `.clock`/`.gate`/`.mlatch` 与 FSM 保留块。
- 两端系统打印与打印选项、VHDL 工作台、SoC RV32IM 汇编工作台、Tcl 控制台、FPGA 板卡编辑器、器件收藏/电路树/工程库管理已接入。
- Verilog 编辑/校验/规范化/仿真/导出工作台已接入；两端 18 个浮点器件完成行为验收并修复缺陷。
- Z-order、撤销/重做历史列表与清空历史、电路统计已接入两端编辑界面。
- SoC 断点/总线注入/跟踪/下载到参考内存、FPGA Commander 流程报告、BLIF 门合成/exdc 最小化/FSM 综合、批量目录/缩放/打印预览已接入两端。
- 层次状态树导航/只读子电路检查、外部工具脚本工作台、自定义库沙箱策略、上游/共享 `.circ` 回归（15 电路）与 ArkTS 198 器件冒烟验收完成。
- 两端 `.circ` 外观与布局工作区、VHDL 结构化图形编辑工作台、仿真器核心性能优化与反馈回路正确性修复完成。
- 偏好设置已应用到主界面与 `.circ` 界面；跨平台逐网络语料回归 18 电路/358 步一致；TTL 85 器件两端行为验收通过并修复 74181 引脚缺陷。
- 自定义 `<appear>` 符号外观编辑器已接入两端外观工作区；Gates/Plexers/Arithmetic/IO/SoC 等 70 个器件两端行为验收通过（报告见 `docs/device-acceptance-*.md`）。
- Memory 11 器件两端行为验收完成并修复多项缺陷；主界面与 `.circ` 界面的安全区/无障碍/大字体/平板布局/RTL 改进完成。
- 旧主界面接入新内核桥接，画布/Chronogram 性能优化（含环形缓冲与视口裁剪），主题与关键语言标签扩展到全部工作台/分析面板。
- Text/Image 注释、扩展 Poke 与子电路实例交互、Tcl 受控执行服务完成；Wiring 14 器件验收通过，198 器件已按全部 13 个库完成两端行为验收。
- 外观引脚位置覆盖渲染/path/curve/image 形状编辑、其余偏好分类、发布说明/限制文档与 `dist/` 签名发布包完成。
- 多帧动画 GIF 采集与目录导出体验、615 变体跨库统一语料与 601 项端口几何两端一致性验收完成。
- 主要器件族图形/端口/朝向渲染、主题对话框与双语文案收尾完成（对应拆分出两项细节收尾任务）。
- TTL/FP/SoC/HDL/TCL/高级 IO/BFH 扩展图形与端口几何完成；工作台主要状态/验证/报告双语与内嵌组件调色板覆盖扩展。
- 工作台/分析面板剩余状态、报告、验证文本与动态行主题收尾完成（核心算法原始错误详情保留并以前缀标注）。
- GitHub Release `v1.0.0` 已发布：Android debug/release APK、HarmonyOS 签名 HAP、lint 报告与 `SHA256SUMS`。
- 全部器件映射后，仍需完成 8/16 位浮点格式、全器件行为验收、平台服务接入、FPGA UI 与完整编辑器，才能视为全功能版本。

## 6. 分析、Chronogram 与导出

- [x] 真值表生成（两端已接入应用；Android 半加器与子电路四行结果已实测）
- [x] 真值表界面、表达式和最小化（两端 Quine-McCluskey、必要质蕴涵项和精确覆盖；复杂输入明确降级为未最小化 SOP）
- [x] Karnaugh 图（两端 1–4 变量 Gray 码、输出切换、0/1/X/E；Android 半加器实机验证）
- [x] 真值表 CSV/TXT 导入、CSV/TXT/TeX 导出和由表达式/真值表生成电路（两端核心自检和构建通过）
- [x] PLA 器件表格编辑器（两端可编辑表格、输入/输出取反、标准/LaTeX 显示，返回时写回 `.circ`）
- [x] K 图质蕴涵项分组、覆盖高亮、组选择与项表达式显示（两端核心与 K 图视图接入，Java 16 组用例与 4000 组随机交叉校验、Harmony 16 组用例通过）
- [x] Chronogram 信号选择、时间轴、缩放和游标（两端支持标签过滤与游标保持值；Android 已实测）
- [x] 信号日志过滤、搜索和 CSV 导出（Android 可见/全部信号，HarmonyOS 可见信号宽表）
- [x] 电路 PNG 图片导出（Android SAF 已实测并读回 2048×860 图片；HarmonyOS 离屏画布及签名 HAP 构建通过）
- [x] 图片分享与 PDF 导出（两端完整电路单页 PDF 与 PNG 系统分享，构建和生成器自检通过）
- [x] 系统打印与打印选项（Android PrintManager 打印就绪 PDF 与纸张/方向/缩放/灰度选项；HarmonyOS 打印选项面板、PrintKit 打印与分享回退）
- [x] 仿真器核心性能优化与组合反馈源预求值修复（两端，基准 1.14–4.31× 加速；见 `docs/performance-report.md`）
- [x] 大电路画布绘制与 Chronogram 日志性能优化（SignalTrace 环形缓冲、二分查找、视口裁剪与渲染缓存；基准 1.35–136×；见 `docs/performance-drawing-log.md`）
- [x] Chronogram step/real-time/clock 采集模式、时钟源、粒度、历史长度和 WaveDrom JSON 导出（两端核心自检通过）
- [x] SVG 1.1 与 TikZ 矢量导出（两端生成器、自检与 SAF/系统保存入口）
- [x] JPEG/GIF 导出与批量 ZIP 导出接入两端 `.circ` 界面（单电路静态 GIF；项目全部非空电路打包 ZIP）
- [x] 批量目录逐文件导出、导出缩放比例、GIF 延迟选项与打印机视图/打印预览（两端）
- [x] 自动多帧动画 GIF 采集界面（帧数/步进/延迟/循环/缩放）与批量目录导出体验优化（冲突重命名、目录信息/文件列表、ZIP 导出与 Harmony 沙箱说明）

## 7. 外部语言、FPGA 与板卡

- [x] VHDL 模型、解析、校验、生成与仿真核心（两端 `VhdlCore`：entity/architecture、端口/信号/常量/组件声明、组合赋值、条件/选择赋值、时钟进程与异步复位、组件实例、诊断与模板；Java/ArkTS 自检通过）
- [x] VHDL 编辑/校验/模板/仿真/导出工作台界面（两端 `VhdlEditorPanel`/`VhdlEditorActivity`，主界面入口已接入）
- [x] VHDL 结构化/图形化实体与架构编辑（端口/信号/语句表单编辑、块图预览、应用前校验；两端工作台）
- [ ] VHDL 外部仿真接口（Modelsim/Questa）与外部工具服务（两端外部工具工作台已支持路径配置、Questа/Vivado/Yosys 脚本生成与沙箱说明，待接入真实外部执行服务）
- [x] BLIF 组合 `.names` 读取、稳定生成和统一四态仿真（Java/Harmony 共同语料互读通过）
- [x] BLIF `.latch`、`.subckt`、层次展开与顺序仿真（按模型解析/展平、环检测、未知指令与注释保留）
- [x] BLIF `.clock`/`.gate`/`.mlatch` 解析校验、`.clock` 逻辑步进与 FSM 块/指令保留（两端自检通过）
- [x] BLIF `.gate` 逻辑合成、`.exdc` don't-care 最小化与 KISS FSM 提取/二进制状态编码综合（两端核心自检通过）
- [x] 移动端受限 Tcl 解释器核心（两端，支持常用命令/过程/表达式/列表字符串，带命令/递归/输出预算与危险命令禁用）
- [x] Tcl 控制台界面（两端脚本编辑、运行、示例、清空与保存脚本/输出，主界面入口已接入）
- [x] Tcl 受控执行服务接入（两端 `HdlTclComponents` 集成受限 TclInterpreter：脚本/行执行、端口变量注入、预算/历史/沙箱限制；见 `docs/tcl-controlled-execution.md`）
- [x] Verilog 可综合子集解析、校验、规范化输出与四态仿真核心（两端 `VerilogCore`，支持模块/端口/线网/assign/表达式/实例/always 时钟块，带诊断）
- [x] Verilog 编辑/校验/规范化/仿真/导出工作台界面（两端，主界面入口已接入）
- [ ] Yosys 外部服务与外部工具调用界面（已支持路径配置与 Yosys 脚本生成/保存，待接入真实执行服务）
- [x] FPGA Commander 界面：31 板选择、端口提取、自动引脚分配、约束编辑/清除、DRC 报告与约束文本/CSV 导出（两端已接入 `.circ` 页面）
- [x] FPGA 网表映射与 VHDL/Verilog 生成（两端 `FpgaNetlist`/`FpgaHdlGenerator` 核心与 FPGA Commander 导出入口；支持门、常量、分线器、Tunnel、DFF/Register，其他器件明确报告不支持）
- [x] 31 块板卡模型加载、引脚数据与约束 DRC 校验（两端全部 31 板自检通过；硬件下载验证未做）
- [ ] Vivado/Quartus 下载外部工具服务（已支持 Vivado/Quartus Tcl 与约束占位脚本生成，待接入真实执行/下载服务）
- [x] JAR/自定义库兼容策略与沙箱说明（两端 `CustomLibraryPolicy` 清单/扩展名/魔数校验，禁止默认 JAR 加载；见 `docs/custom-library-sandbox.md`）
- [x] SoC RV32IM 汇编工作台：编辑、汇编、反汇编/Listing、运行/单步/重置、寄存器查看、HEX/Listing 导出（两端核心与界面，主界面入口已接入）
- [x] SoC 断点、内存/总线注入、执行与总线跟踪窗口、下载到参考 CPU 内存与 BIN 导出（两端）
- [ ] SoC 真实硬件下载适配器
- [x] 自定义 FPGA 板卡编辑与保存（两端编辑器界面：字段/引脚/组件/时钟编辑、校验、XML 与目录保存）
- [x] FPGA Commander 流程报告视图（板卡/端口/约束/自动分配/DRC/网表/HDL 导出状态/步骤清单，支持文本导出）

## 8. 验证与发布

- [x] 两端统一语料逐网络结果回归（18 个电路/358 步组合，Java 与 ArkTS 输出逐网络一致，见 `docs/corpus-per-net-regression.md`）
- [x] TTL 85 器件两端无头行为验收（Java/ArkTS 2321 项断言通过，修复 Java 74181 A=B 引脚方向缺陷；见 `docs/device-acceptance-ttl.md`）
- [x] Gates/Plexers/Arithmetic/IO/IO-Extra/BFH/HDL-IP/TCL/Soc 两端行为验收（1553+39 器件向量通过；修复 ArkTS 映射器多路复用器/解码器 eager 路径、Soc 内存初始化、IO 别名与 Java 74181/BLIF 模板缺陷）
- [x] Memory 11 器件两端行为验收（870 项共享校验 + 121 项独立断言通过；修复 ArkTS 默认外观/触发器别名/Counter 未知态/字节使能未知位、Java Counter max 解析/ROM line 模式/端口坐标等缺陷；见 `docs/device-acceptance-memory.md`）
- [x] `.circ` 上游/共享样例回归（15 个电路：两端读写稳定、序列化字节一致、展开映射仿真通过；修复 ArkTS 注释/未知节点保序与展平 PULL/分线器语义）
- [x] Android 新编辑器安装启动和交互验证（模拟器安装 APK，Preferences/外部工具/Tcl/Verilog/VHDL/SoC 六个工作台启动无崩溃；SoC 汇编+运行 34 步 a0=0x37 通过；.circ 迁移、外观对话框与半加器界面验证）
- [x] Android lint、APK 签名与发布包（lint 0 error；`assembleRelease` 产出已签名 APK，未配置发布密钥时回退 debug 签名；`dist/` 与 `SHA256SUMS` 已生成）
- [ ] HarmonyOS ArkTS 检查、签名 HAP 与安装验证（ArkTS 编译与签名 HAP 构建通过，HAP ZIP 完整性校验通过；HarmonyOS 真机安装交互未验证）
- [x] 功能/限制/发布说明与打包脚本（`docs/release-notes.md`、`docs/limitations.md`、`docs/release-guide.md`、`scripts/build-release.sh`）
- [x] GitHub Release 资产上传与正式版本发布（`v1.0.0`，上传 Android debug/release APK、HarmonyOS 签名 HAP、lint 报告与 SHA256SUMS）

## 并行分工规则

- 轨道 A：映射、文件格式、仿真和器件内核。
- 轨道 B：编辑命令、Android UI、HarmonyOS UI。
- 轨道 C：存储、浮点、TTL、SoC 等独立器件族。
- 轨道 D：真值表、Chronogram、导出、FPGA 和板卡。
- 主线：接口审查、跨端一致性、构建、实机验证和 GitHub 推送。
