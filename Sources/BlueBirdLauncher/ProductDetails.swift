import SwiftUI

struct ProductDetails: View {
    let model: LauncherModel
    let product: Product
    @Environment(\.dismiss) private var dismiss
    @ViewState private var repository = ""
    @ViewState private var description = ""
    @ViewState private var validation: String?
    @ViewState private var confirmingRemoval = false

    private var isCustom: Bool { !Product.builtIn.contains { $0.id == product.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                ProductIcon(product: product, installed: model.installed[product.id], size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    Text(product.name).font(.title2.weight(.semibold))
                    if !isCustom { Text(product.description).foregroundStyle(.secondary) }
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                GridRow {
                    Text("Installiert").foregroundStyle(.secondary)
                    if let installed = model.installed[product.id] {
                        Text(installed.versionLabel)
                        Button("Im Finder zeigen") {
                            NSWorkspace.shared.activateFileViewerSelecting([installed.url])
                        }.buttonStyle(.link)
                    } else {
                        Text("—")
                    }
                }
                GridRow {
                    Text("Verfügbar").foregroundStyle(.secondary)
                    Text(model.releases[product.id]?.version ?? "—")
                    if let repo = model.repository(for: product) { Link("GitHub-Releases", destination: repo.releasePage) }
                }
            }

            Button("Vorhandene App auswählen …") { model.chooseApp(for: product) }
                .disabled(model.installing.contains(product.id))

            Divider()

            if isCustom {
                TextField("Kurzbeschreibung", text: $description, axis: .vertical)
                    .lineLimit(2...3)
                    .accessibilityLabel("Kurzbeschreibung")
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("GitHub-Release-Quelle").font(.headline)
                HStack {
                    TextField("Konto/Repository", text: $repository)
                        .accessibilityLabel("GitHub-Repository")
                        .onSubmit(saveRepository)
                    Button("Speichern", action: saveRepository)
                        .disabled(model.installing.contains(product.id))
                }
                if model.manualDownload(for: product) != nil {
                    Text("Das geprüfte DMG liegt in „Downloads“. Diese Version wird manuell installiert.")
                        .foregroundStyle(.secondary)
                } else if let validation {
                    Text(validation).foregroundStyle(.red)
                } else if let message = model.releaseMessages[product.id] {
                    Text(message).foregroundStyle(.secondary)
                } else if model.releases[product.id] != nil, !model.canInstall(product) {
                    Text("Für die Installation ist ein passendes DMG mit SHA-256-Prüfsumme erforderlich.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Öffentliches GitHub-Repository für Installation und Updates.")
                        .foregroundStyle(.secondary)
                }
            }
            .font(.callout)

            Divider()
            HStack {
                if isCustom {
                    Button("Aus Katalog entfernen", role: .destructive) { confirmingRemoval = true }
                        .disabled(model.installing.contains(product.id))
                }
                Spacer()
                if model.installed[product.id] != nil || model.canInstall(product) {
                    ProductAction(model: model, product: product) {}
                }
                Button("Fertig") {
                    if isCustom { model.setDescription(description, for: product) }
                    dismiss()
                }
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onAppear {
            repository = model.repository(for: product)?.description ?? ""
            description = product.description
        }
        .confirmationDialog("App aus dem Katalog entfernen?", isPresented: $confirmingRemoval) {
            Button("Entfernen", role: .destructive) {
                model.forget(product)
                dismiss()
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
