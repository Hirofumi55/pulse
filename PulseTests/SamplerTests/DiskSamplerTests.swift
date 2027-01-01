//
//  DiskSamplerTests.swift
//  PulseTests
//
//  Created by Pulse Project. Licensed under MIT.
//

import Foundation
import Testing

@testable import Pulse

@Suite("Disk Sampler Tests")
struct DiskSamplerTests {
    @Test("キャンセルされたディスク計測は結果を返さない")
    func stopsCancelledSample() async throws {
        let sampler = DiskSampler()
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await sampler.sample()
        }
        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
    }

    @Test("名前順で先になる内蔵ボリュームがあっても起動ボリュームを優先する")
    func prefersStartupVolume() {
        func volume(_ id: String, _ name: String, internalDisk: Bool = true) -> VolumeInfo {
            VolumeInfo(id: id, name: name, totalBytes: 100, freeBytes: 25, isInternal: internalDisk)
        }
        let startup = volume("/", "Macintosh HD")
        let data = volume("/Volumes/Data", "Data")
        let external = volume("/Volumes/Archive", "Archive", internalDisk: false)
        let backup = volume("/Volumes/Backup", "Backup")
        let volumes = [data, external, backup, startup]
        #expect(volumes.sorted(by: DiskSampler.volumePrecedes) == [startup, backup, data, external])
        #expect([external, data].sorted(by: DiskSampler.volumePrecedes) == [data, external])
    }

    @Test("重複・逆行した計測時刻でディスク速度の基準を上書きしない")
    func retainsLatestCounters() async {
        let sampler = DiskSampler()
        _ = await sampler.calculateSpeed(counters: [1: DiskIOCounters(read: 300, write: 400)], uptime: 3)
        for time in [3.0, 2.0, Double.infinity, Double.nan] {
            let old = await sampler.calculateSpeed(
                counters: [1: DiskIOCounters(read: 100, write: 200)], uptime: time)
            #expect(old.read == 0 && old.write == 0)
        }
        let next = await sampler.calculateSpeed(counters: [1: DiskIOCounters(read: 350, write: 410)], uptime: 4)
        #expect(next.read == 50 && next.write == 10)
    }

    @Test("Sampler returns mounted volumes and IO speeds")
    func returnsValidDiskMetrics() async throws {
        let sampler = DiskSampler()

        let firstMetrics = try await sampler.sample()
        try await Task.sleep(for: .milliseconds(100))

        let metrics = try await sampler.sample()

        #expect(firstMetrics.readBytesPerSecond == 0)
        #expect(firstMetrics.writeBytesPerSecond == 0)
        #expect(!metrics.volumes.isEmpty)
        #expect(metrics.volumes.allSatisfy { $0.totalBytes > 0 })
        #expect(metrics.volumes.allSatisfy { $0.freeBytes <= $0.totalBytes })
        #expect(metrics.volumes.allSatisfy { $0.usageRatio >= 0.0 && $0.usageRatio <= 1.0 })
    }

    @Test("ディスクの着脱時は継続して観測できたデバイスの差分だけを集計する")
    func handlesDeviceChanges() async {
        let sampler = DiskSampler()
        let first = await sampler.calculateSpeed(counters: [1: DiskIOCounters(read: 100, write: 200)], uptime: 10)
        #expect(first.read == 0 && first.write == 0)

        let both = await sampler.calculateSpeed(
            counters: [1: DiskIOCounters(read: 140, write: 210), 2: DiskIOCounters(read: 800, write: 900)],
            uptime: 12
        )
        #expect(both.read == 20 && both.write == 5)

        let remaining = await sampler.calculateSpeed(counters: [2: DiskIOCounters(read: 810, write: 932)], uptime: 14)
        #expect(remaining.read == 5 && remaining.write == 16)
    }

    @Test("Unreadable volumes do not hide readable volumes")
    func skipsUnreadableVolumes() async throws {
        let sampler = DiskSampler()
        let rootURL = URL(fileURLWithPath: "/")
        let missingURL = URL(fileURLWithPath: "/pulse-missing-volume-\(UUID().uuidString)")

        let volumes = try await sampler.sampleVolumes(from: [missingURL, rootURL])

        #expect(volumes.contains { $0.id == rootURL.path(percentEncoded: false) })
    }
}
