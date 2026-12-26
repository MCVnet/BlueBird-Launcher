import AppKit
import Security

struct AppRemoval: Identifiable {
    struct Item: Identifiable {
        let url: URL
        let label: String
        fileprivate let device: UInt64
        fileprivate let inode: UInt64

        var id: URL { url }

        fileprivate init(_ url: URL, label: String, files: FileManager) throws {
            let attributes = try files.attributesOfItem(atPath: url.path)
            guard url.resolvingSymlinksInPath().path == url.path,
                  let type = attributes[.type] as? FileAttributeType,
                  type == .typeDirectory || type == .typeRegular,
                  let device = attributes[.systemNumber] as? NSNumber,
                  let inode = attributes[.systemFileNumber] as? NSNumber else {
                throw Failure.unsafeItem(url)
            }
            self.url = url
            self.label = label
            self.device = device.uint64Value
            self.inode = inode.uint64Value
        }

        fileprivate func verify(using files: FileManager) throws {
            guard let current = try? Item(url, label: label, files: files),
                  current.device == device, current.inode == inode else {
                throw Failure.changed(url)
            }
        }
    }

    let app: InstalledApp
    let bundle: Item
    let data: [Item]
    let unavailable: [URL]
    private let runningQuery: @MainActor () -> Bool

    var id: URL { bundle.url }
    var hasSyncCredentials: Bool { app.id == Product.syncID }

    static func plan(
        for app: InstalledApp,
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        isRunning: @escaping @MainActor (String) -> Bool = { id in
            NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
        }
    ) throws -> Self {
        let files = FileManager.default
        let url = app.url.standardizedFileURL
        let volume = try url.resourceValues(forKeys: [.volumeIsLocalKey, .volumeIsReadOnlyKey])
        guard app.id != LauncherUpdate.bundleID, safeIdentifier(app.id),
              volume.volumeIsLocal == true, volume.volumeIsReadOnly == false,
              !url.deletingLastPathComponent().pathComponents.contains(where: {
                  $0.lowercased().hasSuffix(".app") || $0 == "AppTranslocation" || $0 == ".Trash"
              }),
              !["/System/", "/usr/", "/bin/", "/sbin/"].contains(where: { url.path.hasPrefix($0) }),
              InstalledApp(url)?.id == app.id else { throw Failure.unsafeItem(url) }
        let bundle = try Item(url, label: "Programm", files: files)

        let library = home.resolvingSymlinksInPath().appending(path: "Library")
        var locations: [(String, String)] = [
            ("Preferences/\(app.id).plist", "Einstellungen"),
            ("Application Support/\(app.id)", "App-Daten"),
            ("Caches/\(app.id)", "Cache"),
            ("Containers/\(app.id)", "App-Container"),
            ("Application Scripts/\(app.id)", "App-Skripte"),
            ("Saved Application State/\(app.id).savedState", "Fensterzustand"),
            ("Logs/\(app.id)", "Protokolle"),
            ("WebKit/\(app.id)", "WebKit-Daten"),
            ("HTTPStorages/\(app.id)", "HTTP-Speicher"),
            ("HTTPStorages/\(app.id).binarycookies", "HTTP-Cookies"),
            ("Cookies/\(app.id).binarycookies", "Cookies")
        ]
        switch app.id {
        case Product.folderID:
            locations.append(("Application Support/Bluebird Folder", "Verlauf und Cloud-Konfiguration"))
        case Product.lastcallID:
            locations.append(("Application Support/BlueBird Lastcall", "Sicherungen vorheriger App-Versionen"))
        case Product.warbleID:
            locations.append(("Application Support/BlueBird Warble", "Modelle, Verlauf und Aufnahmen"))
        case Product.typeAndSpeakID:
            locations.append(("Application Support/Bluebird Type & Speak", "Modelle, Verlauf und Schreibstile"))
        default:
            break
        }

        var data: [Item] = []
        var unavailable: [URL] = []
        let byHost = library.appending(path: "Preferences/ByHost")
        if byHost.resolvingSymlinksInPath().path == byHost.path {
            do {
                for name in try files.contentsOfDirectory(atPath: byHost.path)
                    where isHostPreference(name, for: app.id) {
                    locations.append(("Preferences/ByHost/\(name)", "Gerätespezifische Einstellungen"))
                }
            } catch where isMissing(error) {
                // No per-host preferences have been written.
            } catch { unavailable.append(byHost) }
        } else {
            unavailable.append(byHost)
        }
        for (path, label) in locations {
            let item = library.appending(path: path)
            do {
                data.append(try Item(item, label: label, files: files))
            } catch where isMissing(error) {
                continue
            } catch {
                unavailable.append(item)
            }
        }
        return Self(app: app, bundle: bundle, data: data, unavailable: unavailable,
                    runningQuery: { isRunning(app.id) })
    }

    @MainActor var isRunning: Bool { runningQuery() }

    @MainActor func remove(
        includeData: Bool,
        includeCredentials: Bool,
        trash: (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }
    ) throws {
        let files = FileManager.default
        let selection = (includeData ? data : []) + [bundle]
        guard !isRunning else { throw LauncherError.running }
        guard InstalledApp(bundle.url)?.id == app.id else { throw Failure.changed(bundle.url) }
        for item in selection { try item.verify(using: files) }

        if includeData && includeCredentials && hasSyncCredentials {
            // These dedicated services are owned solely by BlueBird Sync. Never read or log secret values.
            try removeCredential(service: app.id + ".smtp")
            try removeCredential(service: app.id + ".mcp-http", account: "loopback-server")
        }

        for (index, item) in selection.enumerated() {
            do {
                guard !isRunning else { throw LauncherError.running }
                try item.verify(using: files)
                try trash(item.url)
            } catch {
                throw Failure.partial(index, selection.count, item.url, error.localizedDescription)
            }
        }
    }

    private static func safeIdentifier(_ id: String) -> Bool {
        id.wholeMatch(of: /[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/) != nil
    }

    private static func isHostPreference(_ name: String, for id: String) -> Bool {
        let prefix = id + "."
        guard name.hasPrefix(prefix), name.hasSuffix(".plist") else { return false }
        return UUID(uuidString: String(name.dropFirst(prefix.count).dropLast(6))) != nil
    }

    private static func isMissing(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == NSCocoaErrorDomain
            && [NSFileNoSuchFileError, NSFileReadNoSuchFileError].contains(error.code)
    }

    private func removeCredential(service: String, account: String? = nil) throws {
        var query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: service]
        if let account { query[kSecAttrAccount as String] = account }
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw Failure.keychain(service, status)
        }
    }

    private enum Failure: LocalizedError {
        case unsafeItem(URL), changed(URL), partial(Int, Int, URL, String), keychain(String, OSStatus)

        var errorDescription: String? {
            switch self {
            case .unsafeItem(let url):
                "Dieser Speicherort kann nicht sicher deinstalliert werden: \(url.path)"
            case .changed(let url):
                "Der Eintrag wurde seit der Prüfung verändert. Öffne die Deinstallation erneut.\n\(url.path)"
            case .partial(let completed, let total, let url, let message):
                "\(completed) von \(total) Einträgen wurden in den Papierkorb gelegt.\n\(url.path)\n\(message)"
            case .keychain(let service, let status):
                "Der Schlüsselbund konnte „\(service)“ nicht entfernen (\(status)). Die App-Dateien wurden noch nicht verschoben."
            }
        }
    }
}
