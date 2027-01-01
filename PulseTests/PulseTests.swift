//
//  PulseTests.swift
//  PulseTests
//
//  Created by Pulse Project. Licensed under MIT.
//

import SwiftUI
import Testing

@testable import Pulse

@Suite("Pulse 初期テスト")
struct PulseTests {
    @Test("6言語のタブ、エラー、アプリ名をバンドルから読み出せる")
    func localizedResources() throws {
        let labels = [
            "ja": ["概要", "メモリ", "ストレージ", "ネットワーク", "ディスク"],
            "en": ["Overview", "Memory", "Storage", "Network", "Disk"],
            "zh-Hant": ["總覽", "記憶體", "儲存空間", "網路", "磁碟"],
            "ko": ["개요", "메모리", "저장 공간", "네트워크", "디스크"],
            "es-MX": ["Resumen", "Memoria", "Disco", "Red", "Disco"],
            "pt-BR": ["Resumo", "Memória", "Disco", "Rede", "Disco"],
        ]
        for (language, expected) in labels {
            let url = try #require(Bundle.main.url(forResource: language, withExtension: "lproj"))
            let bundle = try #require(Bundle(url: url))
            let keys = ["概要", "メモリ", "ストレージ", "ネットワーク", "ディスク"]
            let actual = keys.map { bundle.localizedString(forKey: $0, value: "missing", table: nil) }
            #expect(actual == expected)
            let name = bundle.localizedString(forKey: "CFBundleDisplayName", value: "missing", table: "InfoPlist")
            #expect(name == "Pulse")
        }
    }

    @Test("外部ディスプレイでもメニューバー自身のクリックを外側のクリックとして扱わない")
    func distinguishesMenuBarClick() {
        let frame = CGRect(x: -640, y: 1200, width: 160, height: 24)
        let button = CGPoint(x: -560, y: 1212)
        #expect(!PopoverTransition.shouldDismiss(at: button, buttonFrame: frame))
        #expect(PopoverTransition.shouldDismiss(at: CGPoint(x: -560, y: 1199), buttonFrame: frame))
        #expect(PopoverTransition.shouldDismiss(at: button, buttonFrame: nil))
    }

    @Test("閉じるアニメーション中のクリックは終了通知で一度だけ反映する")
    func reopensAfterDelayedClose() {
        var state = PopoverTransition()
        #expect(state.toggle(isShown: true) == .close)
        #expect(state.toggle(isShown: true) == .wait)
        state.willClose()
        let reopen = state.didClose()
        let duplicate = state.didClose()
        #expect(reopen)
        #expect(!duplicate)
        #expect(state.toggle(isShown: false) == .open)
    }

    @Test("閉じる途中の再クリックやフォーカス移動で再表示を取り消せる")
    func cancelsQueuedReopen() {
        var state = PopoverTransition()
        state.willClose()
        #expect(state.toggle(isShown: false) == .wait)
        #expect(state.toggle(isShown: false) == .wait)
        let afterTwoClicks = state.didClose()
        #expect(!afterTwoClicks)
        state.willClose()
        #expect(state.toggle(isShown: true) == .wait)
        state.cancelReopen()
        let afterFocusChange = state.didClose()
        #expect(!afterFocusChange)
    }

    @Test("履歴は実測時間に合わせて進み、休止中は線を結ばない")
    func traceUsesElapsedTimeAndPreservesGaps() {
        let points = [CGPoint(x: 100, y: 0.2), CGPoint(x: 103, y: 0.4), CGPoint(x: 130, y: 0.6)]
        var trace = TracePath(points: points, endTime: 130, ceiling: 1)
        let bounds = CGRect(x: 0, y: 0, width: 60, height: 100)
        var starts: [CGPoint] = []
        func recordStart(_ element: Path.Element) {
            if case .move(let position) = element { starts.append(position) }
        }

        trace.path(in: bounds).forEach(recordStart)
        #expect(starts == [CGPoint(x: 30, y: 80), CGPoint(x: 60, y: 40)])
        // 次のサンプルへの遷移途中では、時間軸だけが連続的に移動する。
        trace.animatableData = AnimatablePair(131.5, 1)
        #expect(trace.path(in: bounds).currentPoint == CGPoint(x: 58.5, y: 40))
    }

    @Test("ログカテゴリ名が保持される")
    func logCategoryRawValue() {
        #expect(LogCategory.app.rawValue == "App")
    }

    @Test("Phase 1 の表示項目が判定できる")
    func phaseOneDisplayItems() {
        #expect(DisplayItem.cpuUsage.isAvailableInPhase1)
        #expect(DisplayItem.memoryUsage.displayName == String(localized: "メモリ使用率"))
        #expect(!DisplayItem.gpuUsage.isAvailableInPhase1)
    }

    @Test("ガラス表現は透過度とブラー設定を反映する")
    func glassStyleRespondsToOpacityAndBlur() {
        let lowBlur = PulseGlassStyle.backdropMaterialOpacity(for: 0.28, blurRadius: 0)
        let highBlur = PulseGlassStyle.backdropMaterialOpacity(for: 0.28, blurRadius: 30)
        let lowOpacity = PulseGlassStyle.panelMaterialOpacity(for: 0.08, blurRadius: 20)
        let highOpacity = PulseGlassStyle.panelMaterialOpacity(for: 0.9, blurRadius: 20)

        #expect(lowBlur == 0)
        #expect(highBlur - lowBlur > 0.5)
        #expect(highOpacity - lowOpacity > 0.2)
    }

    @Test("黒基調ガラスは通常トーンより濃く表示される")
    func clearBlackGlassToneIsDarkerThanAdaptiveTone() {
        #expect(
            PulseGlassTone.clearBlack.baseOpacityMultiplier > PulseGlassTone.adaptive.baseOpacityMultiplier
        )
        #expect(
            PulseGlassTone.clearBlack.backdropBaseOpacity(for: 0.28)
                > PulseGlassTone.adaptive.backdropBaseOpacity(for: 0.28)
        )
        #expect(
            PulseGlassTone.clearBlack.backdropBaseOpacity(for: 0.8)
                > PulseGlassTone.clearBlack.backdropBaseOpacity(for: 0.2)
        )
        #expect(
            PulseGlassTone.clearBlack.panelBaseOpacity(for: 0.42)
                > PulseGlassTone.adaptive.panelBaseOpacity(for: 0.42)
        )
        #expect(PulseGlassTone.clearBlack.shadowOpacity > PulseGlassTone.adaptive.shadowOpacity)
    }

    @Test("ポップオーバー背景は透過度設定を十分な幅で反映する")
    func popoverBackdropRespondsToOpacity() {
        let lowOpacity = PulseGlassTone.clearBlack.backdropBaseOpacity(for: 0.08)
        let highOpacity = PulseGlassTone.clearBlack.backdropBaseOpacity(for: 0.9)

        #expect(lowOpacity < 0.25)
        #expect(highOpacity > 0.7)
        #expect(highOpacity - lowOpacity > 0.5)
    }

    @Test("VolumeInfo と NetworkMetrics は境界値で安全に計算される")
    func domainMetricsHandleBoundaryValuesSafely() {
        let volume = VolumeInfo(id: "/Volumes/Test", name: "Test", totalBytes: 100, freeBytes: 150, isInternal: false)
        #expect(volume.usedBytes == 0)
        #expect(volume.usageRatio == 0)

        let network = NetworkMetrics(interfaces: [
            InterfaceInfo(
                id: "en0",
                displayName: "en0",
                downloadBytesPerSecond: .max,
                uploadBytesPerSecond: .max,
                isActive: true
            ),
            InterfaceInfo(
                id: "en1",
                displayName: "en1",
                downloadBytesPerSecond: 10,
                uploadBytesPerSecond: 10,
                isActive: true
            ),
        ])
        #expect(network.totalDownloadBytesPerSecond == .max)
        #expect(network.totalUploadBytesPerSecond == .max)
        #expect(MetricFormatter.percentage(.nan) == "--")
        #expect(MetricFormatter.percentage(.infinity) == "--")
    }

    @Test("メモリの内訳が総量を超えても表示値が範囲内に収まる")
    func boundsMemoryUsage() {
        let memory = MemoryMetrics(
            totalBytes: 100, appBytes: 95, wiredBytes: .max, compressedBytes: 20,
            cachedBytes: 0, freeBytes: 0, swapUsedBytes: 0, pressure: 0
        )
        #expect(memory.usedBytes == 100)
        #expect(memory.usageRatio == 1)
        #expect(MetricFormatter.percentage(.greatestFiniteMagnitude) == 1.0.formatted(.percent))
    }

    @Test("メモリ内訳は区切りを含めて指定幅に収まり、空き領域が欠けない")
    @MainActor
    func memorySegmentsFit() {
        let memory = MemoryMetrics(
            totalBytes: 100, appBytes: 50, wiredBytes: 20, compressedBytes: 10,
            cachedBytes: 20, freeBytes: 10, swapUsedBytes: 0, pressure: 0
        )
        let widths = MemoryTab.segmentWidths(memory: memory, width: 118)
        #expect(widths == [50, 20, 10, 20, 10])
        #expect(MemoryTab.segmentWidths(memory: nil, width: 118).isEmpty)
        #expect(MemoryTab.segmentWidths(memory: memory, width: 4).allSatisfy { $0 == 0 })
    }

    @Test("ポップオーバータブ構成と Reduce Motion 設定が正しく機能する")
    func popoverTabsAndMotionRespectAccessibility() {
        #expect(PopoverTab.allCases == [.overview, .cpu, .memory, .storage, .network])
        #expect(
            PopoverTab.allCases.map(\.title) == [
                String(localized: "概要"), "CPU", String(localized: "メモリ"),
                String(localized: "ストレージ"), String(localized: "ネットワーク"),
            ])
        #expect(PulseMotion.resolve(PulseMotion.snappy, reduceMotion: true) == nil)
        #expect(PulseMotion.resolve(PulseMotion.smooth, reduceMotion: false) != nil)
    }
}
