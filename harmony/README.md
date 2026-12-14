# Logisim Mobile · HarmonyOS（原生 ArkTS HAP）

触屏数字电路编辑器 + 四态逻辑模拟器，Logisim Evolution 的 HarmonyOS 原生移植（不依赖任何第三方运行库，仅用 ArkTS / ArkUI Canvas / `@kit.ArkData` preferences）。

- bundle：`com.logisim.evolution.mobile`
- version：`0.1.0`
- 模块：Stage 模型，`entry` 为 HAP
- 共享格式：`../shared/circuit-schema.json`（`logisim-mobile` v1），默认电路为 `../shared/circuits/half-adder.json` 的逐字副本

## 工程结构

```
harmony/
├─ AppScope/app.json5                    应用级配置（bundle/版本/图标）
├─ AppScope/resources/…                  应用名、分层图标
├─ build-profile.json5                   compile 26.0.0 / compatible 5.0.5(17) / target 26.0.0
├─ hvigorfile.ts                         appTasks
├─ oh-package.json5                      modelVersion 26.0.0
├─ hvigor/hvigor-config.json5
└─ entry/
   ├─ build-profile.json5                hap 模块，仅 default target
   ├─ hvigorfile.ts                      hapTasks
   ├─ oh-package.json5
   ├─ obfuscation-rules.txt
   └─ src/main/
      ├─ module.json5                    EntryAbility、main_pages、分层图标
      ├─ resources/base/…                中文文案、颜色、main_pages、图标
      └─ ets/
         ├─ entryability/EntryAbility.ets   loadContent('pages/Index')
         ├─ model/CircuitEngine.ets        电路模型 + JSON 校验 + 四态传播 + 编辑引擎
         ├─ view/CircuitCanvas.ets         Canvas 绘制、命中测试、手势与交互
         ├─ store/CircuitStore.ets         preferences 持久化（key: circuit）
         └─ pages/Index.ets               页面骨架、工具栏、状态栏
```

## 交互说明

| 操作 | 行为 |
| --- | --- |
| 选择模式（默认） | 点按输入元件切换 0/1 并立即重算；点按其他元件选中；拖动元件移动位置；在空白处拖动平移画布 |
| 连线模式 | 先点按源元件（输出端/门），再点按目标元件；系统按触点位置就近选择输入端口 0/1 |
| 删除模式 | 点按元件删除元件及其全部连线；点按连线删除该连线 |
| 底部元件按钮 | 在当前视图中心添加 输入/输出/AND/OR/XOR/NOT/NAND/NOR |
| 双指捏合 | 以捏合中心为锚点缩放（0.3×–3×），同时支持双指平移 |
| 右下角 −／适应／+ | 缩小、适应全部元件、放大；右侧显示当前缩放百分比 |
| 保存 | 把当前电路序列化为 `logisim-mobile` v1 JSON 写入 preferences |
| 读取 | 从 preferences 恢复上次保存的电路 |
| 重置示例 | 重新载入内置半加器 |
| 清空 | 二次确认后清空画布（不影响已保存数据） |

启动时若 preferences 中有存档则自动恢复，否则加载半加器示例。

## 信号语义（对应上游 Logisim `Value`）

- **0 / 1**：确定的低/高电平。
- **X**：端口没有任何驱动，或所有驱动都是 X。
- **E**：同一输入端口存在互相冲突的已知驱动（0 与 1 同时驱动）；或门的输入中出现无法被控制值覆盖的 X。

门的求值：AND/OR 的控制值优先（`0 AND X = 0`，`1 OR X = 1`）；其余含 X 的 AND/OR 输出 E；NOT(X) = E；XOR 任一输入为 X 时输出 E。多驱动时忽略 X 驱动，只在已知值冲突时产生 E。

迭代传播使用不动点求解：每轮对所有元件重新求值，直到状态不再变化；超过 `max(64, 6n+24)` 轮仍未稳定时，统计反复变化的元件（变化次数 ≥ 4）标记为**振荡**并置为 E，随后继续传播到下游。画布上该元件标签下方显示红色「振荡」，页头状态徽标显示「振荡」。

## 引脚与几何

- 元件以 `x, y` 为中心，尺寸 96×64（电路坐标）。
- 输入元件在最右侧有 1 个输出端口；输出元件在最左侧有 1 个输入端口；NOT 有 1 个输入；其余门有 2 个输入（左右上下跨距 ±16）。
- 连线绘制为三段折线（水平—垂直—水平），颜色随信号变化：绿=1，灰=0，蓝=X，红=E。
- 画布不做自动布线持久化，连线几何由端点实时计算，因此拖动元件不会破坏连接。

## JSON 兼容

`CircuitEngine.parseCircuitJson` 严格校验：`format === "logisim-mobile"`、`version === 1`、`name` 非空、元件 `id` 匹配 `^[A-Za-z0-9_-]+$`、`type` 属于 8 种、经纬坐标为数字、id 不重复、连线端点存在且 `input` 在目标端口范围内、禁止自环。任何不满足的输入返回错误提示，不会破坏当前画布。

保存输出只写入 schema 允许的字段：`input` 元件带 `value`，其余元件不带，便于与共享 schema 双向交换。

## 构建与运行

在 DevEco Studio 26.0（API 26 SDK，hvigor 6.26.2）中：

1. `File > Open` 选择本 `harmony` 目录，等待 Sync 完成。
2. `Build > Build Hap(s)/APP(s) > Build Hap(s)`。
3. 连接真机或启动模拟器后 `Run 'entry'`。真机安装需要 IDE 自动签名（`Project Structure > Signing Configs > Automatically generate signature`）。

命令行（在 `harmony` 目录执行；使用 DevEco 自带 hvigor）：

```bat
set DEVECO_SDK_HOME=C:\Program Files\Huawei\DevEco Studio\sdk
set JAVA_HOME=C:\Program Files\Huawei\DevEco Studio\jbr
set NODE_HOME=C:\Program Files\Huawei\DevEco Studio\tools\node
set PATH=%JAVA_HOME%\bin;%NODE_HOME%;C:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin;C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin;%PATH%
ohpm install --all
hvigorw.bat --mode module -p module=entry@default -p product=default -p buildMode=debug assembleHap --no-daemon
```

未配置签名时产物位于 `entry/build/default/outputs/default/entry-default-unsigned.hap`。安装真机需在 IDE 自动签名后重新构建，再用 `hdc install` 安装签名 HAP。

## 已知限制

- 只实现单比特组合逻辑（无时钟、无寄存器、无子电路、无多比特总线）。
- 连线为逻辑边，不可单独拖拽折点；删除模式可删除整条连线。
- 元件标签固定自动生成，暂不支持重命名。
- 未包含单元测试（新工程尚无测试基建）。
