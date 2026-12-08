import SwiftUI

struct CompositorSettingsView: View {
    private enum Page: String, CaseIterable {
        case general = "General", shortcuts = "Shortcuts"

        var symbol: String {
            switch self {
            case .general: "gearshape"
            case .shortcuts: "keyboard"
            }
        }
    }

    @State private var page = Page.general

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Settings").font(.title3.bold()).padding(.leading, 10).padding(.vertical, 12)
                ForEach(Page.allCases, id: \.self) { tab in
                    Button {
                        page = tab
                    } label: {
                        Label(LocalizedStringKey(tab.rawValue), systemImage: tab.symbol)
                            .font(.system(size: 13, weight: page == tab ? .semibold : .regular))
                            .foregroundStyle(page == tab ? Color.white : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10).padding(.vertical, 8)
                            .background(page == tab ? Color.indigo : .clear,
                                        in: .rect(cornerRadius: 7))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == tab ? .isSelected : [])
                }
                Spacer()
            }
            .padding(12)
            .frame(width: 164)
            .frame(maxHeight: .infinity)
            .background(CompositorAppearance.sidebarSurface)
            Divider()
            ZStack {
                GeneralSettings().opacity(page == .general ? 1 : 0).allowsHitTesting(page == .general)
                    .accessibilityHidden(page != .general)
                KeyboardShortcutsSettings(settings: .shared).opacity(page == .shortcuts ? 1 : 0)
                    .disabled(page != .shortcuts).allowsHitTesting(page == .shortcuts).accessibilityHidden(page != .shortcuts)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 744, height: 590)
        .panelSurface()
        .panelTitle(String(localized: "Settings"))
        .toolbar(removing: .title)
        // The toolbar's glass blurred the header drawn under it.
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .background(SettingsWindowMarker())
    }
}

struct SettingsWindowMarker: NSViewRepresentable {
    static let identifier = NSUserInterfaceItemIdentifier("compositorSettings")

    func makeNSView(context: Context) -> MarkerView { MarkerView() }
    func updateNSView(_ view: MarkerView, context: Context) {}

    final class MarkerView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            window?.identifier = SettingsWindowMarker.identifier
            DispatchQueue.main.async { [weak self] in
                guard let window = self?.window else { return }
                PanelTitleBar.install(in: window, title: String(localized: "Settings"), showsCloseButton: true)
            }
        }
    }
}

private struct GeneralSettings: View {
    @AppStorage(CompositorAppearance.defaultsKey) private var appearance = CompositorAppearance.dark
    @AppStorage(MCPAccess.defaultsKey) private var access = MCPAccess.undecided
    @State private var language = AppLanguage.current
    private let mcpDescription = String(localized: "Lets AI apps view and edit your open projects.")

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("General").font(.title2.weight(.semibold))
                SettingsCard {
                    HStack {
                        Text("Appearance").font(SettingsText.title)
                        Spacer()
                        CompositorSegmentedPicker("Appearance", selection: Binding(get: { appearance }, set: { option in
                            appearance = option
                            option.apply()
                        }), options: CompositorAppearance.allCases) { Text(LocalizedStringKey($0.rawValue)) }
                        .fixedSize()
                    }
                }
                SettingsCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Language").font(SettingsText.title)
                            if language != AppLanguage.launched {
                                Text("Takes effect the next time Compositor opens.").font(SettingsText.note).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Picker("Language", selection: Binding(get: { language }, set: { option in
                            language = option
                            option.apply()
                        })) {
                            ForEach(AppLanguage.allCases, id: \.self) { option in
                                // Each language is named in itself, so it can be found whichever one the app is in.
                                Text(verbatim: option == .system ? String(localized: "System") : option.nativeName).tag(option)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }
                SettingsCard {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Allow MCP control").font(SettingsText.title)
                            Text(mcpDescription).font(SettingsText.note).foregroundStyle(.secondary)
                        }
                        .accessibilityHidden(true)
                        Spacer()
                        Toggle("Allow MCP control", isOn: Binding(get: { access == .allowed }, set: {
                            access = $0 ? .allowed : .denied
                        }))
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .labelsHidden()
                        .accessibilityHint(mcpDescription)
                    }
                    Divider()
                    Text("Add Compositor to your AI app").font(SettingsText.note).foregroundStyle(.secondary)
                    // With MCP control off, no AI app can use Compositor: the rows are dimmed and show no connection,
                    // though what's connected is kept for when it's turned on again.
                    ForEach(MCPClient.allCases, id: \.self) { MCPClientRow(client: $0, allowed: access == .allowed) }
                        .disabled(access != .allowed)
                    if access != .allowed {
                        Text("Turn on Allow MCP control to connect AI apps.").font(SettingsText.note).foregroundStyle(.secondary)
                    }
                    if let problem = MCPConnect.shared.problem {
                        Text(problem).font(SettingsText.note).foregroundStyle(.red)
                    }
                }
            }
            .padding(24)
        }
    }
}

/// The language Compositor's menus and panels use. System follows the order in System Settings › Language & Region;
/// the others are kept for this app alone, as its Language setting in System Settings › General would.
enum AppLanguage: String, CaseIterable {
    case system, spanish = "es", english = "en"

    private static let defaultsKey = "AppleLanguages"
    /// The choice the running app started with, since a new one only applies after a relaunch.
    static let launched = current

    static var current: AppLanguage {
        guard let domain = Bundle.main.bundleIdentifier,
              let saved = UserDefaults.standard.persistentDomain(forName: domain)?[defaultsKey] as? [String],
              let first = saved.first else { return .system }
        return allCases.first { $0 != .system && first.hasPrefix($0.rawValue) } ?? .system
    }

    var nativeName: String {
        switch self {
        case .system: "System"
        case .spanish: "Español"
        case .english: "English"
        }
    }

    func apply() {
        if self == .system { UserDefaults.standard.removeObject(forKey: Self.defaultsKey) }
        else { UserDefaults.standard.set([rawValue], forKey: Self.defaultsKey) }
    }
}

struct AboutCompositorCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Compositor") { openWindow(id: "aboutCompositor") }
        }
    }
}

struct AboutCompositorView: View {
    private var version: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String else { return version }
        return "\(version) (\(build))"
    }

    var body: some View {
        VStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 72, height: 72)
                .accessibilityHidden(true)
            Text("Compositor").font(.title2.bold())
            Text("Version \(version)").foregroundStyle(.secondary)
            Text("Created by Robbie Tilton").foregroundStyle(.secondary)
            Divider()
            Text("Translated by David Vaz").font(.headline)
            HStack(spacing: 16) {
                Link("GitHub", destination: URL(string: "https://github.com/DavidVazGuijarro")!)
                Link("X · @davidvaz1999", destination: URL(string: "https://x.com/davidvaz1999")!)
            }
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(width: 340)
    }
}

/// The AI apps an MCP connection is set up in. ChatGPT and Claude connect from here (see MCPConnect); Claude Code takes
/// a line pasted into Terminal, which the sandboxed app can't run itself.
private enum MCPClient: String, CaseIterable {
    case chatGPT = "ChatGPT", claude = "Claude", claudeCode = "Claude Code"
}

private struct MCPClientRow: View {
    let client: MCPClient
    /// MCP control is on: off, a connected app shows no dot.
    var allowed = true
    @State private var connect = MCPConnect.shared
    @State private var copied = false

    private var claudeCodeSetup: String {
        "claude mcp add --scope user compositor -- '\(MCPConnect.helper.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private var note: String {
        if !allowed {
            switch client {
            case .chatGPT: return String(localized: "Adds Compositor to ChatGPT.")
            case .claude: return String(localized: "Adds Compositor to Claude as an extension.")
            case .claudeCode: return String(localized: "Paste into Terminal.")
            }
        }
        switch client {
        case .chatGPT:
            if MCPConnect.installed(MCPConnect.chatGPTBundleIDs) == nil { return String(localized: "ChatGPT isn't on this Mac.") }
            if !connect.chatGPTConnected { return String(localized: "Adds Compositor to ChatGPT.") }
            return connect.chatGPTNeedsRestart ? String(localized: "Connected. Restart ChatGPT to start using it.") : String(localized: "Connected. Ask ChatGPT in a new chat.")
        case .claude:
            if MCPConnect.installed([MCPConnect.claudeBundleID]) == nil { return String(localized: "Claude isn't on this Mac.") }
            if connect.claudeConnected { return String(localized: "Connected. Ask Claude in a new chat.") }
            if connect.claudeInstalled { return String(localized: "Disconnected. To remove it from Claude too, use Claude's Settings › Plugins.") }
            return connect.claudeWaiting ? String(localized: "Click Install in Claude to finish.") : String(localized: "Adds Compositor to Claude as an extension.")
        case .claudeCode:
            return String(localized: "Paste into Terminal.")
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(client.rawValue).font(SettingsText.name)
                    if allowed, client == .chatGPT ? connect.chatGPTConnected : client == .claude && connect.claudeConnected {
                        Circle().fill(.green).frame(width: 6, height: 6).accessibilityLabel("Connected")
                    }
                }
                Text(note).font(SettingsText.note).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            Group {
            switch client {
            case .chatGPT:
                if connect.chatGPTConnected {
                    Button("Disconnect") { connect.disconnectChatGPT() }
                } else {
                    Button("Connect") { connect.connectChatGPT() }
                        .disabled(MCPConnect.installed(MCPConnect.chatGPTBundleIDs) == nil)
                }
            case .claude:
                if connect.claudeConnected {
                    Button("Disconnect") { connect.disconnectClaude() }
                } else {
                    Button(connect.claudeWaiting ? String(localized: "Open Again") : "Connect") { connect.connectClaude() }
                        .disabled(MCPConnect.installed([MCPConnect.claudeBundleID]) == nil)
                }
            case .claudeCode:
                Button(copied ? String(localized: "Copied") : String(localized: "Copy Setup")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(claudeCodeSetup, forType: .string)
                    copied = true
                    Task { try? await Task.sleep(for: .seconds(1.5)); copied = false }
                }
                .help(claudeCodeSetup)
            }
            }
            .controlSize(.small)
        }
        .onAppear { connect.refresh() }
        // Back from Claude or ChatGPT: see what changed there.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in connect.refresh() }
    }
}

/// The General page's three kinds of text: a card's title, an app's name under it, and every note in gray.
private enum SettingsText {
    static let title = Font.system(size: 13, weight: .semibold)
    static let name = Font.system(size: 13)
    static let note = Font.system(size: 11)
}

private struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(CompositorAppearance.ink.opacity(0.04),
                    in: RoundedRectangle(cornerRadius: 12))
    }
}
