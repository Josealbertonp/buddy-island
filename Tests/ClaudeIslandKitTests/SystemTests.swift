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

    @Test func rateLimitedFallsBackToHeaders() async throws {
        let fromHeaders = SubscriptionUsage(fetchedAt: Date(), windows: [UsageWindow(kind: .session, utilization: 0.63, resetsAt: nil)])
        let p = RoutingSubscriptionProvider(oauthUsage: Fixed(r: .failure(.rateLimited(retryAfter: 60))), headers: Fixed(r: .success(fromHeaders)))
        let u = try await p.fetchUsage(for: Account(name: "x", auth: .claudeCodeOAuth))
        #expect(u.session?.utilization == 0.63)
        // Auth failures must NOT fall back (would just fail again and hide the real problem).
        let q = RoutingSubscriptionProvider(oauthUsage: Fixed(r: .failure(.unauthorized)), headers: Fixed(r: .success(fromHeaders)))
        await #expect(throws: ProviderError.unauthorized) { try await q.fetchUsage(for: Account(name: "x", auth: .claudeCodeOAuth)) }
    }
}
