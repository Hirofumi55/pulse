//
//  MetricsCoordinator.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import Foundation
import Observation
import os

private let logger = Logger(category: .sampler)

/// 全 Sampler を統括し、最新スナップショットと短期履歴を管理する。
@Observable
@MainActor
final class MetricsCoordinator {
    private(set) var latestSnapshot: MetricsSnapshot?
    private(set) var history: [MetricsSnapshot] = []

    /// 現在サンプリングを実行しているかどうか。
    var isSampling: Bool { samplingTask != nil }

    private enum Source: String, CaseIterable {
        case cpu = "CPU"
        case memory = "メモリ"
        case disk = "ディスク"
        case network = "ネットワーク"
    }

    private static let warningThreshold = 10
    @ObservationIgnored private var failures: [Source: Int] = [:]
    private(set) var unavailableSources: [String] = []

    private let maxHistoryCount: Int
    private let cpuSampler = CPUSampler()
    private let memorySampler = MemorySampler()
    private let diskSampler = DiskSampler()
    private let networkSampler = NetworkSampler()

    private var samplingTask: Task<Void, Never>?
    private var samplingInterval: Duration

    /// Coordinator を作成する。
    init(maxHistoryCount: Int = 300, samplingInterval: Duration = .seconds(1)) {
        self.maxHistoryCount = max(1, maxHistoryCount)
        self.samplingInterval = samplingInterval
    }

    /// 指定間隔でサンプリングを開始する。
    func start(interval: Duration = .seconds(1)) {
        if samplingTask != nil, samplingInterval == interval {
            return
        }

        samplingInterval = interval
        samplingTask?.cancel()
        samplingTask = Task { [weak self] in
            // 待機中に所有者を保持しない。停止後の古いタスクは結果を反映しない。
            while !Task.isCancelled {
                guard let delay = await self?.sampleOnce() else { return }
                do {
                    try await Task.sleep(for: delay)
                } catch {
                    return
                }
            }
        }
        logger.debug("Sampling started")
    }

    /// サンプリングを停止する。
    func stop() {
        if samplingTask != nil {
            logger.debug("Sampling stopped")
        }
        samplingTask?.cancel()
        samplingTask = nil
    }

    /// サンプリング間隔を更新する。
    func updateInterval(_ interval: Duration) {
        guard samplingInterval != interval else {
            return
        }

        logger.debug("Sampling interval updated")

        if samplingTask != nil {
            start(interval: interval)
        } else {
            samplingInterval = interval
        }
    }

    private func sampleOnce() async -> Duration? {
        async let cpu = Self.read(cpuSampler, source: .cpu)
        async let memory = Self.read(memorySampler, source: .memory)
        async let disk = Self.read(diskSampler, source: .disk)
        async let network = Self.read(networkSampler, source: .network)
        let results = await (cpu, memory, disk, network)
        guard !Task.isCancelled else { return nil }
        recordSample(cpu: results.0, memory: results.1, disk: results.2, network: results.3)
        return samplingInterval
    }

    private static func read<Reader: Sampler>(_ reader: Reader, source: Source) async -> Reader.Output? {
        do {
            try Task.checkCancellation()
            return try await reader.sample()
        } catch {
            if !Task.isCancelled {
                // ボリューム名やパスを含み得る例外の内容はログに残さない。
                logger.error("計測失敗: \(source.rawValue, privacy: .public)")
            }
            return nil
        }
    }

    /// 1回分をまとめて確定し、失敗した項目だけ前回値を使う。
    func recordSample(
        cpu: CPUMetrics?, memory: MemoryMetrics?, disk: DiskMetrics?, network: NetworkMetrics?,
        timestamp: Date = .now
    ) {
        recordFailure(cpu == nil, for: .cpu)
        recordFailure(memory == nil, for: .memory)
        recordFailure(disk == nil, for: .disk)
        recordFailure(network == nil, for: .network)
        let unavailable = Source.allCases.filter { failures[$0] == Self.warningThreshold }.map(\.rawValue)
        if unavailable != unavailableSources { unavailableSources = unavailable }

        let snapshot = MetricsSnapshot(
            timestamp: timestamp,
            cpu: cpu ?? latestSnapshot?.cpu ?? Self.emptyCPU(),
            memory: memory ?? latestSnapshot?.memory ?? Self.emptyMemory(),
            disk: disk ?? latestSnapshot?.disk
                ?? DiskMetrics(volumes: [], readBytesPerSecond: 0, writeBytesPerSecond: 0),
            network: network ?? latestSnapshot?.network ?? NetworkMetrics(interfaces: [])
        )
        appendSnapshot(snapshot)
    }

    private func recordFailure(_ failed: Bool, for source: Source) {
        failures[source] = failed ? min((failures[source] ?? 0) + 1, Self.warningThreshold) : 0
    }

    private func appendSnapshot(_ snapshot: MetricsSnapshot) {
        // 時計を戻した場合は、グラフの時系列と識別子の一意性を保つ。
        while let previous = history.last, previous.timestamp >= snapshot.timestamp {
            history.removeLast()
        }
        latestSnapshot = snapshot
        history.append(snapshot)

        if history.count > maxHistoryCount {
            history.removeFirst(history.count - maxHistoryCount)
        }
    }

    private static func emptyCPU() -> CPUMetrics {
        let logicalCoreCount = ProcessInfo.processInfo.activeProcessorCount
        return CPUMetrics(
            totalUsage: 0,
            userUsage: 0,
            systemUsage: 0,
            idleUsage: 0,
            perCoreUsage: Array(repeating: 0, count: logicalCoreCount),
            physicalCoreCount: ProcessInfo.processInfo.processorCount,
            logicalCoreCount: logicalCoreCount
        )
    }

    private static func emptyMemory() -> MemoryMetrics {
        MemoryMetrics(
            totalBytes: ProcessInfo.processInfo.physicalMemory,
            appBytes: 0,
            wiredBytes: 0,
            compressedBytes: 0,
            cachedBytes: 0,
            freeBytes: 0,
            swapUsedBytes: 0,
            pressure: 0
        )
    }
}
