import SwiftUI

struct ReleaseHistoryView: View {
    let model: LauncherModel
    let product: Product
    let selectVersion: Bool
    @Environment(\.dismiss) private var dismiss
    @ViewState private var history: [Release] = []
    @ViewState private var selection = ""
    @ViewState private var loading = true
    @ViewState private var error: String?

    private var selected: Release? {
        history.first { $0.id == selection } ?? model.releases[product.id]
    }

    private var olderVersion: Bool {
        guard let installed = model.installed[product.id], let selected else { return false }
        return Versions.isNewer(installed.version, than: selected.version)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(selectVersion ? "Version auswählen" : "Versionshinweise")
                .font(.title2.weight(.semibold))
            SuiteBrand.text(product.name, size: 13).foregroundStyle(.secondary).accessibilityLabel(product.name)
            if loading { ProgressView("Versionen werden geladen …").controlSize(.small) }
            if let error { Label(error, systemImage: "exclamationmark.triangle").font(.callout) }
            if !history.isEmpty {
                Picker("Stabile Version", selection: $selection) {
                    ForEach(history) { release in
                        Text(release.version + (release.id == history.first?.id ? " · neueste Version" : ""))
                            .tag(release.id)
                    }
                }
            }
            if let selected {
                ScrollView {
                    ReleaseNotes(release: selected).frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 125, idealHeight: 220, maxHeight: 295)
                if olderVersion && selectVersion {
                    Label("Ältere Versionen können mit neueren App-Daten inkompatibel sein.", systemImage: "exclamationmark.triangle")
                        .font(.callout)
                }
            } else if !loading {
                Text("Keine öffentlichen stabilen Versionen gefunden.").foregroundStyle(.secondary)
            }
            if let selected, let message = model.installFailures[product.id], selectVersion {
                Label(message, systemImage: "exclamationmark.triangle").font(.callout)
                    .accessibilityLabel("Installation \(selected.version): \(message)")
            }
            HStack {
                if let repo = model.repository(for: product) {
                    Link("Alle Versionen auf GitHub", destination: repo.releasePage)
                }
                Spacer()
                Button("Schließen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                if selectVersion, let selected {
                    installAction(for: selected)
                }
            }
        }
        .padding(22)
        .frame(width: 560)
        .task(id: model.repository(for: product)) { await load() }
    }

    @ViewBuilder private func installAction(for release: Release) -> some View {
        if model.installing.contains(product.id) {
            ProgressView().controlSize(.small)
        } else if let url = model.manualDownload(for: product, version: release.version) {
            Button("DMG im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        } else if let repo = model.repository(for: product), ReleaseService.usableAsset(release, from: repo) != nil {
            Button("Version \(release.version) installieren") {
                Task {
                    await model.performInstall(product, selected: release)
                    if let installed = model.installed[product.id],
                       Versions.areEquivalent(installed.version, release.version),
                       model.installFailures[product.id] == nil,
                       model.manualDownload(for: product, version: release.version) == nil {
                        dismiss()
                    }
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(model.updatingLauncher)
        } else {
            Text("Kein passendes geprüftes DMG").font(.caption).foregroundStyle(.secondary)
        }
    }

    private func load() async {
        loading = true
        error = nil
        history = []
        selection = ""
        defer { loading = false }
        guard let repo = model.repository(for: product) else { return }
        do {
            history = try await ReleaseService.history(repo)
            selection = model.releases[product.id]?.id ?? history.first?.id ?? ""
            if !history.contains(where: { $0.id == selection }) { selection = history.first?.id ?? "" }
        } catch {
            if !Task.isCancelled { self.error = error.localizedDescription }
        }
    }
}

struct ReleaseNotes: View {
    let release: Release

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Neu in \(release.version)").font(.headline)
            if let date = release.publishedAt {
                Text(date, format: .dateTime.day().month().year())
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let notes = release.notes {
                let markdown = try? AttributedString(markdown: notes,
                    options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))
                Text(markdown ?? AttributedString(notes)).textSelection(.enabled)
            } else {
                Text("Zu dieser Version sind keine Hinweise veröffentlicht.").foregroundStyle(.secondary)
            }
        }
    }
}
