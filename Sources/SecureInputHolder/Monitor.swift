import AppKit
import IOKit
import Observation

/// Refreshes on console security changes and periodically while the window is open.
@MainActor
@Observable
final class Monitor {
    enum State: Equatable {
        case off
        case held(Holder)
        /// On, but macOS does not name a holder.
        case unknownHolder
    }

    private(set) var state: State = .off
    /// Running password managers and the like while Secure Input is on; see `SecureInput.suspects`.
    private(set) var suspects: [NSRunningApplication] = []
    /// What the last action did, e.g. "Asked Google Chrome to quit."
    var message: String?

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var consoleNotificationPort: IONotificationPortRef?
    @ObservationIgnored private var consoleNotification: io_object_t = 0

    func start() {
        guard timer == nil else { return }
        let interval = observeConsoleSecurity() ? 1.0 : 0.25
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        if let port = consoleNotificationPort {
            IOObjectRelease(consoleNotification)
            IONotificationPortDestroy(port)
            consoleNotificationPort = nil
            consoleNotification = 0
        }
    }

    private func observeConsoleSecurity() -> Bool {
        let service = IORegistryEntryFromPath(kIOMainPortDefault, "IOService:/")
        guard service != 0 else { return false }
        defer { IOObjectRelease(service) }
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return false }

        // XNU sends this private IOKit interest when it updates IOConsoleUsers.
        // The window keeps the monitor alive until stop() destroys the port on the main queue.
        let result = IOServiceAddInterestNotification(
            port, service, "IOConsoleSecurityInterest",
            { context, _, _, _ in
                guard let context else { return }
                MainActor.assumeIsolated {
                    Unmanaged<Monitor>.fromOpaque(context).takeUnretainedValue().refresh()
                }
            },
            Unmanaged.passUnretained(self).toOpaque(), &consoleNotification
        )
        guard result == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            return false
        }
        IONotificationPortSetDispatchQueue(port, .main)
        consoleNotificationPort = port
        return true
    }

    func refresh() {
        let next: State
        if !SecureInput.isEnabled {
            next = .off
        } else if let holder = SecureInput.holder() {
            next = .held(holder)
        } else {
            next = .unknownHolder
        }
        switch next {
        case .off: suspects = []
        case .held(let holder): suspects = SecureInput.suspects(excluding: holder)
        case .unknownHolder: suspects = SecureInput.suspects(excluding: nil)
        }
        if next != state {
            if case .off = next, case .held(let previous) = state {
                message = "Released by \(previous.displayName)."
            }
            state = next
        }
    }

    func focus(_ holder: Holder) {
        guard let app = holder.focusableApp else { return }
        NSApp.yieldActivation(to: app)
        if !app.activate() {
            message = "Could not focus \(holder.displayName)."
        }
    }

    func quit(_ holder: Holder) {
        message =
            SecureInput.quit(holder)
            ? "Asked \(holder.displayName) to quit."
            : "\(holder.displayName) did not accept the request. Try Force Quit."
        refreshSoon()
    }

    func forceQuit(_ holder: Holder) {
        message =
            SecureInput.forceQuit(holder)
            ? "Force-quit \(holder.displayName)."
            : "Could not force-quit \(holder.displayName)."
        refreshSoon()
    }

    func quit(_ app: NSRunningApplication) {
        let name = app.localizedName ?? "the app"
        message = app.terminate() ? "Asked \(name) to quit." : "\(name) did not accept the request."
        refreshSoon()
    }

    private func refreshSoon() {
        for delay in [0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }
}
