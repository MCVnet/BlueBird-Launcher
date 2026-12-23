import AppKit
import SwiftUI

enum LibrarySection: String, CaseIterable, Identifiable {
    case catalog = "Katalog"
    case installed = "Installiert"
    case updates = "Updates"

    var id: Self { self }

    var symbol: String {
        switch self {
        case .catalog: "square.grid.2x2"
        case .installed: "checkmark.circle"
        case .updates: "arrow.down.circle"
        }
    }
}

struct LibraryView: View {
    @Bindable var model: LauncherModel
    @Binding var listLayout: Bool
    @ViewState private var search = ""
    @ViewState private var inspectedID: Product.ID?
    @Environment(\.scenePhase) private var scenePhase

    private var selection: Binding<LibrarySection?> {
        Binding(get: { model.section }, set: { if let section = $0 { model.section = section } })
    }

    private var inspectedProduct: Product? {
        model.products.first { $0.id == inspectedID }
    }

    private var inspectorPresented: Binding<Bool> {
        Binding(get: { inspectedProduct != nil }, set: { if !$0 { inspectedID = nil } })
    }

    private var visibleProducts: [Product] {
        model.products.filter { product in
            (model.section != .installed || model.installed[product.id] != nil)
                && matchesSearch(product)
        }
    }

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 155, ideal: 175)
        } detail: {
            Group {
                if model.section == .updates {
                    UpdatesView(model: model, search: search, clearSearch: { search = "" }, showDetails: inspect)
                } else {
                    catalog
                }
            }
            .navigationTitle(model.section.rawValue)
            .searchable(text: $search, placement: .toolbar, prompt: model.section == .updates ? "Updates suchen" : "Apps suchen")
            .toolbar {
                if model.section != .updates {
                    ToolbarItem(placement: .primaryAction) {
                        Picker("Ansicht", selection: $listLayout) {
                            Label("Raster", systemImage: "square.grid.2x2").tag(false)
                            Label("Liste", systemImage: "list.bullet").tag(true)
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        .help("Zwischen Raster und Liste wechseln")
                    }
                }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Nach Updates suchen", systemImage: "arrow.clockwise") {
                        Task { await model.checkForUpdates() }
                    }
                    .help("Nach Updates suchen (⌘R)")
                    .disabled(model.refreshing)

                    if model.section != .updates {
                        Button("App hinzufügen", systemImage: "plus") { model.chooseApp() }
                            .help("App hinzufügen (⌘O)")
                    }
                }
            }
            .inspector(isPresented: inspectorPresented) {
                if let product = inspectedProduct {
                    ProductDetails(model: model, product: product, close: { inspectedID = nil })
                        .id(product.id)
                        .inspectorColumnWidth(min: 255, ideal: 285, max: 360)
                }
            }
        }
        .alert("BlueBird Launcher", isPresented: Binding(
            get: { model.error != nil },
            set: { if !$0 { model.error = nil } }
        )) {
            Button("OK") { model.error = nil }
        } message: {
            Text(model.error ?? "")
        }
        .sheet(item: $model.pendingRemoval) { plan in
            AppRemovalSheet(model: model, plan: plan)
        }
        .onChange(of: model.section) { search = ""; inspectedID = nil }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.scan() }
        }
    }

    private var sidebar: some View {
        List(selection: selection) {
            ForEach(LibrarySection.allCases) { section in
                Label(section.rawValue, systemImage: section.symbol)
                    .badge(section == .updates ? updateCount : 0)
                    .tag(section)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom, alignment: .leading) {
            SettingsLink { Label("Einstellungen", systemImage: "gearshape") }
                .buttonStyle(.borderless)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
        }
    }

    private var catalog: some View {
        Group {
            if visibleProducts.isEmpty {
                ContentUnavailableView {
                    Label(search.isEmpty ? "Keine Apps installiert" : "Keine Apps gefunden",
                          systemImage: search.isEmpty ? "square.grid.2x2" : "magnifyingglass")
                } description: {
                    Text(search.isEmpty ? "Füge eine vorhandene App hinzu." : "Versuche einen anderen Suchbegriff.")
                } actions: {
                    if search.isEmpty {
                        Button("App hinzufügen …") { model.chooseApp() }
                    } else {
                        Button("Suche zurücksetzen") { search = "" }
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        if model.section == .catalog {
                            HStack(alignment: .firstTextBaseline) {
                                Text("Alle Apps").font(.title.weight(.semibold))
                                    .accessibilityAddTraits(.isHeader)
                                Spacer()
                                Text(visibleProducts.count == 1 ? "1 App" : "\(visibleProducts.count) Apps")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if listLayout {
                            LazyVStack(spacing: 0) {
                                ForEach(visibleProducts) { product in
                                    listRow(product)
                                    if product.id != visibleProducts.last?.id { Divider() }
                                }
                            }
                            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 183, maximum: 310), spacing: 14)], spacing: 14) {
                                ForEach(visibleProducts) { card($0) }
                            }
                        }
                    }
                    .frame(maxWidth: 1050, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var updateCount: Int {
        model.products.filter(model.hasUpdate).count + (model.availableLauncherUpdate == nil ? 0 : 1)
    }

    private func matchesSearch(_ product: Product) -> Bool {
        search.isEmpty || product.name.localizedStandardContains(search)
            || product.description.localizedStandardContains(search)
    }

    private func inspect(_ product: Product) { inspectedID = product.id }

    private func card(_ product: Product) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 96)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .overlay(alignment: .topTrailing) { detailsButton(product).padding(5) }
            VStack(alignment: .leading, spacing: 4) {
                Text(product.name).font(.title3.weight(.semibold))
                    .lineLimit(1).help(product.name)
                Text(product.description).foregroundStyle(.secondary)
                    .lineLimit(3, reservesSpace: true).help(product.description)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)
            Divider()
            HStack(spacing: 8) {
                installationLabel(product)
                Spacer(minLength: 0)
                catalogAction(product)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary) }
        .contextMenu { appCommands(product) }
    }

    private func listRow(_ product: Product) -> some View {
        HStack(spacing: 12) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(product.name).font(.headline)
                Text(product.description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                installationLabel(product)
            }
            Spacer(minLength: 4)
            catalogAction(product)
            detailsButton(product)
        }
        .padding(10)
        .contextMenu { appCommands(product) }
    }

    @ViewBuilder
    private func catalogAction(_ product: Product) -> some View {
        if model.installed[product.id] != nil {
            Button("Öffnen") { model.open(product) }
                .accessibilityLabel("\(product.name) öffnen")
                .disabled(model.installing.contains(product.id))
        } else if model.installing.contains(product.id) {
            ProgressView().controlSize(.small).accessibilityLabel("Installation läuft")
        } else if model.canInstall(product), model.manualDownload(for: product) == nil {
            Button("Installieren") {
                inspect(product)
                Task { await model.performInstall(product) }
            }
            .accessibilityLabel("\(product.name) installieren")
            .disabled(model.updatingLauncher)
        } else {
            Button("Einrichten …") { inspect(product) }
        }
    }

    private func detailsButton(_ product: Product) -> some View {
        Button { inspect(product) } label: {
            Image(systemName: "info.circle")
                .frame(width: 28, height: 28)
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("Details zu \(product.name)")
        .help("App-Details anzeigen")
    }

    private func installationLabel(_ product: Product) -> some View {
        ViewThatFits(in: .horizontal) {
            Text(model.installed[product.id].map { "Version \($0.versionLabel)" } ?? "Nicht installiert")
            Text(model.installed[product.id]?.versionLabel ?? "Fehlt")
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.secondary)
        .lineLimit(1)
    }

    @ViewBuilder
    private func appCommands(_ product: Product) -> some View {
        if let app = model.installed[product.id] {
            Button("Öffnen") { model.open(product) }
                .disabled(model.installing.contains(product.id))
            Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([app.url]) }
            Button("Deinstallieren …", role: .destructive) { model.requestRemoval(product) }
                .disabled(model.updatingLauncher || model.installing.contains(product.id))
        }
        Button("Details anzeigen") { inspect(product) }
    }
}

struct ProductIcon: View {
    let product: Product
    let installed: InstalledApp?
    let size: CGFloat

    private var image: NSImage? {
        let filename: String?
        switch product.id {
        case Product.folderID: filename = "Folder"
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
                Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
            } else {
                Image(systemName: product.symbol)
                    .font(.system(size: size * 0.44, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary, in: .rect(cornerRadius: size * 0.25))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
