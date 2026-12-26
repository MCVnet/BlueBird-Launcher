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

@MainActor @Test func appRemovalIncludesPrivateDataAndRejectsChangedFiles() throws {
    let files = FileManager.default
    let area = try makeTestArea()
    defer { try? files.removeItem(at: area) }
    let url = try makeApp(in: area, name: "Test Folder.app", version: "1.0", id: Product.folderID)
    let app = try #require(InstalledApp(url))
    let support = area.appending(path: "Library/Application Support/Bluebird Folder")
    let documents = area.appending(path: "Documents")
    try files.createDirectory(at: support, withIntermediateDirectories: true)
    try files.createDirectory(at: documents, withIntermediateDirectories: true)
    let link = area.appending(path: "Library/Caches/\(app.id)")
    try files.createDirectory(at: link.deletingLastPathComponent(), withIntermediateDirectories: true)
    try files.createSymbolicLink(at: link, withDestinationURL: documents)

    var moved: [URL] = []
    let runningPlan = try AppRemoval.plan(for: app, home: area, isRunning: { _ in true })
    #expect(throws: (any Error).self) {
        try runningPlan.remove(includeData: true, includeCredentials: false) { moved.append($0) }
    }
    #expect(moved.isEmpty)

    let plan = try AppRemoval.plan(for: app, home: area, isRunning: { _ in false })
    #expect(plan.data.map(\.url.path) == [support.path])
    #expect(plan.unavailable.map(\.path) == [link.path])

    try files.moveItem(at: support, to: area.appending(path: "Original"))
    try files.createDirectory(at: support, withIntermediateDirectories: false)
    #expect(throws: (any Error).self) {
        try plan.remove(includeData: true, includeCredentials: false) { moved.append($0) }
    }
    #expect(moved.isEmpty)
    #expect(files.fileExists(atPath: url.path))
    #expect(files.fileExists(atPath: documents.path))

    let updated = try AppRemoval.plan(for: app, home: area, isRunning: { _ in false })
    let trash = area.appending(path: "Test Trash")
    try files.createDirectory(at: trash, withIntermediateDirectories: false)
    try updated.remove(includeData: true, includeCredentials: false) { item in
        try files.moveItem(at: item, to: trash.appending(path: item.lastPathComponent))
        moved.append(item)
    }
    #expect(moved.map(\.path) == [support.path, url.path])
    #expect(files.fileExists(atPath: documents.path))
}

private func makeTestArea() throws -> URL {
    let url = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
    return url
}

private func makeApp(in root: URL, name: String, version: String, id: String = LauncherUpdate.bundleID) throws -> URL {
    let bundle = root.appending(path: name)
    let contents = bundle.appending(path: "Contents")
    let binaries = contents.appending(path: "MacOS")
    try FileManager.default.createDirectory(at: binaries, withIntermediateDirectories: true)
    let info = [
        "CFBundleIdentifier": id,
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
