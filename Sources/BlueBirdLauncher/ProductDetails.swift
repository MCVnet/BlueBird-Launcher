import SwiftUI

struct ProductDetails: View {
    @Bindable var model: LauncherModel
    let product: Product
    let close: () -> Void
    @ViewState private var repository = ""
    @ViewState private var description = ""
    @ViewState private var validation: String?
    @ViewState private var confirmingRemoval = false
    @ViewState private var tab: DetailPage
    @ViewState private var arguments = ""
    @ViewState private var history: HistoryMode?
    @Environment(\.colorScheme) private var colorScheme

    enum DetailPage: String, CaseIterable {
        case overview = "Übersicht"
        case notes = "Versionshinweise"
        case manage = "Verwalten"
    }

    private enum HistoryMode: String, Identifiable {
        case notes, versions
        var id: Self { self }
    }

    init(model: LauncherModel, product: Product, initialPage: DetailPage, close: @escaping () -> Void) {
        self.model = model
        self.product = product
        self.close = close
        _tab = ViewState(initialValue: initialPage)
    }

    private var isLauncher: Bool { product.id == LauncherUpdate.bundleID }
    private var palette: RasterPalette { RasterPalette(colorScheme) }
    private var isCustom: Bool { !isLauncher && !Product.builtIn.contains { $0.id == product.id } }
    private var release: Release? { isLauncher ? model.launcherRelease : model.releases[product.id] }
    private var source: Repository? { isLauncher ? LauncherUpdate.repository : model.repository(for: product) }
    private var preview: NSImage? {
        guard let name = product.previewResource,
              let url = Bundle.main.url(forResource: name, withExtension: "png", subdirectory: "Previews")
        else { return nil }
        return NSImage(contentsOf: url)
    }

    var body: some View {
        VStack(spacing: 0) {
            header.background(palette.bar)
            Divider().overlay(palette.border)
            Picker("App-Details", selection: $tab) {
                ForEach(DetailPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.top, 14)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    switch tab {
                    case .overview: overview
                    case .notes: notes
                    case .manage: management
                    }
                }
                .padding(22)
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let source {
                Divider().overlay(palette.border)
                HStack(spacing: 14) {
                    Link("GitHub-Repository", destination: source.page)
                    Link("Alle Versionen", destination: source.releasePage)
                    Spacer()
                    Link("Support", destination: source.page.appending(path: "issues"))
                }
                .font(.callout)
                .padding(.horizontal, 22)
                .padding(.vertical, 13)
                .background(palette.bar)
            }
        }
        .background(palette.background)
        .onAppear {
            repository = source?.description ?? ""
            description = product.description
            arguments = model.launchArguments(for: product)
        }
        .sheet(item: $history) { mode in
            ReleaseHistoryView(model: model, product: product, selectVersion: mode == .versions)
        }
        .sheet(item: $model.pendingRemoval) { plan in
            AppRemovalSheet(model: model, plan: plan)
        }
        .confirmationDialog("App aus dem Katalog entfernen?", isPresented: $confirmingRemoval) {
            Button("Entfernen", role: .destructive) {
                model.forget(product)
                close()
            }
        }
    }

    private var header: some View {
        HStack(spacing: 13) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 78)
            VStack(alignment: .leading, spacing: 5) {
                let name = isLauncher ? SuiteBrand.heading : product.name
                SuiteBrand.text(name, size: 24).font(.system(size: 24, weight: .semibold))
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(.isHeader)
                if let category = product.category {
                    Text(category).foregroundStyle(.secondary)
                } else if !isLauncher {
                    SuiteBrand.text(product.description, size: 13).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 10)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { appActions }
                VStack(alignment: .trailing, spacing: 6) { appActions }
            }
            Button("Details schließen", systemImage: "xmark", action: close)
                .labelStyle(.iconOnly)
                .keyboardShortcut(.cancelAction)
                .help("Details schließen (Esc)")
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 10)
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 23) {
            HStack(alignment: .top, spacing: 24) {
                about.layoutPriority(1)
                sidebar.frame(width: 225)
            }
            if !product.features.isEmpty { featureList }
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 14) {
            installation
            if let preview {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Vorschau").font(.headline).accessibilityAddTraits(.isHeader)
                    Image(nsImage: preview)
                        .resizable().interpolation(.high).scaledToFit()
                        .frame(maxWidth: 345, maxHeight: 165, alignment: .leading)
                        .clipShape(.rect(cornerRadius: 8))
                        .accessibilityLabel(product.previewDescription)
                }
            }
        }
    }

    private var about: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Über diese App").font(.headline).accessibilityAddTraits(.isHeader)
            SuiteBrand.text(product.overviewDescription, size: 13)
                .font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(product.overviewDescription)
            if let release {
                Text("Neu in \(release.version)").font(.headline).accessibilityAddTraits(.isHeader)
                Text(release.publishedAt.map { $0.formatted(date: .abbreviated, time: .omitted) } ?? "Stabile Version")
                    .font(.caption).foregroundStyle(.secondary)
                if release.notes != nil {
                    Button("Versionshinweise lesen") { tab = .notes }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var installation: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Installation").font(.headline).accessibilityAddTraits(.isHeader)
            LabeledContent("Installiert", value: isLauncher ? model.launcherVersion : model.installed[product.id]?.versionLabel ?? "Nein")
            LabeledContent("Verfügbar", value: release?.version ?? "—")
            if let source, let release, let bytes = ReleaseService.usableAsset(release, from: source)?.size {
                LabeledContent("Download", value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
            }
            if source != nil && !isLauncher {
                Button("Version auswählen …") { history = .versions }
            }
            if !isLauncher, let message = model.installFailures[product.id] ?? model.releaseMessages[product.id] {
                Label(message, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(palette.card, in: .rect(cornerRadius: 10))
    }

    @ViewBuilder private var notes: some View {
        if let release { ReleaseNotes(release: release) }
        else { Text("Keine Versionshinweise verfügbar.").foregroundStyle(.secondary) }
        if !isLauncher, source != nil {
            Button("Weitere Versionen …") { history = .notes }
        }
    }

    private var featureList: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Funktionen").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(product.features) { feature in
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: feature.symbol)
                        .frame(width: 20)
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(feature.title).font(.callout.weight(.semibold))
                        Text(feature.detail).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(palette.card, in: .rect(cornerRadius: 12))
    }

    @ViewBuilder private var management: some View {
        if isLauncher {
            LabeledContent("Standard-Installationsordner", value: model.defaultInstallDirectory.path)
            SettingsLink { Text("Einstellungen öffnen") }
        } else {
            manageProduct
        }
    }

    private var manageProduct: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 5) {
                Text("Installationsordner").font(.headline)
                Text(model.installDirectory(for: product).path)
                    .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                HStack {
                    Button("Ändern …") { model.chooseInstallDirectory(for: product) }
                    Button("Standard verwenden") { model.resetInstallDirectory(for: product) }
                }
                if let installed = model.installed[product.id] {
                    Button("App im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([installed.url]) }
                }
            }
            Button("Vorhandene App auswählen …") { model.chooseApp(for: product) }
                .disabled(model.installing.contains(product.id))
            DisclosureGroup("Startoptionen") {
                TextField("Ein Argument pro Zeile", text: $arguments, axis: .vertical)
                    .lineLimit(2...4).textFieldStyle(.roundedBorder)
                Button("Startoptionen speichern") { model.setLaunchArguments(arguments, for: product) }
                    .disabled(arguments == model.launchArguments(for: product))
            }
            DisclosureGroup("Update-Quelle") { sourceEditor }
            if model.installed[product.id] != nil {
                Button("Deinstallieren …", role: .destructive) { model.requestRemoval(product) }
                    .disabled(model.updatingLauncher || model.installing.contains(product.id))
            }
            if isCustom {
                DisclosureGroup("Kurzbeschreibung") {
                    TextField("Kurzbeschreibung", text: $description, axis: .vertical)
                        .lineLimit(2...4)
                        .textFieldStyle(.roundedBorder)
                    Button("Beschreibung speichern") { model.setDescription(description, for: product) }
                        .disabled(description == product.description)
                }
                Button("Aus Katalog entfernen …", role: .destructive) { confirmingRemoval = true }
                        .disabled(model.installing.contains(product.id))
            }
        }
    }

    @ViewBuilder private var appActions: some View {
        if isLauncher {
            if model.updatingLauncher {
                ProgressView().controlSize(.small)
            } else if model.availableLauncherUpdate != nil {
                Button("Update öffnen") {
                    close()
                    model.openUpdates()
                }
                .buttonStyle(.borderedProminent)
            }
        } else if model.installing.contains(product.id) {
            ProgressView("Wird geladen und geprüft …").controlSize(.small)
        } else {
            if model.installed[product.id] != nil {
                Button("Öffnen") { model.open(product) }
            }
            if let url = model.manualDownload(for: product) {
                Button("DMG im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            } else if model.canInstall(product), model.installed[product.id] == nil || model.hasUpdate(product) {
                Button(model.installed[product.id] == nil ? "Installieren" : "Aktualisieren") {
                    Task { await model.performInstall(product) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.updatingLauncher)
            } else if model.installed[product.id] == nil {
                Button("Vorhandene App auswählen …") { model.chooseApp(for: product) }
            }
        }
    }

    private var sourceEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            TextField("Konto/Repository", text: $repository)
                .accessibilityLabel("GitHub-Repository")
                .textFieldStyle(.roundedBorder)
                .onSubmit(saveRepository)
            Button("Quelle speichern", action: saveRepository)
                .disabled(model.installing.contains(product.id))
            if let repo = model.repository(for: product) {
                Link("GitHub-Releases", destination: repo.releasePage)
            }
            if let validation {
                Label(validation, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
            } else if let message = model.releaseMessages[product.id] {
                Text(message).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .padding(.top, 6)
    }

    private func saveRepository() {
        guard !model.installing.contains(product.id) else { return }
        do {
            try model.setRepository(repository, for: product)
            repository = model.repository(for: product)?.description ?? ""
            validation = nil
            Task { await model.refreshRelease(for: product) }
        } catch {
            validation = error.localizedDescription
        }
    }
}
