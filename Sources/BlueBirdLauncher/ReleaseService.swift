import AppKit
import CryptoKit
import Foundation
import Security

enum LauncherError: LocalizedError {
    case invalidRepository, networkResponse(Int), invalidDownload, checksumMismatch
    case incompatibleImage, invalidSignature, running, destinationOccupied, changedInstallation
    case releaseVersionMismatch, signingTeamChanged, invalidInstallDirectory
    case commandFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidRepository: "Gib ein öffentliches GitHub-Repository als «Konto/Name» oder HTTPS-Adresse an."
        case .networkResponse(let status): "GitHub hat die Anfrage mit HTTP \(status) beantwortet."
        case .invalidDownload: "Für dieses Release fehlt ein eindeutiges macOS-Installationsimage mit SHA-256-Prüfsumme."
        case .checksumMismatch: "Die Prüfsumme des Downloads stimmt nicht mit GitHub überein."
        case .incompatibleImage: "Das Installationsimage enthält keine eindeutige App mit der erwarteten Bundle-ID."
        case .invalidSignature: "Die App im Installationsimage hat keine gültige Codesignatur."
        case .running: "Beende die App vor der Installation oder Aktualisierung."
        case .destinationOccupied: "Am Installationsort liegt bereits eine andere Datei oder App."
        case .changedInstallation: "Die installierte App hat sich geändert. Aktualisiere die Übersicht und versuche es erneut."
        case .releaseVersionMismatch: "Die App-Version im DMG passt nicht zum Release oder ist nicht neuer als die installierte Version."
        case .signingTeamChanged: "Die Signatur gehört zu einem anderen Entwicklerteam als die installierte App."
        case .invalidInstallDirectory: "Wähle einen beschreibbaren Ordner auf einem lokalen Volume außerhalb anderer Apps."
        case .commandFailed(let details): details
        }
    }
}

struct PreparedRelease: Sendable {
    let directory: URL
    let app: URL

    var diskImage: URL { directory.appending(path: "release.dmg") }

    func discard() { try? FileManager.default.removeItem(at: directory) }
}

enum InstallationResult: Sendable {
    case installed(URL)
    case manualDownload(URL)
}

enum ReleaseService {
    static func latest(_ repository: Repository) async throws -> Release? {
        try await fetch(Release.self, at: repository.latestAPI)
    }

    static func history(_ repository: Repository) async throws -> [Release] {
        var releases: [Release] = []
        var page = 1
        while true {
            let url = repository.historyAPI.appending(queryItems: [URLQueryItem(name: "page", value: String(page))])
            let batch = try await fetch([Release].self, at: url) ?? []
            releases += batch
            guard batch.count == 100 else { break }
            page += 1
        }
        return releases.filter(\.stable).sorted { Versions.isNewer($0.version, than: $1.version) }
    }

    private static func fetch<Value: Decodable>(_ type: Value.Type, at url: URL) async throws -> Value? {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("BlueBirdLauncher", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw LauncherError.networkResponse(status) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(type, from: data)
    }

    static var architecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        var arm64: Int32 = 0
        var size = MemoryLayout.size(ofValue: arm64)
        if sysctlbyname("hw.optional.arm64", &arm64, &size, nil, 0) == 0, arm64 == 1 { return "arm64" }
        return "x86_64"
        #endif
    }

    static func usableAsset(_ release: Release, from repository: Repository) -> Release.Asset? {
        guard let asset = release.diskImage(for: architecture),
              let digest = asset.digest?.lowercased(),
              digest.wholeMatch(of: /sha256:[0-9a-f]{64}/) != nil,
              asset.browserDownloadUrl.scheme == "https",
              asset.browserDownloadUrl.host == "github.com",
              asset.browserDownloadUrl.path.lowercased().hasPrefix("/\(repository.description.lowercased())/releases/download/") else {
            return nil
        }
        return asset
    }

    static func install(
        _ asset: Release.Asset, releaseVersion: String, product: Product, replacing installed: InstalledApp?,
        directory: URL? = nil, explicitlySelected: Bool = false
    ) async throws -> InstallationResult {
        let files = FileManager.default
        let applications = files.homeDirectoryForCurrentUser.appending(path: "Applications", directoryHint: .isDirectory)
        let parent = installed?.url.deletingLastPathComponent() ?? directory ?? applications
        if installed == nil, let directory { try validateInstallDirectory(directory) }
        let canWrite = files.isWritableFile(atPath: parent.path)
            || (installed == nil && !files.fileExists(atPath: parent.path))
        let prepared = try await prepare(asset, bundleID: product.id,
                                         in: canWrite ? parent : files.temporaryDirectory, keepDiskImage: true)
        defer { prepared.discard() }

        guard let candidate = InstalledApp(prepared.app) else { throw LauncherError.incompatibleImage }
        try verifyVersion(candidate.version, releaseVersion: releaseVersion, installedVersion: installed?.version,
                          explicitlySelected: explicitlySelected)
        if let installed {
            try verifySigningContinuity(from: installed.url, to: prepared.app)
        }
        let direct = await Task.detached(priority: .userInitiated) { canInstallDirectly(prepared.app) }.value
        if !canWrite || !direct {
            return .manualDownload(try saveDiskImage(prepared, named: asset.name))
        }

        let destination = installed?.url ?? parent.appending(path: prepared.app.lastPathComponent, directoryHint: .isDirectory)
        guard NSRunningApplication.runningApplications(withBundleIdentifier: product.id).isEmpty else {
            throw LauncherError.running
        }
        if let installed {
            guard (try destination.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink == false,
                  let current = InstalledApp(destination), current.id == product.id, current.version == installed.version else {
                throw LauncherError.changedInstallation
            }
            _ = try files.replaceItemAt(destination, withItemAt: prepared.app, options: .usingNewMetadataOnly)
        } else {
            let itemExists = (try? files.attributesOfItem(atPath: destination.path)) != nil
            let linkExists = (try? files.destinationOfSymbolicLink(atPath: destination.path)) != nil
            guard !itemExists, !linkExists else { throw LauncherError.destinationOccupied }
            try files.moveItem(at: prepared.app, to: destination)
        }
        return .installed(destination)
    }

    static func verifyVersion(
        _ candidate: String, releaseVersion: String, installedVersion: String?, explicitlySelected: Bool = false
    ) throws {
        guard Versions.areEquivalent(candidate, releaseVersion),
              explicitlySelected || (installedVersion.map({ Versions.isNewer(candidate, than: $0) }) ?? true) else {
            throw LauncherError.releaseVersionMismatch
        }
    }

    static func validateInstallDirectory(_ directory: URL) throws {
        let values = try? directory.resourceValues(forKeys: [.isDirectoryKey, .volumeIsLocalKey, .volumeIsReadOnlyKey])
        guard directory.isFileURL, values?.isDirectory == true, values?.volumeIsLocal == true,
              values?.volumeIsReadOnly == false,
              !directory.pathComponents.contains(where: {
                  $0.lowercased().hasSuffix(".app") || [".trash", ".trashes", "apptranslocation"].contains($0.lowercased())
              }),
              FileManager.default.isWritableFile(atPath: directory.path) else {
            throw LauncherError.invalidInstallDirectory
        }
    }

    static func saveDiskImage(_ prepared: PreparedRelease, named filename: String) throws -> URL {
        let files = FileManager.default
        let downloads = try files.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let name = filename.wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9_.-]*[.][dD][mM][gG]/) != nil
            ? filename : "BlueBird-Update.dmg"
        let suggested = downloads.appending(path: name)
        do {
            try files.moveItem(at: prepared.diskImage, to: suggested)
            return suggested
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            let stem = suggested.deletingPathExtension().lastPathComponent
            let alternative = downloads.appending(path: "\(stem)-\(UUID().uuidString.prefix(8)).dmg")
            try files.moveItem(at: prepared.diskImage, to: alternative)
            return alternative
        }
    }

    static func canInstallDirectly(_ app: URL) -> Bool {
        guard signingTeam(of: app) != nil else { return false }
        do {
            try run("/usr/bin/syspolicy_check", ["distribution", app.path])
            return true
        } catch { return false }
    }

    static func verifySigningContinuity(from current: URL, to candidate: URL) throws {
        if let team = signingTeam(of: current), signingTeam(of: candidate) != team {
            throw LauncherError.signingTeamChanged
        }
    }

    static func signingTeam(of app: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var values: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &values) == errSecSuccess,
              let info = values as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }

    static func prepare(
        _ asset: Release.Asset, bundleID: String, in parent: URL, keepDiskImage: Bool = false
    ) async throws -> PreparedRelease {
        let (download, response) = try await URLSession.shared.download(from: asset.browserDownloadUrl)
        defer { try? FileManager.default.removeItem(at: download) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LauncherError.networkResponse(status) }
        return try await Task.detached(priority: .userInitiated) {
            try prepareDiskImage(download, digest: asset.digest, bundleID: bundleID, in: parent, keepDiskImage: keepDiskImage)
        }.value
    }

    private static func prepareDiskImage(
        _ download: URL, digest: String?, bundleID: String, in parent: URL, keepDiskImage: Bool
    ) throws -> PreparedRelease {
        let files = FileManager.default
        let workspace = files.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try files.createDirectory(at: workspace, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: workspace) }

        let image = workspace.appending(path: "release.dmg")
        try files.moveItem(at: download, to: image)
        let file = try FileHandle(forReadingFrom: image)
        defer { try? file.close() }
        var hash = SHA256()
        while let chunk = try file.read(upToCount: 1024 * 1024), !chunk.isEmpty { hash.update(data: chunk) }
        let actual = hash.finalize().map { String(format: "%02x", $0) }.joined()
        guard digest?.lowercased() == "sha256:\(actual)" else { throw LauncherError.checksumMismatch }

        let mount = workspace.appending(path: "volume")
        try run("/usr/bin/hdiutil", ["attach", image.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", mount.path])
        defer {
            do {
                try run("/usr/bin/hdiutil", ["detach", mount.path])
            } catch {
                try? run("/usr/bin/hdiutil", ["detach", mount.path, "-force"])
            }
        }

        let candidates = try files.contentsOfDirectory(at: mount, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])
            .filter { url in
                guard let values = try? url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                      values.isDirectory == true, values.isSymbolicLink == false else { return false }
                return InstalledApp(url)?.id == bundleID
            }
        guard candidates.count == 1, let source = candidates.first else { throw LauncherError.incompatibleImage }
        try verifySignature(at: source)
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appending(path: ".bluebird-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])

        let prepared = PreparedRelease(directory: staging, app: staging.appending(path: source.lastPathComponent))
        do {
            try files.copyItem(at: source, to: prepared.app)
            try quarantine(prepared.app)
            if keepDiskImage {
                try files.copyItem(at: image, to: prepared.diskImage)
                try quarantine(prepared.diskImage)
            }
            return prepared
        } catch {
            try? files.removeItem(at: staging)
            throw error
        }
    }

    private static func quarantine(_ url: URL) throws {
        let value = "0083;\(String(Int(Date().timeIntervalSince1970), radix: 16));BlueBird Launcher;\(UUID().uuidString)"
        try run("/usr/bin/xattr", ["-w", "com.apple.quarantine", value, url.path])
    }

    static func verifySignature(at app: URL) throws {
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", app.path])
        } catch { throw LauncherError.invalidSignature }
    }

    private static func run(_ executable: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        process.standardError = errors
        try process.run()
        let output = errors.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let details = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw LauncherError.commandFailed(details.isEmpty ? "Installation fehlgeschlagen (\(process.terminationStatus))." : details)
        }
    }
}
