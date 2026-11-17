import Foundation

/// Command line mode, so the core can be checked without the window.
///
///   ClaudeProfiles --check
///   ClaudeProfiles --missing <profile>
///   ClaudeProfiles --import <profile> <id> [<id>…] [--allow-deleted]
public enum CLI {
    /// Returns an exit code when the arguments ask for a command line mode, nil otherwise.
    public static func run(_ args: [String]) -> Int32? {
        guard let cmd = args.first(where: { $0.hasPrefix("--") && $0 != "--allow-deleted" }) else { return nil }
        let rest = Array(args.drop(while: { $0 != cmd }).dropFirst()).filter { !$0.hasPrefix("--") }
        switch cmd {
        case "--check": check(); return 0
        case "--missing": return missing(rest)
        case "--import": return importCmd(rest, allowDeleted: args.contains("--allow-deleted"))
        case "--help", "-h": print(usage); return 0
        default: return nil   // unknown flags (e.g. ones macOS adds) → start the app normally
        }
    }

    static let usage = """
    ClaudeProfiles --check                        trạng thái từng profile
    ClaudeProfiles --missing <profile>            liệt kê phiên còn thiếu
    ClaudeProfiles --import <profile> <id>…       nhập phiên đã chọn (id = 8 ký tự hoặc đủ)
                   [--allow-deleted]              cho phép id đã nêu dù có dấu deleted_
    Đặt CLAUDE_PROFILES_ROOT=<thư mục> để chạy trên một bản sao dữ liệu thay cho ~.
    """

    static func check() {
        let profiles = Profile.discover()
        let running = ClaudeProcesses.running()
        let world = SessionWorld(profiles: profiles)
        let nicks = Nicknames.load()
        if Paths.isSandboxed { print("(dữ liệu ở \(Paths.home.path))") }
        print("Claude.app: \(Paths.claudeApp.path)")
        print("Tổng: \(world.records.count) bản ghi ở \(profiles.count) profile, \(world.deletedIds.count) dấu đã xoá, \(world.transcripts.count) transcript\n")
        for p in profiles {
            let s = world.analyze(p)
            let inst = running[ClaudeProcesses.normalize(p.userData.path)]
            let state = inst.map { "chạy (PID \($0.pid))" } ?? "tắt"
            let nick = nicks[p.id].map { " “\($0)”" } ?? ""
            print("\(p.label)\(nick) — \(state)")
            print("  userData:   \(p.userData.path)\(FileManager.default.fileExists(atPath: p.userData.path) ? "" : " (chưa có)")")
            print("  cấu hình:   \(p.configDir.path)")
            print("  tài khoản:  \(s.account.accountId ?? "chưa đăng nhập")  tổ chức: \(s.account.orgId ?? "—")\(s.account.orgSource.map { " (theo \($0))" } ?? "")")
            print("  store đích: \(s.store?.path ?? "—")")
            print("  đang có \(s.existing.count) · còn thiếu \(s.missing.count) (\(formatMB(s.missingBytes))) · bỏ qua vì đã xoá \(s.deletedSkipped) · không có transcript \(s.noTranscriptSkipped)")
            print("")
        }
    }

    static func profile(_ id: String?) -> Profile? {
        guard let id else { return nil }
        let key = id.lowercased()
        return Profile.discover().first { $0.id == key || (key == "chinh" && $0.isMain) }
    }

    static func missing(_ rest: [String]) -> Int32 {
        guard let p = profile(rest.first) else { fputs("Thiếu hoặc sai tên profile (main, acc1…)\n", stderr); return 2 }
        let s = SessionWorld(profiles: Profile.discover()).analyze(p)
        let df = DateFormatter(); df.dateFormat = "yyyy-MM-dd HH:mm"
        for m in s.missing.sorted(by: { $0.record.lastActivityAt > $1.record.lastActivityAt }) {
            let r = m.record
            print("\(r.shortId)  \(df.string(from: r.lastActivity))  \(formatMB(m.bytes).padding(toLength: 9, withPad: " ", startingAt: 0))  \(r.profileId)/\(r.orgId.prefix(8))  \(r.title)  — \(r.cwd)")
        }
        print("\(s.missing.count) phiên, \(formatMB(s.missingBytes))")
        return 0
    }

    static func importCmd(_ rest: [String], allowDeleted: Bool) -> Int32 {
        guard let p = profile(rest.first) else { fputs("Thiếu hoặc sai tên profile\n", stderr); return 2 }
        let ids = Set(rest.dropFirst())
        guard !ids.isEmpty else { fputs("Chưa nêu id nào; mặc định chỉ liệt kê.\n", stderr); return 2 }
        let s = SessionWorld(profiles: Profile.discover()).analyze(p, allowDeleted: allowDeleted ? ids : [])
        let chosen = s.missing.filter { ids.contains($0.record.id) || ids.contains($0.record.shortId) }
        let found = Set(chosen.flatMap { [$0.record.id, $0.record.shortId] })
        for id in ids where !found.contains(id) { print("bỏ qua \(id): không nằm trong danh sách còn thiếu") }
        guard !chosen.isEmpty else { return 1 }
        do {
            let r = try SessionImporter.run(chosen, into: s)
            print("Đã nhập \(r.addedRecords.count) bản ghi, chép \(r.copiedTranscripts.count) mục transcript (\(formatMB(chosen.reduce(0) { $0 + $1.bytes }))).")
            if !r.skipped.isEmpty { print("Đã có sẵn, không ghi đè: \(r.skipped.count)") }
            print("Sao lưu: \(r.backupDir.path)")
            if ClaudeProcesses.instance(for: p) != nil {
                print("Profile \(p.label) đang chạy: cần khởi động lại app để thấy phiên mới.")
            }
            return 0
        } catch {
            fputs("Lỗi: \(error.localizedDescription)\n", stderr)
            return 1
        }
    }
}
