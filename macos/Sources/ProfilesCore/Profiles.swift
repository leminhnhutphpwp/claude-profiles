import Foundation

/// Where everything lives. `CLAUDE_PROFILES_ROOT` swaps the home folder so the core can be
/// exercised against a copy of the data (used for testing imports without touching real data).
public enum Paths {
    public static let home: URL = {
        if let root = ProcessInfo.processInfo.environment["CLAUDE_PROFILES_ROOT"], !root.isEmpty {
            return URL(fileURLWithPath: root, isDirectory: true)
        }
        return FileManager.default.homeDirectoryForCurrentUser
    }()
    public static var isSandboxed: Bool { ProcessInfo.processInfo.environment["CLAUDE_PROFILES_ROOT"]?.isEmpty == false }
    public static let appSupport = home.appendingPathComponent("Library/Application Support", isDirectory: true)
    public static let managerDir = appSupport.appendingPathComponent("ClaudeProfiles", isDirectory: true)
    public static let settingsFile = managerDir.appendingPathComponent("profiles.json")
    public static let backupsDir = managerDir.appendingPathComponent("backups", isDirectory: true)
    public static let mainUserData = appSupport.appendingPathComponent("Claude", isDirectory: true)
    public static let mainConfigDir = home.appendingPathComponent(".claude", isDirectory: true)

    /// Claude Desktop bundle: /Applications first, then ~/Applications.
    public static var claudeApp: URL {
        let candidates = [URL(fileURLWithPath: "/Applications/Claude.app"),
                          FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/Claude.app")]
        return candidates.first { FileManager.default.fileExists(atPath: $0.path) } ?? candidates[0]
    }
}

public struct Profile: Identifiable, Hashable {
    /// "main" for the default app, "accN" otherwise.
    public let id: String
    public let number: Int          // 0 for main
    public let userData: URL
    public let configDir: URL

    public var isMain: Bool { number == 0 }
    public var label: String { isMain ? "App chính" : id }

    public static func main() -> Profile {
        Profile(id: "main", number: 0, userData: Paths.mainUserData, configDir: Paths.mainConfigDir)
    }
    public static func acc(_ n: Int) -> Profile {
        Profile(id: "acc\(n)", number: n,
                userData: Paths.appSupport.appendingPathComponent("Claude-acc\(n)", isDirectory: true),
                configDir: Paths.home.appendingPathComponent(".claude-acc\(n)", isDirectory: true))
    }

    /// Main app plus every accN that has a userData folder or a config folder on disk.
    public static func discover() -> [Profile] {
        let fm = FileManager.default
        var numbers = Set<Int>()
        let pattern = try! NSRegularExpression(pattern: "^(?:Claude-acc|\\.claude-acc)([0-9]+)$")
        for dir in [Paths.appSupport, Paths.home] {
            for name in (try? fm.contentsOfDirectory(atPath: dir.path)) ?? [] {
                let r = NSRange(name.startIndex..., in: name)
                if let m = pattern.firstMatch(in: name, range: r), let rr = Range(m.range(at: 1), in: name),
                   let n = Int(name[rr]), n > 0 {
                    numbers.insert(n)
                }
            }
        }
        return [main()] + numbers.sorted().map { acc($0) }
    }

    public static func nextAcc(after profiles: [Profile]) -> Profile {
        acc((profiles.map(\.number).max() ?? 0) + 1)
    }

    /// Account/org the app was last signed in with, read from the profile's own config.json.
    /// (On macOS every instance writes to the same ~/Library/Logs/Claude/main.log without a PID,
    /// so the log cannot tell profiles apart.)
    public func account() -> AccountInfo {
        let url = userData.appendingPathComponent("config.json")
        var info = AccountInfo()
        guard let data = try? Data(contentsOf: url),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return info }
        info.accountId = obj["lastKnownAccountUuid"] as? String
        if let ssh = obj["sshTransportFlagLastAnswer"] as? [String: Any], let org = ssh["orgUuid"] as? String {
            info.orgId = org
            info.orgSource = "config.json"
        }
        if info.orgId == nil, let acc = info.accountId {
            // Fall back to the org folder with the most recently written record.
            let accDir = sessionsRoot.appendingPathComponent(acc)
            var best: (Date, String)?
            for org in (try? FileManager.default.contentsOfDirectory(atPath: accDir.path)) ?? [] {
                let orgDir = accDir.appendingPathComponent(org)
                for f in (try? FileManager.default.contentsOfDirectory(atPath: orgDir.path)) ?? [] where f.hasPrefix("local_") {
                    if let d = (try? orgDir.appendingPathComponent(f).resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                       best == nil || d > best!.0 { best = (d, org) }
                }
            }
            if let b = best { info.orgId = b.1; info.orgSource = "thư mục mới nhất" }
        }
        return info
    }

    public var sessionsRoot: URL { userData.appendingPathComponent("claude-code-sessions", isDirectory: true) }

    public func store(for info: AccountInfo) -> URL? {
        guard let a = info.accountId, let o = info.orgId else { return nil }
        return sessionsRoot.appendingPathComponent(a).appendingPathComponent(o)
    }
}

public struct AccountInfo: Hashable {
    public var accountId: String?
    public var orgId: String?
    public var orgSource: String?
    public init() {}
    public var shortAccount: String { accountId.map { String($0.prefix(8)) } ?? "—" }
}

/// Nicknames, kept in ~/Library/Application Support/ClaudeProfiles/profiles.json.
public enum Nicknames {
    public static func load() -> [String: String] {
        guard let data = try? Data(contentsOf: Paths.settingsFile),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let nicks = obj["nicknames"] as? [String: String] else { return [:] }
        return nicks
    }

    public static func save(_ nicks: [String: String]) throws {
        try FileManager.default.createDirectory(at: Paths.managerDir, withIntermediateDirectories: true)
        var obj: [String: Any] = [:]
        if let data = try? Data(contentsOf: Paths.settingsFile),
           let old = try? JSONSerialization.jsonObject(with: data) as? [String: Any] { obj = old }
        obj["nicknames"] = nicks
        let data = try JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: Paths.settingsFile, options: .atomic)
    }
}
