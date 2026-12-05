import SwiftUI

@main
struct LazyClickApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            Toggle(
                "启用\(AppDisplay.name)",
                isOn: Binding(
                    get: { delegate.environment.model.isEnabled },
                    set: delegate.environment.setEnabled
                ))
            Button("设置…") { delegate.showSettings() }
            Text(delegate.environment.model.statusLine)
            if !delegate.environment.model.activeApplicationName.isEmpty {
                Text("当前应用：\(delegate.environment.model.activeApplicationName)")
            }
            Divider()
            Text("版本 \(AppVersion.marketing)")
            Button("退出\(AppDisplay.name)") { NSApp.terminate(nil) }
        } label: {
            Image(nsImage: RemoteIcon.remote(isConnected: delegate.environment.model.isConnected))
        }
        .menuBarExtraStyle(.menu)
    }
}
