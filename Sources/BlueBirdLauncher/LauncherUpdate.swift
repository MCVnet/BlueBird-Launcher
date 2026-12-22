import AppKit
import Darwin
import Foundation
import Security

enum LauncherUpdate {
    static let bundleID = "net.mcvnet.bluebird.launcher"
    static let repository = Repository("MCVnet/BlueBird-Launcher")!
    static let workerArgument = "--apply-launcher-update"
    @MainActor private static var handoff: (Process, Pipe)?
    static let errorArgument = "--launcher-update-error"

    enum UpdateError: LocalizedError {
        case unwritable, versionMismatch, launchFailure(String), rollbackFailure(String)

        var errorDescription: String? {
            switch self {
            case .unwritable:
                "Der aktuelle Speicherort unterstützt keine direkten Updates. Lege BlueBird Launcher unter „Programme“ ab oder lade die neue Version von GitHub."
            case .versionMismatch:
                "Die Version im Download stimmt nicht mit dem GitHub-Release überein."
            case .launchFailure(let reason):
                "macOS konnte die neue Version nicht starten. Die vorherige Version wurde wiederhergestellt. \(reason)"
            case .rollbackFailure(let backup):
                "macOS konnte die neue Version nicht starten. Die vorherige App liegt unter \(backup)."
            }
        }
    }

    static var installed: InstalledApp? {
        guard let app = InstalledApp(Bundle.main.bundleURL), app.id == bundleID else { return nil }
        return app
    }

    static func canReplace(_ url: URL) -> Bool {
        let parent = url.deletingLastPathComponent()
        let volume = try? parent.resourceValues(forKeys: [.volumeIsReadOnlyKey, .volumeSupportsSwapRenamingKey])
        return FileManager.default.isWritableFile(atPath: parent.path)
            && volume?.volumeIsReadOnly == false && volume?.volumeSupportsSwapRenaming == true
            && !url.pathComponents.contains("AppTranslocation")
    }

    static func prepare(_ release: Release, replacing current: InstalledApp) async throws -> PreparedRelease {
        guard canReplace(current.url) else { throw UpdateError.unwritable }
        guard Versions.isNewer(release.version, than: current.version),
              let asset = ReleaseService.usableAsset(release, from: repository) else {
            throw LauncherError.invalidDownload
        }
        let prepared = try await ReleaseService.prepare(
            asset, bundleID: bundleID, in: current.url.deletingLastPathComponent(), keepDiskImage: true
        )
        do {
            try validate(prepared.app, expectedVersion: release.version, replacing: current)
            return prepared
        } catch {
            prepared.discard()
            throw error
        }
    }

    static func requiresManualInstall(_ prepared: PreparedRelease) -> Bool {
        signingTeam(of: prepared.app) == nil
    }

    static func saveForManualInstall(_ prepared: PreparedRelease, version: String) throws -> URL {
        let files = FileManager.default
        let downloads = try files.url(for: .downloadsDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
        let version = version.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }
        let filename = "BlueBird-Launcher-\(version)"
        let suggested = downloads.appending(path: "\(filename).dmg")
        do {
            try files.moveItem(at: prepared.diskImage, to: suggested)
            return suggested
        } catch let error as CocoaError where error.code == .fileWriteFileExists {
            let alternative = downloads.appending(path: "\(filename)-\(UUID().uuidString.prefix(8)).dmg")
            try files.moveItem(at: prepared.diskImage, to: alternative)
            return alternative
        }
    }

    @MainActor
    static func restart(with prepared: PreparedRelease, replacing current: InstalledApp, version: String) throws {
        guard let executable = Bundle.main.executableURL else { throw LauncherError.changedInstallation }
        let child = Process()
        child.executableURL = executable
        child.arguments = [workerArgument, prepared.directory.lastPathComponent, prepared.app.lastPathComponent,
                           current.version, version]
        let exitSignal = Pipe()
        child.standardInput = exitSignal
        child.standardOutput = FileHandle.nullDevice
        child.standardError = FileHandle.nullDevice
        try child.run()
        // Keep the write end open until the launcher exits.
        handoff = (child, exitSignal)
        NSApp.terminate(nil)
    }

    @MainActor
    static func runWorker(arguments: [String]) async {
        guard arguments.count == 6, let current = installed else { return }
        let directory = arguments[2]
        let filename = arguments[3]
        guard directory.hasPrefix(".bluebird-"), UUID(uuidString: String(directory.dropFirst(10))) != nil,
              filename == URL(fileURLWithPath: filename).lastPathComponent,
              filename.lowercased().hasSuffix(".app"),
              current.version == arguments[4] else { return }
        let parent = current.url.deletingLastPathComponent()
        let area = parent.appending(path: directory, directoryHint: .isDirectory)
        let prepared = PreparedRelease(directory: area, app: area.appending(path: filename, directoryHint: .isDirectory))

        guard (try? area.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]).isDirectory) == true,
              (try? area.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == false else { return }
        var cleanup = true
        defer { if cleanup { prepared.discard() } }
        var signal = pollfd(fd: FileHandle.standardInput.fileDescriptor, events: Int16(POLLHUP), revents: 0)
        guard poll(&signal, 1, 30_000) > 0, signal.revents & Int16(POLLHUP) != 0 else { return }
        do {
            let deadline = ProcessInfo.processInfo.systemUptime + 3
            while isRunning(at: current.url) {
                guard ProcessInfo.processInfo.systemUptime < deadline else { throw LauncherError.running }
                try await Task.sleep(for: .milliseconds(50))
            }
            try validate(prepared.app, expectedVersion: arguments[5], replacing: current)
            try await replace(current, with: prepared.app) {
                try await relaunch(current.url)
            }
        } catch {
            if case UpdateError.rollbackFailure = error { cleanup = false }
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.arguments = [errorArgument, error.localizedDescription]
            _ = try? await NSWorkspace.shared.openApplication(at: current.url, configuration: configuration)
        }
    }

    @MainActor
    private static func relaunch(_ url: URL) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let app = try await NSWorkspace.shared.openApplication(at: url, configuration: configuration)
        let deadline = ProcessInfo.processInfo.systemUptime + 8
        repeat {
            let pid = app.processIdentifier
            guard pid > 0, !app.isTerminated, kill(pid, 0) == 0 else {
                throw CocoaError(.executableLoad)
            }
            if app.isFinishedLaunching { return }
            try await Task.sleep(for: .milliseconds(100))
        } while ProcessInfo.processInfo.systemUptime < deadline
        // At this point Launch Services confirms that the new process is alive.
    }

    private static func isRunning(at url: URL) -> Bool {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let destination = url.resolvingSymlinksInPath()
        return NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).contains { application in
            let pid = application.processIdentifier
            guard pid > 0, pid != ownPID, !application.isTerminated,
                  application.bundleURL?.resolvingSymlinksInPath() == destination else { return false }
            return kill(pid, 0) == 0 || errno == EPERM
        }
    }

    private static func validate(_ app: URL, expectedVersion: String, replacing current: InstalledApp) throws {
        guard let candidate = InstalledApp(app), candidate.id == bundleID,
              Versions.areEquivalent(candidate.version, expectedVersion),
              Versions.isNewer(candidate.version, than: current.version) else { throw UpdateError.versionMismatch }
        try ReleaseService.verifySignature(at: app)
        if let currentTeam = signingTeam(of: current.url), signingTeam(of: app) != currentTeam {
            throw LauncherError.invalidSignature
        }
    }

    private static func signingTeam(of app: URL) -> String? {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code else { return nil }
        var values: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &values) == errSecSuccess,
              let info = values as? [String: Any] else { return nil }
        return info[kSecCodeInfoTeamIdentifier as String] as? String
    }

    @MainActor
    static func replace(_ installed: InstalledApp, with prepared: URL, reopen: () async throws -> Void) async throws {
        let parent = installed.url.deletingLastPathComponent()
        let lock = Darwin.open(parent.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard lock >= 0 else { throw UpdateError.unwritable }
        defer { close(lock) }
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw LauncherError.changedInstallation }
        guard try installed.url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink == false,
              let current = InstalledApp(installed.url),
              current.id == installed.id, current.version == installed.version else {
            throw LauncherError.changedInstallation
        }
        try exchange(installed.url, prepared)
        do {
            try await reopen()
        } catch {
            do {
                try exchange(installed.url, prepared)
            } catch {
                throw UpdateError.rollbackFailure(prepared.path)
            }
            throw UpdateError.launchFailure(error.localizedDescription)
        }
    }

    private static func exchange(_ first: URL, _ second: URL) throws {
        guard renamex_np(first.path, second.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }
}
