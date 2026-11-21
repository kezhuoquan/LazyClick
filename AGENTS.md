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
| 单指手势识别：移动、单击、双击后滑动滚动、惯性 | `LazyClickCore/Sources/LazyClickCore/TouchGesture.swift`：`TouchGesture`、`GestureTuning`、`SurfaceEffect` |
| 触摸面原始数据读取 | `Sources/CLazyClickTouch/TouchBridge.m`：`LCFrameCallback`、`LCTouchBridge`；`LazyClick/Input/TouchSession.swift`：`TouchSession` |
| 指针速度、拖拽、点击与滚动投递 | `LazyClick/Actions/PointerEngine.swift`：`PointerEngine`、`setDragSensitivity`、`takeModifierDrag` |
| 指针加速度与坐标换算 | `LazyClickCore/Sources/LazyClickCore/PointerMath.swift`：`PointerMath`、`PointerTuning` |
| 修饰键拖拽、抬指继续选、方向键扩展选区 | `TouchGesture.swift`：`TouchGesture`；`LazyClick/AppEnvironment.swift`：`extendsSelection`、`startNudge` |
| 播放、静音、音量键作为修饰键 | `LazyClick/Actions/MediaKeyGate.swift`：`MediaKeyGate`；`AppEnvironment.swift`：`handleMediaModifier`；`TouchGesture.swift`：`ModifierHold` |
| 文本输入框模式：方向键移动光标、中间键回车、返回键删除 | `LazyClick/Input/TextInputKeys.swift`：`TextInputFocus`、`TextInputKeys`、`TextKeyRepeater`；`LazyClickCore/Sources/LazyClickCore/TextInputRole.swift`：`TextInputRole` |
| 遥控器按键读取与 HID 占用 | `LazyClick/Input/HIDSession.swift`：`HIDSession`；`LazyClickCore/Sources/LazyClickCore/HIDUsageMap.swift`：`HIDUsageMap` |
| 自定义按键连线 | `LazyClickCore/Sources/LazyClickCore/BindingMap.swift`：`BindingMap`；`LazyClickCore/Sources/LazyClickCore/Dispatcher.swift`：`Dispatcher`；`LazyClick/Settings/WireBoard.swift`：`WireBoard` |
| 左键、右键与语音功能执行 | `LazyClick/Actions/FunctionRunner.swift`：`FunctionRunner`；`LazyClickCore/Sources/LazyClickCore/FunctionID.swift`：`FunctionID` |
| Siri 听写与麦克风切换 | `LazyClick/Actions/SystemDictation.swift`、`LazyClick/Actions/AudioInput.swift`、`LazyClick/Actions/ControlDoublePress.swift`；`LazyClickCore/Sources/LazyClickCore/VoiceFrameParser.swift` |
| 遥控器 Opus 解码与 PCM 投递 | `LazyClickCore/Sources/LazyClickCore/OpusDecoder.swift`：`OpusDecoder`；`LazyClickCore/Sources/LazyClickCore/HCITraceParser.swift`：`HCITraceParser`；`Mic/Feed/main.swift`、`TraceFollower.swift`、`VoicePacketProcessor.swift`、`FramePacer.swift`；`Mic/Shared/MicRingBridge.c`：共享内存 ABI |
| App 内语音组件安装 | `LazyClick/Support/MicService.swift`：`MicService`（SMAppService / 本机管理员授权）；`Mic/Feed/EmbeddedDriverInstaller.swift`、`LegacyInstaller.swift`；`Mic/com.kxq.LazyClick.micfeed.plist` |
| 鼠标、键盘与媒体事件注入 | `LazyClick/Actions/EventPoster.swift`：`EventPoster` |
| 应用入口、按键分派、睡眠与唤醒恢复 | `LazyClick/LazyClickApp.swift`、`LazyClick/AppEnvironment.swift`：`AppEnvironment`、`AppDelegate` |
| 设置界面 | `LazyClick/Settings/SettingsView.swift`、`LazyClick/Settings/FunctionColumn.swift`、`LazyClick/Settings/RemoteFace.swift` |
| 设置保存与读取 | `LazyClick/SettingsDocument.swift`：`SettingsDocument`、`MappingStore` |
| 权限入口 | `LazyClick/Support/Permissions.swift`：`Permissions` |
| 中文名称与功能说明 | `LazyClick/Support/Display.swift` |
| 核心逻辑测试 | `LazyClickCore/Tests/LazyClickCoreTests/CoreTests.swift`、`HCITraceParserTests.swift`、`OpusDecoderTests.swift` |

## 功能文档约定

- 新功能或现有功能改动完成后，同步更新本文件的「功能与源码入口」，写清功能对应的源码路径和入口类型或函数。
- 面向用户的功能说明同步更新 `README.md`。
- 已有功能重构或移动源码后，更新入口索引，避免索引指向旧位置。
- 纯内部实现细节不必逐项写入，只有可以从该入口定位一个功能时才加入。
- 完成改动后运行相关测试；核心测试运行 `swift test`，应用层改动至少运行 `swift build` 和 `./Scripts/package-app.sh`。
