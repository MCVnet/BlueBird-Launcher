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
    var error: String?

    init() {
        let defaults = UserDefaults.standard
        self.defaults = defaults
        if let data = defaults.data(forKey: "library"),
           let saved = try? JSONDecoder().decode(Preferences.self, from: data) {
            preferences = saved
        } else {
            preferences = Preferences()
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
                                                 description: "Manuell hinzugefügte macOS-App.", symbol: "app.fill"))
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

    func forget(_ product: Product) {
        guard !installing.contains(product.id) else { return }
        preferences.products.removeAll { $0.id == product.id }
        preferences.paths[product.id] = nil
        preferences.repositories[product.id] = nil
        preferences.notified[product.id] = nil
        installed[product.id] = nil
        releases[product.id] = nil
        releaseMessages[product.id] = nil
        save()
        scan()
    }

    func setRepository(_ input: String, for product: Product) throws {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let repo = Repository(value)
        guard value.isEmpty || repo != nil else { throw LauncherError.invalidRepository }
        preferences.repositories[product.id] = repo?.description ?? ""
        preferences.notified[product.id] = nil
        releases[product.id] = nil
        releaseMessages[product.id] = nil
        save()
    }

    func refresh() async {
        scan()
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let sources = products.compactMap { product in repository(for: product).map { (product.id, $0) } }
        for (id, repo) in sources {
            if Task.isCancelled { return }
            await fetchRelease(for: id, from: repo)
        }
        if defaults.bool(forKey: "notifyUpdates") { await notify() }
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
        guard !installing.contains(product.id), let repo = repository(for: product),
              let release = releases[product.id],
              let asset = ReleaseService.usableAsset(release, from: repo) else { return }
        installing.insert(product.id)
        defer { installing.remove(product.id) }
        do {
            let url = try await ReleaseService.install(asset, product: product, replacing: installed[product.id])
            preferences.paths[product.id] = url.path
            save()
            scan()
        } catch {
            self.error = error.localizedDescription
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
        for product in products where hasUpdate(product) {
            guard let release = releases[product.id], preferences.notified[product.id] != release.version else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Update für \(product.name)"
            content.body = "Version \(release.version) ist verfügbar."
            let request = UNNotificationRequest(identifier: product.id, content: content, trigger: nil)
            do {
                try await center.add(request)
                preferences.notified[product.id] = release.version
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
