import AppKit
import SwiftUI

@main
struct SecureInputHolderApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var monitor = Monitor()

    var body: some Scene {
        Window("Secure Input Holder", id: "main") {
            ContentView(monitor: monitor)
                .onAppear { monitor.start() }
                .onDisappear { monitor.stop() }
        }
        .windowResizability(.contentSize)
        .commands {
            HolderCommands(monitor: monitor)
        }
    }
}

private struct HolderCommands: Commands {
    let monitor: Monitor

    private var quittableHolder: Holder? {
        guard case .held(let holder) = monitor.state, !holder.isSelf, !holder.isSystemProcess else {
            return nil
        }
        return holder
    }

    private var focusableHolder: Holder? {
        guard case .held(let holder) = monitor.state, holder.focusableApp != nil else {
            return nil
        }
        return holder
    }

    var body: some Commands {
        CommandGroup(after: .toolbar) {
            Button("Refresh") { monitor.refresh() }
                .keyboardShortcut("r")
            Button("Focus Holding App") {
                if let focusableHolder { monitor.focus(focusableHolder) }
            }
            .keyboardShortcut("f", modifiers: [])
            .disabled(focusableHolder == nil)
            Button("Quit Holding App") {
                if let quittableHolder { monitor.quit(quittableHolder) }
            }
            .keyboardShortcut("k", modifiers: [])
            .disabled(quittableHolder == nil)
        }
        CommandGroup(after: .appTermination) {
            Button("Close") { NSApp.terminate(nil) }
                .keyboardShortcut("q", modifiers: [])
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
