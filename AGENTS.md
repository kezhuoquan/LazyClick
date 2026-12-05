<!-- CODEGRAPH_START -->
## CodeGraph

In repositories indexed by CodeGraph (a `.codegraph/` directory exists at the repo root), reach for it BEFORE grep/find or reading files when you need to understand or locate code:

- **MCP tool** (when available): `codegraph_explore` answers most code questions in one call — the relevant symbols' verbatim source plus the call paths between them, including dynamic-dispatch hops grep can't follow. Name a file or symbol in the query to read its current line-numbered source. If it's listed but deferred, load it by name via tool search.
- **Shell** (always works): `codegraph explore "<symbol names or question>"` prints the same output.

If there is no `.codegraph/` directory, skip CodeGraph entirely — indexing is the user's decision.
<!-- CODEGRAPH_END -->

## 功能与源码入口

先从这里定位功能，不要重新猜项目结构。路径都相对仓库根目录；列出的类型或函数是最有用的入口。

| 功能 | 源码入口 |
|---|---|
| SPM 构建、App Bundle 打包与签名 | `Package.swift`；`Scripts/package-app.sh`；`Mic/build.sh`；`Resources/Info.plist` |
| GitHub Actions Release 构建 | `.github/workflows/release.yml`：`release` 分支或手动触发发布 CI 预发布版，标签 `vX.Y.Z` 且与 `VERSION` 一致时发布正式版；本机 `xcode-27` 运行器，ARM64 临时签名、ZIP 与校验和、GitHub Release；`Scripts/actions-runner/job-started.sh`：任务开始前拒绝 fork pull request 及其他非 `push` / `workflow_dispatch` 事件；`Scripts/actions-runner/install.sh`：安装运行器 |
| 版本号 | `VERSION`：当前营销版本；`Scripts/version.sh`：`print` / `check` / `set` / `bump`，同步 Info.plist、`AppVersion` 与产品页；`LazyClick/Support/AppVersion.swift`：菜单栏和设置侧栏显示的版本；`CHANGELOG.md`：正式版说明 |
| GitHub Pages 产品页 | `.github/workflows/pages.yml`：把 `Website/` 推到 `gh-pages` 再发布到 `kezhuoquan.github.io/LazyClick`，使用本机 `xcode-27` 运行器，不包含仓库源码；fork pull request 由 `Scripts/actions-runner/job-started.sh` 在步骤开始前拒绝 |
| macOS 27 统一遥控器图标 | `Resources/AppIcon.icon/icon.json`、`Resources/AppIcon.icon/Assets/Remote.svg`：浅色／深色背景与 Liquid Glass 遥控器；`Scripts/build-icon.sh`：预览和 ICNS 导出；`LazyClick/Support/RemoteIcon.swift`：菜单栏与设置窗口共用的白色模板遥控器 |
| 单指手势识别：移动、单击、双击、双击后滑动滚动、惯性 | `LazyClickCore/Sources/LazyClickCore/TouchGesture.swift`：`TouchGesture`、`GestureTuning`、`SurfaceEffect` |
| 触摸面原始数据读取 | `Sources/CLazyClickTouch/TouchBridge.m`：`LCFrameCallback`、`LCTouchBridge`；`LazyClick/Input/TouchSession.swift`：`TouchSession` |
| 指针速度、拖拽、点击与滚动投递 | `LazyClick/Actions/PointerEngine.swift`：`PointerEngine`、`setDragSensitivity`、`takeModifierDrag` |
| 指针加速度与坐标换算 | `LazyClickCore/Sources/LazyClickCore/PointerMath.swift`：`PointerMath`、`PointerTuning` |
| 修饰键组合、触摸拖拽、抬指继续选、方向键扩展选区 | `LazyClickCore/Sources/LazyClickCore/ButtonChordTracker.swift`：`ButtonChordTracker`；`TouchGesture.swift`：`TouchGesture`；`LazyClick/AppEnvironment.swift`：`handle` |
| 播放、静音、音量键作为修饰键；组合键原生媒体事件拦截 | `LazyClick/Actions/MediaKeyGate.swift`：`MediaKeyGate`；`LazyClickCore/Sources/LazyClickCore/MediaKeySuppression.swift`：`MediaKeySuppression`；`AppEnvironment.swift`：`handle`；`TouchGesture.swift`：`ModifierHold` |
| 文本输入框全局固定单键：方向键移动光标、中间键回车、返回键删除 | `LazyClick/Input/TextInputFocus.swift`：`TextInputFocus`；`LazyClickCore/Sources/LazyClickCore/ControlMapping.swift`：`MappingResolver` |
| 遥控器按键读取与 HID 占用 | `LazyClick/Input/HIDSession.swift`：`HIDSession`；`LazyClickCore/Sources/LazyClickCore/HIDUsageMap.swift`：`HIDUsageMap` |
| 遥控器型号、序列号匹配与 BLE 电量 | `LazyClick/Input/HIDSession.swift`：Product ID 与设备名，日志不写设备名；`LazyClickCore/Sources/LazyClickCore/HIDUsageMap.swift`：`RemoteIdentity.displayName` 只显示型号；`LazyClick/Input/RemoteBattery.swift`：`RemoteBattery`；`LazyClick/AppEnvironment.swift`：`AppModel.statusLine`；`Resources/Info.plist`：蓝牙权限说明 |
| 自定义单键与组合、全局与 App 专属映射 | `LazyClickCore/Sources/LazyClickCore/ControlMapping.swift`：`InputTrigger`、`MappingAction`、`ControlMapping`、`MappingResolver`；`ButtonChordTracker.swift`；`LazyClick/Settings/KeyMappingSettings.swift` |
| 鼠标、快捷键、媒体与语音动作执行 | `LazyClick/Actions/FunctionRunner.swift`：`FunctionRunner`；`LazyClickCore/Sources/LazyClickCore/ControlMapping.swift`：`MappingAction`；`LazyClick/Actions/EventPoster.swift` |
| Siri 听写与麦克风切换 | `LazyClick/Actions/SystemDictation.swift`、`LazyClick/Actions/AudioInput.swift`、`LazyClick/Actions/ControlDoublePress.swift`；`LazyClickCore/Sources/LazyClickCore/VoiceFrameParser.swift` |
| 遥控器 Opus 解码与 PCM 投递 | `LazyClickCore/Sources/LazyClickCore/OpusDecoder.swift`：`OpusDecoder`；`LazyClickCore/Sources/LazyClickCore/HCITraceParser.swift`：`HCITraceParser`；`Mic/Feed/main.swift`、`TraceFollower.swift`、`VoicePacketProcessor.swift`、`FramePacer.swift`；`Mic/Shared/MicRingBridge.c`：共享内存 ABI，仅 root 与 `_coreaudiod` 可访问 |
| App 内语音组件安装与移除 | `LazyClick/Support/MicService.swift`：`MicService.install` / `remove`（SMAppService / 本机管理员授权）；`Mic/Feed/EmbeddedDriverInstaller.swift`、`LegacyInstaller.swift`、`VoiceUninstaller.swift`；`Mic/Feed/TraceController.swift`：服务停止时关闭并删除 HCI 记录；`Mic/com.kxq.LazyClick.micfeed.plist` |
| 鼠标、键盘与媒体事件注入 | `LazyClick/Actions/EventPoster.swift`：`EventPoster` |
| 应用入口、按键分派、睡眠与唤醒恢复 | `LazyClick/LazyClickApp.swift`、`LazyClick/AppEnvironment.swift`：`AppEnvironment`、`AppDelegate` |
| 设置界面与快捷键录制 | `LazyClick/Settings/SettingsView.swift`、`KeyMappingSettings.swift`、`GlobalControlsSettings.swift`、`GeneralSettings.swift`、`RemoteFace.swift`、`ShortcutRecorder.swift`；`Theme.swift`：跟随系统的浅色／深色主题与共享样式；`ActionCatalog.swift`：可选功能目录 |
| 静态产品展示网页：功能介绍、交互式默认映射与构建指引 | `Website/index.html`；`Website/styles.css`；`Website/script.js`；`Website/favicon.svg` |
| 设置保存、读取与旧版迁移 | `LazyClick/SettingsDocument.swift`：`SettingsDocument`、`MappingStore` |
| 开机自动启动 | `LazyClick/Support/LaunchAtLogin.swift`：`LaunchAtLogin`；`LazyClick/AppEnvironment.swift`：`setLaunchAtLogin` |
| 权限入口 | `LazyClick/Support/Permissions.swift`：`Permissions`、`PrivacyPermission.required`。macOS 27.0–27.2 的「设备控制与数据访问」只对应辅助功能；输入监控仍单独检查。设置页 `GeneralSettings` 分项显示授权状态 |
| 应用名称本地化与功能说明 | `Resources/en.lproj/InfoPlist.strings`、`Resources/zh-Hans.lproj/InfoPlist.strings`：英文／简体中文应用名与权限说明；`LazyClick/Support/Display.swift`：`AppDisplay.name` 与功能说明 |
| 核心逻辑测试 | `LazyClickCore/Tests/LazyClickCoreTests/CoreTests.swift`、`ControlMappingTests.swift`、`TouchDoubleClickTests.swift`、`HCITraceParserTests.swift`、`OpusDecoderTests.swift` |

## 功能文档约定

- 新功能或现有功能改动完成后，同步更新本文件的「功能与源码入口」，写清功能对应的源码路径和入口类型或函数。
- 面向用户的功能说明同步更新 `README.md`。
- 每次新增或删除面向用户的功能，都必须同步更新 `Website/` 中的静态展示网页，包括相关的功能介绍、手势／映射说明与 `Website/script.js` 中的演示数据；不能只更新代码和文档。功能调整导致网页说明或演示过期时也要同步修改。
- 已有功能重构或移动源码后，更新入口索引，避免索引指向旧位置。
- 纯内部实现细节不必逐项写入，只有可以从该入口定位一个功能时才加入。
- 完成改动后运行相关测试；核心测试运行 `swift test`，应用层改动至少运行 `swift build` 和 `./Scripts/package-app.sh`。
