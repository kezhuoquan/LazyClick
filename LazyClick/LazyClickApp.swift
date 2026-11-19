import SwiftUI

@main
struct LazyClickApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            Button("设置…") { delegate.showSettings() }
            Text(delegate.environment.model.statusLine)
            Divider()
            Button("退出懒人点") { NSApp.terminate(nil) }
        } label: {
            Image(systemName: delegate.environment.model.isConnected ? "av.remote.fill" : "av.remote")
        }
        .menuBarExtraStyle(.menu)
    }
}
