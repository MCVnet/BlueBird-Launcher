import Foundation
import Testing
@testable import BlueBirdLauncher

@Test func rejectsRepositoryInputsOutsidePublicGitHubPath() {
    #expect(Repository("https://github.com/MCVnet/BlueBird-Launcher")?.description == "MCVnet/BlueBird-Launcher")
    #expect(Repository("MCVnet/bluebird.git")?.description == "MCVnet/bluebird.git")
    #expect(Repository("https://github.com.evil.example/owner/app") == nil)
    #expect(Repository("https://github.com/owner/app/releases") == nil)
    #expect(Repository("owner/..") == nil)
}

@Test func selectsReleaseImageForHardware() {
    let release = Release(tagName: "v1.10.0", assets: [
        asset("launcher-windows.zip"), asset("launcher-x86_64.dmg"),
        asset("launcher-universal.dmg"), asset("launcher-arm64.dmg")
    ])
    #expect(release.version == "1.10.0")
    #expect(release.diskImage(for: "arm64")?.name == "launcher-arm64.dmg")
    #expect(release.diskImage(for: "x86_64")?.name == "launcher-x86_64.dmg")

    let ambiguous = Release(tagName: "1.0", assets: [asset("one-arm64.dmg"), asset("two-arm64.dmg")])
    #expect(ambiguous.diskImage(for: "arm64") == nil)
    #expect(ambiguous.diskImage(for: "x86_64") == nil)
}

@Test func requiresGitHubDownloadFromConfiguredRepositoryWithDigest() throws {
    let repo = try #require(Repository("MCVnet/BlueBird-Launcher"))
    let valid = asset("launcher-universal.dmg")
    let wrong = asset("launcher-universal.dmg", repo: "another/launcher")
    let missing = Release.Asset(name: valid.name, browserDownloadUrl: valid.browserDownloadUrl, digest: nil)
    #expect(ReleaseService.usableAsset(Release(tagName: "1.0", assets: [valid]), from: repo) != nil)
    #expect(ReleaseService.usableAsset(Release(tagName: "1.0", assets: [wrong]), from: repo) == nil)
    #expect(ReleaseService.usableAsset(Release(tagName: "1.0", assets: [missing]), from: repo) == nil)
}

@Test func comparesVersionComponentsNumerically() {
    #expect(Versions.isNewer("v1.10.0", than: "1.9"))
    #expect(!Versions.isNewer("v1.1", than: "1.1.0"))
    #expect(!Versions.isNewer("2.0-beta.1", than: "1.0"))
    #expect(!Versions.isNewer("2.0", than: ""))
}

private func asset(_ name: String, repo: String = "MCVnet/BlueBird-Launcher") -> Release.Asset {
    Release.Asset(
        name: name,
        browserDownloadUrl: URL(string: "https://github.com/\(repo)/releases/download/v1.0/\(name)")!,
        digest: "sha256:" + String(repeating: "a", count: 64)
    )
}

@Test func warbleIsBuiltInAndAppearsOnlyOnce() throws {
    let custom = Product(id: "de.mcvnet.BlueBirdWarble", name: "Alt", description: "", symbol: "mic")
    let matches = Product.catalog(adding: [custom]).filter { $0.id == custom.id }
    #expect(matches.count == 1)
    #expect(matches.first?.name == "BlueBird Warble")
    #expect(matches.first?.symbol == "waveform")
}

@Test func warbleReleaseSourceRespectsOverridesAndOptOut() throws {
    let id = Product.warbleID
    let repo = try #require(Product.releaseSource(for: id, overrides: [:]))
    #expect(repo.description == "MCVnet/BlueBird-Warble")
    #expect(Product.releaseSource(for: id, overrides: [id: ""]) == nil)
    #expect(Product.releaseSource(for: id, overrides: [id: "example/custom"])?.description == "example/custom")
    #expect(Product.releaseSource(for: "unknown", overrides: [:]) == nil)
    let dmg = asset("BlueBird-Warble-0.4-macos-arm64.dmg", repo: repo.description)
    let release = Release(tagName: "v0.4", assets: [dmg])
    #expect(release.version == "0.4")
    #expect(release.diskImage(for: "arm64")?.name == dmg.name)
    #expect(release.diskImage(for: "x86_64") == nil)
}

@Test func folderReleaseSourceAndAppleSiliconDownload() throws {
    let id = Product.folderID
    let repo = try #require(Product.releaseSource(for: id, overrides: [:]))
    #expect(repo.description == "MCVnet/BlueBird-Folder")
    #expect(Product.releaseSource(for: id, overrides: [id: ""]) == nil)
    #expect(Product.releaseSource(for: id, overrides: [id: "example/custom"])?.description == "example/custom")
    let dmg = asset("BlueBird-Folder-1.67-macos-arm64.dmg", repo: repo.description)
    let release = Release(tagName: "v1.67", assets: [dmg])
    #expect(release.diskImage(for: "arm64")?.name == dmg.name)
    #expect(release.diskImage(for: "x86_64") == nil)
}

@Test func syncUsesItsOfficialGitHubReleaseSource() {
    #expect(Product.releaseSource(for: Product.syncID, overrides: [:])?.description == "MCVnet/BlueBird-Sync")
    #expect(Product.releaseSource(for: Product.syncID, overrides: [Product.syncID: ""]) == nil)
}

@Test func appInstallRequiresThePublishedVersionAndRejectsDowngrades() throws {
    try ReleaseService.verifyVersion("0.5.0", releaseVersion: "0.5", installedVersion: "0.4.0")
    #expect(throws: LauncherError.self) {
        try ReleaseService.verifyVersion("0.4.0", releaseVersion: "0.5.0", installedVersion: nil)
    }
    #expect(throws: LauncherError.self) {
        try ReleaseService.verifyVersion("0.5.0", releaseVersion: "0.5.0", installedVersion: "0.6.0")
    }
}
