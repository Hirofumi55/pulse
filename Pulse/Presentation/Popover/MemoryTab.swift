//
//  MemoryTab.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import SwiftUI

/// メモリ使用量の詳細を表示するタブ。
struct MemoryTab: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var history: [MetricsSnapshot] {
        Array(coordinator.history.suffix(120))
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                summaryCard
                memoryCompositionCard

                MetricCard(
                    title: String(localized: "使用率の推移"),
                    value: latestMemory.map { MetricFormatter.percentage($0.usageRatio) } ?? "--",
                    subtitle: memoryTotalSubtitle,
                    tint: .teal
                ) {
                    SparklineChart(snapshots: history, tint: .teal, yDomain: 0...100) { snapshot in
                        snapshot.memory.usageRatio * 100
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .scrollIndicators(.hidden)
    }

    private var summaryCard: some View {
        HStack(spacing: 14) {
            GaugeView(value: latestMemory?.pressure ?? 0, title: String(localized: "圧力"), tint: pressureTint)

            VStack(alignment: .leading, spacing: 8) {
                memoryText(String(localized: "使用中"), bytes: latestMemory?.usedBytes)
                memoryText(String(localized: "キャッシュ"), bytes: latestMemory?.cachedBytes)
                memoryText(String(localized: "空き"), bytes: latestMemory?.freeBytes)
                memoryText(String(localized: "スワップ"), bytes: latestMemory?.swapUsedBytes)
            }
        }
        .padding(12)
        .pulseGlassPanel(
            cornerRadius: 16,
            tint: .teal,
            materialOpacity: PulseGlassStyle.panelMaterialOpacity(
                for: preferences.popoverBackgroundOpacity,
                blurRadius: preferences.popoverBackgroundBlurRadius
            ),
            tone: .clearBlack
        )
    }

    private var memoryCompositionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("メモリ内訳")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.primary.opacity(0.86))

            GeometryReader { proxy in
                let colors: [Color] = [.teal, .blue, .purple, .white.opacity(0.32), .white.opacity(0.10)]
                let widths = Self.segmentWidths(memory: latestMemory, width: proxy.size.width)
                HStack(spacing: Self.segmentSpacing) {
                    ForEach(widths.indices, id: \.self) { index in
                        Rectangle().fill(colors[index]).frame(width: widths[index])
                    }
                }
            }
            .frame(height: 10)
            .clipShape(Capsule(style: .continuous))
            .animation(
                PulseMotion.resolve(PulseMotion.smooth, reduceMotion: reduceMotion), value: latestMemory?.usedBytes)

            HStack(spacing: 10) {
                legend(String(localized: "App"), color: .teal)
                legend(String(localized: "確保"), color: .blue)
                legend(String(localized: "圧縮"), color: .purple)
                legend(String(localized: "キャッシュ"), color: .white.opacity(0.45))
                legend(String(localized: "空き"), color: .white.opacity(0.18))
            }
        }
        .padding(12)
        .pulseGlassPanel(
            cornerRadius: 16,
            tint: .teal,
            materialOpacity: PulseGlassStyle.panelMaterialOpacity(
                for: preferences.popoverBackgroundOpacity,
                blurRadius: preferences.popoverBackgroundBlurRadius
            ),
            tone: .clearBlack
        )
    }

    private var latestMemory: MemoryMetrics? {
        coordinator.latestSnapshot?.memory
    }

    private var pressureTint: Color {
        let pressure = latestMemory?.pressure ?? 0
        if pressure >= 0.75 {
            return .red
        }
        if pressure >= 0.50 {
            return .orange
        }
        return .teal
    }

    private var memoryTotalSubtitle: String {
        guard let latestMemory else {
            return String(localized: "取得待ち")
        }

        let used = MetricFormatter.bytes(latestMemory.usedBytes, dataUnit: preferences.dataUnit)
        let total = MetricFormatter.bytes(latestMemory.totalBytes, dataUnit: preferences.dataUnit)
        return "\(used) / \(total)"
    }

    private func memoryText(_ title: String, bytes: UInt64?) -> some View {
        HStack {
            Text(title)
                .foregroundStyle(.secondary)
            Spacer()
            Text(bytes.map { MetricFormatter.bytes($0, dataUnit: preferences.dataUnit) } ?? "--")
                .foregroundStyle(.primary)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .font(.system(size: 11, weight: .medium))
    }

    private static let segmentSpacing: CGFloat = 2

    /// 区切り幅を先に確保し、統計値の合計が実メモリを超えた場合も右端を欠けさせない。
    static func segmentWidths(memory: MemoryMetrics?, width: CGFloat) -> [CGFloat] {
        guard let memory, memory.totalBytes > 0 else { return [] }
        let values = [
            memory.appBytes, memory.wiredBytes, memory.compressedBytes, memory.cachedBytes, memory.freeBytes,
        ].map { Double($0) }
        let available = max(0, width - CGFloat(values.count - 1) * segmentSpacing)
        let total = max(Double(memory.totalBytes), values.reduce(0, +))
        return values.map { available * CGFloat($0 / total) }
    }

    private func legend(_ title: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Circle()
                .fill(color)
                .frame(width: 5, height: 5)
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.92)
        }
    }
}
