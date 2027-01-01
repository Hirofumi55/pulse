//
//  MetricsCoordinatorTests.swift
//  PulseTests
//
//  Created by Pulse Project. Licensed under MIT.
//

import Foundation
import Testing

@testable import Pulse

@Suite("Metrics Coordinator Tests")
@MainActor
struct MetricsCoordinatorTests {
    @Test("停止中に設定した間隔は引数なしの開始時にも維持する")
    func preservesConfiguredInterval() async throws {
        let coordinator = MetricsCoordinator(samplingInterval: .seconds(10))
        defer { coordinator.stop() }
        coordinator.updateInterval(.milliseconds(40))
        coordinator.start()
        try await waitForSample(coordinator, count: 2)
        let elapsed = coordinator.history[1].timestamp.timeIntervalSince(coordinator.history[0].timestamp)
        #expect(elapsed < 0.9)
    }

    @Test("無効な間隔を指定しても計測ループを空回りさせない")
    func rejectsInvalidInterval() async throws {
        let coordinator = MetricsCoordinator(samplingInterval: .seconds(10))
        defer { coordinator.stop() }
        coordinator.start(interval: .zero)
        try await waitForSample(coordinator, count: 1)
        coordinator.updateInterval(.seconds(-1))
        try await Task.sleep(for: .milliseconds(100))
        #expect(coordinator.history.count == 1)
    }

    @Test("一時停止中の負荷や通信量を再開直後の計測値に含めない")
    func resumesWithFreshCounters() async throws {
        let coordinator = MetricsCoordinator()
        defer { coordinator.stop() }
        coordinator.start(interval: .seconds(10))
        try await waitForSample(coordinator, count: 1)
        let first = try #require(coordinator.latestSnapshot)
        coordinator.stop()
        try await Task.sleep(for: .milliseconds(120))

        coordinator.start(interval: .seconds(10))
        try await waitForSample(coordinator, count: 2)
        let resumed = try #require(coordinator.latestSnapshot)
        #expect(coordinator.history.first == first)
        #expect(resumed.cpu.totalUsage == 0)
        #expect(resumed.cpu.idleUsage == 0)
        #expect(resumed.cpu.perCoreUsage.allSatisfy { $0 == 0 })
        #expect(resumed.network.totalDownloadBytesPerSecond == 0)
        #expect(resumed.network.totalUploadBytesPerSecond == 0)
        #expect(resumed.disk.readBytesPerSecond == 0)
        #expect(resumed.disk.writeBytesPerSecond == 0)
    }

    @Test("計測直後に更新頻度を切り替えても短い間隔の計測を追加しない")
    func intervalChangesRespectLastSample() async throws {
        let coordinator = MetricsCoordinator()
        defer { coordinator.stop() }
        coordinator.start(interval: .seconds(10))
        try await waitForSample(coordinator, count: 1)
        coordinator.updateInterval(.seconds(1))
        try await Task.sleep(for: .milliseconds(100))
        coordinator.updateInterval(.seconds(10))
        try await Task.sleep(for: .milliseconds(100))
        #expect(coordinator.history.count == 1)
        coordinator.updateInterval(.milliseconds(50))
        try await waitForSample(coordinator, count: 2)
        let elapsed = coordinator.history[1].timestamp.timeIntervalSince(coordinator.history[0].timestamp)
        #expect(elapsed >= 0.2)
    }

    private func waitForSample(_ coordinator: MetricsCoordinator, count: Int) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while coordinator.history.count < count && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(coordinator.history.count >= count)
    }

    @Test("start updates latest snapshot and history")
    func startUpdatesSnapshotAndHistory() async throws {
        let coordinator = MetricsCoordinator(maxHistoryCount: 10)

        coordinator.start(interval: .milliseconds(50))
        try await Task.sleep(for: .milliseconds(180))
        coordinator.stop()

        #expect(coordinator.latestSnapshot != nil)
        #expect(!coordinator.history.isEmpty)
        #expect(coordinator.history.count <= 10)
    }

    @Test("history count does not exceed max count")
    func historyDoesNotExceedLimit() async throws {
        let coordinator = MetricsCoordinator(maxHistoryCount: 2)

        coordinator.start(interval: .milliseconds(20))
        try await Task.sleep(for: .milliseconds(180))
        coordinator.stop()

        #expect(coordinator.history.count <= 2)
    }

    @Test("updateInterval restarts sampling with new interval")
    func updateIntervalRestartsSampling() async throws {
        let coordinator = MetricsCoordinator(maxHistoryCount: 20)

        coordinator.start(interval: .seconds(10))
        let initialDeadline = Date().addingTimeInterval(1)
        while coordinator.history.isEmpty && Date() < initialDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        let countBeforeUpdate = coordinator.history.count
        #expect(countBeforeUpdate >= 1)

        coordinator.updateInterval(.milliseconds(20))
        let updateDeadline = Date().addingTimeInterval(0.6)
        while coordinator.history.count <= countBeforeUpdate && Date() < updateDeadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        coordinator.stop()

        #expect(coordinator.history.count > countBeforeUpdate)
    }

    @Test("stop cancels sampling task")
    func stopCancelsSamplingTask() async throws {
        let coordinator = MetricsCoordinator(maxHistoryCount: 20)

        #expect(!coordinator.isSampling)
        coordinator.start(interval: .milliseconds(30))
        #expect(coordinator.isSampling)
        try await Task.sleep(for: .milliseconds(120))
        coordinator.stop()
        #expect(!coordinator.isSampling)
        let countAfterStop = coordinator.history.count

        try await Task.sleep(for: .milliseconds(120))

        #expect(coordinator.history.count == countAfterStop)
    }

    @Test("最後の所有者を解放したら計測ループも終了する")
    func releasesSamplingOwner() async throws {
        var owner: MetricsCoordinator? = MetricsCoordinator()
        let reference = { [weak owner] in owner }
        owner?.start(interval: .seconds(10))
        let deadline = ContinuousClock.now + .seconds(2)
        while owner?.latestSnapshot == nil && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(owner?.latestSnapshot != nil)
        owner = nil
        let released = reference() == nil
        #expect(released)
        reference()?.stop()
    }

    @Test("項目別に10回連続で失敗した場合のみ警告し、復旧時に解除する")
    func warnsAndRecoversIndependently() throws {
        let coordinator = MetricsCoordinator()
        let disk = DiskMetrics(volumes: [], readBytesPerSecond: 42, writeBytesPerSecond: 9)
        coordinator.recordSample(cpu: nil, memory: nil, disk: disk, network: nil)
        let initial = try #require(coordinator.latestSnapshot)
        for _ in 0..<9 {
            coordinator.recordSample(cpu: initial.cpu, memory: initial.memory, disk: nil, network: nil)
        }
        #expect(coordinator.unavailableSources == ["ネットワーク"])
        #expect(coordinator.latestSnapshot?.disk == disk)
        coordinator.recordSample(cpu: initial.cpu, memory: initial.memory, disk: nil, network: initial.network)
        #expect(coordinator.unavailableSources == ["ディスク"])
        coordinator.recordSample(cpu: initial.cpu, memory: initial.memory, disk: disk, network: initial.network)
        #expect(coordinator.unavailableSources.isEmpty)
    }

    @Test("時計を戻しても履歴の時刻は重複せず、直近1分のみを集計する")
    func correctsHistoryRange() {
        let coordinator = MetricsCoordinator()
        for time in [0, 15, 80, 75, 75] {
            coordinator.recordSample(
                cpu: nil, memory: nil, disk: nil, network: nil,
                timestamp: Date(timeIntervalSinceReferenceDate: Double(time))
            )
        }
        #expect(coordinator.history.map { $0.timestamp.timeIntervalSinceReferenceDate } == [0, 15, 75])
        #expect(OverviewTab.visibleSamples(coordinator.history).count == 2)
        #expect(OverviewTab.visibleSamples([]).isEmpty)
    }

    @Test("履歴のポインタは最寄りの実測値を選び、空白期間には値を表示しない")
    func selectsNearestMeasurement() {
        let coordinator = MetricsCoordinator()
        for time in [0, 30, 40, 60] {
            coordinator.recordSample(
                cpu: nil, memory: nil, disk: nil, network: nil,
                timestamp: Date(timeIntervalSinceReferenceDate: Double(time))
            )
        }
        let samples = OverviewTab.visibleSamples(coordinator.history)
        func timestamp(at fraction: CGFloat) -> TimeInterval? {
            OverviewTab.nearestSample(in: samples, fraction: fraction)?.timestamp.timeIntervalSinceReferenceDate
        }
        #expect(OverviewTab.nearestSample(in: [], fraction: 0.5) == nil)
        #expect(timestamp(at: 0) == 0)
        #expect(timestamp(at: 0.25) == nil)
        #expect(timestamp(at: 0.55) == 30)
        #expect(timestamp(at: 0.60) == 40)
        #expect(timestamp(at: 1) == 60)
    }

    @Test("履歴の先頭が切れた場合も最寄りの値と等距離時の選択を維持する")
    func hoverMatchesLinearSearch() {
        let coordinator = MetricsCoordinator()
        for time in [0, 12, 22, 25, 30, 50, 60, 72] {
            coordinator.recordSample(
                cpu: nil, memory: nil, disk: nil, network: nil,
                timestamp: Date(timeIntervalSinceReferenceDate: Double(time))
            )
        }
        let samples = OverviewTab.visibleSamples(coordinator.history)
        #expect(samples.startIndex == 1)
        for step in 0...120 {
            let fraction = CGFloat(step) / 120
            let target = Date(timeIntervalSinceReferenceDate: 72 + (Double(fraction) - 1) * 60)
            let closest = samples.min {
                abs($0.timestamp.timeIntervalSince(target)) < abs($1.timestamp.timeIntervalSince(target))
            }
            let expected = closest.flatMap { abs($0.timestamp.timeIntervalSince(target)) <= 5 ? $0 : nil }
            #expect(OverviewTab.nearestSample(in: samples, fraction: fraction) == expected)
        }
        #expect(OverviewTab.nearestSample(in: samples, fraction: .nan) == nil)
    }

    @Test("連続した開始と停止の後に古い結果が混ざらず、再開できる")
    func cancelsSupersededTasks() async throws {
        let coordinator = MetricsCoordinator()
        for _ in 0..<30 {
            coordinator.start(interval: .seconds(3))
            coordinator.updateInterval(.seconds(1))
            coordinator.stop()
        }
        try await Task.sleep(for: .milliseconds(60))
        #expect(coordinator.history.isEmpty)
        coordinator.start(interval: .seconds(10))
        coordinator.start(interval: .seconds(10))
        let deadline = ContinuousClock.now + .seconds(2)
        while coordinator.history.isEmpty && ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        coordinator.stop()
        #expect(coordinator.history.count == 1)
    }
}
