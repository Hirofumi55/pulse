//
//  NetworkSamplerTests.swift
//  PulseTests
//
//  Created by Pulse Project. Licensed under MIT.
//

import Foundation
import Testing

@testable import Pulse

@Suite("Network Sampler Tests")
struct NetworkSamplerTests {
    @Test("片方向だけが上限を超えても逆方向は全インターフェースを集計する")
    func independentTotals() {
        let metrics = NetworkMetrics(interfaces: [
            InterfaceInfo(
                id: "en0", displayName: "en0", downloadBytesPerSecond: .max,
                uploadBytesPerSecond: 5, isActive: true),
            InterfaceInfo(
                id: "en1", displayName: "en1", downloadBytesPerSecond: 1,
                uploadBytesPerSecond: 8, isActive: false),
        ])
        #expect(metrics.totalDownloadBytesPerSecond == .max)
        #expect(metrics.totalUploadBytesPerSecond == 13)
    }

    @Test("Sampler returns filtered interfaces and speeds")
    func returnsValidNetworkMetrics() async throws {
        let sampler = NetworkSampler()

        let firstMetrics = try await sampler.sample()
        try await Task.sleep(for: .milliseconds(100))

        let metrics = try await sampler.sample()

        #expect(firstMetrics.totalDownloadBytesPerSecond == 0)
        #expect(firstMetrics.totalUploadBytesPerSecond == 0)
        #expect(!metrics.interfaces.isEmpty)
        #expect(metrics.interfaces.allSatisfy { !$0.id.hasPrefix("lo") })
        #expect(metrics.interfaces.allSatisfy { !$0.id.hasPrefix("awdl") })
        #expect(metrics.interfaces.allSatisfy { !$0.id.hasPrefix("llw") })
        #expect(metrics.interfaces.allSatisfy { !$0.id.hasPrefix("utun") })
    }

    @Test("Duplicate interface names are deduplicated without double counting")
    func deduplicatesInterfaceNames() async {
        let sampler = NetworkSampler()
        let firstDate = Date(timeIntervalSinceReferenceDate: 100)
        let secondDate = firstDate.addingTimeInterval(1)

        _ = await sampler.makeMetrics(from: [
            NetworkRawStats(name: "en0", downloadBytes: 1_000, uploadBytes: 500, flags: 0, timestamp: firstDate)
        ])

        let metrics = await sampler.makeMetrics(from: [
            NetworkRawStats(name: "en0", downloadBytes: 2_000, uploadBytes: 1_000, flags: 0, timestamp: secondDate),
            NetworkRawStats(name: "en0", downloadBytes: 3_000, uploadBytes: 1_500, flags: 0, timestamp: secondDate),
        ])

        #expect(metrics.interfaces.count == 1)
        #expect(metrics.interfaces.first?.id == "en0")
        #expect(metrics.totalDownloadBytesPerSecond == 2_000)
        #expect(metrics.totalUploadBytesPerSecond == 1_000)
    }

    @Test("同一インターフェースの古い行が末尾にあっても最新のカウンタを使う")
    func ignoresOlderDuplicate() async {
        let sampler = NetworkSampler()
        _ = await sampler.makeMetrics(from: [row(100, at: 1)])
        let received = await sampler.makeMetrics(from: [row(400, at: 3), row(200, at: 2)])
        #expect(received.totalDownloadBytesPerSecond == 150)
        let next = await sampler.makeMetrics(from: [row(450, at: 4)])
        #expect(next.totalDownloadBytesPerSecond == 50)
    }

    @Test("古い計測が届いても次の速度の基準を巻き戻さない")
    func retainsLatestBaseline() async {
        let sampler = NetworkSampler()
        _ = await sampler.makeMetrics(from: [row(300, at: 3)])
        let old = await sampler.makeMetrics(from: [row(100, at: 2)])
        #expect(old.totalDownloadBytesPerSecond == 0)
        let next = await sampler.makeMetrics(from: [row(350, at: 4)])
        #expect(next.totalDownloadBytesPerSecond == 50)
    }

    private func row(_ bytes: UInt64, at seconds: Double) -> NetworkRawStats {
        NetworkRawStats(
            name: "en0", downloadBytes: bytes, uploadBytes: 0, flags: 0,
            timestamp: Date(timeIntervalSinceReferenceDate: seconds)
        )
    }

    @Test("同じ台数での差し替えと再接続では自然順と初回速度を維持する")
    func handlesInterfaceReplacement() async {
        let sampler = NetworkSampler()
        func sample(_ name: String) -> NetworkRawStats {
            NetworkRawStats(name: name, downloadBytes: 90, uploadBytes: 10, flags: 0, timestamp: .now)
        }
        let first = await sampler.makeMetrics(from: [sample("en10"), sample("en2"), sample("lo0")])
        #expect(first.interfaces.map(\.id) == ["en2", "en10"])
        let second = await sampler.makeMetrics(from: [sample("en2"), sample("en1")])
        #expect(second.interfaces.map(\.id) == ["en1", "en2"])
        _ = await sampler.makeMetrics(from: [])
        let reconnected = await sampler.makeMetrics(from: [row(999, at: 15)])
        #expect(reconnected.totalDownloadBytesPerSecond == 0)
    }
}
