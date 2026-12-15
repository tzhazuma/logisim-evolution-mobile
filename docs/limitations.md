# 已知限制与未支持项

本文件按设备/平台与功能域汇总当前版本的已知限制，内容依据 `README.md`、`docs/remaining-tasks.md` 以及 `docs/` 下各验收/回归报告（截至 2026-12-16）。标记为“未完成/待验证”的内容不应视为已交付。`docs/remaining-tasks.md` 中仍为 `[ ]` 的工作包是权威剩余任务清单。

## 1. 发布包与设备验证

- Android 发布签名在没有完整提供 `LOGISIM_RELEASE_*` 变量/属性时会回退到 debug signingConfig，产物虽已签名可安装，但不是正式发布签名。
- HarmonyOS 签名材料保存在本机 `harmony/build-profile.json5`，未配置签名时只生成 `entry-default-unsigned.hap`，无法安装到真机；签名材料不得提交。
- Android 模拟器已做过部分交互验证（半加器、保存恢复、六个工作台启动、SoC 汇编运行、真值表/Chronogram/HEX 等场景），但未覆盖全部界面与真实设备矩阵。
- HarmonyOS 已完成无头核心验收与签名 HAP 构建，但真机/设备交互与余下界面交互仍待验证；`docs/responsive-accessibility.md` 记录其验证仅限静态检查。
- 当前 Android 版本为 `1.0.0`（versionCode 2），HarmonyOS `harmony/AppScope/app.json5` 仍为 `0.1.0`（versionCode 1000000），两侧版本号尚未统一，正式发布前需确认是否同步更新。
- 发布脚本 `scripts/build-release.sh` 依赖本机 Android SDK/JDK 与 DevEco Studio 工具环境，不提供签名口令，也不替代人工检查 lint 报告、签名证书与真机安装结果。

## 2. Android / HarmonyOS 平台差异

### Android

- 包名 `com.logisim.evolution.mobile`，minSdk 26 / targetSdk 36，Java 17；原生 Java + View/Canvas，不依赖 Compose/AndroidX/第三方运行库。
- RTL 仅通过 `supportsRtl` 与主界面/`.circ` 界面的 `start/end` 布局改善，未触及的次要界面仍可能使用物理 `left/right` 属性。
- 主题/语言覆盖主界面、`.circ` 界面与工作台/分析面板的关键标题/按钮；`AlertDialog`、选择器内部及大量动态行、状态消息、toast、错误/诊断文本仍为中文或平台默认主题，动态创建行可能需下次 `onResume` 才完整重绘。
- 无障碍覆盖关键自定义画布/按钮与描述，未实现完整 TalkBack 流程与画布逐元素探索。
- 安全区/大字体/平板横屏改进限于主要界面（`MainActivity`、`CircDocumentActivity`），次要编辑器/面板未全面改造。

### HarmonyOS

- bundle `com.logisim.evolution.mobile`，Stage 模型，compile/target SDK 26.0.0，compatible 5.0.5(17)。
- 未实现主动 RTL 支持（布局混用显式左右边距/回调，ArkUI 自动镜像有限）。
- 响应式仅为有限改进（宽屏增加内边距与更密的操作按钮网格），`.circ` 画布与侧栏未重排为多栏布局。
- 语言覆盖关键标题/按钮/标签；多数状态消息、校验诊断、对话框/浮层和生成报告内容仍为中文。
- 部分面板内部小芯片组件使用固定深色字面量，`CircDocumentPanel` 在极大字体下部分固定高度区域可能仍被裁剪。
- 图片注释为占位渲染；设备交互与余下界面交互待验证。

## 3. 外部进程、JAR 与自定义库

- **禁止外部进程执行**：Android 与 HarmonyOS 应用不会启动 Yosys、ModelSim/Questa、Vivado、Quartus 等外部可执行文件；`ExternalToolService` 的 `EXTERNAL_EXECUTION_SUPPORTED` 为 `false`。外部工具工作台只校验路径、保存偏好并生成/复制/导出确定性脚本与约束占位文件；这些脚本需在桌面工具链运行，且生成的 HDL/约束占位需要用户补充真实文件。
- 路径校验仅做绝对路径/语法/存在性（及 Android 可执行位）检查；HarmonyOS 沙箱无法授予外部执行，已存在路径也标记为 `NOT_EXECUTABLE`。
- **禁止 JAR/类加载**：`JAR_LOADING_ALLOWED_BY_DEFAULT = false`，应用不存在 JAR/class 加载 API，不能直接运行桌面版 Logisim JAR 库或第三方 Java 器件库。
- 自定义库策略仅接受声明式清单与安全相对路径，按扩展名白名单（`.circ`、`.json`、`.xml`、`.txt`、`.md`、`.csv`、`.png`、`.svg`、`.vhd`/`.vhdl`、`.v`/`.sv`、`.hex`）和二进制魔数检查（拒绝 ZIP/JAR、class、ELF、PE/MZ、Mach-O）校验；不提供完整第三方库兼容层或解包执行能力。

## 4. 仿真与器件

- 198/198 目录器件已接入两端映射器并可建立默认模型，13 个库均已提交两端行为验收报告；但以下工作仍未完成：
  - 器件图形、端口位置、朝向和属性与上游完全一致；
  - 198 器件跨库统一语料、逐属性变体验收与收尾；
  - Telnet、Video、RTC 等依赖平台服务的器件行为/平台适配仍需继续验收；Wiring 双向电气场景仍需继续验收。
- 组合反馈环或不受支持拓扑经旧主界面桥接时会回退到旧模拟器并给出提示；旧版单比特编辑器与 v1 JSON 仅作兼容保留，新功能以 `.circ` 与四态多比特核心为准。
- 主电路/子电路映射中，子电路的专用 `PulledNet`/`SplitterNet` 展平与自定义外观仍需完善。
- Boolean 最小化在复杂度上限时会降级为未最小化规范 SOP，不做穷尽最小化。
- 算术语义以四态/位宽规则实现；浮点 8/16/32/64 位共 18 个器件已做两端行为验收并修复已知缺陷（见 `docs/device-acceptance-floating-point-*.md`），但属核心验收而非完整桌面浮点编辑器交互验收。

## 5. 编辑器、外观与项目工作流

- 自定义 `<appear>` 外观编辑支持矩形/椭圆/线/折线/多边形/文本/anchor/port 的解析、编辑、校验、预览、往返与重置；**`path`/`curve`/`image` 等形状编辑未实现**。
- 引脚位置覆盖（pin location override）尚未应用到渲染。
- 子电路自定义外观仍需继续完善；HarmonyOS 图片注释为占位渲染。
- 多语言/主题收尾未完成（见第 2 节）；部分偏好分类（外部工具路径、实验特性与其余分类）未完整落地。
- 自动多帧动画 GIF 采集界面与批量目录选择体验未完成；当前 GIF 导出为单电路静态帧。
- 项目合并/独立子电路导出保留外部 VHDL/BLIF 文件依赖的原引用，不内联外部文件内容。

## 6. 外部语言与 SoC

- **VHDL**：支持 entity/architecture、端口/信号/常量/组件声明、组合赋值、条件/选择赋值、时钟进程与异步复位、组件实例、诊断/模板与表单化结构编辑；不是完整 VHDL 编译器/仿真器，不支持外部 ModelSim/Questa 仿真接口，图形工作台也不是自由绘制的完整原理图编辑器。
- **Verilog**：支持可综合子集（模块/端口/线网/`assign`/表达式/实例/`always` 时钟块）解析、校验、规范化、四态仿真与导出；不是完整 IEEE Verilog，不能调用 Yosys 外部服务做综合或完整语义验证。
- **BLIF**：支持 `.names`、`.latch`、`.subckt`、`.clock`、`.gate`、`.mlatch`、FSM 保留块、门合成、`.exdc` 最小化与 KISS FSM 综合；未知指令/不支持原语/参数会产生诊断，不能覆盖完整 BLIF 语法与全部综合能力。
- **Tcl**：仅为受限解释器子集，缺失完整 Tcl 特性（无文件/通道/套接字、无 `namespace`/`trace`/`uplevel`/`array`/`dict`/`switch`/`catch` 等），禁止 `exec`、`open`、`socket`、`source`、`load`、`file`、`glob`、`cd`、`pwd`、`exit`、`after`、`clock`、`env`、`namespace`、`interp` 等危险命令；受预算限制（默认每 `eval` 1000 条命令、递归深度 32、`puts` 输出 16384 字符、脚本长度 65536 字符、历史 32 条）；解释器内部单个字符串变量/结果在求值期间不做大小限制；ArkTS 侧内联 `script` 仍会在构造时由旧 `RestrictedTclConsole` 执行一次以兼容协议，受控服务为权威时钟沿输出；旧受限控制台专有命令（`force`、`examine`、`echo`、`run`、`info` 等）不再自动走旧解释器。
- **SoC**：RV32IM 为参考 CPU 核心与汇编/反汇编工作台；SoC 断点、内存/总线注入、总线追踪、下载到参考 CPU 内存与 HEX/BIN 导出已接入，但真实硬件下载适配器缺失，SoC 总线/VGA/JTAG 平台服务与 ELF/UI 工作流仍需完善，不能把参考内存下载等同于硬件烧录。

## 7. FPGA 与板卡

- 31 块板卡模型、引脚约束与 DRC 核心及 FPGA Commander 界面已实现，但硬件下载验证未做，也未接入真实 Vivado/Quartus 执行/下载服务（只生成脚本与约束占位）。
- FPGA 网表 HDL 生成支持门、常量、分线器、Tunnel、DFF/Register；其他器件会明确报告不支持。生成的 VHDL/Verilog 仍需要桌面工具链补充板卡相关文件并验证。
- 自定义 FPGA 板卡编辑器校验/保存 XML 与目录，但软件模型/DRC 结果不等同于真实板卡时序与电气验证。
- 引脚位置、封装与约束文件格式覆盖以现有 31 板模型为准，未验证的板卡/器件组合需要按流程报告确认。

## 8. 分析、Chronogram、导出与打印

- 真值表/K 图/K 图分组与最小化面向移动端规模；超出最小化复杂度上限的表达式降级为未最小化 SOP；K 图为 1–4 变量。
- Chronogram 支持 step/real-time/clock 采集模式、过滤/搜索/游标与 CSV/WaveDrom 导出；HarmonyOS CSV 导出为可见信号宽表，Android 支持可见/全部信号；自动多帧动画 GIF 采集界面未完成。
- PNG/JPEG/GIF/PDF/SVG/TikZ/ZIP/TeX 等导出与系统打印均已接入，但图像导出受内存/像素上限保护；PDF 为单页完整电路；系统打印与分享依赖平台打印/分享服务，其实际设备行为需按目标设备验证。
- 大电路性能优化（信号环形缓冲、视口裁剪、渲染缓存等）已做基准验证，但极端规模电路的内存占用与流畅度仍受移动设备限制。

## 9. 验收口径说明

- `docs/device-acceptance-*.md` 与 `docs/corpus-per-net-regression.md` 主要是**无头（headless）核心级验证**，通过桌面 JVM/Node 运行转译后的核心代码完成，不包含完整 UI 交互或真机安装验证；验收报告明确记录了未运行 Gradle/hvigor 的情况。
- “198 个器件已接入/验收”指目录器件映射与逐器件默认行为向量，不表示完整上游属性编辑器、全部外观变体、平台服务器件与全部交互场景已验收。
- “剩余任务”状态以 `docs/remaining-tasks.md` 为准（当前清单为 99 项完成、14 项未完成，共 113 个工作包，且部分已完成项仍注明验收/真机限制）。
