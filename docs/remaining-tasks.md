# 全功能移植剩余任务与执行路线

本清单以 2026-12-14 当前仓库为准。`[x]` 表示已有生产实现并至少通过对应平台编译；`[ ]` 表示未完成。编译通过不等于完整功能验收。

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

- [ ] Android `.circ` 几何网络到仿真模型的映射（开发中）
- [ ] HarmonyOS `.circ` 几何网络到仿真模型的映射（开发中）
- [ ] Android SAF 文件导入导出（开发中）
- [ ] HarmonyOS Picker 文件导入导出（开发中）
- [ ] `.circ` 写出后重新读取的结构与语义回归
- [ ] 旧 v1 JSON 到 v2 网络模型迁移
- [ ] 工程内多电路切换、主电路和库管理
- [ ] 子电路实例、端口映射和状态树接入传播器
- [ ] 分线器、总线、Tunnel、Power/Ground/Constant、位扩展与上拉/下拉
- [ ] 完整 `.circ` 属性和未知库的无损往返
- [ ] 新内核替换旧应用的单比特组合模拟器

## 3. 时序、存储与基础器件

- [ ] Counter、Up/Down Counter、Shift Register、Register
- [ ] RAM、ROM、Dual RAM、地址/数据位宽和 HEX 内容
- [ ] Clock 器件接入真实编辑器和传播器
- [ ] 可控缓冲/反相器、三态与多驱动冲突
- [ ] 可配置门输入数、负输入、门尺寸、朝向和位宽
- [ ] Plexers 全部变体：Mux/Demux/Decoder/BitSelector/PriorityEncoder
- [ ] Arithmetic 全部变体：Adder/Subtractor/Multiplier/Divider/Negator/Comparator/BitAdder/BitFinder/Shift
- [ ] Floating Point 全部 18 个器件及特殊值语义
- [ ] BFH 两个器件

## 4. 编辑器与项目工作流

- [ ] 新内核接入 Android Canvas 编辑器
- [ ] 新内核接入 HarmonyOS ArkUI Canvas 编辑器
- [ ] 撤销/重做命令接入全部编辑操作
- [ ] 组件添加/删除/移动/旋转/复制/粘贴/复制副本
- [ ] 框选、多选、对齐和属性批量编辑
- [ ] 导线折点、节点合并、网络冲突检测和导线删除
- [ ] 组件属性表、标签、朝向、位宽和输入数编辑
- [ ] 分类器件箱、搜索、收藏和电路树
- [ ] 仿真开始/暂停/单步/时钟半周期/重置/速度控制
- [ ] 自动保存、脏标记、崩溃恢复和最近项目
- [ ] 横屏、平板、系统安全区、无障碍、大字体和 RTL
- [ ] 多语言、主题与偏好设置

## 5. 完整器件库

- [ ] Wiring 全部 14 个器件
- [ ] Gates 全部 13 个器件
- [ ] Plexers 全部 5 个器件
- [ ] Arithmetic 全部 13 个器件
- [ ] FPArithmetic 全部 18 个器件
- [ ] Memory 全部 11 个器件
- [ ] I/O 全部 17 个器件
- [ ] I/O Extra 全部 8 个器件
- [ ] TTL 全部 85 个器件及逐个功能验证
- [ ] SoC 全部 8 个器件、RV32IM/Nios2/DMA/VGA 适配
- [ ] HDL-IP 和 TCL 组件
- [ ] 器件图形、端口位置、朝向和属性与上游一致

## 6. 分析、Chronogram 与导出

- [ ] 真值表生成（两端开发中）
- [ ] 真值表界面、表达式和最小化
- [ ] 组合分析、Karnaugh 图、PLA 和测试向量
- [ ] Chronogram 信号选择、时间轴、缩放和游标
- [ ] 信号日志过滤、搜索和 CSV 导出
- [ ] 电路图片导出、分享、PDF 和打印
- [ ] 大电路增量传播、绘制和日志性能优化

## 7. 外部语言、FPGA 与板卡

- [ ] VHDL 模型、解析、编辑和生成
- [ ] VHDL 仿真接口及 Modelsim/Questa 外部服务
- [ ] BLIF 读取、生成和仿真
- [ ] Tcl 控制台及移动端解释器/受控执行服务
- [ ] Verilog 导入和 Yosys 外部服务
- [ ] FPGA 映射、DRC、HDL 生成和引脚约束
- [ ] 31 块板卡的实际映射与校验
- [ ] Vivado/Quartus 下载外部工具服务
- [ ] JAR/自定义库兼容策略与沙箱说明

## 8. 验证与发布

- [ ] 两端统一语料逐网络结果回归
- [ ] 全部器件的无头行为验证
- [ ] `.circ` 真实上游项目回归
- [ ] 两端新编辑器安装启动和交互验证
- [ ] Android lint、APK 签名与发布包
- [ ] HarmonyOS ArkTS 检查、签名 HAP 与安装验证
- [ ] 全功能版本说明、限制说明和 GitHub 发布

## 并行分工规则

- 轨道 A：映射、文件格式、仿真和器件内核。
- 轨道 B：编辑命令、Android UI、HarmonyOS UI。
- 轨道 C：存储、浮点、TTL、SoC 等独立器件族。
- 轨道 D：真值表、Chronogram、导出、FPGA 和板卡。
- 主线：接口审查、跨端一致性、构建、实机验证和 GitHub 推送。
