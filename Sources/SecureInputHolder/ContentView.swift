import AppKit
import SwiftUI

struct ContentView: View {
    let monitor: Monitor
    @State private var confirmingForceQuit = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch monitor.state {
            case .off:
                status(
                    symbol: "checkmark.shield.fill", tint: .green,
                    title: "Secure Input is off",
                    detail: "Raycast and other global hotkeys should work."
                )
            case .unknownHolder:
                status(
                    symbol: "lock.trianglebadge.exclamationmark.fill", tint: .orange,
                    title: "Secure Input is on",
                    detail: "macOS does not say which app holds it. Lock and unlock the screen to reset it."
                )
                lockScreenButton
            case .held(let holder):
                held(holder)
            }

            suspectList

            if let message = monitor.message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(width: 440, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .animation(.default, value: monitor.state)
    }

    // MARK: - States

    private func status(symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 40))
                .foregroundStyle(tint)
                .frame(width: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.title2.bold())
                Text(detail).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder
    private func held(_ holder: Holder) -> some View {
        let canQuit = !holder.isSelf && !holder.isSystemProcess

        HStack(alignment: .top, spacing: 14) {
            Image(nsImage: icon(for: holder))
                .resizable()
                .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(holder.displayName).font(.title2.bold())
                Label("is holding Secure Input", systemImage: "lock.fill")
                    .foregroundStyle(.red)
            }
        }

        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 6) {
            row("PID", "\(holder.pid)")
            if holder.isHelper {
                row("Process", holder.processName)
            }
            if let path = holder.executablePath {
                row("Path", path)
            }
            if let started = holder.startedAt {
                row("Running since", started.formatted(date: .abbreviated, time: .shortened))
            }
        }
        .font(.callout)

        if holder.isSelf {
            Text("A background app turned Secure Input on while this window was in front, so macOS named this app instead. Quit a suspect below, or lock and unlock the screen.")
                .foregroundStyle(.secondary)
        } else if holder.isSystemProcess {
            Text("This is a macOS system process and should not be quit. Lock and unlock the screen instead.")
                .foregroundStyle(.secondary)
        }

        VStack(alignment: .leading) {
            if canQuit {
                HStack {
                    Button {
                        monitor.quit(holder)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Quit \(holder.displayName)").lineLimit(1)
                            Text("(K, ↩)").fixedSize()
                        }
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                    Button("Force Quit…", role: .destructive) { confirmingForceQuit = true }
                }
            }
            HStack {
                if holder.focusableApp != nil {
                    Button("Focus (F)") { monitor.focus(holder) }
                        .keyboardShortcut("f", modifiers: [])
                }
                lockScreenButton
            }
        }
        .controlSize(canQuit ? .large : .regular)
        .confirmationDialog(
            "Force quit \(holder.displayName)?",
            isPresented: $confirmingForceQuit
        ) {
            Button("Force Quit", role: .destructive) { monitor.forceQuit(holder) }
        } message: {
            Text("Unsaved changes in \(holder.displayName) will be lost.")
        }

        Text("If a background app turned Secure Input on, macOS names the app that was in front at the time. Quitting that app then doesn't help.")
            .font(.footnote)
            .foregroundStyle(.tertiary)
    }

    @ViewBuilder
    private var suspectList: some View {
        if !monitor.suspects.isEmpty {
            Divider()
            Text("Also running, and known to hold Secure Input")
                .font(.headline)
            ForEach(monitor.suspects, id: \.processIdentifier) { app in
                HStack(spacing: 10) {
                    if let icon = app.icon {
                        Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                    }
                    Text(app.localizedName ?? app.bundleIdentifier ?? "PID \(app.processIdentifier)")
                    Spacer()
                    Button("Quit") { monitor.quit(app) }
                }
            }
        }
    }

    @ViewBuilder
    private var lockScreenButton: some View {
        if let lock = SecureInput.lockScreen {
            Button("Lock Screen (⌃⌘Q)", action: lock)
                .help("Locking and unlocking the screen resets Secure Input.")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        GridRow {
            Text(label).foregroundStyle(.secondary)
            Text(value)
                .textSelection(.enabled)
                .lineLimit(2)
                .truncationMode(.middle)
        }
    }

    private func icon(for holder: Holder) -> NSImage {
        if let icon = holder.app?.icon { return icon }
        if let path = holder.executablePath { return NSWorkspace.shared.icon(forFile: path) }
        return NSImage(systemSymbolName: "questionmark.app", accessibilityDescription: nil) ?? NSImage()
    }
}
