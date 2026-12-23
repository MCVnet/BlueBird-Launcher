import SwiftUI

struct ProductDetails: View {
    let model: LauncherModel
    let product: Product
    let close: () -> Void
    let showVersions: (Bool) -> Void
    @ViewState private var repository = ""
    @ViewState private var description = ""
    @ViewState private var validation: String?
    @ViewState private var confirmingRemoval = false
    @ViewState private var tab = DetailPage.overview
    @ViewState private var arguments = ""

    private enum DetailPage: String, CaseIterable {
        case overview = "Übersicht"
        case notes = "Versionshinweise"
        case manage = "Verwalten"
    }

    private var isCustom: Bool { !Product.builtIn.contains { $0.id == product.id } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                HStack {
                    Text("App-Details").font(.headline).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("Details schließen", systemImage: "xmark", action: close)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .keyboardShortcut(.cancelAction)
                        .help("Details schließen (Esc)")
                }
                ProductIcon(product: product, installed: model.installed[product.id], size: 78)
                VStack(alignment: .leading, spacing: 5) {
                    Text(product.name).font(.title2.weight(.semibold))
                    Text(product.description).foregroundStyle(.secondary)
                }
                appActions
                Picker("Details", selection: $tab) {
                    ForEach(DetailPage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                switch tab {
                case .overview:
                    if !product.features.isEmpty { featureList }
                    overview
                case .notes:
                    if let release = model.releases[product.id] { ReleaseNotes(release: release) }
                    else { Text("Keine Versionshinweise verfügbar.").foregroundStyle(.secondary) }
                    Button("Weitere Versionen …") { showVersions(false) }
                        .disabled(model.repository(for: product) == nil)
                case .manage: management
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            repository = model.repository(for: product)?.description ?? ""
            description = product.description
            arguments = model.launchArguments(for: product)
        }
        .confirmationDialog("App aus dem Katalog entfernen?", isPresented: $confirmingRemoval) {
            Button("Entfernen", role: .destructive) {
                model.forget(product)
                close()
            }
        }
    }

    private var overview: some View {
        VStack(alignment: .leading, spacing: 12) {
            LabeledContent("Installiert", value: model.installed[product.id]?.versionLabel ?? "Nein")
            LabeledContent("Verfügbar", value: model.releases[product.id]?.version ?? "—")
            if let repo = model.repository(for: product) {
                if let release = model.releases[product.id],
                   let bytes = ReleaseService.usableAsset(release, from: repo)?.size {
                    LabeledContent("Download", value: ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file))
                }
                Button("Version auswählen …") { showVersions(true) }
                Link("GitHub-Repository", destination: repo.page)
                Link("Alle Versionen", destination: repo.releasePage)
                Link("Support", destination: repo.page.appending(path: "issues"))
            }
        }
        .font(.callout)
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
        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
    }

    private var management: some View {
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
        if model.hasUpdate(product) {
            if let url = model.manualDownload(for: product) {
                Button("Update im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            } else {
                Button("Auf \(model.releases[product.id]?.version ?? "") aktualisieren") {
                    Task { await model.performInstall(product) }
                }
                .buttonStyle(.borderedProminent)
                .disabled(model.installing.contains(product.id) || model.updatingLauncher || !model.canInstall(product))
            }
        }
        if model.installing.contains(product.id) {
            ProgressView("Wird geladen und geprüft …").controlSize(.small)
        } else if model.installed[product.id] != nil {
            ViewThatFits(in: .horizontal) {
                HStack { installedActions }
                VStack(alignment: .leading) { installedActions }
            }
        } else if let url = model.manualDownload(for: product) {
            Button("DMG im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        } else if model.canInstall(product) {
            Button(model.installFailures[product.id] == nil ? "Installieren" : "Erneut versuchen") {
                Task { await model.performInstall(product) }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.updatingLauncher)
        } else {
            Button("Vorhandene App auswählen …") { model.chooseApp(for: product) }
        }
        if let message = model.installFailures[product.id] {
            Label(message, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var installedActions: some View {
        Button("Öffnen") { model.open(product) }
        Button("Deinstallieren …", role: .destructive) { model.requestRemoval(product) }
            .disabled(model.updatingLauncher || model.installing.contains(product.id))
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
