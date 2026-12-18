import AppKit
import CryptoKit
import Foundation
import Observation

/// Where releases are published (GitHub Releases of the open-source repo).
public enum AppInfo {
    public static let repoOwner = "Josealbertonp"
    public static let repoName = "claude-island"
    public static var releasesPage: URL { URL(string: "https://github.com/\(repoOwner)/\(repoName)/releases/latest")! }

    /// Version of the running app ("0.0.0" when not running from an .app bundle).
    public static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    /// Only a real app bundle can update itself (the destination is chosen by `installDestination`).
    public static var canSelfUpdate: Bool { Bundle.main.bundleURL.pathExtension == "app" }

    /// Folders macOS protects with a privacy prompt (touching them from the app asks for access).
    static func isProtectedLocation(_ url: URL, home: URL) -> Bool {
        let p = url.standardizedFileURL.path
        return ["Documents", "Desktop", "Downloads"].contains { p.hasPrefix(home.appendingPathComponent($0).path + "/") }
    }

    /// Where an update goes: replace in place when the app already lives in an Applications folder;
    /// otherwise (Documents, Downloads, a build folder…) install into /Applications (or ~/Applications)
    /// so the update never has to touch a privacy-protected folder.
    public static func installDestination(current: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
                                          systemApplicationsWritable: Bool = FileManager.default.isWritableFile(atPath: "/Applications")) -> URL {
        let name = "Claude Island.app"
        let userApps = home.appendingPathComponent("Applications")
        let parent = current.deletingLastPathComponent().standardizedFileURL.path
        if parent == "/Applications" || parent == userApps.standardizedFileURL.path { return current }
        if !isProtectedLocation(current, home: home),
           FileManager.default.isWritableFile(atPath: current.deletingLastPathComponent().path) { return current }
        return (systemApplicationsWritable ? URL(fileURLWithPath: "/Applications") : userApps).appendingPathComponent(name)
    }
}

/// A published release with the assets produced by `.github/workflows/release.yml`.
public struct AppRelease: Equatable, Sendable {
    public var tag: String
    public var version: String
    public var page: URL
    public var zip: URL?
    public var checksums: URL?

    /// Parses `GET /repos/{owner}/{repo}/releases/latest`.
    public static func parse(_ data: Data) throws -> AppRelease {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String,
              let page = (root["html_url"] as? String).flatMap(URL.init(string:)) else {
            throw ProviderError.decoding("release")
        }
        let assets = root["assets"] as? [[String: Any]] ?? []
        func asset(_ match: (String) -> Bool) -> URL? {
            assets.first { match($0["name"] as? String ?? "") }
                .flatMap { ($0["browser_download_url"] as? String).flatMap(URL.init(string:)) }
        }
        return AppRelease(tag: tag, version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag, page: page,
                          zip: asset { $0.hasSuffix(".zip") }, checksums: asset { $0 == "SHA256SUMS.txt" })
    }
}

public enum UpdateMath {
    /// Numeric, component-wise comparison ("0.10.0" > "0.9.2"); pre-release suffixes are ignored.
    public static func isNewer(_ candidate: String, than current: String) -> Bool {
        func parts(_ v: String) -> [Int] {
            v.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let a = parts(candidate), b = parts(current)
        for i in 0..<max(a.count, b.count) {
            let x = i < a.count ? a[i] : 0, y = i < b.count ? b[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    /// Finds the expected hash for `fileName` in a `shasum -a 256` listing.
    public static func expectedSHA256(in sums: String, for fileName: String) -> String? {
        for line in sums.split(separator: "\n") {
            let cols = line.split(separator: " ", omittingEmptySubsequences: true)
            if cols.count >= 2, cols.last.map(String.init)?.trimmingCharacters(in: CharacterSet(charactersIn: "*")) == fileName {
                return String(cols[0]).lowercased()
            }
        }
        return nil
    }

    public static func sha256(of url: URL) throws -> String {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}

/// What the island should do when a check finds a newer version.
public enum UpdateNotice: Equatable, Sendable {
    case announce   // first time this version is seen
    case remind     // still not installed after `reminderAfter`; at most once a day
    case none

    public static func decide(version: String, firstSeenVersion: String?, firstSeenAt: Date?,
                              lastReminderAt: Date?, now: Date) -> UpdateNotice {
        guard firstSeenVersion == version, let first = firstSeenAt else { return .announce }
        guard now.timeIntervalSince(first) >= UpdateController.reminderAfter else { return .none }
        if let last = lastReminderAt, now.timeIntervalSince(last) < 24 * 3600 { return .none }
        return .remind
    }
}

/// Checks GitHub Releases and installs updates in place.
@MainActor
@Observable
public final class UpdateController {
    public enum State: Equatable {
        case idle, checking, upToDate
        case available(AppRelease)
        case downloading, installing
        case failed(String)
    }

    public private(set) var state: State = .idle
    public private(set) var lastChecked: Date?
    @ObservationIgnored public var onAvailable: ((AppRelease) -> Void)?
    @ObservationIgnored private var loop: Task<Void, Never>?

    public init() {}

    public var available: AppRelease? {
        if case .available(let r) = state { return r }
        return nil
    }

    nonisolated public static let checkInterval: TimeInterval = 24 * 3600      // once a day
    nonisolated public static let reminderAfter: TimeInterval = 2 * 24 * 3600  // nag after 2 days available

    /// Checks shortly after launch and then once a day.
    public func startAutomaticChecks(skipped: @escaping () -> String?) {
        loop?.cancel()
        loop = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))   // let the app settle first
            while !Task.isCancelled {
                await self?.check(manual: false, skipped: skipped())
                try? await Task.sleep(for: .seconds(UpdateController.checkInterval))
            }
        }
    }

    public func stopAutomaticChecks() { loop?.cancel(); loop = nil }

    public func check(manual: Bool, skipped: String? = nil) async {
        if case .downloading = state { return }
        if case .installing = state { return }
        state = .checking
        do {
            var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(AppInfo.repoOwner)/\(AppInfo.repoName)/releases/latest")!)
            req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            req.setValue("ClaudeIsland/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = 20
            let (data, response) = try await URLSession.shared.data(for: req)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw ProviderError.badResponse((response as? HTTPURLResponse)?.statusCode ?? 0) }
            let release = try AppRelease.parse(data)
            lastChecked = Date()
            if UpdateMath.isNewer(release.version, than: AppInfo.version), manual || release.version != skipped {
                state = .available(release)
                onAvailable?(release)   // the app decides whether to announce or remind
            } else {
                state = .upToDate
            }
            DiagLog.write("update check: latest \(release.version), running \(AppInfo.version)")
        } catch {
            state = manual ? .failed(L("Couldn't check for updates.")) : .idle
            DiagLog.write("update check failed: \(error)")
        }
    }

    /// Downloads, verifies (SHA-256 + code signature + bundle id), swaps the app and relaunches.
    /// Falls back to opening the release page when the app can't replace itself.
    public func install(_ release: AppRelease) async {
        guard AppInfo.canSelfUpdate, let zipURL = release.zip else {
            NSWorkspace.shared.open(release.page)
            return
        }
        state = .downloading
        do {
            let work = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeIslandUpdate-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
            let (tmpZip, _) = try await URLSession.shared.download(from: zipURL)
            let zip = work.appendingPathComponent(zipURL.lastPathComponent)
            try FileManager.default.moveItem(at: tmpZip, to: zip)

            if let sumsURL = release.checksums {
                let (sumsData, _) = try await URLSession.shared.data(from: sumsURL)
                guard let expected = UpdateMath.expectedSHA256(in: String(decoding: sumsData, as: UTF8.self), for: zip.lastPathComponent),
                      try UpdateMath.sha256(of: zip) == expected else { throw UpdateError.checksum }
            }

            state = .installing
            try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path])
            guard let newApp = try FileManager.default.contentsOfDirectory(at: work, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }),
                  Bundle(url: newApp)?.bundleIdentifier == Bundle.main.bundleIdentifier else { throw UpdateError.badBundle }
            try await Self.run("/usr/bin/codesign", ["--verify", "--deep", "--strict", newApp.path])

            // Swap off the main thread (a privacy prompt must never freeze the island).
            let destination = AppInfo.installDestination(current: Bundle.main.bundleURL)
            try await Task.detached(priority: .userInitiated) {
                let fm = FileManager.default
                try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: destination.path) { try fm.trashItem(at: destination, resultingItemURL: nil) }
                try fm.moveItem(at: newApp, to: destination)
            }.value
            DiagLog.write("update installed: \(release.version) → \(destination.path)")
            let relaunch = Process()
            relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
            relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", destination.path]
            try relaunch.run()
            NSApp.terminate(nil)
        } catch {
            DiagLog.write("update install failed: \(error)")
            state = .failed(L("Update failed. Opening the release page…"))
            NSWorkspace.shared.open(release.page)
        }
    }

    enum UpdateError: Error { case checksum, badBundle, tool(String, Int32) }

    private static func run(_ tool: String, _ args: [String]) async throws {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: tool)
            p.arguments = args
            p.terminationHandler = { proc in
                proc.terminationStatus == 0 ? c.resume() : c.resume(throwing: UpdateError.tool(tool, proc.terminationStatus))
            }
            do { try p.run() } catch { c.resume(throwing: error) }
        }
    }
}
