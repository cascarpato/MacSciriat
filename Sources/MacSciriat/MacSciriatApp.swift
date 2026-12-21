import AppKit
import SwiftUI

@main
struct MacSciriatApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @StateObject private var cleanup = CleanupModel()
    @StateObject private var docker = DockerModel()
    @StateObject private var homebrew = HomebrewModel()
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
                .environmentObject(homebrew)
                .environmentObject(llm)
                .environmentObject(timeMachine)
                .environmentObject(simulators)
                .environmentObject(browsers)
                .frame(minWidth: 960, minHeight: 600)
        }
        .defaultSize(width: 1280, height: 820)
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
        applyDevelopmentIcon()
        applyLaunchWindowSize()
    }

    /// Fuori dal bundle .app (swift run) macOS non trova l'icona: la carichiamo da Assets/ nel sorgente.
    private func applyDevelopmentIcon() {
        guard Bundle.main.bundleURL.pathExtension != "app" else { return }
        let icon = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()            // Sources/MacSciriat
            .deletingLastPathComponent()            // Sources
            .deletingLastPathComponent()            // radice del progetto
            .appendingPathComponent("Assets/AppIcon.icns")
        if let image = NSImage(contentsOf: icon) {
            NSApp.applicationIconImage = image
        }
    }

    /// Dimensione della finestra da riga di comando, es. `--args -windowSize 1400x900` (utile per gli screenshot).
    private func applyLaunchWindowSize() {
        guard let value = UserDefaults.standard.string(forKey: "windowSize") else { return }
        let parts = value.split(separator: "x").compactMap { Double($0) }
        guard parts.count == 2 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return }
            var frame = window.frame
            frame.origin.y += frame.height - parts[1]
            frame.size = NSSize(width: parts[0], height: parts[1])
            window.setFrame(frame, display: true)
            window.center()
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
