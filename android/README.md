# Logisim Evolution Mobile（Android 原生版）

面向触屏的 Android 原生数字电路编辑器/模拟器，使用 **Java + Android View/Canvas** 实现，不依赖 Compose、AndroidX 或第三方运行库。电路数据严格遵循仓库共享格式 `shared/circuit-schema.json`（format `logisim-mobile`，version 1），默认载入半加器 `shared/circuits/half-adder.json`。

- 包名：`com.logisim.evolution.mobile`
- 版本：`0.1.0`（versionCode 1）
- minSdk 26 / compileSdk、targetSdk 36
- 构建：AGP 9.5.3 + Gradle wrapper 9.6.1，Java 17 兼容

## 目录结构

```
android/
├── settings.gradle.kts
├── build.gradle.kts
├── gradle.properties
├── gradlew / gradlew.bat
├── gradle/wrapper/…                 # Gradle 9.6.1 wrapper
├── app/build.gradle.kts             # 包名、SDK、版本、Java 17
├── app/src/main/AndroidManifest.xml
└── app/src/main/
    ├── assets/circuits/half-adder.json   # 默认示例（与 shared 一致）
    ├── res/layout/activity_main.xml      # 状态栏 + 画布 + 工具/组件两行工具栏
    ├── res/values/…                      # 中文文案、深色主题、按钮样式
    └── java/com/logisim/evolution/mobile/
        ├── MainActivity.java          # 界面、模式切换、保存/清空/重置
        ├── CircuitView.java           # Canvas 渲染 + 触控/缩放/平移/连线/删除
        ├── Circuit.java               # 电路模型与半加器兜底
        ├── CircuitComponent.java      # 组件（位置、端口、显示名）
        ├── Connection.java            # from/to/input 连线
        ├── ComponentType.java         # 8 种组件与门计算
        ├── LogicValue.java            # 0/1/X/E 四态与驱动合并
        ├── CircuitSimulator.java      # 迭代传播与振荡检测
        ├── CircuitJson.java           # 共享 JSON 格式读写
        └── CircuitStore.java          # SharedPreferences 持久化 + 载入 asset
```

## 交互说明

| 操作 | 效果 |
| --- | --- |
| 选择模式（默认） | 点输入组件切换 `0/1`；点击其他组件选中；按住组件拖动移动 |
| 拖动画布 | 单指在空白处拖动平移；双指捏合缩放（以焦点为中心） |
| 适应画布 | 顶部工具栏「适应画布」，自动缩放到全部组件可见 |
| 连线模式 | 先点来源组件（高亮并显示虚线预览），再点目标组件；按点击位置自动选择其最近的输入端口（与/或/异或/与非/或非有 0、1 两个端口，非只有 1 个） |
| 删除模式 | 点组件删除组件及其连线；点连线删除该连线 |
| 添加组件 | 第二行「输入/输出/与/或/异或/非/与非/或非」，点画布空白处放置，可连续添加 |
| 清空 | 二次确认后删除全部组件与连线 |
| 重置示例 | 二次确认后重新载入半加器并写入本地存储 |
| 保存 | 立即写入 SharedPreferences；退出/切后台时也会自动保存 |
| 启动恢复 | 优先恢复本地保存的电路；没有存档时读取 `assets/circuits/half-adder.json` |

端口与连线：所有组件的输出在右侧，输入在左侧；连线为三次贝塞尔曲线，颜色随信号变化——绿色 `1`、灰色 `0`、橙色 `X`、红色 `E`。

## 信号语义（参考上游 Logisim `Value`）

- 四种状态：`0`、`1`、`X`（未连接/未知）、`E`（多驱动冲突）。
- **AND**：任一输入为 `0` 即输出 `0`；否则只要存在 `X/E` 就输出 `E`，全 `1` 才输出 `1`。
- **OR**：任一输入为 `1` 即输出 `1`；否则只要存在 `X/E` 就输出 `E`，全 `0` 才输出 `0`。
- **XOR**：任一输入为 `X/E` 即输出 `E`，否则按奇偶输出。
- **NOT**：`E→E`、`X→E`，其余取反；`NAND = NOT(AND)`，`NOR = NOT(OR)`。
- 未连接的输入端口按 `X` 处理。
- 同一输入端口合并所有驱动：无驱动为 `X`；`X` 让位于确定电平；`0` 与 `1` 冲突或任一驱动为 `E` 时输出 `E`。
- 仿真从所有非输入组件输出 `0` 开始，使反馈环的变化可以被观察；逐轮同步重算，直到状态不再变化或检测到重复状态。重复的非稳定状态判为**振荡**，状态栏显示「检测到振荡」；单次仿真上限 256 轮。

## 数据格式与持久化

保存内容与共享 schema 完全一致：

```json
{
  "format": "logisim-mobile",
  "version": 1,
  "name": "Half Adder",
  "components": [
    { "id": "a", "type": "input", "label": "A", "x": 80, "y": 120, "value": false }
  ],
  "connections": [
    { "from": "a", "to": "xor", "input": 0 }
  ]
}
```

写入时只对 `input` 组件输出 `value`；读取时校验 format/version、组件类型、id 字符集、坐标、连线端点与输入下标，非法条目会被跳过。保存位置为应用私有 `SharedPreferences`（`logisim_mobile` / `circuit_json`），不申请任何权限或网络权限。

## 构建与安装

需要 JDK 17+、Android SDK Platform 36，并配置 `ANDROID_HOME` 或 `android/local.properties` 中的 `sdk.dir`。

```bash
cd C:/Users/tzh03/Downloads/logisim-evolution-mobile/android

# Windows
gradlew.bat assembleDebug

# macOS / Linux / Git Bash
./gradlew assembleDebug
```

产物：`app/build/outputs/apk/debug/app-debug.apk`

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

其他常用命令：

```bash
gradlew.bat assembleRelease   # 未配置签名，产物为 unsigned
gradlew.bat clean
```

## 已知限制

- 连线只能从一个组件输出连到另一个组件的单个输入端口，不支持一条连线分叉到多个端口（可在目标端口重复添加驱动以观察 `E`）。
- 没有撤销/重做、框选多选、旋转或复制粘贴。
- 组件只有单比特输入/输出，未实现多比特总线、时钟、子电路等上游高级功能。
