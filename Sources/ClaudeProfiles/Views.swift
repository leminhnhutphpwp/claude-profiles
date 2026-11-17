import ProfilesCore
import SwiftUI

extension Color {
    static let claude = Color(red: 0.851, green: 0.467, blue: 0.341)   // #d97757
}

/// Avatar colour per profile: Claude orange for the main app, then a fixed hue per accN.
func profileColor(_ p: Profile) -> Color {
    if p.isMain { return .claude }
    let hues: [Color] = [.blue, .purple, .teal, .pink, .indigo, .green, .mint, .cyan]
    return hues[(p.number - 1) % hues.count]
}

private let shortDate: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "dd/MM HH:mm"; return f
}()
private let longDate: DateFormatter = {
    let f = DateFormatter(); f.dateFormat = "dd/MM/yy"; return f
}()

func compactDate(_ d: Date) -> String {
    Calendar.current.isDate(d, equalTo: Date(), toGranularity: .year) ? shortDate.string(from: d) : longDate.string(from: d)
}

/// Behind-window blur, kept "active" so the glass does not turn flat grey when the window
/// loses focus.
struct Glass: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .sidebar
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

/// Lets the window itself be see-through, so the glass shows under every column.
struct ClearWindow: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            w.isOpaque = false
            w.backgroundColor = .clear
            w.titlebarAppearsTransparent = true
        }
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
}

struct ContentView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        NavigationSplitView {
            Sidebar()
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 280)
        } detail: {
            DetailView()
        }
        .background(Glass(material: .sidebar).ignoresSafeArea())
        .background(ClearWindow())
        .tint(.claude)
        .frame(minWidth: 760, minHeight: 440)
        .overlay(alignment: .bottom) {
            if let s = model.status {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(s).font(.callout)
                }
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(.regularMaterial, in: Capsule())
                .overlay(Capsule().strokeBorder(.separator))
                .shadow(color: .black.opacity(0.15), radius: 10, y: 4)
                .padding(.bottom, 56)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeOut(duration: 0.2), value: model.status)
    }
}

// MARK: sidebar

struct Sidebar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        List(selection: $model.selectedId) {
            Section("Profile") {
                ForEach(model.profiles) { p in
                    ProfileRow(profile: p)
                        .tag(p.id)
                        .contextMenu { ProfileActions(profile: p) }
                }
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            HStack {
                Button { model.addProfile() } label: {
                    Label("Thêm profile", systemImage: "plus.circle.fill")
                }
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                Spacer()
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
        }
    }
}

struct Avatar: View {
    let profile: Profile
    var size: CGFloat = 26

    var body: some View {
        let c = profileColor(profile)
        ZStack {
            Circle().fill(LinearGradient(colors: [c.opacity(0.95), c.opacity(0.7)], startPoint: .top, endPoint: .bottom))
            if profile.isMain {
                Image(systemName: "sparkle").font(.system(size: size * 0.46, weight: .bold))
            } else {
                Text("\(profile.number)").font(.system(size: size * 0.48, weight: .semibold, design: .rounded))
            }
        }
        .foregroundStyle(.white)
        .frame(width: size, height: size)
    }
}

struct StatusDot: View {
    let on: Bool
    var body: some View {
        Circle()
            .fill(on ? Color.green : Color.secondary.opacity(0.35))
            .frame(width: 7, height: 7)
            .overlay(Circle().stroke(on ? Color.green.opacity(0.35) : .clear, lineWidth: 3))
    }
}

struct ProfileRow: View {
    @EnvironmentObject var model: AppModel
    let profile: Profile

    var body: some View {
        let running = model.isRunning(profile) != nil
        let nick = model.nicknames[profile.id]
        HStack(spacing: 9) {
            Avatar(profile: profile)
            VStack(alignment: .leading, spacing: 1) {
                Text(nick ?? profile.label).lineLimit(1)
                Text(nick != nil ? profile.label : (model.accounts[profile.id]?.accountId.map { String($0.prefix(8)) } ?? "chưa đăng nhập"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            StatusDot(on: running)
                .help(running ? "Đang chạy" : "Đang tắt")
        }
        .padding(.vertical, 3)
    }
}

/// Same actions in the toolbar menu and in the sidebar right-click menu.
struct ProfileActions: View {
    @EnvironmentObject var model: AppModel
    let profile: Profile

    var body: some View {
        let running = model.isRunning(profile) != nil
        Button(running ? "Đưa cửa sổ lên" : "Mở app") { model.openApp(profile) }
        Button("Mở ở thư mục…") { model.openInFolder(profile) }
        Divider()
        Button("Khởi động lại…") { model.restart(profile) }.disabled(!running)
        Button("Đóng app…") { model.quit(profile) }.disabled(!running)
        Divider()
        Button("Đặt tên gợi nhớ…") { model.editNickname(profile) }
        Button("Mở thư mục cấu hình") { model.revealConfig(profile) }
    }
}

// MARK: detail

struct DetailView: View {
    @EnvironmentObject var model: AppModel
    @State private var query = ""
    @State private var tab = UserDefaults.standard.string(forKey: "tab") == "existing" ? 1 : 0

    var body: some View {
        if let p = model.selected {
            VStack(spacing: 0) {
                Header(profile: p)
                Divider()
                if tab == 0 { MissingTab(query: query) } else { ExistingTab(query: query) }
            }
            .navigationTitle(model.nicknames[p.id] ?? p.label)
            .navigationSubtitle(subtitle(p))
            .searchable(text: $query, placement: .toolbar, prompt: "Lọc theo tên hoặc thư mục")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Picker("", selection: $tab) {
                        Text("Còn thiếu").tag(0)
                        Text("Đang có").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 190)
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    let running = model.isRunning(p) != nil
                    Button { model.openApp(p) } label: {
                        Label(running ? "Đưa cửa sổ lên" : "Mở app", systemImage: running ? "macwindow.on.rectangle" : "play.fill")
                    }
                    .help(running ? "Đưa cửa sổ Claude của profile này lên trước" : "Mở Claude ở profile này")
                    Button { model.openInFolder(p) } label: {
                        Label("Mở ở thư mục…", systemImage: "folder.badge.plus")
                    }
                    .help("Mở phiên Claude Code mới ở một thư mục")
                    Menu {
                        ProfileActions(profile: p)
                    } label: {
                        Label("Thêm", systemImage: "ellipsis.circle")
                    }
                    .help("Khởi động lại, đóng app, đặt tên…")
                }
            }
        } else {
            EmptyState(symbol: "person.2", title: "Chọn một profile")
        }
    }

    func subtitle(_ p: Profile) -> String {
        let acc = model.accounts[p.id]?.accountId.map { String($0.prefix(8)) } ?? "chưa đăng nhập"
        let state = model.isRunning(p).map { "đang chạy · PID " + String($0.pid) } ?? "đang tắt"
        let name = model.nicknames[p.id] != nil ? p.label + " · " : ""
        return name + acc + " · " + state
    }
}

struct Header: View {
    @EnvironmentObject var model: AppModel
    let profile: Profile

    var body: some View {
        HStack(spacing: 6) {
            if let s = model.sessions, s.profile.id == profile.id {
                if s.store == nil {
                    Pill(symbol: "person.crop.circle.badge.questionmark", text: "Chưa đăng nhập", tint: .orange)
                } else {
                    Pill(symbol: "tray.full", text: "\(s.existing.count) đang có", tint: .secondary)
                    Pill(symbol: "arrow.down.circle", text: "\(s.missing.count) còn thiếu · \(formatMB(s.missingBytes))",
                         tint: s.missing.isEmpty ? .secondary : .claude)
                    Pill(symbol: "trash", text: "\(s.deletedSkipped) đã xoá, không nhập", tint: .secondary)
                    if s.noTranscriptSkipped > 0 {
                        Pill(symbol: "doc.questionmark", text: "\(s.noTranscriptSkipped) thiếu transcript", tint: .secondary)
                    }
                }
            }
            Spacer()
            if model.scanning {
                ProgressView().controlSize(.small)
            } else {
                Button { model.scan() } label: { Image(systemName: "arrow.clockwise") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Quét lại")
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

struct Pill: View {
    let symbol: String
    let text: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.subheadline)
            .foregroundStyle(tint == .secondary ? Color.secondary : tint)
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background((tint == .secondary ? Color.secondary : tint).opacity(0.1), in: Capsule())
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    var detail: String? = nil

    var body: some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 34, weight: .light)).foregroundStyle(.tertiary)
            Text(title).font(.headline).foregroundStyle(.secondary)
            if let detail { Text(detail).font(.callout).foregroundStyle(.tertiary).multilineTextAlignment(.center) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FolderCell: View {
    let cwd: String
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "folder").foregroundStyle(.tertiary)
            Text((cwd as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
        }
        .help(cwd)
    }
}

struct MissingTab: View {
    @EnvironmentObject var model: AppModel
    let query: String
    @State private var sort = [KeyPathComparator(\MissingRow.lastActivity, order: .reverse)]

    var body: some View {
        let rows = model.filteredMissing(query).sorted(using: sort)
        VStack(spacing: 0) {
            if model.missingRows.isEmpty && !model.scanning {
                EmptyState(symbol: "checkmark.circle", title: "Không thiếu phiên nào",
                           detail: "Mọi phiên ở các profile khác đã có ở đây, hoặc đã bị xoá có chủ đích.")
            } else {
                filterBar(rows)
                Divider()
                table(rows)
                bottomBar
            }
        }
    }

    func filterBar(_ rows: [MissingRow]) -> some View {
        HStack(spacing: 14) {
            Menu {
                Picker("Nguồn", selection: $model.sourceFilter) {
                    Text("Mọi nguồn").tag("*")
                    ForEach(model.sources, id: \.id) { s in Text(s.label).tag(s.id) }
                }
                .pickerStyle(.inline)
            } label: {
                Label("Nguồn: \(model.sourceFilter == "*" ? "mọi nguồn" : (model.sources.first { $0.id == model.sourceFilter }?.label ?? model.sourceFilter))",
                      systemImage: "line.3.horizontal.decrease.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            Spacer()
            Button("Chọn hết") { model.checked.formUnion(rows.map(\.id)) }
                .help("Chọn mọi phiên đang hiện theo bộ lọc")
            Button("Bỏ chọn") { model.checked = [] }
                .disabled(model.checked.isEmpty)
        }
        .buttonStyle(.borderless)
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 7)
    }

    func table(_ rows: [MissingRow]) -> some View {
        Table(rows, sortOrder: $sort) {
            TableColumn("") { r in
                Toggle("", isOn: Binding(
                    get: { model.checked.contains(r.id) },
                    set: { on in if on { model.checked.insert(r.id) } else { model.checked.remove(r.id) } }))
                .labelsHidden()
                .toggleStyle(.checkbox)
            }
            .width(18)
            TableColumn("Tên", value: \.title) { r in
                Text(r.title.isEmpty ? "Không tên" : r.title).lineLimit(1).help(r.title)
            }
            .width(min: 120, ideal: 190)
            TableColumn("Thư mục", value: \.folder) { r in FolderCell(cwd: r.cwd) }
                .width(min: 80, ideal: 120)
            TableColumn("Hoạt động", value: \.lastActivity) { r in
                Text(compactDate(r.lastActivity)).monospacedDigit().foregroundStyle(.secondary)
            }
            .width(min: 78, ideal: 82)
            TableColumn("Sẽ chép", value: \.bytes) { r in
                Text(formatMB(r.bytes)).monospacedDigit().foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 54, ideal: 58)
            TableColumn("Nguồn", value: \.source) { r in
                Text(r.source)
                    .font(.caption)
                    .padding(.horizontal, 6).padding(.vertical, 1)
                    .background(Color.secondary.opacity(0.12), in: Capsule())
                    .help("Tổ chức \(r.sourceOrg)…")
            }
            .width(min: 64, ideal: 72)
            TableColumn("ID", value: \.shortId) { r in
                Text(r.shortId).font(.system(.caption, design: .monospaced)).foregroundStyle(.tertiary)
            }
            .width(min: 58, ideal: 60)
        }
        .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
        .overlay {
            if rows.isEmpty && !model.scanning {
                EmptyState(symbol: "magnifyingglass", title: "Không có phiên nào khớp bộ lọc")
            }
        }
    }

    var bottomBar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 12) {
                Text(model.checked.isEmpty ? "Chưa chọn phiên nào"
                                           : "Đã chọn \(model.checked.count) phiên · \(formatMB(model.checkedBytes))")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    model.importChecked()
                } label: {
                    Label("Nhập phiên đã chọn", systemImage: "square.and.arrow.down")
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.checked.isEmpty || model.sessions?.store == nil)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }
}

struct ExistingTab: View {
    @EnvironmentObject var model: AppModel
    let query: String
    @State private var sort = [KeyPathComparator(\ExistingRow.lastActivity, order: .reverse)]
    @State private var selection = Set<String>()

    var body: some View {
        let rows = model.filteredExisting(query).sorted(using: sort)
        if model.existingRows.isEmpty && !model.scanning {
            EmptyState(symbol: "tray", title: "Chưa có phiên nào",
                       detail: model.sessions?.store == nil ? "Profile này chưa đăng nhập." : nil)
        } else {
            Table(rows, selection: $selection, sortOrder: $sort) {
                TableColumn("Tên", value: \.title) { r in
                    HStack(spacing: 5) {
                        Text(r.title.isEmpty ? "Không tên" : r.title).lineLimit(1).help(r.title)
                        if r.archived {
                            Image(systemName: "archivebox").font(.caption).foregroundStyle(.tertiary).help("Đã lưu trữ")
                        }
                    }
                }
                .width(min: 140, ideal: 230)
                TableColumn("Thư mục", value: \.folder) { r in FolderCell(cwd: r.cwd) }
                    .width(min: 80, ideal: 130)
                TableColumn("Hoạt động", value: \.lastActivity) { r in
                    Text(compactDate(r.lastActivity)).monospacedDigit().foregroundStyle(.secondary)
                }
                .width(min: 78, ideal: 82)
                TableColumn("Dung lượng", value: \.bytes) { r in
                    Text(formatMB(r.bytes)).monospacedDigit().foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
                .width(min: 58, ideal: 64)
                TableColumn("ID", value: \.shortId) { r in
                    Text(r.shortId).font(.system(.caption, design: .monospaced)).foregroundStyle(.tertiary)
                }
                .width(min: 58, ideal: 60)
            }
            .tableStyle(.inset(alternatesRowBackgrounds: false))
        .scrollContentBackground(.hidden)
            .contextMenu(forSelectionType: String.self) { ids in
                Button("Mở thư mục trong Finder") { reveal(ids, rows) }
            } primaryAction: { ids in
                reveal(ids, rows)
            }
            .overlay {
                if rows.isEmpty && !model.scanning {
                    EmptyState(symbol: "magnifyingglass", title: "Không có phiên nào khớp bộ lọc")
                }
            }
        }
    }

    func reveal(_ ids: Set<String>, _ rows: [ExistingRow]) {
        for id in ids { if let r = rows.first(where: { $0.id == id }) { model.revealFolder(r.cwd) } }
    }
}
