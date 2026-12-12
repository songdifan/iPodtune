import SwiftUI
import AppKit

@main
struct iPodTuneApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @State private var viewModel = AppViewModel()

    var body: some Scene {
        WindowGroup("iPodTune — iPod 音乐格式转换器") {
            ContentView(viewModel: viewModel)
                .frame(minWidth: 1020, minHeight: 660)
        }
        .defaultSize(width: 1220, height: 760)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("添加音频文件…") {
                    viewModel.pickFiles()
                }
                .keyboardShortcut("o", modifiers: [.command])

                Button("添加音乐文件夹…") {
                    viewModel.pickFolder()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }
}
