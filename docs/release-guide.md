# 发布构建与安装指南（Android APK / HarmonyOS HAP）

本指南说明如何构建、签名、安装和校验本项目的 Android APK 与 HarmonyOS HAP，以及如何使用一键发布脚本 `scripts/build-release.sh`。签名材料、口令和本机绝对路径只保存在开发者本机，**不得提交到 Git**；仓库的 `.gitignore` 已忽略 `*.jks`、`*.keystore`、`*.p12`、`*.cer`、`*.p7b`、`harmony/.signing/`、`android/local.properties`、`dist/` 等文件。

## 1. 版本与产物

Android 应用配置在 `android/app/build.gradle.kts`：

- applicationId：`com.logisim.evolution.mobile`
- 当前发布候选版本：`versionName = "1.0.0"`，`versionCode = 2`
- `minSdk = 26`，`compileSdk = 36`，`targetSdk = 36`

HarmonyOS 应用配置位于 `harmony/AppScope/app.json5`（bundle `com.logisim.evolution.mobile`，Stage 模型，模块 `entry`）。本指南不修改 HarmonyOS 版本字段；如需与 Android 版本号一致，请在 HarmonyOS 侧单独更新并同步 `docs/release-notes.md`。

预期构建产物：

| 产物 | 路径 |
| --- | --- |
| Android debug APK | `android/app/build/outputs/apk/debug/app-debug.apk` |
| Android release APK | `android/app/build/outputs/apk/release/app-release.apk` |
| HarmonyOS 签名 HAP（release） | `harmony/entry/build/default/outputs/default/entry-default-signed.hap` |
| HarmonyOS 未签名 HAP（仅当未配置签名时） | `harmony/entry/build/default/outputs/default/entry-default-unsigned.hap` |
| Android lint 报告（可选） | `android/app/build/reports/lint-results*.html` |

## 2. Android 构建与签名

### 2.1 环境要求

- JDK 17 或更高版本（`JAVA_HOME` 指向可用的 JDK）
- Android SDK Platform 36，且在环境中设置 `ANDROID_HOME`，或在 `android/local.properties` 配置 `sdk.dir`（该文件不入库）
- 仓库自带 Gradle Wrapper（`android/gradlew` / `gradlew.bat`，Gradle 9.6.1，AGP 9.5.3）

### 2.2 发布签名配置（可选）

`android/app/build.gradle.kts` 在配置阶段依次读取以下四项（**环境变量优先，其次 Gradle 属性**）：

| 名称 | 说明 |
| --- | --- |
| `LOGISIM_RELEASE_STORE_FILE` | 发布 keystore 路径（推荐绝对路径；若为相对路径则相对于 `android/app` 解析） |
| `LOGISIM_RELEASE_STORE_PASSWORD` | keystore 口令 |
| `LOGISIM_RELEASE_KEY_ALIAS` | 密钥别名 |
| `LOGISIM_RELEASE_KEY_PASSWORD` | 密钥口令 |

Gradle 属性可通过命令行 `-P` 或用户级 `~/.gradle/gradle.properties` 提供（不要写入版本控制中的文件），例如：

```bash
# 方式一：环境变量（Bash / WSL / Git Bash）
export LOGISIM_RELEASE_STORE_FILE="/absolute/path/to/logisim-release.jks"
export LOGISIM_RELEASE_STORE_PASSWORD="..."
export LOGISIM_RELEASE_KEY_ALIAS="logisim"
export LOGISIM_RELEASE_KEY_PASSWORD="..."
```

```bash
# 方式二：Gradle 属性（示例仅写入本机 ~/.gradle/gradle.properties）
./gradlew assembleRelease \
  -PLOGISIM_RELEASE_STORE_FILE=/absolute/path/to/logisim-release.jks \
  -PLOGISIM_RELEASE_STORE_PASSWORD=... \
  -PLOGISIM_RELEASE_KEY_ALIAS=logisim \
  -PLOGISIM_RELEASE_KEY_PASSWORD=...
```

生成新 keystore 的示例（请自行妥善备份）：

```bash
keytool -genkeypair -v -keystore logisim-release.jks \
  -alias logisim -keyalg RSA -keysize 4096 -validity 10000
```

**未配置签名时的回退行为（重要）**：四项中任意一项缺失或为空时，Gradle 不会创建 `release` signingConfig，`release` buildType 会回退使用 Android 插件自动生成的 `debug` signingConfig。因此 `assembleRelease` 仍会产出一个**已签名、可安装**的 `app-release.apk`（使用 debug 密钥签名）。该回退产物适合本地验证和测试安装，**不是应用商店或正式分发可用的发布签名**；正式发布必须设置全部四项发布签名变量并重新构建。签名配置不会打印口令，脚本也不接受或保存口令。

### 2.3 构建与安装命令

```bash
cd android
./gradlew assembleDebug assembleRelease lint --no-daemon
```

Windows 原生命令提示符下将 `./gradlew` 替换为 `gradlew.bat`。

产物与安装：

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
adb install -r app/build/outputs/apk/release/app-release.apk
```

可选校验签名：

```bash
apksigner verify --verbose --print-certs app/build/outputs/apk/release/app-release.apk
```

## 3. HarmonyOS 构建与签名

### 3.1 环境要求

- DevEco Studio 26.0（API 26 SDK，hvigor 6.26.2），或等价命令行环境
- 命令行需要可用的 `DEVECO_SDK_HOME`、`JAVA_HOME`（DevEco 自带 JBR）、`NODE_HOME`（DevEco 自带 Node），以及 `ohpm`、`hvigorw` 所在目录加入 `PATH`。可参考 `harmony/README.md` 的 Windows 环境变量示例。

在 Git Bash / WSL 中，脚本会自动探测常见安装目录 `C:\Program Files\Huawei\DevEco Studio`（`/c/...` 或 `/mnt/c/...`），也可通过环境变量 `DEVECO_HOME` 显式指定安装根目录；若已自行配置 `JAVA_HOME` 并希望保留，可设置 `HARMONY_JAVA_HOME` 指定 HarmonyOS 构建使用的 JDK。

### 3.2 签名配置

HarmonyOS HAP 的签名配置位于 `harmony/build-profile.json5` 的 `signingConfigs` / `products[].signingConfig`。推荐在 DevEco Studio 中打开 `harmony/` 工程，通过 `File > Project Structure > Signing Configs` 生成本机调试/发布签名，由 IDE 写入本机绝对路径、证书和加密口令。**该文件中的签名路径和口令属于本机材料，不要提交**；仓库当前工作区若已有本机签名修改，提交前请只保留不含签名材料的版本。

`scripts/build-release.sh` 会在构建前检查：如果 `signingConfigs` 为空数组，会直接报错退出并提示先配置本机签名。未配置签名的手动构建只会生成 `entry-default-unsigned.hap`，无法安装到真机。

### 3.3 命令行构建与安装

在 `harmony/` 目录执行（示例为 Windows 原生命令行，Git Bash/WSL 使用对应路径与 shell）：

```bat
set DEVECO_SDK_HOME=C:\Program Files\Huawei\DevEco Studio\sdk
set JAVA_HOME=C:\Program Files\Huawei\DevEco Studio\jbr
set NODE_HOME=C:\Program Files\Huawei\DevEco Studio\tools\node
set PATH=%JAVA_HOME%\bin;%NODE_HOME%;C:\Program Files\Huawei\DevEco Studio\tools\ohpm\bin;C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin;%PATH%
ohpm install --all
hvigorw.bat --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon
```

产物：`entry/build/default/outputs/default/entry-default-signed.hap`（若签名未生效则为 `entry-default-unsigned.hap`，发布流程视为失败）。

安装到已连接设备：

```bash
hdc install entry/build/default/outputs/default/entry-default-signed.hap
```

## 4. 一键发布脚本

仓库根目录的 `scripts/build-release.sh` 使用 Bash（Git Bash / WSL / Linux）执行，所有路径基于脚本自身位置解析，不依赖当前工作目录，也不内嵌或接收任何签名口令：

1. 从 `android/app/build.gradle.kts` 读取 `versionName` 与 `versionCode`；
2. 在 `android/` 执行 `./gradlew assembleDebug assembleRelease lint --no-daemon`；
3. 如需要则探测 DevEco 工具路径，在 `harmony/` 执行 `ohpm install --all`，再执行 `hvigorw --mode module -p module=entry@default -p product=default -p buildMode=release assembleHap --no-daemon`；
4. 校验三个必需产物（Android debug APK、Android release APK、HarmonyOS 签名 HAP）均存在，否则报错退出；
5. 清空并重新创建 `dist/`，复制产物为带版本号的文件名，附带可选的 Android lint HTML 报告；
6. 在 `dist/SHA256SUMS` 生成校验和并打印产物列表、大小与 SHA-256 摘要。

执行：

```bash
# Android 发布签名通过环境变量（或 ~/.gradle/gradle.properties）提供
./scripts/build-release.sh
```

预期的 `dist/` 结构（版本号取自 Android 配置，当前为 `1.0.0`）：

```text
dist/
├── logisim-evolution-mobile-1.0.0-android-debug.apk
├── logisim-evolution-mobile-1.0.0-android-release.apk
├── logisim-evolution-mobile-1.0.0-harmonyos-signed.hap
├── logisim-evolution-mobile-1.0.0-android-lint.html   # 若 lint 报告存在
└── SHA256SUMS
```

`dist/` 已加入 `.gitignore`。脚本每次运行会重建 `dist/`，不要在其中放置需要保留的文件。

校验下载/分发文件：

```bash
cd dist
sha256sum -c SHA256SUMS
```

## 5. 发布前检查清单

- Android：`./gradlew assembleDebug assembleRelease lint` 成功；release APK 使用预期密钥签名（`apksigner verify --print-certs` 确认不是 debug 证书），且 lint 报告已人工检查。
- HarmonyOS：签名 HAP 存在且可安装到目标真机/模拟器；`harmony/build-profile.json5` 的本机签名材料未被误提交。
- 安装冒烟：Android `adb install -r` 安装 debug/release APK 并启动；HarmonyOS 使用 `hdc install` 安装签名 HAP 并启动。
- 校验和：`dist/SHA256SUMS` 与实际文件一致。
- 文档：确认 `docs/release-notes.md`、`docs/limitations.md` 与当前实现一致，且版本号在 Android/HarmonyOS 两侧说明清楚。
