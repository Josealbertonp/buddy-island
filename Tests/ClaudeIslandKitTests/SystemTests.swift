import Foundation
import Testing
@testable import ClaudeIslandKit

@Suite("System stats & routing")
struct SystemTests {
    @Test func memoryIsSane() {
        let m = SystemStats.memory()
        #expect(m.total == ProcessInfo.processInfo.physicalMemory)
        #expect(m.used > 0 && m.used <= m.total)
    }

    @Test func cpuUsageMath() {
        let a = SystemStats.CPUTicks(user: 100, system: 50, idle: 850, nice: 0)
        let b = SystemStats.CPUTicks(user: 200, system: 100, idle: 1150, nice: 0)
        #expect(SystemStats.cpuUsage(from: a, to: b) == 150.0 / 450.0)   // busy 150 of 450 ticks
        #expect(SystemStats.cpuUsage(from: a, to: a) == nil)
        #expect(SystemStats.cpuTicks() != nil)
    }

    @Test func residentMemoryOfSelf() {
        #expect(SystemStats.residentMemory(of: getpid()) > 1_000_000)
        #expect(SystemStats.format(bytes: 1_610_612_736) == "1.5 GB")
        #expect(SystemStats.format(bytes: 300 * 1_048_576) == "300 MB")
    }

    struct Fixed: SubscriptionUsageProviding {
        let r: Result<SubscriptionUsage, ProviderError>
        func fetchUsage(for account: Account) async throws -> SubscriptionUsage { try r.get() }
    }

    @Test func routingUsesStatusLineByDefaultAndTokenOnlyWhenChosen() async throws {
        let fromStatusLine = SubscriptionUsage(fetchedAt: Date(), windows: [UsageWindow(kind: .session, utilization: 0.19, resetsAt: nil)])
        let fromToken = SubscriptionUsage(fetchedAt: Date(), windows: [UsageWindow(kind: .session, utilization: 0.5, resetsAt: nil)])
        let acct = Account(name: "x", auth: .claudeCodeOAuth)
        let official = RoutingSubscriptionProvider(statusLine: Fixed(r: .success(fromStatusLine)), loginToken: Fixed(r: .success(fromToken)), source: { .statusLine })
        #expect(try await official.fetchUsage(for: acct).session?.utilization == 0.19)
        let optIn = RoutingSubscriptionProvider(statusLine: Fixed(r: .success(fromStatusLine)), loginToken: Fixed(r: .success(fromToken)), source: { .loginToken })
        #expect(try await optIn.fetchUsage(for: acct).session?.utilization == 0.5)
        // .token accounts: never read with the subscription token.
        await #expect(throws: ProviderError.self) { try await official.fetchUsage(for: Account(name: "t", auth: .tokenFile, tokenFile: "/x.token")) }
    }
}
