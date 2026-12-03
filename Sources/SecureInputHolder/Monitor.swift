import AppKit
import Observation

/// Polls the Secure Input state once a second while the window is open.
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

    func start() {
        refresh()
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    func refresh() {
        let next: State
        if let holder = SecureInput.holder() {
            next = .held(holder)
        } else if SecureInput.isEnabled {
            next = .unknownHolder
        } else {
            next = .off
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
