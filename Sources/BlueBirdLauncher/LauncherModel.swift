import AppKit
import Observation
import UniformTypeIdentifiers
import UserNotifications

@MainActor
@Observable
final class LauncherModel {
    private struct Preferences: Codable {
        var products: [Product] = []
        var paths: [String: String] = [:]
        var repositories: [String: String] = [:]
        var notified: [String: String] = [:]
    }

    private let defaults: UserDefaults
    private var preferences: Preferences
    private(set) var installed: [String: InstalledApp] = [:]
    private(set) var releases: [String: Release] = [:]
    private(set) var releaseMessages: [String: String] = [:]
    @ObservationIgnored private var updateTask: Task<Void, Never>?
    private(set) var installing = Set<String>()
    private(set) var refreshing = false
    private(set) var hasCheckedUpdates = false
    private(set) var installFailures: [String: String] = [:]
    var pendingRemoval: AppRemoval?
    private(set) var completedUpdates: [String: String] = [:]
    private(set) var launcherInstallFailure: String?
    var section: LibrarySection = .catalog
    private(set) var launcherRelease: Release?
    private(set) var launcherCheckMessage: String?
    private(set) var updatingLauncher = false
    private var manualProductDownloads: [String: (version: String, url: URL)] = [:]
    private(set) var manualLauncherDownload: (version: String, url: URL)?
    var error: String?

    var launcherVersion: String { LauncherUpdate.installed?.versionLabel ?? "Unbekannt" }

    var availableLauncherUpdate: Release? {
        guard let launcherRelease, Versions.isNewer(launcherRelease.version, than: launcherVersion) else { return nil }
        return launcherRelease
    }

    var canUpdateLauncherHere: Bool {
        guard let release = availableLauncherUpdate, let current = LauncherUpdate.installed else { return false }
        return LauncherUpdate.canReplace(current.url) && ReleaseService.usableAsset(release, from: LauncherUpdate.repository) != nil
    }

    init() {
        let defaults = UserDefaults.standard
        self.defaults = defaults
        if let data = defaults.data(forKey: "library"),
           let saved = try? JSONDecoder().decode(Preferences.self, from: data) {
            preferences = saved
        } else {
            preferences = Preferences()
        }
        let arguments = CommandLine.arguments
        if let index = arguments.firstIndex(of: LauncherUpdate.errorArgument), arguments.indices.contains(index + 1) {
            launcherInstallFailure = arguments[index + 1]
            section = .updates
        }
        scan()
        configureAutomaticUpdates(defaults.object(forKey: "automaticUpdates") as? Bool ?? true)
    }

    var products: [Product] { Product.catalog(adding: preferences.products) }

    func repository(for product: Product) -> Repository? {
        Product.releaseSource(for: product.id, overrides: preferences.repositories)
    }

    func hasUpdate(_ product: Product) -> Bool {
        guard let installed = installed[product.id], let release = releases[product.id] else { return false }
        return Versions.isNewer(release.version, than: installed.version)
    }

    func manualDownload(for product: Product) -> URL? {
        guard let download = manualProductDownloads[product.id],
              download.version == releases[product.id]?.version,
              installed[product.id] == nil || hasUpdate(product),
              FileManager.default.fileExists(atPath: download.url.path) else { return nil }
        return download.url
    }

    func canInstall(_ product: Product) -> Bool {
        guard let repo = repository(for: product), let release = releases[product.id] else { return false }
        return ReleaseService.usableAsset(release, from: repo) != nil
    }

    func scan() {
        let workspace = NSWorkspace.shared
        let locations = [
            FileManager.default.homeDirectoryForCurrentUser.appending(path: "Applications"),
            URL(fileURLWithPath: "/Applications", isDirectory: true)
        ]
        for product in products {
            let saved = preferences.paths[product.id].map { URL(fileURLWithPath: $0) }
            let suggested = locations.map { $0.appending(path: "\(product.name).app") }
            let registered = workspace.urlForApplication(withBundleIdentifier: product.id)
            var candidates = [saved].compactMap { $0 }
            let directory = Bundle.main.bundleURL.deletingLastPathComponent()
            if product.id == Product.warbleID,
               directory.lastPathComponent == "dist",
               directory.deletingLastPathComponent().lastPathComponent == "BlueBird-Launcher" {
                let root = directory.deletingLastPathComponent().deletingLastPathComponent()
                candidates.append(root.appending(path: "BlueBirdWarble/dist/BlueBird Warble.app"))
            }
            candidates += [registered].compactMap { $0 } + suggested
            installed[product.id] = candidates.lazy.compactMap(InstalledApp.init)
                .first { $0.id == product.id }
        }
    }

    func link(_ app: InstalledApp) {
        guard app.id != Bundle.main.bundleIdentifier else { return }
        if !products.contains(where: { $0.id == app.id }) {
            preferences.products.append(Product(id: app.id, name: app.name,
                                                 description: app.summary ?? "Manuell hinzugefügte macOS-App.",
                                                 symbol: "app.fill"))
        }
        preferences.paths[app.id] = app.url.path
        save()
        scan()
    }

    func chooseApp(for product: Product? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.prompt = "Hinzufügen"
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        guard let app = InstalledApp(url), app.id != Bundle.main.bundleIdentifier,
              product == nil || product?.id == app.id else {
            error = "Die gewählte App passt nicht zu diesem Eintrag."
            return
        }
        link(app)
    }

    func setDescription(_ description: String, for product: Product) {
        guard let index = preferences.products.firstIndex(where: { $0.id == product.id }) else { return }
        let text = description.trimmingCharacters(in: .whitespacesAndNewlines)
        preferences.products[index] = Product(id: product.id, name: product.name,
                                               description: text.isEmpty ? "Manuell hinzugefügte macOS-App." : text,
                                               symbol: product.symbol)
        save()
    }

    func forget(_ product: Product) {
        guard !installing.contains(product.id) else { return }
        preferences.products.removeAll { $0.id == product.id }
        preferences.paths[product.id] = nil
        preferences.repositories[product.id] = nil
        preferences.notified[product.id] = nil
        installed[product.id] = nil
        releases[product.id] = nil
        releaseMessages[product.id] = nil
        manualProductDownloads[product.id] = nil
        installFailures[product.id] = nil
        completedUpdates[product.id] = nil
        save()
        scan()
    }

    func requestRemoval(_ product: Product) {
        guard !updatingLauncher, !installing.contains(product.id), let app = installed[product.id] else { return }
        do {
            pendingRemoval = try AppRemoval.plan(for: app)
        } catch {
            self.error = error.localizedDescription
        }
    }

    func performRemoval(_ plan: AppRemoval, includeData: Bool, includeCredentials: Bool) async throws {
        let id = plan.app.id
        guard !updatingLauncher, !installing.contains(id),
              installed[id]?.url.standardizedFileURL == plan.bundle.url else {
            throw LauncherError.changedInstallation
        }
        installing.insert(id)
        defer {
            installing.remove(id)
            scan()
        }

        for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) where !app.isTerminated {
            guard app.terminate() else { throw LauncherError.running }
        }
        for _ in 0..<50 {
            guard plan.isRunning else { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        try plan.remove(includeData: includeData, includeCredentials: includeCredentials)

        preferences.paths[id] = nil
        preferences.notified[id] = nil
        installFailures[id] = nil
        completedUpdates[id] = nil
        manualProductDownloads[id] = nil
        save()
        pendingRemoval = nil
        if includeData && !plan.unavailable.isEmpty {
            error = "Die App wurde deinstalliert. Diese Pfade konnten nicht geprüft oder entfernt werden:\n"
                + plan.unavailable.map(\.path).joined(separator: "\n")
        }
    }

    func setRepository(_ input: String, for product: Product) throws {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let repo = Repository(value)
        guard value.isEmpty || repo != nil else { throw LauncherError.invalidRepository }
        preferences.repositories[product.id] = repo?.description ?? ""
        preferences.notified[product.id] = nil
        releases[product.id] = nil
        releaseMessages[product.id] = nil
        manualProductDownloads[product.id] = nil
        installFailures[product.id] = nil
        completedUpdates[product.id] = nil
        save()
    }

    func openUpdates() {
        section = .updates
    }

    func checkForUpdates() async {
        openUpdates()
        await refresh()
    }

    func refresh() async {
        scan()
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        await checkLauncherRelease()
        let sources = products.compactMap { product in repository(for: product).map { (product.id, $0) } }
        for (id, repo) in sources {
            if Task.isCancelled { return }
            await fetchRelease(for: id, from: repo)
        }
        guard !Task.isCancelled else { return }
        hasCheckedUpdates = true
        if defaults.bool(forKey: "notifyUpdates") { await notify() }
    }

    private func checkLauncherRelease() async {
        do {
            let release = try await ReleaseService.latest(LauncherUpdate.repository)
            guard !Task.isCancelled else { return }
            launcherRelease = release
            launcherCheckMessage = release == nil ? "Kein Launcher-Release auf GitHub gefunden." : nil
        } catch {
            guard !Task.isCancelled else { return }
            launcherCheckMessage = error.localizedDescription
        }
    }

    func updateLauncher() async {
        guard !updatingLauncher, installing.isEmpty, let current = LauncherUpdate.installed,
              let release = availableLauncherUpdate,
              let asset = ReleaseService.usableAsset(release, from: LauncherUpdate.repository) else { return }
        launcherInstallFailure = nil
        updatingLauncher = true
        defer { updatingLauncher = false }
        do {
            let prepared = try await LauncherUpdate.prepare(release, replacing: current)
            do {
                let manual = await Task.detached(priority: .userInitiated) { LauncherUpdate.requiresManualInstall(prepared) }.value
                if manual {
                    let url = try ReleaseService.saveDiskImage(prepared, named: asset.name)
                    prepared.discard()
                    manualLauncherDownload = (release.version, url)
                } else {
                    try LauncherUpdate.restart(with: prepared, replacing: current, version: release.version)
                }
            } catch {
                prepared.discard()
                throw error
            }
        } catch {
            launcherInstallFailure = error.localizedDescription
        }
    }

    func configureAutomaticUpdates(_ enabled: Bool) {
        updateTask?.cancel()
        updateTask = nil
        guard enabled else { return }
        updateTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                do { try await Task.sleep(for: .seconds(3600)) } catch { return }
            }
        }
    }

    func refreshRelease(for product: Product) async {
        guard let repo = repository(for: product) else { return }
        await fetchRelease(for: product.id, from: repo)
    }

    private func fetchRelease(for id: String, from repo: Repository) async {
        do {
            let release = try await ReleaseService.latest(repo)
            guard !Task.isCancelled, Product.releaseSource(for: id, overrides: preferences.repositories) == repo else { return }
            releases[id] = release
            releaseMessages[id] = release == nil ? "Kein öffentliches Release gefunden." : nil
        } catch {
            guard !Task.isCancelled, Product.releaseSource(for: id, overrides: preferences.repositories) == repo else { return }
            releaseMessages[id] = error.localizedDescription
        }
    }

    func performInstall(_ product: Product) async {
        guard !updatingLauncher, !installing.contains(product.id), let repo = repository(for: product),
              let release = releases[product.id],
              installed[product.id] == nil || hasUpdate(product),
              let asset = ReleaseService.usableAsset(release, from: repo) else { return }
        let isUpdate = installed[product.id] != nil
        installFailures[product.id] = nil
        completedUpdates[product.id] = nil
        installing.insert(product.id)
        defer { installing.remove(product.id) }
        do {
            let result = try await ReleaseService.install(
                asset, releaseVersion: release.version, product: product, replacing: installed[product.id]
            )
            switch result {
            case .installed(let url):
                preferences.paths[product.id] = url.path
                manualProductDownloads[product.id] = nil
                if isUpdate { completedUpdates[product.id] = release.version }
                save()
                scan()
            case .manualDownload(let url):
                manualProductDownloads[product.id] = (release.version, url)
            }
        } catch {
            installFailures[product.id] = error.localizedDescription
        }
    }

    func open(_ product: Product) {
        guard let app = installed[product.id] else { return }
        NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard let message = error?.localizedDescription else { return }
            Task { @MainActor in self.error = message }
        }
    }

    func requestNotifications() async {
        let allowed = (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
        if !allowed {
            defaults.set(false, forKey: "notifyUpdates")
            error = "Erlaube Mitteilungen für BlueBird Launcher in den Systemeinstellungen."
        }
    }

    private func notify() async {
        let center = UNUserNotificationCenter.current()
        var updates = products.compactMap { product -> (String, String, String)? in
            guard hasUpdate(product), let release = releases[product.id] else { return nil }
            return (product.id, product.name, release.version)
        }
        if let release = availableLauncherUpdate {
            updates.append((LauncherUpdate.bundleID, "BlueBird Launcher", release.version))
        }
        for (id, name, version) in updates where preferences.notified[id] != version {
            let content = UNMutableNotificationContent()
            content.title = "Update für \(name)"
            content.body = "Version \(version) ist verfügbar."
            let request = UNNotificationRequest(identifier: id, content: content, trigger: nil)
            do {
                try await center.add(request)
                preferences.notified[id] = version
                save()
            } catch {
                continue
            }
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(preferences) { defaults.set(data, forKey: "library") }
    }
}
