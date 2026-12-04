import AppKit
import Carbon
import IOKit

/// The process macOS names as the holder of Secure Event Input, and the app it belongs to.
struct Holder: Equatable {
    let pid: pid_t
    /// The executable's name, e.g. "Google Chrome Helper (Renderer)".
    let processName: String
    let executablePath: String?
    let startedAt: Date?
    /// The running app for the process itself or the `.app` a helper process lives in.
    let app: NSRunningApplication?

    var displayName: String { app?.localizedName ?? processName }

    /// True when the holder is a helper inside another app rather than the app itself.
    var isHelper: Bool { app.map { $0.processIdentifier != pid } ?? false }

    /// System processes (loginwindow, WindowServer, …) must not be killed; locking the screen resets
    /// them. Regular apps from Apple, such as TextEdit or Finder, can be quit like any other.
    var isSystemProcess: Bool {
        if app?.bundleIdentifier == "com.apple.loginwindow" { return true }
        if app?.activationPolicy == .regular { return false }
        guard let path = executablePath else { return true }
        return path.hasPrefix("/System/") || path.hasPrefix("/usr/") || path.hasPrefix("/sbin/")
    }

    var isSelf: Bool { pid == ProcessInfo.processInfo.processIdentifier }

    var focusableApp: NSRunningApplication? {
        guard !isSelf, let app, !app.isTerminated, app.activationPolicy != .prohibited else {
            return nil
        }
        return app
    }
}

enum SecureInput {
    /// Whether any process in this session has Secure Event Input on.
    static var isEnabled: Bool { IsSecureEventInputEnabled() }

    /// `kCGSSessionSecureInputPID` of the current user's console session, from the IORegistry root
    /// (the same value `ioreg -l -w 0 | grep SecureInput` prints).
    static func holderPID() -> pid_t? {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        guard
            let value = IORegistryEntryCreateCFProperty(
                root, "IOConsoleUsers" as CFString, kCFAllocatorDefault, 0
            )?.takeRetainedValue(),
            let users = value as? [[String: Any]]
        else { return nil }

        let uid = Int(getuid())
        let user = users.first { ($0["kCGSSessionUserIDKey"] as? Int) == uid } ?? users.first
        guard let pid = user?["kCGSSessionSecureInputPID"] as? Int, pid > 0 else { return nil }
        return pid_t(pid)
    }

    static func holder() -> Holder? {
        guard let pid = holderPID(), kill(pid, 0) == 0 || errno == EPERM else { return nil }
        let path = executablePath(of: pid)
        return Holder(
            pid: pid,
            processName: path.map { URL(fileURLWithPath: $0).lastPathComponent } ?? "PID \(pid)",
            executablePath: path,
            startedAt: startDate(of: pid),
            app: owningApp(pid: pid, path: path)
        )
    }

    // MARK: - Process details

    static func executablePath(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(decoding: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }

    static func startDate(of pid: pid_t) -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, u_int(mib.count), &info, &size, nil, 0) == 0, size > 0 else { return nil }
        let start = info.kp_proc.p_un.__p_starttime
        return Date(timeIntervalSince1970: Double(start.tv_sec) + Double(start.tv_usec) / 1_000_000)
    }

    /// The outermost `.app` the executable lives in, as a running app: for
    /// `/Applications/Google Chrome.app/Contents/Frameworks/…/Google Chrome Helper.app/…`
    /// that is Google Chrome itself.
    static func owningApp(pid: pid_t, path: String?) -> NSRunningApplication? {
        if let path, let range = path.range(of: ".app/") {
            let bundlePath = String(path[..<range.lowerBound]) + ".app"
            let match = NSWorkspace.shared.runningApplications.first {
                $0.bundleURL?.standardizedFileURL.path == bundlePath
            }
            if let match { return match }
        }
        return NSRunningApplication(processIdentifier: pid)
    }

    // MARK: - Suspects

    /// Password managers known to leave Secure Input on, by bundle ID.
    static let knownHolders: Set<String> = [
        "com.bitwarden.desktop",
        "com.1password.1password",
        "com.agilebits.onepassword7",
        "org.keepassxc.keepassxc",
        "com.lastpass.LastPass",
        "com.dashlane.dashlanephonefinal",
        "me.proton.pass.electron",
    ]

    /// Running apps that commonly hold Secure Input, other than the named holder. macOS names the
    /// app that was in front when a background app turned it on, so the real holder may be here.
    static func suspects(excluding holder: Holder?) -> [NSRunningApplication] {
        let terminalSecure =
            UserDefaults(suiteName: "com.apple.Terminal")?.bool(forKey: "SecureKeyboardEntry") ?? false
        return NSWorkspace.shared.runningApplications.filter { app in
            guard let id = app.bundleIdentifier, app != holder?.app else { return false }
            return knownHolders.contains(id) || (terminalSecure && id == "com.apple.Terminal")
        }
    }

    // MARK: - Actions

    /// Asks the holder's app to quit, like ⌘Q, or sends SIGTERM to a bare process.
    @discardableResult
    static func quit(_ holder: Holder) -> Bool {
        if let app = holder.app { return app.terminate() }
        return kill(holder.pid, SIGTERM) == 0
    }

    /// Force-quits the holder's app, or sends SIGKILL to a bare process.
    @discardableResult
    static func forceQuit(_ holder: Holder) -> Bool {
        if let app = holder.app { return app.forceTerminate() }
        return kill(holder.pid, SIGKILL) == 0
    }

    /// Locks the screen, which resets Secure Input for the session. Uses `SACLockScreenImmediate`
    /// from the private login framework, as ⌃⌘Q does; nil when it is not available.
    static let lockScreen: (@Sendable () -> Void)? = {
        guard
            let handle = dlopen("/System/Library/PrivateFrameworks/login.framework/Versions/Current/login", RTLD_LAZY),
            let symbol = dlsym(handle, "SACLockScreenImmediate")
        else { return nil }
        typealias LockFunction = @convention(c) () -> Int32
        let lock = unsafeBitCast(symbol, to: LockFunction.self)
        return { _ = lock() }
    }()
}
