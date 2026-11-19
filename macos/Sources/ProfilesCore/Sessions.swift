import Darwin
import Foundation

/// One `local_<uuid>.json` record as Claude Desktop stores it.
public struct SessionRecord: Identifiable, Hashable {
    public let id: String                 // the uuid in local_<uuid>
    public let cliSessionId: String?
    public let previousCliSessionIds: [String]
    public let title: String
    public let cwd: String
    public let lastActivityAt: Double     // ms since 1970
    public let completedTurns: Int
    public let isArchived: Bool
    public let file: URL
    public let mtime: Date
    public let profileId: String
    public let accountId: String
    public let orgId: String

    public var sessionId: String { "local_" + id }
    public var shortId: String { String(id.prefix(8)) }
    public var lastActivity: Date { Date(timeIntervalSince1970: lastActivityAt / 1000) }
    public var storeDir: URL { file.deletingLastPathComponent() }

    /// Every id that can name this session: local uuid, sessionId, current and previous CLI ids.
    public var allIds: Set<String> {
        var s: Set<String> = [id, sessionId]
        if let c = cliSessionId { s.insert(c) }
        s.formUnion(previousCliSessionIds)
        return s
    }

    /// Newest copy wins: lastActivityAt, then completedTurns, then file mtime.
    public func isNewer(than o: SessionRecord) -> Bool {
        if lastActivityAt != o.lastActivityAt { return lastActivityAt > o.lastActivityAt }
        if completedTurns != o.completedTurns { return completedTurns > o.completedTurns }
        return mtime > o.mtime
    }

    static func load(_ url: URL, profileId: String, accountId: String, orgId: String) -> SessionRecord? {
        let name = url.lastPathComponent
        guard name.hasPrefix("local_"), name.hasSuffix(".json"),
              let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let uuid = String(name.dropFirst(6).dropLast(5))
        let sid = (o["sessionId"] as? String).map { $0.hasPrefix("local_") ? String($0.dropFirst(6)) : $0 } ?? uuid
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return SessionRecord(
            id: sid,
            cliSessionId: o["cliSessionId"] as? String,
            previousCliSessionIds: (o["previousCliSessionIds"] as? [String]) ?? [],
            title: (o["title"] as? String) ?? "",
            cwd: (o["cwd"] as? String) ?? "",
            lastActivityAt: (o["lastActivityAt"] as? NSNumber)?.doubleValue ?? 0,
            completedTurns: (o["completedTurns"] as? NSNumber)?.intValue ?? 0,
            isArchived: (o["isArchived"] as? Bool) ?? false,
            file: url, mtime: mtime, profileId: profileId, accountId: accountId, orgId: orgId)
    }
}

/// Where a CLI transcript lives: `<config>/projects/<encoded cwd>/<cliId>.jsonl` (+ optional
/// folder of the same name without the extension).
public struct TranscriptLocation: Hashable {
    public let configDir: String          // normalized
    public let projectDir: String         // encoded cwd folder name
    public let jsonl: URL
    public var companion: URL { jsonl.deletingPathExtension() }
}

/// Everything on disk, read once: all records in all profiles, all delete markers, all transcripts.
public final class SessionWorld {
    public let profiles: [Profile]
    public private(set) var records: [SessionRecord] = []
    public private(set) var deletedIds: Set<String> = []          // every marker, any profile (statistics only)
    private var deletedByProfile: [String: [String: Double]] = [:] // profile id -> marker id -> deleted at (ms), over all its folders
    private var deletedByDir: [String: [String: Double]] = [:]     // store folder path -> marker id -> deleted at (ms)
    public private(set) var transcripts: [String: [TranscriptLocation]] = [:]
    private var sizeCache: [URL: Int64] = [:]
    private let lock = NSLock()

    public init(profiles: [Profile]) {
        self.profiles = profiles
        load()
    }

    private func load() {
        let fm = FileManager.default
        for p in profiles {
            for acc in (try? fm.contentsOfDirectory(atPath: p.sessionsRoot.path)) ?? [] {
                let accDir = p.sessionsRoot.appendingPathComponent(acc)
                for org in (try? fm.contentsOfDirectory(atPath: accDir.path)) ?? [] {
                    let orgDir = accDir.appendingPathComponent(org)
                    for name in (try? fm.contentsOfDirectory(atPath: orgDir.path)) ?? [] {
                        if name.hasPrefix("deleted_") {
                            var id = String(name.dropFirst(8))
                            if id.hasPrefix("local_") { id = String(id.dropFirst(6)) }
                            if id.hasSuffix(".json") { id = String(id.dropLast(5)) }
                            deletedIds.insert(id)
                            let when = Self.markerTime(orgDir.appendingPathComponent(name))
                            deletedByProfile[p.id, default: [:]][id] = max(deletedByProfile[p.id]?[id] ?? 0, when)
                            deletedByDir[orgDir.path, default: [:]][id] = max(deletedByDir[orgDir.path]?[id] ?? 0, when)
                        } else if let r = SessionRecord.load(orgDir.appendingPathComponent(name), profileId: p.id,
                                                             accountId: acc, orgId: org) {
                            records.append(r)
                        }
                    }
                }
            }
        }
        var seenConfig = Set<String>()
        for p in profiles {
            let cfg = ClaudeProcesses.normalize(p.configDir.path)
            guard seenConfig.insert(cfg).inserted else { continue }
            let projects = URL(fileURLWithPath: cfg).appendingPathComponent("projects")
            for proj in (try? fm.contentsOfDirectory(atPath: projects.path)) ?? [] {
                let pdir = projects.appendingPathComponent(proj)
                for f in (try? fm.contentsOfDirectory(atPath: pdir.path)) ?? [] where f.hasSuffix(".jsonl") {
                    let id = String(f.dropLast(6))
                    transcripts[id, default: []].append(
                        TranscriptLocation(configDir: cfg, projectDir: proj, jsonl: pdir.appendingPathComponent(f)))
                }
            }
        }
    }

    /// Deleted as far as importing into `target` goes. A marker blocks when it sits in the target
    /// profile (the user deleted it there), in the profile the record comes from (deleted at its
    /// source; the record is a leftover) or in the record's own folder. A marker in some third
    /// profile does not: the session is still alive in its source, so sessions can move back and forth.
    /// A marker only counts if it is not older than the session's last activity: a session used
    /// after it was deleted is not a deleted one.
    public func isDeleted(_ r: SessionRecord, target: Profile? = nil) -> Bool {
        var tables = [deletedByDir[r.storeDir.path] ?? [:]]
        for pid in Set([r.profileId] + (target.map { [$0.id] } ?? [])) { tables.append(deletedByProfile[pid] ?? [:]) }
        return tables.contains { t in r.allIds.contains { (t[$0] ?? -1) >= r.lastActivityAt } }
    }

    /// When a session was deleted, in ms: Claude writes that into the marker; mtime if it is empty.
    static func markerTime(_ url: URL) -> Double {
        if let text = try? String(contentsOf: url, encoding: .utf8),
           let ms = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) { return ms }
        let m = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        return (m?.timeIntervalSince1970 ?? 0) * 1000
    }

    public func profile(_ id: String) -> Profile? { profiles.first { $0.id == id } }

    /// Size of a transcript (jsonl + companion folder).
    public func bytes(_ loc: TranscriptLocation) -> Int64 {
        size(of: loc.jsonl) + size(of: loc.companion)
    }

    func size(of url: URL) -> Int64 {
        lock.lock(); if let s = sizeCache[url] { lock.unlock(); return s }; lock.unlock()
        var total: Int64 = 0
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if isDir.boolValue {
                let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
                while let f = e?.nextObject() as? URL {
                    let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                    if v?.isRegularFile == true { total += Int64(v?.fileSize ?? 0) }
                }
            } else {
                total = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
            }
        }
        lock.lock(); sizeCache[url] = total; lock.unlock()
        return total
    }

    /// Transcript for `cliId` already inside `configDir`?
    func location(_ cliId: String, in configDir: String) -> TranscriptLocation? {
        transcripts[cliId]?.first { $0.configDir == configDir }
    }

    // MARK: per-profile view

    /// `allowDeleted`: ids (full or 8-char prefix) the user named explicitly; only those may
    /// pass the delete-marker rule.
    public func analyze(_ p: Profile, allowDeleted: Set<String> = []) -> ProfileSessions {
        let info = p.account()
        let store = p.store(for: info)
        let storePath = store.map { ClaudeProcesses.normalize($0.path) }
        let cfg = ClaudeProcesses.normalize(p.configDir.path)
        let sourceCfg: [String: String] = Dictionary(uniqueKeysWithValues: profiles.map { ($0.id, ClaudeProcesses.normalize($0.configDir.path)) })

        let existing = records.filter { storePath != nil && ClaudeProcesses.normalize($0.storeDir.path) == storePath }
        var targetIds = Set<String>()
        for r in existing { targetIds.formUnion(r.allIds) }

        let existingRows = existing.map { r -> ExistingSession in
            let loc = r.cliSessionId.flatMap { location($0, in: cfg) ?? transcripts[$0]?.first }
            return ExistingSession(record: r, bytes: loc.map(bytes) ?? 0, hasTranscript: loc != nil)
        }

        // Newest copy of every session outside the target folder.
        var newest: [String: SessionRecord] = [:]
        for r in records where storePath == nil || ClaudeProcesses.normalize(r.storeDir.path) != storePath {
            if let old = newest[r.id], !r.isNewer(than: old) { continue }
            newest[r.id] = r
        }
        var missing: [MissingSession] = []
        var deletedSkipped = 0, noTranscript = 0
        var taken = targetIds
        for r in newest.values.sorted(by: { $0.isNewer(than: $1) }) {
            guard r.allIds.isDisjoint(with: taken) else { continue }
            if isDeleted(r, target: p) && !(allowDeleted.contains(r.id) || allowDeleted.contains(r.shortId)) {
                deletedSkipped += 1; continue
            }
            // Never rebuild a record from a transcript: no transcript = not importable.
            guard let cli = r.cliSessionId, transcripts[cli]?.isEmpty == false else { noTranscript += 1; continue }
            taken.formUnion(r.allIds)
            let srcCfg = sourceCfg[r.profileId]
            var copies: [TranscriptLocation] = []
            for id in [cli] + r.previousCliSessionIds where location(id, in: cfg) == nil {
                guard let locs = transcripts[id], !locs.isEmpty else { continue }
                copies.append(locs.first { $0.configDir == srcCfg } ?? locs[0])
            }
            missing.append(MissingSession(record: r, copies: copies, bytes: copies.reduce(0) { $0 + bytes($1) }))
        }
        return ProfileSessions(profile: p, account: info, store: store, existing: existingRows,
                               missing: missing, deletedSkipped: deletedSkipped, noTranscriptSkipped: noTranscript)
    }
}

public struct ExistingSession: Identifiable, Hashable {
    public let record: SessionRecord
    public let bytes: Int64
    public let hasTranscript: Bool
    public var id: String { record.id }
}

public struct MissingSession: Identifiable, Hashable {
    public let record: SessionRecord
    public let copies: [TranscriptLocation]   // transcripts the target does not have yet
    public let bytes: Int64                   // what importing will copy
    public var id: String { record.id }
}

public struct ProfileSessions {
    public let profile: Profile
    public let account: AccountInfo
    public let store: URL?
    public let existing: [ExistingSession]
    public let missing: [MissingSession]
    public let deletedSkipped: Int
    public let noTranscriptSkipped: Int
    public var missingBytes: Int64 { missing.reduce(0) { $0 + $1.bytes } }
}

// MARK: import

public struct ImportResult {
    public let backupDir: URL
    public let addedRecords: [String]
    public let copiedTranscripts: [String]
    public let skipped: [String]
}

public enum SessionImporter {
    /// Imports the chosen sessions into the profile's current account/org folder.
    /// 1. back up the whole target account folder (+ manifest.json of what was added)
    /// 2. copy missing transcripts into the target config dir (copy, never symlink)
    /// 3. write each record with exclusive create (never overwrite)
    public static func run(_ chosen: [MissingSession], into target: ProfileSessions) throws -> ImportResult {
        guard let store = target.store, let acc = target.account.accountId else {
            throw ProfileError.message("Profile \(target.profile.label) chưa đăng nhập nên chưa biết thư mục tài khoản đích.")
        }
        let fm = FileManager.default
        let stamp: String = {
            let f = DateFormatter(); f.dateFormat = "yyyyMMdd-HHmmss"; f.locale = Locale(identifier: "en_US_POSIX")
            return f.string(from: Date())
        }()
        let backupDir = Paths.backupsDir.appendingPathComponent("\(target.profile.id)-\(stamp)", isDirectory: true)
        try fm.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let accDir = target.profile.sessionsRoot.appendingPathComponent(acc)
        if fm.fileExists(atPath: accDir.path) {
            try fm.copyItem(at: accDir, to: backupDir.appendingPathComponent(acc))
        }

        var added: [String] = [], copied: [String] = [], skipped: [String] = []
        var failure: Error?
        defer {
            let manifest: [String: Any] = [
                "createdAt": ISO8601DateFormatter().string(from: Date()),
                "profile": target.profile.id,
                "targetStore": store.path,
                "backupOf": accDir.path,
                "addedRecords": added,
                "copiedTranscripts": copied,
                "skipped": skipped,
                "error": failure.map { "\($0.localizedDescription)" } as Any,
            ]
            if let data = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) {
                try? data.write(to: backupDir.appendingPathComponent("manifest.json"))
            }
        }
        do {
            try fm.createDirectory(at: store, withIntermediateDirectories: true)
            let projects = target.profile.configDir.appendingPathComponent("projects", isDirectory: true)
            for m in chosen {
                for loc in m.copies {
                    let destDir = projects.appendingPathComponent(loc.projectDir, isDirectory: true)
                    try fm.createDirectory(at: destDir, withIntermediateDirectories: true)
                    for src in [loc.jsonl, loc.companion] where fm.fileExists(atPath: src.path) {
                        let dest = destDir.appendingPathComponent(src.lastPathComponent)
                        if fm.fileExists(atPath: dest.path) { skipped.append(dest.path); continue }
                        try fm.copyItem(at: src, to: dest)   // APFS clones when it can; still a separate file
                        copied.append(dest.path)
                    }
                }
            }
            for m in chosen {
                let dest = store.appendingPathComponent("local_\(m.record.id).json")
                let data = try Data(contentsOf: m.record.file)
                let fd = open(dest.path, O_WRONLY | O_CREAT | O_EXCL, 0o600)
                if fd < 0 {
                    if errno == EEXIST { skipped.append(dest.path); continue }
                    throw ProfileError.message("Không tạo được \(dest.path): \(String(cString: strerror(errno)))")
                }
                let ok = data.withUnsafeBytes { buf in write(fd, buf.baseAddress, buf.count) == buf.count }
                close(fd)
                if !ok { throw ProfileError.message("Ghi \(dest.path) không trọn vẹn.") }
                added.append(dest.path)
            }
        } catch {
            failure = error
            throw error
        }
        return ImportResult(backupDir: backupDir, addedRecords: added, copiedTranscripts: copied, skipped: skipped)
    }
}

public func formatMB(_ bytes: Int64) -> String {
    if bytes == 0 { return "0 MB" }
    let mb = Double(bytes) / 1_048_576
    if mb >= 1024 { return String(format: "%.2f GB", mb / 1024) }
    if mb >= 10 { return String(format: "%.0f MB", mb) }
    return String(format: "%.1f MB", mb)
}
