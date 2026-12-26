import AppKit
import SwiftUI

struct UpdatesView: View {
    let model: LauncherModel
    let search: String
    let clearSearch: () -> Void
    let showDetails: (Product) -> Void

    private var products: [Product] {
        model.products.filter { product in
            matches(product.name) && (model.hasUpdate(product)
                || model.installing.contains(product.id) && model.installed[product.id] != nil
                || completedVersion(for: product) != nil)
        }
    }

    private func completedVersion(for product: Product) -> String? {
        guard let installed = model.installed[product.id]?.version,
              let completed = model.completedUpdates[product.id],
              Versions.areEquivalent(installed, completed) else { return nil }
        return completed
    }

    private var checkIssues: Bool {
        model.launcherCheckMessage != nil || !model.releaseMessages.isEmpty
    }

    private var showLauncher: Bool {
        matches("BlueBird Launcher")
            && (model.availableLauncherUpdate != nil || model.launcherInstallFailure != nil || model.updatingLauncher)
    }

    private func matches(_ name: String) -> Bool {
        search.isEmpty || name.localizedStandardContains(search)
    }

    var body: some View {
        Group {
            if products.isEmpty && !showLauncher {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if model.refreshing {
                            ProgressView("Updates werden gesucht …").controlSize(.small)
                        } else if checkIssues {
                            Label("Einige Update-Quellen konnten nicht geprüft werden.", systemImage: "exclamationmark.triangle")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        VStack(spacing: 0) {
                            if showLauncher {
                                launcherRow
                                if let release = model.availableLauncherUpdate {
                                    DisclosureGroup("Versionshinweise zu \(release.version)") {
                                        ReleaseNotes(release: release).padding(.top, 8)
                                    }
                                    .padding(.horizontal, 14)
                                    .padding(.bottom, 12)
                                }
                                if !products.isEmpty { Divider() }
                            }
                            ForEach(products) { product in
                                productRow(product)
                                if product.id != products.last?.id { Divider() }
                            }
                        }
                        .background(Color(nsColor: .controlBackgroundColor), in: .rect(cornerRadius: 12))
                        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary) }
                    }
                    .frame(maxWidth: 850, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
    }

    @ViewBuilder private var emptyState: some View {
        if !search.isEmpty {
            ContentUnavailableView {
                Label("Keine Updates gefunden", systemImage: "magnifyingglass")
            } actions: {
                Button("Suche zurücksetzen", action: clearSearch)
            }
        } else if model.refreshing {
            ProgressView("Updates werden gesucht …")
        } else {
            ContentUnavailableView {
                if checkIssues {
                    Label("Update-Prüfung unvollständig", systemImage: "exclamationmark.triangle")
                } else if model.hasCheckedUpdates {
                    Label("Alles auf dem neuesten Stand", systemImage: "checkmark.circle")
                } else {
                    Label("Nach Updates suchen", systemImage: "arrow.down.circle")
                }
            } description: {
                if checkIssues {
                    Text("Mindestens eine GitHub-Quelle konnte nicht geprüft werden.")
                } else if model.hasCheckedUpdates {
                    Text("Für den Launcher und die geprüften Apps sind keine neuen Versionen verfügbar.")
                }
            } actions: {
                Button(checkIssues ? "Erneut versuchen" : "Nach Updates suchen") {
                    Task { await model.checkForUpdates() }
                }
            }
        }
    }

    private var launcherRow: some View {
        let version = model.availableLauncherUpdate?.version
        let download = model.manualLauncherDownload.flatMap { saved in
            saved.version == version && FileManager.default.fileExists(atPath: saved.url.path) ? saved.url : nil
        }
        return UpdateRow(
            name: "BlueBird Launcher", installed: model.launcherVersion, available: version,
            message: download.map { _ in "DMG geprüft. Öffne es zur Installation in „Downloads“." },
            failure: model.launcherInstallFailure, busy: model.updatingLauncher
        ) {
            Image(nsImage: NSApp.applicationIconImage).resizable().scaledToFit()
                .frame(width: 48, height: 48).accessibilityHidden(true)
        } actions: {
            if let download {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([download]) }
            } else if model.canUpdateLauncherHere {
                Button(model.launcherInstallFailure == nil ? "Update laden" : "Erneut versuchen") {
                    Task { await model.updateLauncher() }
                }
                .disabled(!model.installing.isEmpty)
                .help("Lädt und prüft das DMG. Bei direkter Installation startet der Launcher neu.")
            } else if version != nil {
                Link("GitHub-Release", destination: LauncherUpdate.repository.releasePage)
            }
        }
    }

    private func productRow(_ product: Product) -> some View {
        let download = model.manualDownload(for: product)
        let available = model.hasUpdate(product) ? model.releases[product.id]?.version : nil
        let message = switch (download, completedVersion(for: product), available) {
        case (.some, _, _): "DMG geprüft. Öffne es zur Installation in „Downloads“."
        case (_, .some(let version), nil): "Auf Version \(version) aktualisiert."
        default: nil as String?
        }
        return UpdateRow(
            name: product.name, installed: model.installed[product.id]?.versionLabel, available: available,
            message: message, failure: model.installFailures[product.id], busy: model.installing.contains(product.id)
        ) {
            ProductIcon(product: product, installed: model.installed[product.id], size: 48)
        } actions: {
            if let download {
                Button("Im Finder zeigen") { NSWorkspace.shared.activateFileViewerSelecting([download]) }
            } else if available != nil, model.canInstall(product) {
                Button(model.installFailures[product.id] == nil ? "Update laden" : "Erneut versuchen") {
                    Task { await model.performInstall(product) }
                }
                .disabled(model.updatingLauncher)
                .help("Lädt das DMG und prüft, ob die App direkt installiert werden kann.")
            } else if available != nil, let repo = model.repository(for: product) {
                Link("GitHub-Release", destination: repo.releasePage)
            }
            Button { showDetails(product) } label: {
                Image(systemName: "info.circle").frame(width: 28, height: 28)
            }
            .buttonStyle(.borderless)
            .help("App-Details anzeigen")
            .accessibilityLabel("Details zu \(product.name)")
        }
    }
}

private struct UpdateRow<Icon: View, Actions: View>: View {
    let name: String
    let installed: String?
    let available: String?
    let message: String?
    let failure: String?
    let busy: Bool
    @ViewBuilder let icon: () -> Icon
    @ViewBuilder let actions: () -> Actions

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            icon()
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 12) {
                    summary.frame(minWidth: 150, maxWidth: .infinity, alignment: .leading)
                    statusControl.fixedSize(horizontal: true, vertical: false)
                }
                VStack(alignment: .leading, spacing: 8) {
                    summary
                    statusControl
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 4) {
            SuiteBrand.text(name, size: 13).font(.headline).accessibilityLabel(name)
            if let installed, let available {
                Text("Installiert \(installed) · Verfügbar \(available)")
                    .font(.callout.monospacedDigit()).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let installed {
                Text("Version \(installed)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let message {
                Text(message).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder private var statusControl: some View {
        if busy {
            ProgressView("Wird geladen und geprüft …").controlSize(.small)
        } else {
            HStack(spacing: 6, content: actions)
        }
    }
}
