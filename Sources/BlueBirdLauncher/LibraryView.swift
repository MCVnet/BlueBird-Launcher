import AppKit
import SwiftUI

enum LibrarySection: String, CaseIterable, Identifiable {
    case catalog = "Alle Apps"
    case installed = "Installiert"
    case updates = "Updates"

    var id: Self { self }
}

private struct RasterPalette {
    let background: Color
    let bar: Color
    let card: Color
    let border: Color
    let control: Color
    let selected: Color

    init(_ scheme: ColorScheme) {
        let dark = scheme == .dark
        background = Self.color(dark ? 0x10121A : 0xF2F5FB)
        bar = Self.color(dark ? 0x171A24 : 0xE9EEF8)
        card = Self.color(dark ? 0x1B1F2C : 0xFFFFFF)
        border = Self.color(dark ? 0x343C50 : 0xC8D2E5)
        control = Self.color(dark ? 0x242B3D : 0xE9EEF8)
        selected = Self.color(dark ? 0x283652 : 0xD4E5FB)
    }

    private static func color(_ hex: UInt32) -> Color {
        Color(red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
              blue: Double(hex & 255) / 255)
    }
}

private struct RasterButtonStyle: ButtonStyle {
    let palette: RasterPalette
    var selected = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 12, weight: .semibold))
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background((selected ? palette.selected : palette.control)
                .opacity(configuration.isPressed ? 0.62 : 1), in: .rect(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(selected ? Color.accentColor : palette.border)
                    .allowsHitTesting(false)
            }
            .contentShape(.rect(cornerRadius: 6))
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

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.openWindow) private var openWindow
    @FocusState private var searchFocused: Bool
    @ViewState private var showLauncherNotes = false

    private var palette: RasterPalette { RasterPalette(colorScheme) }

    private var inspectedProduct: Product? {
        model.products.first { $0.id == inspectedID }
    }

    private var inspectorPresented: Binding<Bool> {
        Binding(get: { inspectedProduct != nil }, set: { if !$0 { inspectedID = nil } })
    }

    private var visibleProducts: [Product] {
        let visible = (model.products + [.launcher]).filter { product in
            (model.section != .installed || installedVersion(product) != nil)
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
        VStack(spacing: 0) {
            header
            Divider().overlay(palette.border)
            filters
            Group {
                if model.section == .updates {
                    UpdatesView(model: model, search: search, clearSearch: { search = "" }, showDetails: inspect)
                } else {
                    catalog
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider().overlay(palette.border)
            statusBar
        }
        .background(palette.background)
        .ignoresSafeArea(.container, edges: .top)
        .inspector(isPresented: inspectorPresented) {
            if let product = inspectedProduct {
                ProductDetails(model: model, product: product, close: { inspectedID = nil }) { choose in
                    productPanel = ProductPanel(product: product, action: choose ? .versions : .notes)
                }
                .id(product.id)
                .inspectorColumnWidth(min: 285, ideal: 360, max: 500)
            }
        }
        .sheet(isPresented: $showLauncherNotes) {
            VStack(alignment: .leading, spacing: 16) {
                Text("Versionshinweise · BlueBird Launcher").font(.title2.weight(.semibold))
                if let release = model.launcherRelease {
                    ScrollView { ReleaseNotes(release: release) }
                        .frame(maxHeight: 280)
                }
                HStack {
                    Link("Alle Versionen auf GitHub", destination: LauncherUpdate.repository.releasePage)
                    Spacer()
                    Button("Schließen") { showLauncherNotes = false }.keyboardShortcut(.cancelAction)
                }
            }
            .padding(22)
            .frame(width: 520)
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

    private var header: some View {
        HStack(spacing: 20) {
            HStack(spacing: 8) {
                ProductIcon(product: .launcher, installed: LauncherUpdate.installed, size: 37)
                Text("BlueBird").font(.system(size: 17, weight: .bold)).fixedSize()
                Text("Launcher").font(.system(size: 12)).foregroundStyle(.secondary).fixedSize()
            }
            .frame(width: 166, alignment: .leading)
            Spacer(minLength: 0)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Apps und Funktionen suchen", text: $search)
                    .textFieldStyle(.plain)
                    .accessibilityLabel("Apps und Funktionen suchen")
                    .focused($searchFocused)
                Button { searchFocused = true } label: {
                    Text("⌘K").font(.caption.monospaced()).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .keyboardShortcut("k", modifiers: .command)
                .accessibilityLabel("Suche fokussieren")
            }
            .padding(.horizontal, 11)
            .frame(maxWidth: 400, minHeight: 34)
            .background(palette.background, in: .rect(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(palette.border).allowsHitTesting(false) }
            Spacer(minLength: 0)
            SettingsLink {
                Label("Einstellungen", systemImage: "gearshape").labelStyle(.iconOnly)
            }
            .buttonStyle(RasterButtonStyle(palette: palette))
            .help("Einstellungen")
            .frame(width: 214, alignment: .trailing)
        }
        .padding(.leading, 72)
        .padding(.trailing, 24)
        .frame(height: 65)
        .background(palette.bar)
    }

    private var filters: some View {
        HStack(spacing: 8) {
            ForEach(LibrarySection.allCases) { section in
                Button {
                    model.section = section
                } label: {
                    if section == .updates, updateCount > 0 {
                        Text("Updates · \(updateCount)")
                    } else {
                        Text(section.rawValue)
                    }
                }
                .buttonStyle(RasterButtonStyle(palette: palette, selected: model.section == section))
                .accessibilityAddTraits(model.section == section ? .isSelected : [])
            }
            Menu {
                Picker("Sortierung", selection: $sortByName) {
                    Text("Suite-Reihenfolge").tag(false)
                    Text("Name A–Z").tag(true)
                }
                Toggle("Ausgeblendete Apps anzeigen", isOn: $model.showHiddenApps)
                Button("App hinzufügen …") { model.chooseApp() }
            } label: {
                Text(sortByName ? "Name A–Z" : "Suite-Reihenfolge").font(.system(size: 12))
            }
            .fixedSize()
            .disabled(model.section == .updates)

            Spacer(minLength: 6)
            if model.products.contains(where: { model.hasUpdate($0) && model.canInstall($0) }) {
                Button("Alle Apps aktualisieren") { Task { await model.updateApps() } }
                    .buttonStyle(RasterButtonStyle(palette: palette))
                    .disabled(model.refreshing || model.updatingLauncher || !model.installing.isEmpty)
            }
            Button {
                Task { await model.checkForUpdates() }
            } label: {
                ViewThatFits(in: .horizontal) {
                    Text("Nach Updates suchen").fixedSize()
                    Image(systemName: "arrow.clockwise")
                }
            }
            .buttonStyle(RasterButtonStyle(palette: palette))
            .accessibilityLabel("Nach Updates suchen")
            .help("Nach Updates suchen (⌘R)")
            .disabled(model.refreshing)

            Button { listLayout.toggle() } label: {
                Label(listLayout ? "Rasteransicht" : "Listenansicht",
                      systemImage: listLayout ? "square.grid.2x2" : "list.bullet")
                    .labelStyle(.iconOnly)
            }
            .buttonStyle(RasterButtonStyle(palette: palette))
            .help(listLayout ? "Rasteransicht" : "Listenansicht")
            .disabled(model.section == .updates)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
    }

    private var statusBar: some View {
        HStack {
            Group {
                if let date = model.lastChecked {
                    Text("Zuletzt geprüft \(date.formatted(date: .omitted, time: .shortened)) · GitHub")
                } else if model.refreshing {
                    Text("GitHub-Releases werden geprüft …")
                } else {
                    Text("\(visibleProducts.count) Apps")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Text(model.defaultInstallDirectory.standardizedFileURL == ReleaseService.defaultInstallDirectory
                 ? "Programme · /Applications" : model.defaultInstallDirectory.path)
                .lineLimit(1).truncationMode(.middle)

            Link("GitHub ↗", destination: LauncherUpdate.repository.page)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 24)
        .frame(height: 34)
        .background(palette.bar)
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
                GeometryReader { geometry in
                    let products = visibleProducts
                    let spacing: CGFloat = 15
                    let availableWidth = geometry.size.width - 48
                    let fittingColumns = max(1, Int((availableWidth + spacing) / (265 + spacing)))
                    let columnCount = listLayout ? 1 : min(products.count, fittingColumns)
                    let columns = Array(repeating: GridItem(.flexible(), spacing: spacing), count: columnCount)
                    ScrollView {
                        LazyVGrid(columns: columns, spacing: spacing) {
                            ForEach(products) { card($0) }
                        }
                        .frame(maxWidth: listLayout ? 750 : .infinity, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var updateCount: Int {
        model.products.filter(model.hasUpdate).count + (model.availableLauncherUpdate == nil ? 0 : 1)
    }

    private func matchesSearch(_ product: Product) -> Bool {
        search.isEmpty || product.name.localizedStandardContains(search)
            || product.description.localizedStandardContains(search)
            || (product.category?.localizedStandardContains(search) ?? false)
            || product.features.contains {
                $0.title.localizedStandardContains(search) || $0.detail.localizedStandardContains(search)
            }
    }

    private func inspect(_ product: Product) {
        if product.id == LauncherUpdate.bundleID { showLauncherNotes = true }
        else { inspectedID = product.id }
    }

    private func card(_ product: Product) -> some View {
        let isLauncher = product.id == LauncherUpdate.bundleID
        let installed = installedVersion(product)
        let release = isLauncher ? model.launcherRelease : model.releases[product.id]
        let tint = product.cardTint(for: colorScheme)
        let changesVersion = release.map { Versions.isNewer($0.version, than: installed ?? "") } ?? false
        let repository = isLauncher ? LauncherUpdate.repository : model.repository(for: product)
        let bytes = release.flatMap { release in repository.flatMap { ReleaseService.usableAsset(release, from: $0)?.size } }

        return VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .top, spacing: 7) {
                ProductIcon(product: product, installed: model.installed[product.id], size: 64)
                    .padding(.leading, -4)
                VStack(alignment: .leading, spacing: 4) {
                    Button(product.name) { inspect(product) }
                        .buttonStyle(.plain)
                        .font(.system(size: 15, weight: .semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text(product.description)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                        .help(product.description)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Menu {
                    if isLauncher {
                        Button("Versionshinweise") { showLauncherNotes = true }
                        Link("Alle Versionen auf GitHub", destination: LauncherUpdate.repository.releasePage)
                    } else {
                        appCommands(product)
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 29, height: 27)
                        .background(palette.control, in: .rect(cornerRadius: 6))
                }
                .accessibilityLabel("Aktionen für \(product.name)")
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
            }

            HStack(spacing: 4) {
                Text(installed.map { changesVersion ? "Installiert \($0)" : "Installiert" } ?? "Nicht installiert")
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if let version = changesVersion ? release?.version : installed ?? release?.version {
                    Text("\(changesVersion || installed == nil ? "Verfügbar" : "Version") \(version)")
                        .foregroundStyle(tint)
                        .lineLimit(1)
                }
            }
            .font(.caption.monospacedDigit())

            Divider().overlay(palette.border)
            Text(product.features.prefix(3).map(\.title).joined(separator: " · "))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2, reservesSpace: true)
                .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 7) {
                if let bytes, bytes > 0 {
                    let formatted = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
                    Label(formatted, systemImage: "arrow.down.to.line")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .fixedSize()
                        .accessibilityLabel("Downloadgröße \(formatted)")
                        .help("Größe des Downloads")
                }
                primaryAction(product, installed: installed)
                if !changesVersion {
                    Button {
                        if isLauncher { showLauncherNotes = true }
                        else { productPanel = ProductPanel(product: product, action: .notes) }
                    } label: {
                        ViewThatFits(in: .horizontal) {
                            Text("Versionshinweise").fixedSize()
                            Image(systemName: "doc.text")
                        }
                    }
                    .accessibilityLabel("Versionshinweise zu \(product.name)")
                    .disabled(!isLauncher && repository == nil)
                }
            }
            .buttonStyle(RasterButtonStyle(palette: palette))
        }
        .padding(13)
        .background(palette.card, in: .rect(cornerRadius: 9))
        .overlay {
            RoundedRectangle(cornerRadius: 9).strokeBorder(palette.border).allowsHitTesting(false)
        }
        .overlay(alignment: .top) {
            Rectangle().fill(tint).frame(height: 2).allowsHitTesting(false)
        }
        .clipShape(.rect(cornerRadius: 9))
        .contextMenu { if !isLauncher { appCommands(product) } }
    }

    private func installedVersion(_ product: Product) -> String? {
        product.id == LauncherUpdate.bundleID ? model.launcherVersion : model.installed[product.id]?.versionLabel
    }

    @ViewBuilder
    private func primaryAction(_ product: Product, installed: String?) -> some View {
        if product.id == LauncherUpdate.bundleID {
            if model.updatingLauncher {
                ProgressView().controlSize(.small).frame(maxWidth: .infinity).accessibilityLabel("Launcher wird aktualisiert")
            } else if model.availableLauncherUpdate != nil {
                Button { model.openUpdates() } label: {
                    Text("Aktualisieren").frame(maxWidth: .infinity)
                }
            } else {
                Button { openWindow(id: "library") } label: {
                    Text("Öffnen").frame(maxWidth: .infinity)
                }
            }
        } else if model.installing.contains(product.id) {
            ProgressView().controlSize(.small).frame(maxWidth: .infinity).accessibilityLabel("Installation läuft")
        } else if let download = model.manualDownload(for: product) {
            Button { NSWorkspace.shared.activateFileViewerSelecting([download]) } label: {
                Text("Im Finder zeigen").frame(maxWidth: .infinity)
            }
        } else if model.canInstall(product), installed == nil || model.hasUpdate(product) {
            Button {
                inspect(product)
                Task { await model.performInstall(product) }
            } label: {
                Text(installed == nil ? "Installieren" : "Aktualisieren").frame(maxWidth: .infinity)
            }
            .disabled(model.updatingLauncher)
        } else if installed != nil {
            Button { model.open(product) } label: {
                Text("Öffnen").frame(maxWidth: .infinity)
            }
            .accessibilityLabel("\(product.name) öffnen")
        } else {
            Button { inspect(product) } label: {
                Text("Einrichten …").frame(maxWidth: .infinity)
            }
        }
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
        if product.id == LauncherUpdate.bundleID {
            return NSImage(named: NSImage.applicationIconName)
        }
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
