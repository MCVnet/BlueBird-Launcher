import SwiftUI

struct AppRemovalSheet: View {
    let model: LauncherModel
    let plan: AppRemoval
    @Environment(\.dismiss) private var dismiss
    @ViewState private var includeData = true
    @ViewState private var includeCredentials = false
    @ViewState private var removing = false
    @ViewState private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SuiteBrand.text("\(plan.app.name) deinstallieren?", size: 20)
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("Der Launcher beendet die App bei Bedarf und verschiebt die aufgeführten Dateien in den Papierkorb.")
                .foregroundStyle(.secondary)
            Toggle("Lokale App-Daten ebenfalls entfernen", isOn: $includeData)
            if includeData && plan.hasSyncCredentials {
                Toggle("Gespeicherte SMTP-Zugangsdaten und MCP-Token endgültig löschen", isOn: $includeCredentials)
            }
            List {
                item(plan.bundle)
                if includeData {
                    ForEach(plan.data) { item($0) }
                    ForEach(plan.unavailable, id: \.self) { url in
                        Label(url.path, systemImage: "exclamationmark.triangle")
                            .font(.caption)
                            .help("Dieser Pfad konnte nicht geprüft werden und wird übersprungen.")
                    }
                }
            }
            .frame(minHeight: 116, idealHeight: 210, maxHeight: 290)
            if includeData {
                Text("Dateien außerhalb der aufgeführten Pfade bleiben erhalten, etwa Sync-Ordner, Exporte und gemeinsam genutzte Cloud-Daten.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let failure {
                Label(failure, systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .textSelection(.enabled)
            }
            HStack {
                if removing { ProgressView().controlSize(.small) }
                Spacer()
                Button(failure == nil ? "Abbrechen" : "Schließen") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Deinstallieren", role: .destructive, action: remove)
                    .disabled(failure != nil)
            }
        }
        .padding(20)
        .frame(width: 520)
        .disabled(removing)
        .interactiveDismissDisabled(removing)
    }

    private func item(_ item: AppRemoval.Item) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.label)
            Text(item.url.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
        }
        .padding(.vertical, 2)
    }

    private func remove() {
        removing = true
        Task {
            defer { removing = false }
            do {
                try await model.performRemoval(plan, includeData: includeData, includeCredentials: includeCredentials)
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
