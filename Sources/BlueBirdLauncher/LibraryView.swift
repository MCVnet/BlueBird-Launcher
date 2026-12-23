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
    @ViewState private var productPanel: ProductPanel?
    @ViewState private var launchOptions = ""
    @ViewState private var sortByName = false
    @Environment(\.scenePhase) private var scenePhase

    private struct ProductPanel: Identifiable {
        let product: Product
        let action: Action
        enum Action: String { case notes, versions, launch }
        var id: String { product.id + action.rawValue }
    }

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
        let visible = model.products.filter { product in
            (model.section != .installed || model.installed[product.id] != nil)
                && (model.showHiddenApps || !model.isHidden(product))
                && matchesSearch(product)
        }
        guard sortByName else { return visible }
        return visible.sorted {
            if model.isPinned($0) != model.isPinned($1) { return model.isPinned($0) }
            return $0.name.localizedStandardCompare($1.name) == .orderedAscending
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
                    if model.products.contains(where: { model.hasUpdate($0) && model.canInstall($0) }) {
                        Button("Alle Apps aktualisieren", systemImage: "arrow.down.to.line") {
                            Task { await model.updateApps() }
                        }
                        .disabled(model.refreshing || model.updatingLauncher || !model.installing.isEmpty)
                    }
                }
            }
            .inspector(isPresented: inspectorPresented) {
                if let product = inspectedProduct {
                    ProductDetails(model: model, product: product, close: { inspectedID = nil }) { choose in
                        productPanel = ProductPanel(product: product, action: choose ? .versions : .notes)
                    }
                        .id(product.id)
                        .inspectorColumnWidth(min: 285, ideal: 360, max: 500)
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
        .sheet(item: $productPanel) { panel in
            if panel.action == .launch {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Startoptionen für \(panel.product.name)").font(.headline)
                    TextField("Ein Argument pro Zeile", text: $launchOptions, axis: .vertical)
                        .lineLimit(4...7).textFieldStyle(.roundedBorder)
                    HStack {
                        Spacer()
                        Button("Abbrechen") { productPanel = nil }.keyboardShortcut(.cancelAction)
                        Button("Speichern") {
                            model.setLaunchArguments(launchOptions, for: panel.product)
                            productPanel = nil
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                }
                .padding(20).frame(width: 440)
            } else {
                ReleaseHistoryView(model: model, product: panel.product, selectVersion: panel.action == .versions)
            }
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
                    if !model.showHiddenApps, model.products.contains(where: model.isHidden) {
                        Button("Ausgeblendete Apps anzeigen") { model.showHiddenApps = true }
                    }
                }
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        catalogHeader
                        if listLayout {
                            LazyVStack(spacing: 0) {
                                ForEach(visibleProducts) { product in
                                    listRow(product)
                                    if product.id != visibleProducts.last?.id { Divider() }
                                }
                            }
                            .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
                        } else {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 288, maximum: 420), spacing: 16)], spacing: 16) {
                                ForEach(visibleProducts) { card($0) }
                            }
                        }
                        if let date = model.lastChecked {
                            Text("Zuletzt geprüft \(date.formatted(date: .omitted, time: .shortened)) · GitHub")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: 1360, alignment: .leading)
                    .padding(24)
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

    private var catalogHeader: some View {
        HStack(alignment: .bottom, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(model.section == .catalog ? "BlueBird Suite" : "Installierte Apps")
                    .font(.system(.largeTitle, design: .default, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Text(visibleProducts.count == 1 ? "1 App" : "\(visibleProducts.count) Apps")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Menu {
                Toggle("Nach Namen sortieren", isOn: $sortByName)
                Toggle("Ausgeblendete Apps anzeigen", isOn: $model.showHiddenApps)
            } label: {
                Label("Katalogoptionen", systemImage: "line.3.horizontal.decrease")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
    }

    private func matchesSearch(_ product: Product) -> Bool {
        search.isEmpty || product.name.localizedStandardContains(search)
            || product.description.localizedStandardContains(search)
            || (product.category?.localizedStandardContains(search) ?? false)
            || product.features.contains {
                $0.title.localizedStandardContains(search) || $0.detail.localizedStandardContains(search)
            }
    }

    private func inspect(_ product: Product) { inspectedID = product.id }

    private func card(_ product: Product) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top) {
                    ProductIcon(product: product, installed: model.installed[product.id], size: 80)
                        .padding(.leading, -7)
                    Spacer()
                    if model.isPinned(product) {
                        Image(systemName: "pin.fill").foregroundStyle(.secondary)
                            .accessibilityLabel("Angeheftet")
                    }
                    Menu {
                        appCommands(product)
                    } label: {
                        Label("Aktionen für \(product.name)", systemImage: "ellipsis.circle")
                            .labelStyle(.iconOnly)
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let category = product.category {
                        Text(category).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    }
                    Text(product.name)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(product.description)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(2, reservesSpace: true)
                        .help(product.description)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topLeading) {
                LinearGradient(colors: [product.cardTint.opacity(0.20), product.cardTint.opacity(0.04), .clear],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }

            VStack(alignment: .leading, spacing: 9) {
                ForEach(product.features.prefix(3)) { feature in
                    Label {
                        Text(feature.title).font(.callout.weight(.medium))
                    } icon: {
                        Image(systemName: feature.symbol)
                            .font(.callout)
                            .frame(width: 19)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(maxWidth: .infinity, minHeight: 65, alignment: .topLeading)
            .padding(.horizontal, 16)
            .padding(.bottom, 16)
            .accessibilityElement(children: .contain)

            Divider()
            VStack(alignment: .leading, spacing: 10) {
                versionSummary(product)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Button("Details") { inspect(product) }
                        .accessibilityLabel("Details zu \(product.name)")
                    Spacer(minLength: 0)
                    catalogAction(product)
                }
                .controlSize(.regular)
            }
            .padding(14)
        }
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 18))
        .clipShape(.rect(cornerRadius: 18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(inspectedID == product.id ? Color.accentColor : Color.primary.opacity(0.10))
                .allowsHitTesting(false)
        }
        .contextMenu { appCommands(product) }
    }

    private func versionSummary(_ product: Product) -> some View {
        let available = model.releases[product.id]?.version
        let installed = model.installed[product.id]?.versionLabel
        return Text(installed.map { "Installiert \($0)" } ?? "Nicht installiert")
            + Text(available.map { "  ·  GitHub \($0)" } ?? "")
    }

    private func listRow(_ product: Product) -> some View {
        HStack(spacing: 12) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 54)
            VStack(alignment: .leading, spacing: 3) {
                Text(product.name).font(.headline)
                Text(product.description).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if !product.features.isEmpty {
                    Text(product.features.prefix(3).map(\.title).joined(separator: "  ·  "))
                        .font(.callout.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                }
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
            if model.hasUpdate(product), model.canInstall(product) {
                Button("Aktualisieren") { Task { await model.performInstall(product) } }
                    .buttonStyle(.borderedProminent)
                    .disabled(model.updatingLauncher || model.installing.contains(product.id))
            }
        } else if model.installing.contains(product.id) {
            ProgressView().controlSize(.small).accessibilityLabel("Installation läuft")
        } else if model.canInstall(product), model.manualDownload(for: product) == nil {
            Button("Installieren") {
                inspect(product)
                Task { await model.performInstall(product) }
            }
            .buttonStyle(.borderedProminent)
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
        if let repo = model.repository(for: product) {
            Button("Versionshinweise …") { productPanel = ProductPanel(product: product, action: .notes) }
            Button("Version auswählen …") { productPanel = ProductPanel(product: product, action: .versions) }
            Divider()
            Link("GitHub-Repository", destination: repo.page)
            Link("Alle Versionen", destination: repo.releasePage)
        }
        Divider()
        Button(model.isPinned(product) ? "Anheftung lösen" : "Oben anheften") { model.togglePin(product) }
        Button("Startoptionen …") {
            launchOptions = model.launchArguments(for: product)
            productPanel = ProductPanel(product: product, action: .launch)
        }
        Button(model.isHidden(product) ? "App einblenden" : "App ausblenden") { model.toggleHidden(product) }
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
