import AppKit
import Foundation

struct Product: Identifiable, Codable, Equatable, Sendable {
    let id: String
    let name: String
    let description: String
    let symbol: String

    static let folderID = "local.bluebird.folder"
    static let syncID = "net.mcvnet.bluebird.sync"
    static let lastcallID = "net.mcvnet.bluebird.lastcall"
    static let warbleID = "de.mcvnet.BlueBirdWarble"
    static let typeAndSpeakID = "de.mcvnet.bluebird.typeandspeak"
    static let launcher = Product(
        id: LauncherUpdate.bundleID, name: "BlueBird Launcher",
        description: "Die BlueBird-Apps zentral installieren, öffnen und verwalten.", symbol: "square.grid.2x2"
    )

    static func releaseSource(for id: String, overrides: [String: String]) -> Repository? {
        if let configured = overrides[id] { return Repository(configured) }
        switch id {
        case folderID: return Repository("MCVnet/BlueBird-Folder")
        case syncID: return Repository("MCVnet/BlueBird-Sync")
        case lastcallID: return Repository("MCVnet/BlueBird-Lastcall")
        case warbleID: return Repository("MCVnet/BlueBird-Warble")
        case typeAndSpeakID: return Repository("MCVnet/BlueBird-Type-and-Speak")
        default: return nil
        }
    }

    static func catalog(adding custom: [Product]) -> [Product] {
        var ids = Set(builtIn.map(\.id))
        return builtIn + custom.filter { ids.insert($0.id).inserted }
    }

    static let builtIn = [
        Product(id: folderID, name: "BlueBird Folder",
                description: "Dateien, Laufwerke und Server in zwei Ordneransichten verwalten.", symbol: "folder.fill"),
        Product(id: syncID, name: "BlueBird Sync",
                description: "Ordner, Laufwerke und Netzwerkfreigaben abgleichen.", symbol: "arrow.triangle.2.circlepath"),
        Product(id: warbleID, name: "BlueBird Warble",
                description: "Diktate, Besprechungen und Audiodateien offline transkribieren.", symbol: "waveform"),
        Product(id: typeAndSpeakID, name: "Bluebird Type & Speak",
                description: "Texte lokal überarbeiten und übersetzen.", symbol: "text.bubble"),
        Product(id: lastcallID, name: "BlueBird Lastcall",
                description: "Mac-Apps auf Updates prüfen, aktualisieren und frühere Versionen wiederherstellen.", symbol: "arrow.down.circle")
    ]
}

struct InstalledApp: Sendable {
    let url: URL
    let id: String
    let name: String
    let version: String
    let summary: String?

    init?(_ url: URL) {
        guard url.pathExtension.lowercased() == "app",
              let info = try? Data(contentsOf: url.appending(path: "Contents/Info.plist")),
              let plist = try? PropertyListSerialization.propertyList(from: info, format: nil) as? [String: Any],
              let id = plist["CFBundleIdentifier"] as? String, !id.isEmpty,
              let executable = plist["CFBundleExecutable"] as? String,
              !executable.isEmpty, !executable.contains("/"),
              executable != ".", executable != "..",
              FileManager.default.isExecutableFile(atPath: url.appending(path: "Contents/MacOS").appending(path: executable).path)
        else { return nil }
        self.url = url
        self.id = id
        name = plist["CFBundleDisplayName"] as? String
            ?? plist["CFBundleName"] as? String
            ?? url.deletingPathExtension().lastPathComponent
        version = plist["CFBundleShortVersionString"] as? String ?? ""
        let infoText = (plist["CFBundleGetInfoString"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        summary = infoText.isEmpty ? nil : infoText
    }

    var versionLabel: String { version.isEmpty ? "Unbekannt" : version }
}

struct Repository: Hashable, Sendable, CustomStringConvertible {
    let owner: String
    let name: String

    init?(_ input: String) {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let path: String
        if let url = URLComponents(string: value), url.scheme?.lowercased() == "https",
           url.host?.lowercased() == "github.com", url.user == nil, url.password == nil, url.port == nil,
           url.query == nil, url.fragment == nil {
            path = String(url.path.dropFirst())
        } else {
            path = value
        }

        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2,
              parts[0].wholeMatch(of: /[A-Za-z0-9][A-Za-z0-9-]{0,38}/) != nil,
              parts[1].wholeMatch(of: /[A-Za-z0-9_.-]{1,100}/) != nil,
              parts[1] != ".", parts[1] != ".." else { return nil }
        owner = String(parts[0])
        name = String(parts[1])
    }

    var description: String { "\(owner)/\(name)" }
    var page: URL { URL(string: "https://github.com/\(description)")! }
    var releasePage: URL { URL(string: "https://github.com/\(description)/releases")! }
    var latestAPI: URL { URL(string: "https://api.github.com/repos/\(description)/releases/latest")! }
    var historyAPI: URL { URL(string: "https://api.github.com/repos/\(description)/releases?per_page=100")! }
}

struct Release: Decodable, Sendable, Identifiable {
    struct Asset: Decodable, Sendable {
        let name: String
        let browserDownloadUrl: URL
        let digest: String?
        var size: Int? = nil
    }

    let tagName: String
    let assets: [Asset]
    var body: String? = nil
    var publishedAt: Date? = nil
    var draft: Bool? = nil
    var prerelease: Bool? = nil
    var id: String { tagName }

    var notes: String? {
        guard let text = body?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        return text
    }

    var stable: Bool { draft != true && prerelease != true && Versions.areEquivalent(version, version) }

    var version: String {
        tagName.lowercased().hasPrefix("v") ? String(tagName.dropFirst()) : tagName
    }

    func diskImage(for architecture: String) -> Asset? {
        let candidates = assets.compactMap { asset -> (Asset, Int)? in
            let name = asset.name.lowercased()
            guard name.hasSuffix(".dmg") else { return nil }
            let arm = name.contains("arm64") || name.contains("aarch64")
            let intel = name.contains("x86_64") || name.contains("x64") || name.contains("amd64") || name.contains("intel")
            if name.contains("universal") { return (asset, 2) }
            if arm && intel { return (asset, 2) }
            if arm { return architecture == "arm64" ? (asset, 3) : nil }
            if intel { return architecture == "x86_64" ? (asset, 3) : nil }
            return (asset, 1)
        }
        guard let rank = candidates.map(\.1).max() else { return nil }
        let best = candidates.filter { $0.1 == rank }
        return best.count == 1 ? best[0].0 : nil
    }
}

enum Versions {
    static func isNewer(_ candidate: String, than installed: String) -> Bool {
        guard let left = components(candidate), let right = components(installed) else { return false }
        let length = max(left.count, right.count)
        for index in 0..<length {
            let comparison = (index < left.count ? left[index] : 0, index < right.count ? right[index] : 0)
            if comparison.0 != comparison.1 { return comparison.0 > comparison.1 }
        }
        return false
    }

    static func areEquivalent(_ first: String, _ second: String) -> Bool {
        guard var left = components(first), var right = components(second) else { return false }
        while left.last == 0 { left.removeLast() }
        while right.last == 0 { right.removeLast() }
        return left == right
    }

    private static func components(_ version: String) -> [Int]? {
        let value = version.lowercased().hasPrefix("v") ? String(version.dropFirst()) : version
        let base = value.split(separator: "+", maxSplits: 1).first ?? ""
        let parts = base.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
            return Int(part)
        }
        return !parts.isEmpty && parts.count == numbers.count ? numbers : nil
    }
}
