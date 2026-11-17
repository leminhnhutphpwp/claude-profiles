import AppKit
import Foundation
import ProfilesCore
import SwiftUI

struct MissingRow: Identifiable, Hashable {
    let id: String
    let shortId: String
    let title: String
    let lastActivity: Date
    let bytes: Int64
    let source: String
    let sourceOrg: String
    let sourceProfile: String
    let cwd: String
    var folder: String { (cwd as NSString).lastPathComponent }
}

struct ExistingRow: Identifiable, Hashable {
    let id: String
    let shortId: String
    let title: String
    let lastActivity: Date
    let bytes: Int64
    let archived: Bool
    let cwd: String
    var folder: String { (cwd as NSString).lastPathComponent }
}

@MainActor
final class AppModel: ObservableObject {
    @Published var profiles: [Profile] = []
    @Published var running: [String: ClaudeProcesses.Instance] = [:]
    @Published var accounts: [String: AccountInfo] = [:]
    @Published var nicknames: [String: String] = Nicknames.load()
    @Published var selectedId: String? { didSet { if oldValue != selectedId { scan() } } }

    @Published var sessions: ProfileSessions?
    @Published var missingRows: [MissingRow] = []
    @Published var existingRows: [ExistingRow] = []
    @Published var scanning = false
    @Published var status: String?          // long-running action in progress
    @Published var checked: Set<String> = []
    @Published var sourceFilter: String = "*"

    private var timer: Timer?
    private var scanToken = 0

    init() {
        reloadProfiles()
        // `-select acc1` on the command line preselects a profile.
        let wanted = UserDefaults.standard.string(forKey: "select")
        selectedId = profiles.first { $0.id == wanted }?.id ?? profiles.first?.id
        scan()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            guard let model = self else { return }
            Task { @MainActor in model.refreshStatus() }
        }
    }

    var selected: Profile? { profiles.first { $0.id == selectedId } }

    func isRunning(_ p: Profile) -> ClaudeProcesses.Instance? {
        running[ClaudeProcesses.normalize(p.userData.path)]
    }

    func reloadProfiles() {
        profiles = Profile.discover()
        refreshStatus()
    }

    func refreshStatus() {
        let found = Profile.discover()
        if found.map(\.id) != profiles.map(\.id) { profiles = found }
        running = ClaudeProcesses.running()
        var acc: [String: AccountInfo] = [:]
        for p in profiles { acc[p.id] = p.account() }
        if acc != accounts { accounts = acc }
    }

    // MARK: sessions

    func scan() {
        guard let p = selected else { return }
        scanning = true
        scanToken += 1
        let token = scanToken
        let all = profiles
        Task.detached(priority: .userInitiated) {
            let world = SessionWorld(profiles: all)
            let s = world.analyze(p)
            let labels = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0.label) })
            let missing = s.missing.map { m in
                MissingRow(id: m.record.id, shortId: m.record.shortId, title: m.record.title,
                           lastActivity: m.record.lastActivity, bytes: m.bytes,
                           source: labels[m.record.profileId] ?? m.record.profileId,
                           sourceOrg: String(m.record.orgId.prefix(8)),
                           sourceProfile: m.record.profileId, cwd: m.record.cwd)
            }
            let existing = s.existing.map { e in
                ExistingRow(id: e.record.id, shortId: e.record.shortId, title: e.record.title,
                            lastActivity: e.record.lastActivity, bytes: e.bytes,
                            archived: e.record.isArchived, cwd: e.record.cwd)
            }
            await MainActor.run {
                guard token == self.scanToken else { return }
                self.sessions = s
                self.missingRows = missing
                self.existingRows = existing
                self.checked = []
                // Default source: the profile itself (its own sessions from an older org), if any.
                self.sourceFilter = missing.contains { $0.sourceProfile == p.id } ? p.id : "*"
                self.scanning = false
            }
        }
    }

    var sources: [(id: String, label: String)] {
        let ids = Set(missingRows.map(\.sourceProfile))
        return profiles.filter { ids.contains($0.id) }.map { ($0.id, $0.label) }
    }

    func filteredMissing(_ query: String) -> [MissingRow] {
        missingRows.filter { (sourceFilter == "*" || $0.sourceProfile == sourceFilter) && matches($0.title, $0.cwd, query) }
    }

    func filteredExisting(_ query: String) -> [ExistingRow] {
        existingRows.filter { matches($0.title, $0.cwd, query) }
    }

    private func matches(_ title: String, _ cwd: String, _ q: String) -> Bool {
        let q = q.trimmingCharacters(in: .whitespaces)
        return q.isEmpty || title.localizedCaseInsensitiveContains(q) || cwd.localizedCaseInsensitiveContains(q)
    }

    var checkedBytes: Int64 { missingRows.filter { checked.contains($0.id) }.reduce(0) { $0 + $1.bytes } }

    func importChecked() {
        guard let s = sessions, !checked.isEmpty else { return }
        let chosen = s.missing.filter { checked.contains($0.id) }
        let bytes = chosen.reduce(0) { $0 + $1.bytes }
        guard confirm("Nhập \(chosen.count) phiên vào \(s.profile.label)?",
                      "Sẽ chép \(formatMB(bytes)) transcript sang \(s.profile.configDir.path)/projects và thêm \(chosen.count) bản ghi vào thư mục tài khoản hiện tại. Thư mục tài khoản được sao lưu trước khi ghi; không file nào bị ghi đè.",
                      ok: "Nhập") else { return }
        let p = s.profile
        runLong("Đang nhập \(chosen.count) phiên…") {
            let r = try SessionImporter.run(chosen, into: s)
            await MainActor.run {
                self.scan()
                var text = "Đã thêm \(r.addedRecords.count) bản ghi và chép \(r.copiedTranscripts.count) mục transcript.\nSao lưu ở \(r.backupDir.path)."
                if !r.skipped.isEmpty { text += "\n\(r.skipped.count) mục đã có sẵn nên giữ nguyên." }
                if self.isRunning(p) != nil {
                    text += "\n\nClaude ở profile này đang chạy và chỉ đọc bản ghi lúc khởi động, nên cần khởi động lại app mới thấy phiên mới."
                    if self.confirm("Đã nhập xong", text, ok: "Khởi động lại…", cancel: "Để sau") { self.restart(p) }
                } else {
                    self.info("Đã nhập xong", text + "\n\nLần mở app tới sẽ thấy các phiên này.")
                }
            }
        }
    }

    // MARK: profile actions

    func openApp(_ p: Profile) {
        runLong(nil) { try ClaudeProcesses.openOrRaise(p) }
    }

    func openInFolder(_ p: Profile) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Mở trong \(p.label)"
        panel.message = "Chọn thư mục để mở phiên Claude Code mới trong \(p.label)"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let link = ClaudeProcesses.newCodeSessionURL(folder: url.path)
        runLong(isRunning(p) == nil ? "Đang mở \(p.label)…" : nil) { try ClaudeProcesses.openURL(link, in: p) }
    }

    func restart(_ p: Profile) {
        guard confirm("Khởi động lại Claude ở \(p.label)?",
                      "Các phiên Claude Code đang chạy trong app này sẽ bị ngắt.", ok: "Khởi động lại") else { return }
        runLong("Đang khởi động lại \(p.label)…") { try ClaudeProcesses.restart(p) }
    }

    func quit(_ p: Profile) {
        guard confirm("Đóng Claude ở \(p.label)?",
                      "Các phiên Claude Code đang chạy trong app này sẽ bị ngắt.", ok: "Đóng app") else { return }
        runLong("Đang đóng \(p.label)…") { try ClaudeProcesses.quit(p) }
    }

    func editNickname(_ p: Profile) {
        let alert = NSAlert()
        alert.messageText = "Tên gợi nhớ cho \(p.label)"
        alert.informativeText = "Để trống để xoá."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = nicknames[p.id] ?? ""
        alert.accessoryView = field
        alert.addButton(withTitle: "Lưu")
        alert.addButton(withTitle: "Huỷ")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        var n = nicknames
        n[p.id] = name.isEmpty ? nil : name
        do { try Nicknames.save(n); nicknames = n } catch { info("Không lưu được", error.localizedDescription) }
    }

    func revealConfig(_ p: Profile) {
        try? FileManager.default.createDirectory(at: p.configDir, withIntermediateDirectories: true)
        NSWorkspace.shared.open(p.configDir)
    }

    func addProfile() {
        let p = Profile.nextAcc(after: profiles)
        guard confirm("Thêm profile \(p.id)?",
                      "Claude sẽ mở với dữ liệu riêng ở \(p.userData.path) và cấu hình Claude Code ở \(p.configDir.path). Bạn tự đăng nhập trong cửa sổ đó.",
                      ok: "Thêm và mở") else { return }
        runLong("Đang mở \(p.id)…") {
            try ClaudeProcesses.launch(p)
            await MainActor.run {
                self.reloadProfiles()
                self.selectedId = p.id
            }
        }
    }

    func revealFolder(_ path: String) {
        guard !path.isEmpty else { return }
        if FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else {
            info("Thư mục không còn", path)
        }
    }

    // MARK: helpers

    private func runLong(_ message: String?, _ work: @escaping () async throws -> Void) {
        if let message { status = message }
        Task.detached(priority: .userInitiated) {
            do { try await work() } catch {
                await MainActor.run { self.info("Không làm được", error.localizedDescription) }
            }
            await MainActor.run {
                if message != nil { self.status = nil }
                self.refreshStatus()
            }
        }
    }

    func confirm(_ title: String, _ text: String, ok: String, cancel: String = "Huỷ") -> Bool {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.addButton(withTitle: ok)
        a.addButton(withTitle: cancel)
        return a.runModal() == .alertFirstButtonReturn
    }

    func info(_ title: String, _ text: String) {
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
