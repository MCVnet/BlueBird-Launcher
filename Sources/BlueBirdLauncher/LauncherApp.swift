import AppKit
import SwiftUI

// Resolve the property wrapper explicitly for Command Line Tools builds.
typealias ViewState<Value> = SwiftUI.State<Value>

@main
struct LauncherEntry {
    @MainActor
    static func main() async {
        let arguments = CommandLine.arguments
        if arguments.dropFirst().first == LauncherUpdate.workerArgument {
            await LauncherUpdate.runWorker(arguments: arguments)
        } else {
            LauncherApp.main()
        }
    }
}

struct LauncherApp: App {
    @ViewState private var model = LauncherModel()
    @AppStorage("listLayout") private var listLayout = false
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("appearance") private var appearance = Appearance.dark
    private static let menuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "MenuIcon", withExtension: "png"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    var body: some Scene {
        Window(SuiteBrand.heading, id: "library") {
            LibraryView(model: model, listLayout: $listLayout)
                .preferredColorScheme(appearance.colorScheme)
                .frame(minWidth: 720, minHeight: 410)
        }
        .defaultSize(width: 1280, height: 640)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .sidebar) {
                Button("Als Raster") { listLayout = false }
                    .keyboardShortcut("1")
                    .disabled(model.section == .updates || !listLayout)
                Button("Als Liste") { listLayout = true }
                    .keyboardShortcut("2")
                    .disabled(model.section == .updates || listLayout)
            }
            CommandGroup(after: .newItem) {
                Button("App hinzufügen …") { model.chooseApp() }
                    .keyboardShortcut("o")
                Button("Nach Updates suchen") { Task { await model.checkForUpdates() } }
                    .keyboardShortcut("r")
                    .disabled(model.refreshing)
            }
        }

        Settings {
            LauncherSettings(model: model, showMenuBar: $showMenuBar, appearance: $appearance)
                .preferredColorScheme(appearance.colorScheme)
        }
        .windowResizability(.contentSize)

        MenuBarExtra(isInserted: $showMenuBar) {
            LauncherMenu(model: model)
        } label: {
            Group {
                if let icon = Self.menuIcon { Image(nsImage: icon) }
                else { Image(systemName: "square.grid.2x2") }
            }
            .accessibilityLabel("BlueBird Launcher")
        }
    }
}

enum Appearance: String, CaseIterable {
    case system = "System"
    case light = "Hell"
    case dark = "Dunkel"

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct LauncherMenu: View {
    let model: LauncherModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button {
            openWindow(id: "library")
            NSApp.activate()
        } label: {
            SuiteBrand.text("BlueBird Launcher öffnen", size: 13)
        }
        Divider()
        ForEach(model.products.filter { model.installed[$0.id] != nil }) { product in
            Button(product.name) { model.open(product) }
        }
        Divider()
        Button("Updates anzeigen") {
            model.openUpdates()
            openWindow(id: "library")
            NSApp.activate()
        }
        SettingsLink { Text("Einstellungen …") }
        Button("Beenden") { NSApp.terminate(nil) }
    }
}

private struct LauncherSettings: View {
    let model: LauncherModel
    @Binding var showMenuBar: Bool
    @Binding var appearance: Appearance
    @AppStorage("automaticUpdates") private var automaticUpdates = true
    @AppStorage("notifyUpdates") private var notifyUpdates = false

    var body: some View {
        Form {
            Section("Allgemein") {
                Picker("Erscheinungsbild", selection: $appearance) {
                    ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("In der Menüleiste anzeigen", isOn: $showMenuBar)
            }
            Section("Installation") {
                LabeledContent("Standardordner") {
                    VStack(alignment: .trailing) {
                        Text(model.defaultInstallDirectory.path).textSelection(.enabled)
                        HStack {
                            Button("Standard verwenden") { model.resetInstallDirectory() }
                            Button("Ordner wählen …") { model.chooseInstallDirectory() }
                        }
                    }
                }
            }
            Section("Updates") {
                Toggle("Automatisch nach Updates suchen", isOn: $automaticUpdates)
                    .onChange(of: automaticUpdates) { _, enabled in model.configureAutomaticUpdates(enabled) }
                Toggle("Bei neuen Updates benachrichtigen", isOn: $notifyUpdates)
                    .onChange(of: notifyUpdates) { _, enabled in
                        if enabled { Task { await model.requestNotifications() } }
                    }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 460)
    }
}
