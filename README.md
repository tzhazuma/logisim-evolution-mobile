# Logisim Evolution Mobile

将 [Logisim Evolution](https://github.com/logisim-evolution/logisim-evolution) 的核心数字电路设计与模拟体验迁移到原生 Android 和 HarmonyOS。

当前原生版本以 `0fbe8f35fdbc5f5eed3912439974052b9d721d69` 上游源码为行为参考，采用各平台原生 UI 和独立的移动电路模型。桌面版依赖 Swing/AWT 的界面不能直接运行于移动端，因此本项目按层迁移信号语义、模拟器和编辑交互。

## 当前范围

- 原生读取、写出和仿真 Logisim Evolution `.circ` 工程，保留未知 XML、工具栏和选项。
- 上游目录中的 198 个可放置器件均可在两端建立默认仿真模型；逐器件属性变体和行为验收仍在继续。
- 64 位四态信号、确定性事件传播、多比特总线、分线器、多驱动冲突和振荡检测。
- 时序与存储器件、8/16/32/64 位浮点、TTL、受限 HDL/BLIF/Tcl 和 SoC 模型。
- 多电路切换、子电路展开、独立实例状态、Clock/POR 时间步进、项目合并与独立子电路导出。
- 真值表、布尔表达式与 Quine-McCluskey 最小化、Karnaugh 图及质蕴涵项分组高亮、带采集选项和 WaveDrom 的 Chronogram、信号过滤、游标和 CSV 导出。
- 测试向量组合/顺序执行、RAM/ROM HEX 编辑、PLA 表格编辑、触控结构编辑、标签、复制/粘贴、旋转、属性、撤销/重做、仿真速度与时间控制。
- 真值表 CSV/TXT 导入、CSV/TXT/TeX 导出与由表达式/真值表生成电路。
- 自动保存、离线草稿恢复与最近项目；电路 PNG、单页 PDF 导出与 PNG 系统分享。
- 31 块 FPGA 板卡的模型、引脚数据与约束/DRC 核心，以及板卡选择、自动引脚分配、约束编辑和 DRC/约束导出的 FPGA Commander 界面。
- SVG 与 TikZ 矢量电路导出、项目仿真选项（步数上限、未定义输入策略、随机种子、存储器初始未知值）及选项对话框。
- 偏好设置界面（主题、语言、默认速度、显示开关、工具路径）、JPEG/GIF/批量 ZIP 导出，以及 FPGA 网表与 VHDL/Verilog 导出。
- 画布多选/框选/对齐/分布、批量属性编辑、导线绘制/拆分/合并/端点移动与网络诊断。
- BLIF `.latch`/`.subckt`/`.clock` 层次展开与顺序仿真，VHDL 子集解析/生成/仿真核心，RV32IM SoC 汇编器/反汇编器/参考 CPU 核心。
- 系统打印与打印选项（纸张/方向/缩放/灰度）、VHDL 工作台与 SoC RV32IM 汇编工作台。
- 受限 Tcl 解释器与控制台、自定义 FPGA 板卡编辑器，Verilog 编辑/仿真工作台与可综合子集核心。
- 8/16/32/64 位浮点 18 器件行为验收，Z-order、撤销/重做历史列表与电路统计。
- SoC 断点与总线追踪、FPGA Commander 流程报告、BLIF 门合成/exdc 最小化/FSM 综合，批量目录/缩放/打印预览。
- 层次状态树导航与只读子电路检查、外部工具脚本工作台（Yosys/Questa/Vivado/Quartus）、自定义库沙箱策略。
- 电路外观/布局切换与外观重置、VHDL 结构化图形编辑工作台，仿真器核心性能优化（1.14–4.31×）。
- 主界面与 `.circ` 界面的主题/速度/显示偏好应用，跨平台逐网络语料回归与 TTL 85 器件行为验收。
- 自定义 `<appear>` 符号外观编辑，以及 Gates/Plexers/Arithmetic/IO/SoC/Memory 等器件族的双平台行为验收。
- 主界面与 `.circ` 界面的安全区、无障碍描述、大字体弹性布局、平板宽屏与 Android RTL 改进。
- 旧主界面新内核桥接、画布视口裁剪/渲染缓存与 Chronogram 环形日志优化，全工作台主题与关键中英标签覆盖。
- Text/Image 画布注释、扩展 Poke 与子电路交互、Tcl 受控执行服务，以及全部 13 个库共 198 个器件的双平台行为验收。
- 外观引脚位置覆盖与 path/curve/image 形状、显示网格/吸附/自动保存间隔等偏好分类、发布说明/限制文档与发布包。
- 多帧动画 GIF 采集、批量目录导出体验优化，以及 615 变体跨库统一语料与 601 项端口几何一致性验收。
- 主要器件族的上游风格图形/端口/朝向渲染（含 TTL/FP/SoC/HDL/TCL/高级 IO/BFH 特征块）、主题对话框与关键双语提示。
- 器件收藏、电路依赖树、主电路与工程库管理，扩展的项目仿真选项与偏好存储。
- Android SAF 与 HarmonyOS 系统文件选择器。

共享旧版 JSON 格式见 [`shared/circuit-schema.json`](shared/circuit-schema.json)，`.circ` 回归样例见 [`shared/examples/`](shared/examples/)。当前完成项、限制和剩余工作以 [`docs/remaining-tasks.md`](docs/remaining-tasks.md) 为准；Java 核心器件验收记录见 [`docs/device-acceptance-java.md`](docs/device-acceptance-java.md)。

## 工程

- `android/`：原生 Java、Android View/Canvas、AGP 工程
- `harmony/`：ArkTS、ArkUI Canvas、Stage 模型工程

各目录包含对应平台的构建与操作说明。完整编辑器、组合分析扩展、外部语言工具链、FPGA 下载和板卡工作流仍在持续迁移。

## 发布与限制

- 发布说明：[`docs/release-notes.md`](docs/release-notes.md)
- 已知限制与未支持项：[`docs/limitations.md`](docs/limitations.md)
- Android APK / HarmonyOS HAP 构建、签名与安装指南：[`docs/release-guide.md`](docs/release-guide.md)
- 一键发布脚本：[`scripts/build-release.sh`](scripts/build-release.sh)（构建 debug/release APK、Android lint 与 HarmonyOS 签名 release HAP，产物与 `SHA256SUMS` 输出到已忽略的 `dist/`）

## 许可

本项目采用 GNU General Public License v3.0，与上游一致。详见 [`LICENSE.md`](LICENSE.md)。
