import AppKit
import SwiftUI

@main
struct MacSciriatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var cleanup = CleanupModel()
    @StateObject private var docker = DockerModel()
    @StateObject private var llm = LLMModelsModel()
    @StateObject private var timeMachine = TimeMachineModel()
    @StateObject private var simulators = SimulatorsModel()
    @StateObject private var browsers = BrowserCachesModel()

    var body: some Scene {
        WindowGroup("MacSciriat") {
            ContentView()
                .environmentObject(model)
                .environmentObject(cleanup)
                .environmentObject(docker)
                .environmentObject(llm)
                .environmentObject(timeMachine)
                .environmentObject(simulators)
                .environmentObject(browsers)
                .frame(minWidth: 960, minHeight: 600)
        }
        .commands {
            CommandGroup(after: .newItem) {
                Button("Analizza cartella…") { model.chooseFolderAndScan() }
                    .keyboardShortcut("o")
                Button("Ripeti scansione") { model.rescan() }
                    .keyboardShortcut("r")
                    .disabled(model.lastScannedURL == nil)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Necessario quando l'eseguibile è lanciato fuori da un bundle .app (swift run).
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
