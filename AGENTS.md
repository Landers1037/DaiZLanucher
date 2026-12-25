# DaiZLanucher 开发环境

本机已具备 Flutter Android 开发环境。后续会话优先使用下列路径，不要重新猜测安装位置。

验证日期：2026-12-22。`flutter doctor -v` 结果为 **No issues found**。

## 工具链路径

| 组件 | 路径 / 版本 |
|---|---|
| Flutter SDK | `D:\app\flutter_windows_3.47.5-stable\flutter` |
| Flutter / Dart 可执行文件 | `D:\app\flutter_windows_3.47.5-stable\flutter\bin` |
| Flutter | 3.47.5 stable |
| Dart | 3.13.4 |
| Android Studio | `D:\Program Files\Android\Android Studio`（2026.2.3） |
| Flutter 实际使用的 JDK | `D:\Program Files\Android\Android Studio\jbr`（OpenJDK 25.0.4） |
| 系统 JDK | `C:\Program Files\Eclipse Adoptium\jdk-25.0.5.8-hotspot`（Temurin 25.0.5） |
| Android SDK | `C:\Users\opsad\AppData\Local\Android\Sdk` |
| adb | `C:\Users\opsad\AppData\Local\Android\Sdk\platform-tools\adb.exe` |
| sdkmanager | `C:\Users\opsad\AppData\Local\Android\Sdk\cmdline-tools\latest\bin\sdkmanager.bat` |
| Command-line Tools | `C:\Users\opsad\AppData\Local\Android\Sdk\cmdline-tools\latest`（24.0） |
| Emulator | `C:\Users\opsad\AppData\Local\Android\Sdk\emulator\emulator.exe`（37.3.10.0） |
| Android 10 Platform | `C:\Users\opsad\AppData\Local\Android\Sdk\platforms\android-29` |
| 当前编译 Platform | `C:\Users\opsad\AppData\Local\Android\Sdk\platforms\android-37.0` |
| Build-Tools | `C:\Users\opsad\AppData\Local\Android\Sdk\build-tools\36.0.0` |
| 现有 AVD | `Medium_Phone_API_37.0`，目录 `C:\Users\opsad\.android\avd\Medium_Phone.avd` |
| Visual Studio | `C:\Program Files\Microsoft Visual Studio\2022\Community` |
| Windows 10 SDK | 10.0.26100.0 |
| Chrome | `C:\Program Files\Google\Chrome\Application\chrome.exe` |

## 环境变量与 PATH

- `flutter`、`dart` 已在 PATH 中。
- 系统 JDK 的 `java` 已在 PATH 中，来源是 Eclipse Temurin 25。
- `ANDROID_HOME`、`ANDROID_SDK_ROOT`、`JAVA_HOME`、`FLUTTER_ROOT` 当前未设置。
- Flutter 已能自动发现默认 SDK 路径 `C:\Users\opsad\AppData\Local\Android\Sdk`。
- `adb`、`sdkmanager` 当前不在 PATH 中；需要时使用上表绝对路径，或临时加入：

```powershell
$env:ANDROID_HOME = "C:\Users\opsad\AppData\Local\Android\Sdk"
$env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
$env:PATH = "$env:ANDROID_HOME\platform-tools;$env:ANDROID_HOME\cmdline-tools\latest\bin;$env:ANDROID_HOME\emulator;$env:PATH"
```

## Android 兼容目标

- 目标：开发兼容 **Android 7.0+** 的应用（已针对全志 T3 / K2001N 等老款车机优化）。
- Android 7.0 对应 API 24（Flutter 3.47.5 默认 `minSdkVersion = 24`）；本机无需另装 `platforms\android-24`，使用现有 `compileSdk = 37` + `minSdk = 24` 即可向下兼容打包。
- 保持 `minSdk = 24`，即可覆盖 Android 7.0/7.1、8.0+ 及更新系统；若需在本机模拟器验证低版本 Android，需另装对应 API 的 system image，或直接连接真机/车机调试。

## APK 构建规范（仅 32 位）

- 后续编译 Release APK **只生成 32 位 ARM（`armeabi-v7a`）安装包**，输出目标文件为 `build\app\outputs\flutter-apk\app-armeabi-v7a-release.apk`，不要构建 `arm64-v8a`、`x86_64` 或全架构通用包。
- 标准构建命令：

```powershell
flutter build apk --release --target-platform android-arm --split-per-abi
```

## 常用检查命令

```powershell
flutter doctor -v
flutter devices
& "C:\Users\opsad\AppData\Local\Android\Sdk\platform-tools\adb.exe" devices -l
& "C:\Users\opsad\AppData\Local\Android\Sdk\emulator\emulator.exe" -list-avds
```

启动现有模拟器：

```powershell
& "C:\Users\opsad\AppData\Local\Android\Sdk\emulator\emulator.exe" -avd Medium_Phone_API_37.0
```

## 已知缺口

- SDK 中尚未预装 NDK。首次 `flutter build apk` 时 Gradle 可能会自动下载 Flutter 所需 NDK。
- 当前没有已连接的 Android 真机；调试前先启动模拟器或连接设备。
