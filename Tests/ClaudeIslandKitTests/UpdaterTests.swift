import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("Updater")
struct UpdaterTests {
    @Test func versionComparison() {
        #expect(UpdateMath.isNewer("0.2.0", than: "0.1.0"))
        #expect(UpdateMath.isNewer("0.10.0", than: "0.9.9"))
        #expect(UpdateMath.isNewer("1.0", than: "0.9.9"))
        #expect(!UpdateMath.isNewer("0.1.0", than: "0.1.0"))
        #expect(!UpdateMath.isNewer("0.1.0", than: "0.2.0"))
        #expect(!UpdateMath.isNewer("0.2.0-beta", than: "0.2.0"))
    }

    @Test func parsesGitHubRelease() throws {
        let json = """
        {"tag_name":"v0.2.0","html_url":"https://github.com/o/r/releases/tag/v0.2.0",
         "assets":[{"name":"SHA256SUMS.txt","browser_download_url":"https://x/SHA256SUMS.txt"},
                   {"name":"Claude-Island-0.2.0-arm64.zip","browser_download_url":"https://x/Claude-Island-0.2.0-arm64.zip"}]}
        """
        let r = try AppRelease.parse(Data(json.utf8))
        #expect(r.tag == "v0.2.0" && r.version == "0.2.0")
        #expect(r.zip?.lastPathComponent == "Claude-Island-0.2.0-arm64.zip")
        #expect(r.checksums?.lastPathComponent == "SHA256SUMS.txt")
        #expect(throws: (any Error).self) { try AppRelease.parse(Data("{}".utf8)) }
    }

    @Test func checksumLookupAndHash() throws {
        let sums = """
        aaa111  Other.zip
        5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03  Claude-Island-0.2.0-arm64.zip
        """
        #expect(UpdateMath.expectedSHA256(in: sums, for: "Claude-Island-0.2.0-arm64.zip") == "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03")
        #expect(UpdateMath.expectedSHA256(in: sums, for: "missing.zip") == nil)
        let f = FileManager.default.temporaryDirectory.appendingPathComponent("ci-sha-\(UUID().uuidString)")
        try "hello\n".write(to: f, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: f) }
        #expect(try UpdateMath.sha256(of: f) == "5891b5b522d5df086d0ff0b110fbd9d21bb4fc7163af34d08286a2e846f6be03")
    }

    @Test func announceThenRemindAfterTwoDaysAtMostDaily() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        // New version never seen → announce.
        #expect(UpdateNotice.decide(version: "0.2.0", firstSeenVersion: nil, firstSeenAt: nil, lastReminderAt: nil, now: t0) == .announce)
        // A different (newer) version replaces the old one → announce again.
        #expect(UpdateNotice.decide(version: "0.3.0", firstSeenVersion: "0.2.0", firstSeenAt: t0, lastReminderAt: nil, now: t0) == .announce)
        // Seen 1 day ago → nothing yet.
        #expect(UpdateNotice.decide(version: "0.2.0", firstSeenVersion: "0.2.0", firstSeenAt: t0, lastReminderAt: nil, now: t0 + day) == .none)
        // 2+ days → remind.
        #expect(UpdateNotice.decide(version: "0.2.0", firstSeenVersion: "0.2.0", firstSeenAt: t0, lastReminderAt: nil, now: t0 + 2 * day) == .remind)
        // Reminded 3 h ago → wait.
        #expect(UpdateNotice.decide(version: "0.2.0", firstSeenVersion: "0.2.0", firstSeenAt: t0, lastReminderAt: t0 + 2 * day, now: t0 + 2 * day + 3 * 3600) == .none)
        // Next day → remind again.
        #expect(UpdateNotice.decide(version: "0.2.0", firstSeenVersion: "0.2.0", firstSeenAt: t0, lastReminderAt: t0 + 2 * day, now: t0 + 3 * day) == .remind)
    }
}

@Suite("Update destination")
struct UpdateDestinationTests {
    let home = URL(fileURLWithPath: "/Users/dev")

    @Test func protectedFoldersInstallIntoApplications() {
        for folder in ["Documents/ClaudeIsland/build", "Downloads", "Desktop"] {
            let current = home.appendingPathComponent("\(folder)/Claude Island.app")
            #expect(AppInfo.installDestination(current: current, home: home, systemApplicationsWritable: true).path
                    == "/Applications/Claude Island.app", "from \(folder)")
        }
        // No admin rights for /Applications → ~/Applications.
        #expect(AppInfo.installDestination(current: home.appendingPathComponent("Downloads/Claude Island.app"),
                                           home: home, systemApplicationsWritable: false).path
                == "/Users/dev/Applications/Claude Island.app")
    }

    @Test func applicationsFoldersUpdateInPlace() {
        let sys = URL(fileURLWithPath: "/Applications/Claude Island.app")
        #expect(AppInfo.installDestination(current: sys, home: home) == sys)
        let user = home.appendingPathComponent("Applications/Claude Island.app")
        #expect(AppInfo.installDestination(current: user, home: home) == user)
    }

    @Test func protectedLocationDetection() {
        #expect(AppInfo.isProtectedLocation(home.appendingPathComponent("Documents/x/A.app"), home: home))
        #expect(!AppInfo.isProtectedLocation(home.appendingPathComponent("Developer/A.app"), home: home))
        #expect(!AppInfo.isProtectedLocation(home.appendingPathComponent("DocumentsBackup/A.app"), home: home))
    }
}
