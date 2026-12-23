import AppKit
import SwiftUI

private enum LibrarySection: String, CaseIterable, Identifiable {
    case all = "Alle Apps"
    case installed = "Installiert"
    case updates = "Updates"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .all: "square.grid.2x2"
        case .installed: "checkmark.circle"
        case .updates: "arrow.down.circle"
        }
    }
}

struct LibraryView: View {
    @Bindable var model: LauncherModel
    @ViewState private var selection: LibrarySection = .all
    @ViewState private var search = ""
    @ViewState private var details: Product?
    @AppStorage("listLayout") private var listLayout = false
    @Environment(\.scenePhase) private var scenePhase

    private var visibleProducts: [Product] {
        model.products.filter { product in
            let matches = search.isEmpty || product.name.localizedStandardContains(search)
                || product.description.localizedStandardContains(search)
            guard matches else { return false }
            switch selection {
            case .all: return true
            case .installed: return model.installed[product.id] != nil
            case .updates: return model.hasUpdate(product)
            }
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 170, ideal: 190)
        } detail: {
            library
        }
        .searchable(text: $search, placement: .toolbar, prompt: "Apps suchen")
        .toolbar {
            ToolbarItemGroup {
                Picker("Ansicht", selection: $listLayout) {
                    Image(systemName: "square.grid.2x2").accessibilityLabel("Raster").tag(false)
                    Image(systemName: "list.bullet").accessibilityLabel("Liste").tag(true)
                }
                .pickerStyle(.segmented)
                .help("Zwischen Raster und Liste wechseln")
                Button("Nach Updates suchen", systemImage: "arrow.clockwise") {
                    Task { await model.refresh() }
                }
                .disabled(model.refreshing)
                Button("App hinzufügen", systemImage: "plus") { model.chooseApp() }
            }
        }
        .sheet(item: $details) { product in
            ProductDetails(model: model, product: product)
        }
        .alert("BlueBird Launcher", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.scan() }
        }

    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                if let url = Bundle.main.url(forResource: "BlueBirdLauncher", withExtension: "icns"),
                   let icon = NSImage(contentsOf: url) {
                    Image(nsImage: icon)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 34, height: 34)
                        .accessibilityHidden(true)
                }
                Text("BlueBird").font(.title2.weight(.semibold))
            }
            .padding(.horizontal, 16)

            List {
                ForEach(LibrarySection.allCases) { section in
                    Button {
                        selection = section
                    } label: {
                        HStack(spacing: 10) {
                            Label(section.rawValue, systemImage: section.symbol)
                            Spacer()
                            let count = section == .updates ? updateCount : 0
                            if count > 0 { Text(count.formatted()).monospacedDigit() }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(selection == section ? Color.accentColor.opacity(0.15) : .clear, in: .rect(cornerRadius: 8))
                        .contentShape(Rectangle())
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selection == section ? .isSelected : [])
                }
            }
            .listStyle(.sidebar)

            VStack(alignment: .leading, spacing: 7) {
                SettingsLink { Label("Einstellungen", systemImage: "gearshape") }
                    .buttonStyle(.plain)
                Text("Version \(model.launcherVersion)")
                    .font(.caption.monospacedDigit())
            }
            .foregroundStyle(.secondary)
            .padding(.horizontal, 20)
        }
        .padding(.vertical, 18)
    }

    private var library: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(selection.rawValue)
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if model.refreshing {
                    ProgressView().controlSize(.small).accessibilityLabel("Suche nach Updates")
                } else {
                    Text(visibleProducts.count == 1 ? "1 App" : "\(visibleProducts.count) Apps")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)

            if model.availableLauncherUpdate != nil || (selection == .updates && search.isEmpty) {
                launcherUpdateStatus
                    .padding(.horizontal, 28)
                    .padding(.bottom, 18)
            }

            if visibleProducts.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? selection.rawValue : "Keine Treffer",
                    systemImage: search.isEmpty ? selection.symbol : "magnifyingglass",
                    description: Text(emptyDescription)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                GeometryReader { geometry in
                    ScrollView {
                        if listLayout {
                            LazyVStack(spacing: 10) {
                                ForEach(visibleProducts) { product in row(product) }
                            }
                        } else {
                            let available = max(0, geometry.size.width - 56)
                            let count = max(1, min(4, visibleProducts.count, Int((available + 16) / 252)))
                            let column = GridItem(.flexible(), spacing: 16)
                            LazyVGrid(columns: Array(repeating: column, count: count), spacing: 16) {
                                ForEach(visibleProducts) { product in card(product) }
                            }
                            .frame(maxWidth: CGFloat(count) * 340 + CGFloat(count - 1) * 16)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .contentMargins(.horizontal, 28, for: .scrollContent)
                    .contentMargins(.bottom, 28, for: .scrollContent)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var emptyDescription: String {
        if !search.isEmpty { return "Versuche einen anderen Suchbegriff." }
        if selection == .updates { return "Für die Apps im Katalog sind keine Updates bekannt." }
        return "Füge eine installierte App über die Symbolleiste hinzu."
    }

    private var updateCount: Int {
        model.products.filter(model.hasUpdate).count + (model.availableLauncherUpdate == nil ? 0 : 1)
    }

    private var launcherUpdateStatus: some View {
        let download = model.manualLauncherDownload.flatMap { saved in
            saved.version == model.availableLauncherUpdate?.version
                && FileManager.default.fileExists(atPath: saved.url.path) ? saved.url : nil
        }
        return HStack(spacing: 14) {
            Image(systemName: model.availableLauncherUpdate == nil ? "arrow.down.circle" : "arrow.down.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(model.availableLauncherUpdate.map { "BlueBird Launcher \($0.version) verfügbar" } ?? "BlueBird Launcher")
                    .font(.headline)
                if model.updatingLauncher {
                    Text("Update wird geladen und geprüft …")
                } else if download != nil {
                    Text("Das geprüfte DMG liegt in „Downloads“. Diese Version wird manuell installiert.")
                } else if let message = model.launcherCheckMessage {
                    Text(message)
                } else if model.availableLauncherUpdate != nil {
                    Text("Installierte Version \(model.launcherVersion)")
                } else {
                    Text(model.launcherRelease == nil ? "Installierte Version \(model.launcherVersion)" : "Version \(model.launcherVersion) ist aktuell.")
                }
            }
            .foregroundStyle(.primary)
            Spacer(minLength: 4)
            if model.updatingLauncher {
                ProgressView().controlSize(.small)
                    .accessibilityLabel("Launcher-Update wird vorbereitet")
            } else if let download {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([download]) }
                    .buttonStyle(.borderedProminent)
            } else if model.availableLauncherUpdate != nil {
                if model.canUpdateLauncherHere {
                    Button("Update laden") { Task { await model.updateLauncher() } }
                        .buttonStyle(.borderedProminent)
                        .disabled(!model.installing.isEmpty)
                        .help("Prüft den Download und startet den Launcher bei direkter Installation neu.")
                }
                Link("GitHub", destination: LauncherUpdate.repository.releasePage)
                    .help("Download und Versionshinweise auf GitHub")
            }
        }
        .font(.callout)
        .padding(14)
        .background(Color.accentColor.opacity(0.10), in: .rect(cornerRadius: 12))
    }

    private func card(_ product: Product) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                RoundedRectangle(cornerRadius: 12)
                    .fill(Color.accentColor.opacity(0.08))
                ProductIcon(product: product, installed: model.installed[product.id], size: 108)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                detailsButton(product)
                    .padding(8)
            }
            .frame(height: 132)
            .padding(10)

            VStack(alignment: .leading, spacing: 6) {
                Text(product.name)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .help(product.name)
                Text(product.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true)
                    .help(product.description)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 16)

            Divider()
                .padding(.top, 12)

            HStack(spacing: 6) {
                status(product)
                Spacer(minLength: 2)
                ProductAction(model: model, product: product) { details = product }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(.quaternary)
        }
    }

    private func row(_ product: Product) -> some View {
        HStack(spacing: 14) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 62)
            VStack(alignment: .leading, spacing: 4) {
                Text(product.name).font(.headline).lineLimit(1)
                Text(product.description).font(.callout).foregroundStyle(.secondary)
                    .lineLimit(2).help(product.description)
                status(product)
            }
            Spacer(minLength: 8)
            ProductAction(model: model, product: product) { details = product }
            detailsButton(product)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary)
        }
    }

    private func detailsButton(_ product: Product) -> some View {
        Button {
            details = product
        } label: {
            Image(systemName: "ellipsis.circle")
                .font(.title3)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Details zu \(product.name)")
        .help("Details und Release-Quelle")
    }

    private func status(_ product: Product) -> some View {
        let local = model.installed[product.id]
        let label: String
        if model.hasUpdate(product), let local, let release = model.releases[product.id] {
            label = "\(local.versionLabel) → \(release.version)"
        } else {
            label = local.map { "Version \($0.versionLabel)" } ?? "Nicht installiert"
        }
        return Text(label)
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
    }
}

struct ProductIcon: View {
    let product: Product
    let installed: InstalledApp?
    let size: CGFloat

    private var image: NSImage? {
        let filename: String?
        switch product.id {
        case "local.bluebird.folder": filename = "Folder"
        case Product.syncID: filename = "Sync"
        case Product.warbleID: filename = "Warble"
        default: filename = nil
        }
        if let filename, let url = Bundle.main.url(forResource: filename, withExtension: "png", subdirectory: "AppIcons"),
           let image = NSImage(contentsOf: url) {
            return image
        }
        return installed.map { NSWorkspace.shared.icon(forFile: $0.url.path) }
    }

    var body: some View {
        Group {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                Image(systemName: product.symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color.accentColor.opacity(0.13), in: .rect(cornerRadius: size * 0.25))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

struct ProductAction: View {
    let model: LauncherModel
    let product: Product
    let showDetails: () -> Void

    var body: some View {
        if model.installing.contains(product.id) {
            ProgressView().controlSize(.small).accessibilityLabel("Installation läuft")
        } else if let download = model.manualDownload(for: product) {
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([download]) }
                .buttonStyle(.bordered)
                .help("Das geprüfte DMG liegt in „Downloads“ und wird manuell installiert.")
        } else if model.hasUpdate(product), model.canInstall(product) {
            Button("Aktualisieren") { Task { await model.performInstall(product) } }
                .buttonStyle(.borderedProminent)
                .disabled(model.updatingLauncher)
        } else if model.hasUpdate(product), let repo = model.repository(for: product) {
            Link("GitHub-Release", destination: repo.releasePage)
        } else if model.installed[product.id] != nil {
            Button("Öffnen") { model.open(product) }
                .buttonStyle(.bordered)
        } else if model.canInstall(product) {
            Button("Installieren") { Task { await model.performInstall(product) } }
                .buttonStyle(.borderedProminent)
                .disabled(model.updatingLauncher)
        } else {
            Button("Einrichten", action: showDetails)
                .buttonStyle(.bordered)
        }
    }
}
