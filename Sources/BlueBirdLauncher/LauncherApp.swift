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
    @AppStorage("showMenuBar") private var showMenuBar = true
    @AppStorage("appearance") private var appearance = Appearance.system

    var body: some Scene {
        Window("BlueBird Launcher", id: "library") {
            LibraryView(model: model)
                .preferredColorScheme(appearance.colorScheme)
                .frame(minWidth: 760, minHeight: 540)
        }
        .defaultSize(width: 1060, height: 690)
        .commands {
            CommandGroup(after: .newItem) {
                Button("App hinzufügen …") { model.chooseApp() }
                    .keyboardShortcut("o")
                Button("Nach Updates suchen") { Task { await model.refresh() } }
                    .keyboardShortcut("r")
                    .disabled(model.refreshing)
            }
        }

        Settings {
            LauncherSettings(model: model, showMenuBar: $showMenuBar, appearance: $appearance)
                .preferredColorScheme(appearance.colorScheme)
        }

        MenuBarExtra("BlueBird Launcher", systemImage: "bird.fill", isInserted: $showMenuBar) {
            LauncherMenu(model: model)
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
        Button("BlueBird Launcher öffnen") {
            openWindow(id: "library")
            NSApp.activate()
        }
        Divider()
        ForEach(model.products.filter { model.installed[$0.id] != nil }) { product in
            Button(product.name) { model.open(product) }
        }
        Button(model.availableLauncherUpdate == nil ? "Nach Updates suchen" : "Launcher-Update anzeigen") {
            openWindow(id: "library")
            NSApp.activate()
            Task { await model.refresh() }
        }
        Divider()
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
            Picker("Erscheinungsbild", selection: $appearance) {
                ForEach(Appearance.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("In der Menüleiste anzeigen", isOn: $showMenuBar)
            Toggle("Regelmäßig nach Updates suchen", isOn: $automaticUpdates)
                .onChange(of: automaticUpdates) { _, enabled in model.configureAutomaticUpdates(enabled) }
            Toggle("Bei verfügbaren Updates benachrichtigen", isOn: $notifyUpdates)
                .onChange(of: notifyUpdates) { _, enabled in
                    if enabled { Task { await model.requestNotifications() } }
                }
        }
        .formStyle(.grouped)
        .frame(width: 460)
    }
}
