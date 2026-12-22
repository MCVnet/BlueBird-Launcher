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
                            let count = section == .updates ? model.products.filter(model.hasUpdate).count : 0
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

            SettingsLink {
                Label("Einstellungen", systemImage: "gearshape")
            }
            .buttonStyle(.plain)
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
            .padding(24)

            if visibleProducts.isEmpty {
                ContentUnavailableView(
                    search.isEmpty ? selection.rawValue : "Keine Treffer",
                    systemImage: search.isEmpty ? selection.symbol : "magnifyingglass",
                    description: Text(emptyDescription)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    if listLayout {
                        LazyVStack(spacing: 10) {
                            ForEach(visibleProducts) { product in row(product) }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 14)], spacing: 14) {
                            ForEach(visibleProducts) { product in card(product) }
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 24)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var emptyDescription: String {
        if !search.isEmpty { return "Versuche einen anderen Suchbegriff." }
        if selection == .updates { return "Für die verbundenen Apps liegen keine verfügbaren Updates vor." }
        return "Füge eine installierte App über die Symbolleiste hinzu."
    }

    private func card(_ product: Product) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                ProductIcon(product: product, installed: model.installed[product.id], size: 44)
                Spacer()
                detailsButton(product)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(product.name).font(.title3.weight(.semibold)).lineLimit(1)
                Text(product.description)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2, reservesSpace: true)
            }
            Divider()
            HStack {
                status(product)
                Spacer(minLength: 4)
                ProductAction(model: model, product: product) { details = product }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: .rect(cornerRadius: 15))
        .overlay {
            RoundedRectangle(cornerRadius: 15).strokeBorder(.quaternary)
        }
    }

    private func row(_ product: Product) -> some View {
        HStack(spacing: 12) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(product.name).font(.headline)
                Text(product.description).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            status(product)
            ProductAction(model: model, product: product) { details = product }
            detailsButton(product)
        }
        .padding(12)
        .background(.regularMaterial, in: .rect(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary)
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
        let label = local.map { "Version \($0.versionLabel)" } ?? "Nicht installiert"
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

    var body: some View {
        Group {
            if let installed {
                Image(nsImage: NSWorkspace.shared.icon(forFile: installed.url.path))
                    .resizable()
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
        } else if model.hasUpdate(product), model.canInstall(product) {
            Button("Aktualisieren") { Task { await model.performInstall(product) } }
                .buttonStyle(.borderedProminent)
        } else if model.installed[product.id] != nil {
            Button("Öffnen") { model.open(product) }
                .buttonStyle(.bordered)
        } else if model.canInstall(product) {
            Button("Installieren") { Task { await model.performInstall(product) } }
                .buttonStyle(.borderedProminent)
        } else {
            Button("Einrichten", action: showDetails)
                .buttonStyle(.bordered)
        }
    }
}
