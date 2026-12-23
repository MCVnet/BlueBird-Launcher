import SwiftUI

struct ProductDetails: View {
    let model: LauncherModel
    let product: Product
    let close: () -> Void
    @ViewState private var repository = ""
    @ViewState private var description = ""
    @ViewState private var validation: String?
    @ViewState private var confirmingRemoval = false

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
                ProductIcon(product: product, installed: model.installed[product.id], size: 68)
                VStack(alignment: .leading, spacing: 5) {
                    Text(product.name).font(.title2.weight(.semibold))
                    Text(product.description).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 8) {
                    LabeledContent("Installiert", value: model.installed[product.id]?.versionLabel ?? "Nein")
                    LabeledContent("Verfügbar", value: model.releases[product.id]?.version ?? "—")
                }
                .font(.callout.monospacedDigit())

                appActions
                Divider()

                if isCustom {
                    DisclosureGroup("Kurzbeschreibung") {
                        TextField("Kurzbeschreibung", text: $description, axis: .vertical)
                            .lineLimit(2...4)
                            .textFieldStyle(.roundedBorder)
                        Button("Beschreibung speichern") { model.setDescription(description, for: product) }
                            .disabled(description == product.description)
                    }
                }
                DisclosureGroup("Update-Quelle") {
                    sourceEditor
                }

                DisclosureGroup("Installation") {
                    if let installed = model.installed[product.id] {
                        Button("App im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([installed.url])
                        }
                    }
                    Button("Vorhandene App auswählen …") { model.chooseApp(for: product) }
                        .disabled(model.installing.contains(product.id))
                    if isCustom {
                        Button("Aus Katalog entfernen …", role: .destructive) { confirmingRemoval = true }
                            .disabled(model.installing.contains(product.id))
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear {
            repository = model.repository(for: product)?.description ?? ""
            description = product.description
        }
        .confirmationDialog("App aus dem Katalog entfernen?", isPresented: $confirmingRemoval) {
            Button("Entfernen", role: .destructive) {
                model.forget(product)
                close()
            }
        }
    }

    @ViewBuilder private var appActions: some View {
        if model.hasUpdate(product) {
            if let url = model.manualDownload(for: product) {
                Button("Update im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
            } else {
                Button("Update anzeigen") {
                    model.openUpdates()
                    close()
                }
                .buttonStyle(.borderedProminent)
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
