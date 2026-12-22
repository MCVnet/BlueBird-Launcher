import AppKit
import CryptoKit
import Foundation

enum LauncherError: LocalizedError {
    case invalidRepository, networkResponse(Int), invalidDownload, checksumMismatch
    case incompatibleImage, invalidSignature, running, destinationOccupied, changedInstallation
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
        case .commandFailed(let details): details
        }
    }
}

enum ReleaseService {
    static func latest(_ repository: Repository) async throws -> Release? {
        var request = URLRequest(url: repository.latestAPI, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("BlueBirdLauncher", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 404 { return nil }
        guard status == 200 else { throw LauncherError.networkResponse(status) }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Release.self, from: data)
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

    static func install(_ asset: Release.Asset, product: Product, replacing installed: InstalledApp?) async throws -> URL {
        let (download, response) = try await URLSession.shared.download(from: asset.browserDownloadUrl)
        defer { try? FileManager.default.removeItem(at: download) }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw LauncherError.networkResponse(status) }
        return try await Task.detached(priority: .userInitiated) {
            try diskInstall(download, digest: asset.digest, product: product, replacing: installed)
        }.value
    }

    private static func diskInstall(
        _ download: URL, digest: String?, product: Product, replacing installed: InstalledApp?
    ) throws -> URL {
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
                return InstalledApp(url)?.id == product.id
            }
        guard candidates.count == 1, let source = candidates.first else { throw LauncherError.incompatibleImage }
        do {
            try run("/usr/bin/codesign", ["--verify", "--deep", "--strict", source.path])
        } catch { throw LauncherError.invalidSignature }

        let applications = files.homeDirectoryForCurrentUser.appending(path: "Applications", directoryHint: .isDirectory)
        let destination = installed?.url ?? applications.appending(path: source.lastPathComponent, directoryHint: .isDirectory)
        let parent = destination.deletingLastPathComponent()
        try files.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appending(path: ".bluebird-\(UUID().uuidString)", directoryHint: .isDirectory)
        try files.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? files.removeItem(at: staging) }

        let prepared = staging.appending(path: source.lastPathComponent, directoryHint: .isDirectory)
        try files.copyItem(at: source, to: prepared)
        let quarantine = "0083;\(String(Int(Date().timeIntervalSince1970), radix: 16));BlueBird Launcher;\(UUID().uuidString)"
        try run("/usr/bin/xattr", ["-w", "com.apple.quarantine", quarantine, prepared.path])
        guard NSRunningApplication.runningApplications(withBundleIdentifier: product.id).isEmpty else {
            throw LauncherError.running
        }
        if let installed {
            guard (try destination.resourceValues(forKeys: [.isSymbolicLinkKey])).isSymbolicLink == false,
                  let current = InstalledApp(destination), current.id == product.id, current.version == installed.version else {
                throw LauncherError.changedInstallation
            }
            _ = try files.replaceItemAt(destination, withItemAt: prepared)
        } else {
            let itemExists = (try? files.attributesOfItem(atPath: destination.path)) != nil
            let linkExists = (try? files.destinationOfSymbolicLink(atPath: destination.path)) != nil
            guard !itemExists, !linkExists else { throw LauncherError.destinationOccupied }
            try files.moveItem(at: prepared, to: destination)
        }
        return destination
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
