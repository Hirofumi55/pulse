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
