import AppKit
import Foundation
import ProfilesCore
import SwiftUI

// `--check` and friends run without any window.
if let code = CLI.run(Array(CommandLine.arguments.dropFirst())) { exit(code) }

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    /// Right-click on the Dock icon: one "Mở <profile>" item per profile.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        let menu = NSMenu()
        let nicks = Nicknames.load()
        for p in Profile.discover() {
            let title = "Mở \(p.label)" + (nicks[p.id].map { " (\($0))" } ?? "")
            let item = NSMenuItem(title: title, action: #selector(openProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = p.id
            menu.addItem(item)
        }
        return menu
    }

    @objc func openProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String,
              let p = Profile.discover().first(where: { $0.id == id }) else { return }
        DispatchQueue.global().async {
            do { try ClaudeProcesses.openOrRaise(p) } catch {
                DispatchQueue.main.async {
                    let a = NSAlert(); a.messageText = "Không mở được \(p.label)"; a.informativeText = error.localizedDescription; a.runModal()
                }
            }
        }
    }
}

/// Light / dark / follow the system. Applied to the whole app through NSApp.appearance
/// (SwiftUI's preferredColorScheme(nil) does not switch back reliably on macOS 13).
enum AppearanceChoice: String, CaseIterable {
    case system, light, dark
    var title: String { ["system": "Theo hệ thống", "light": "Sáng", "dark": "Tối"][rawValue]! }
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}

struct ClaudeProfilesApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()
    @AppStorage("appearance") private var appearance = AppearanceChoice.system.rawValue

    var body: some Scene {
        Window("Claude Profiles", id: "main") {
            ContentView()
                .environmentObject(model)
                .onAppear { (AppearanceChoice(rawValue: appearance) ?? .system).apply() }
                .onChange(of: appearance) { (AppearanceChoice(rawValue: $0) ?? .system).apply() }
        }
        .defaultSize(width: 920, height: 560)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .sidebar) {
                Picker("Giao diện", selection: $appearance) {
                    ForEach(AppearanceChoice.allCases, id: \.rawValue) { Text($0.title).tag($0.rawValue) }
                }
            }
        }
    }
}

ClaudeProfilesApp.main()
