import AppKit
import CoreServices
import Darwin
import Foundation

/// Finds, starts, raises and stops Claude Desktop instances.
///
/// macOS has no `SingletonLock` for Claude, so an instance is identified by its main process:
/// executable `…/Claude.app/Contents/MacOS/Claude`, and its `--user-data-dir` argument
/// (no argument = the main app's default folder).
public enum ClaudeProcesses {
    public struct Instance: Hashable {
        public let pid: pid_t
        public let userData: String   // standardized path
    }

    /// All running Claude Desktop main processes, keyed by standardized userData path.
    public static func running() -> [String: Instance] {
        var result: [String: Instance] = [:]
        for pid in allPids() {
            guard let path = executablePath(pid), path.hasSuffix(".app/Contents/MacOS/Claude"),
                  let args = arguments(pid) else { continue }
            var ud: String?
            var i = 1
            while i < args.count {
                let a = args[i]
                if a.hasPrefix("--user-data-dir=") { ud = String(a.dropFirst("--user-data-dir=".count)) }
                else if a == "--user-data-dir", i + 1 < args.count { ud = args[i + 1]; i += 1 }
                i += 1
            }
            let dir = normalize(ud ?? realMainUserData)
            // Keep the oldest process if two ever claim the same folder.
            if let old = result[dir], old.pid < pid { continue }
            result[dir] = Instance(pid: pid, userData: dir)
        }
        return result
    }

    /// The main app's folder on the real disk (not affected by CLAUDE_PROFILES_ROOT).
    static let realMainUserData = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Claude").path

    public static func instance(for p: Profile) -> Instance? {
        running()[normalize(p.userData.path)]
    }

    public static func normalize(_ path: String) -> String {
        var s = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath().path
        while s.count > 1 && s.hasSuffix("/") { s.removeLast() }
        return s
    }

    public static func isAlive(_ pid: pid_t) -> Bool {
        if kill(pid, 0) != 0 && errno == ESRCH { return false }
        return executablePath(pid)?.hasSuffix(".app/Contents/MacOS/Claude") ?? false
    }

    // MARK: start

    /// Environment for a launched Claude: current environment minus anything Claude-specific
    /// (CLAUDE_CONFIG_DIR, CLAUDECODE*, CLAUDE_CODE_*, and the rest of CLAUDE_*), so starting
    /// from inside a Claude Code session never leaks that session's account into the profile.
    public static func cleanEnvironment() -> [String: String] {
        ProcessInfo.processInfo.environment.filter { key, _ in
            !(key == "CLAUDE_CONFIG_DIR" || key.hasPrefix("CLAUDECODE") || key.hasPrefix("CLAUDE_"))
        }
    }

    /// Starts the profile through LaunchServices (`open -n`), so the app is its own process
    /// (parent launchd, not this manager) and keeps running when the manager quits.
    public static func launch(_ p: Profile) throws {
        try FileManager.default.createDirectory(at: p.configDir, withIntermediateDirectories: true)
        var args = ["-n", "-a", Paths.claudeApp.path]
        if !p.isMain {
            args += ["--env", "CLAUDE_CONFIG_DIR=\(p.configDir.path)", "--args", "--user-data-dir=\(p.userData.path)"]
        }
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        proc.arguments = args
        proc.environment = cleanEnvironment()
        let err = Pipe()
        proc.standardError = err
        try proc.run()
        proc.waitUntilExit()
        if proc.terminationStatus != 0 {
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw ProfileError.message("Không mở được Claude: \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
    }

    /// Opens the profile if needed, then waits until its main process has a window.
    @discardableResult
    public static func ensureRunning(_ p: Profile, timeout: TimeInterval = 40) throws -> Instance {
        if let i = instance(for: p) { return i }
        try launch(p)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if let i = instance(for: p), hasWindow(i.pid) {
                Thread.sleep(forTimeInterval: 2) // let the web view register its URL handler
                return i
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw ProfileError.message("Claude ở profile \(p.label) không lên cửa sổ sau \(Int(timeout)) giây.")
    }

    public static func hasWindow(_ pid: pid_t) -> Bool {
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return false }
        return list.contains { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
    }

    /// Open the app, or bring its window forward if it is already running.
    public static func openOrRaise(_ p: Profile) throws {
        if let i = instance(for: p) {
            raise(i.pid)
        } else {
            try launch(p)
        }
    }

    /// Reopen event ('aevt'/'rapp') makes Electron show its main window even if it was closed.
    public static func raise(_ pid: pid_t) {
        _ = sendAppleEvent(to: pid, eventClass: 0x6165_7674, eventID: 0x7261_7070, url: nil)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [.activateIgnoringOtherApps])
    }

    /// Delivers a claude:// URL to this exact process. `open claude://…` would go to whichever
    /// instance LaunchServices picks, since every profile shares one bundle id.
    public static func openURL(_ url: String, in p: Profile) throws {
        let i = try ensureRunning(p)
        let err = sendAppleEvent(to: i.pid, eventClass: 0x4755_524C, eventID: 0x4755_524C, url: url)
        if err == -1743 {
            throw ProfileError.message("macOS chưa cho ClaudeProfiles gửi lệnh tới Claude. Mở Cài đặt hệ thống → Quyền riêng tư & Bảo mật → Tự động hoá và bật Claude cho ClaudeProfiles.")
        }
        if err != 0 { throw ProfileError.message("Gửi liên kết tới Claude lỗi (mã \(err)).") }
        NSRunningApplication(processIdentifier: i.pid)?.activate(options: [.activateIgnoringOtherApps])
    }

    public static func newCodeSessionURL(folder: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let enc = folder.addingPercentEncoding(withAllowedCharacters: allowed) ?? folder
        return "claude://code/new?folder=\(enc)&source=desktop_action"
    }

    @discardableResult
    static func sendAppleEvent(to pid: pid_t, eventClass: UInt32, eventID: UInt32, url: String?) -> OSStatus {
        let target = NSAppleEventDescriptor(processIdentifier: pid)
        let ev = NSAppleEventDescriptor.appleEvent(withEventClass: AEEventClass(eventClass), eventID: AEEventID(eventID),
                                                   targetDescriptor: target, returnID: AEReturnID(kAutoGenerateReturnID),
                                                   transactionID: AETransactionID(kAnyTransactionID))
        if let url { ev.setParam(NSAppleEventDescriptor(string: url), forKeyword: AEKeyword(keyDirectObject)) }
        guard let desc = ev.aeDesc else { return -1 }
        var reply = AppleEvent()
        // Wait for the reply so a denied Automation permission comes back as -1743.
        let status = AESendMessage(desc, &reply, AESendMode(kAEWaitReply), 60 * 15)
        AEDisposeDesc(&reply)
        // -1712 = timeout waiting for a reply; the event was still delivered.
        return status == -1712 ? 0 : status
    }

    // MARK: stop

    /// SIGTERM, then wait up to `timeout` seconds for the process to go away.
    public static func quit(_ p: Profile, timeout: TimeInterval = 15) throws {
        guard let i = instance(for: p) else { return }
        kill(i.pid, SIGTERM)
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !isAlive(i.pid) { return }
            Thread.sleep(forTimeInterval: 0.3)
        }
        throw ProfileError.message("Claude ở profile \(p.label) (PID \(i.pid)) chưa tắt sau \(Int(timeout)) giây.")
    }

    public static func restart(_ p: Profile) throws {
        try quit(p)
        try launch(p)
    }

    // MARK: low level

    static func allPids() -> [pid_t] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)
        let got = pids.withUnsafeMutableBufferPointer { buf in
            proc_listallpids(buf.baseAddress, Int32(buf.count * MemoryLayout<pid_t>.size))
        }
        return Array(pids.prefix(Int(max(got, 0)))).filter { $0 > 0 }
    }

    static func executablePath(_ pid: pid_t) -> String? {
        var buf = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        let r = proc_pidpath(pid, &buf, UInt32(buf.count))
        return r > 0 ? String(cString: buf) : nil
    }

    /// argv of another process (KERN_PROCARGS2).
    static func arguments(_ pid: pid_t) -> [String]? {
        var argmax: Int32 = 0
        var size = MemoryLayout<Int32>.size
        var mibMax: [Int32] = [CTL_KERN, KERN_ARGMAX]
        guard sysctl(&mibMax, 2, &argmax, &size, nil, 0) == 0 else { return nil }
        var buf = [UInt8](repeating: 0, count: Int(argmax))
        var len = Int(argmax)
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        guard sysctl(&mib, 3, &buf, &len, nil, 0) == 0, len > 4 else { return nil }
        let argc = buf.withUnsafeBytes { $0.load(as: Int32.self) }
        var idx = 4
        while idx < len && buf[idx] != 0 { idx += 1 }   // exec path
        while idx < len && buf[idx] == 0 { idx += 1 }   // padding
        var args: [String] = []
        while args.count < argc && idx < len {
            let start = idx
            while idx < len && buf[idx] != 0 { idx += 1 }
            args.append(String(decoding: buf[start..<idx], as: UTF8.self))
            idx += 1
        }
        return args
    }
}

public enum ProfileError: LocalizedError {
    case message(String)
    public var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}
