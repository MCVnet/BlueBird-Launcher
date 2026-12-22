import Foundation
import Testing
@testable import BlueBirdLauncher

@Test func launcherVersionsMatchReleaseTagsWithoutAllowingDowngrades() {
    #expect(Versions.areEquivalent("0.2.0", "v0.2"))
    #expect(!Versions.areEquivalent("0.2.0", "0.2.0-beta.1"))
    #expect(!Versions.areEquivalent("version 2", "version 2"))
    #expect(Versions.isNewer("0.2.0", than: "0.1.9"))
    #expect(!Versions.isNewer("0.1.9", than: "0.2.0"))
}

@MainActor @Test func launcherReplacementKeepsBackupUntilRelaunchSucceeds() async throws {
    let area = try makeTestArea()
    defer { try? FileManager.default.removeItem(at: area) }
    let previous = try makeApp(in: area, name: "Launcher.app", version: "0.1.0")
    let next = try makeApp(in: area, name: "Downloaded.app", version: "0.2.0")
    let installed = try #require(InstalledApp(previous))

    try await LauncherUpdate.replace(installed, with: next) {
        #expect(InstalledApp(previous)?.version == "0.2.0")
        #expect(InstalledApp(next)?.version == "0.1.0")
    }
    #expect(InstalledApp(previous)?.version == "0.2.0")
    #expect(InstalledApp(next)?.version == "0.1.0")
}

@MainActor @Test func launcherReplacementRollsBackWhenMacOSRejectsRelaunch() async throws {
    let area = try makeTestArea()
    defer { try? FileManager.default.removeItem(at: area) }
    let previous = try makeApp(in: area, name: "Launcher.app", version: "0.1.0")
    let next = try makeApp(in: area, name: "Downloaded.app", version: "0.2.0")
    let installed = try #require(InstalledApp(previous))

    await #expect(throws: LauncherUpdate.UpdateError.self) {
        try await LauncherUpdate.replace(installed, with: next) {
            throw CocoaError(.fileReadNoPermission)
        }
    }
    #expect(InstalledApp(previous)?.version == "0.1.0")
    #expect(InstalledApp(next)?.version == "0.2.0")
}

private func makeTestArea() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
}

private func makeApp(in root: URL, name: String, version: String) throws -> URL {
    let bundle = root.appending(path: name)
    let contents = bundle.appending(path: "Contents")
    let binaries = contents.appending(path: "MacOS")
    try FileManager.default.createDirectory(at: binaries, withIntermediateDirectories: true)
    let info = [
        "CFBundleIdentifier": LauncherUpdate.bundleID,
        "CFBundleExecutable": "Launcher",
        "CFBundleShortVersionString": version
    ]
    let plist = try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0)
    try plist.write(to: contents.appending(path: "Info.plist"))
    let executable = binaries.appending(path: "Launcher")
    try Data().write(to: executable)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
    return bundle
}
