//
//  OverviewTab.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import SwiftUI

/// 現在の計測値と直近1分の履歴を一覧にする。
struct OverviewTab: View {
    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore
    let onSelectTab: (PopoverTab) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @Environment(\.pixelLength) private var pixelLength

    private struct Metric {
        let title: String
        let icon: String
        let tab: PopoverTab

        var tint: Color {
            switch tab {
            case .cpu: InspectorTint.amber
            case .memory, .network: InspectorTint.aqua
            case .storage: InspectorTint.lavender
            case .overview: .primary
            }
        }
    }
    private struct Flow {
        let key: KeyPath<MetricsSnapshot, UInt64>
        let spoken: String
        var symbol: String?
    }

    private var latest: MetricsSnapshot? { coordinator.latestSnapshot }
    static func visibleSamples(_ samples: [MetricsSnapshot]) -> ArraySlice<MetricsSnapshot> {
        guard let end = samples.last?.timestamp else { return [] }
        return samples.drop { end.timeIntervalSince($0.timestamp) > 60 }
    }

    static func nearestSample(in samples: ArraySlice<MetricsSnapshot>, fraction: CGFloat) -> MetricsSnapshot? {
        guard fraction.isFinite, let end = samples.last?.timestamp else { return nil }
        let target = end.addingTimeInterval((Double(fraction) - 1) * 60)
        // 時刻順に並んだ履歴で、対象時刻を挟む2点だけを比較する。等距離なら手前を選ぶ。
        var lower = samples.startIndex
        var upper = samples.endIndex
        while lower < upper {
            let middle = lower + (upper - lower) / 2
            if samples[middle].timestamp < target {
                lower = middle + 1
            } else {
                upper = middle
            }
        }
        let neighbors = samples[max(samples.startIndex, lower - 1)..<min(samples.endIndex, lower + 1)]
        let nearest = neighbors.min {
            abs($0.timestamp.timeIntervalSince(target)) < abs($1.timestamp.timeIntervalSince(target))
        }
        // 通常の最長計測間隔は10秒。長い停止区間の中央にはカーソルを表示しない。
        guard let nearest, abs(nearest.timestamp.timeIntervalSince(target)) <= 5 else { return nil }
        return nearest
    }

    private var history: [MetricsSnapshot] {
        guard let end = latest?.timestamp else { return [] }
        // 左端を通過する点も残し、グラフ更新時の途切れを防ぐ。
        return coordinator.history.suffix(65).filter { end.timeIntervalSince($0.timestamp) <= 75 }
    }

    var body: some View {
        let samples = history
        VStack(spacing: 14) {
            metricsList(samples)
            CPUHistory(samples: samples)
                .padding(.horizontal, 5)
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 15)
    }

    private func metricsList(_ samples: [MetricsSnapshot]) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        return VStack(spacing: 0) {
            cpuRow
            separator
            capacityRows
            separator
            activityRow(
                Metric(title: String(localized: "ネットワーク"), icon: "globe", tab: .network), samples: samples,
                first: Flow(
                    key: \.network.totalDownloadBytesPerSecond, spoken: String(localized: "受信"), symbol: "arrow.down"),
                second: Flow(
                    key: \.network.totalUploadBytesPerSecond, spoken: String(localized: "送信"), symbol: "arrow.up")
            )
            separator
            activityRow(
                Metric(title: String(localized: "ディスク I/O"), icon: "arrow.up.arrow.down.square", tab: .storage),
                samples: samples,
                first: Flow(key: \.disk.readBytesPerSecond, spoken: String(localized: "読込")),
                second: Flow(key: \.disk.writeBytesPerSecond, spoken: String(localized: "書込"))
            )
        }
        .padding(4)
        .background(shape.fill(reduceTransparency ? Color(white: 0.19) : .white.opacity(0.046)))
        .overlay(shape.strokeBorder(.white.opacity(0.095), lineWidth: 0.75).allowsHitTesting(false))
    }

    private var separator: some View {
        Rectangle().fill(.white.opacity(0.105)).frame(height: pixelLength)
            .padding(.leading, 40).padding(.trailing, 12)
    }

    private var cpuRow: some View {
        let cpu = latest?.cpu
        let detail = String(localized: "ユーザー \(percent(cpu?.userUsage))　システム \(percent(cpu?.systemUsage))")
        return metricRow(
            Metric(title: "CPU", icon: "cpu", tab: .cpu),
            value: String(localized: "\(percent(cpu?.totalUsage))、\(detail)")
        ) {
            CoreLoadBars(values: cpu?.perCoreUsage ?? [])
        } readout: {
            number(percent(cpu?.totalUsage))
        }
    }

    private var capacityRows: some View {
        let memory = latest?.memory
        let volumes = latest?.disk.volumes ?? []
        let volume = volumes.first(where: \.isInternal) ?? volumes.first
        let storageMetric = Metric(title: String(localized: "ストレージ"), icon: "internaldrive", tab: .storage)
        return Group {
            metricRow(
                Metric(title: String(localized: "メモリ"), icon: "memorychip", tab: .memory),
                value: percent(memory?.usageRatio)
            ) {
                CapacityMeter(ratio: memory?.usageRatio, tint: InspectorTint.aqua)
            } readout: {
                number(percent(memory?.usageRatio))
            }
            separator
            metricRow(storageMetric, value: percent(volume?.usageRatio)) {
                CapacityMeter(ratio: volume?.usageRatio, tint: InspectorTint.lavender)
            } readout: {
                number(percent(volume?.usageRatio))
            }
        }
    }

    private func activityRow(
        _ metric: Metric, samples: [MetricsSnapshot], first: Flow, second: Flow
    ) -> some View {
        let peak = Self.visibleSamples(samples).reduce(UInt64.zero) { result, sample in
            max(result, sample[keyPath: first.key], sample[keyPath: second.key])
        }
        let ceiling = Double(peak)
        let firstRate = rate(latest?[keyPath: first.key])
        let secondRate = rate(latest?[keyPath: second.key])
        return metricRow(
            metric,
            value: String(localized: "\(first.spoken) \(firstRate)、\(second.spoken) \(secondRate)")
        ) {
            VStack(spacing: 3) {
                HistoryTrace(
                    samples: samples, value: { Double($0[keyPath: first.key]) }, ceiling: ceiling,
                    color: InspectorTint.aqua)
                HistoryTrace(
                    samples: samples, value: { Double($0[keyPath: second.key]) }, ceiling: ceiling,
                    color: InspectorTint.lavender)
            }
            .frame(height: 28)
        } readout: {
            VStack(alignment: .trailing, spacing: 3) {
                rateLine(first, firstRate, tint: InspectorTint.aqua)
                rateLine(second, secondRate, tint: InspectorTint.lavender)
            }
        }
    }

    private func rateLine(_ flow: Flow, _ value: String, tint: Color) -> some View {
        HStack(spacing: 6) {
            if let symbol = flow.symbol {
                Image(systemName: symbol)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(tint)
            } else {
                Text(flow.spoken).font(.system(size: 10)).foregroundStyle(.secondary)
                    .minimumScaleFactor(0.84)
            }
            Text(value).font(.system(size: 12, weight: .medium)).monospacedDigit()
                .minimumScaleFactor(0.8)
                .frame(minWidth: 55, alignment: .trailing)
                .contentTransition(reduceMotion ? .identity : .numericText())
                .animation(PulseMotion.resolve(PulseMotion.numeric, reduceMotion: reduceMotion), value: value)
        }
    }

    private func metricRow<Meter: View, Readout: View>(
        _ metric: Metric, value: String,
        @ViewBuilder meter: () -> Meter, @ViewBuilder readout: () -> Readout
    ) -> some View {
        Button {
            onSelectTab(metric.tab)
        } label: {
            HStack(spacing: 8) {
                HStack(spacing: 9) {
                    Image(systemName: metric.icon)
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(metric.tint)
                        .frame(width: 20)
                    Text(metric.title).font(.system(size: 12.5, weight: .medium)).minimumScaleFactor(0.75)
                }
                .frame(width: 104, alignment: .leading)
                meter().frame(maxWidth: .infinity)
                readout()
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(minWidth: 92, alignment: .trailing)
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(height: 50)
            .contentShape(Rectangle())
        }
        .buttonStyle(InspectorRowStyle())
        .accessibilityLabel("\(metric.title)の詳細")
        .accessibilityValue(value)
    }

    private func number(_ value: String) -> some View {
        Text(value)
            .font(.system(size: 18, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(PulseMotion.resolve(PulseMotion.numeric, reduceMotion: reduceMotion), value: value)
    }

    private func percent(_ ratio: Double?) -> String {
        ratio.map(MetricFormatter.percentage) ?? "—"
    }

    private func rate(_ bytes: UInt64?) -> String {
        bytes.map { MetricFormatter.bytesPerSecond($0, dataUnit: preferences.dataUnit) } ?? "—"
    }
}

private struct InspectorRowStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        configuration.label
            .offset(x: hovered && !reduceMotion ? -6 : 0)
            .overlay(alignment: .trailing) {
                if hovered {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.trailing, 2)
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: -3)))
                        .accessibilityHidden(true)
                }
            }
            .background(shape.fill(.white.opacity(pressed ? 0.14 : hovered ? 0.075 : 0)))
            .scaleEffect(pressed && !reduceMotion ? 0.982 : 1)
            .contentShape(shape)
            .onHover { hovered = $0 }
            .animation(PulseMotion.resolve(.smooth(duration: 0.18), reduceMotion: reduceMotion), value: hovered)
            .animation(
                PulseMotion.resolve(
                    pressed ? .easeOut(duration: 0.08) : PulseMotion.snappy,
                    reduceMotion: reduceMotion), value: pressed)
    }
}

/// ポインタ位置に最も近い実測値を凡例に表示する。
private struct CPUHistory: View {
    let samples: [MetricsSnapshot]
    private let visible: ArraySlice<MetricsSnapshot>
    private let ceiling: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.pixelLength) private var pixelLength
    @State private var pointerFraction: CGFloat?
    private let axisWidth: CGFloat = 32
    private let inset: CGFloat = 4

    // ポインタ移動のたびに表示範囲と縦軸を再計算しない。
    init(samples: [MetricsSnapshot]) {
        self.samples = samples
        visible = OverviewTab.visibleSamples(samples)
        let peak = visible.reduce(0.0) { max($0, $1.cpu.userUsage, $1.cpu.systemUsage) }
        ceiling = min(1, max(0.25, ceil(peak * 4) / 4))
    }

    var body: some View {
        let focused = pointerFraction.flatMap { OverviewTab.nearestSample(in: visible, fraction: $0) }
        let current = focused ?? visible.last
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .firstTextBaseline) {
                Text("CPUの履歴").font(.system(size: 13, weight: .semibold)).foregroundStyle(.primary)
                Spacer()
                if let focused {
                    Text(focused.timestamp, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                } else {
                    Text("直近1分")
                }
            }
            .font(.caption)
            .foregroundStyle(.primary.opacity(0.80))
            .animation(PulseMotion.resolve(.easeOut(duration: 0.14), reduceMotion: reduceMotion), value: focused != nil)

            GeometryReader { proxy in
                ZStack {
                    VStack(spacing: 0) {
                        guide(MetricFormatter.percentage(ceiling))
                        Spacer()
                        guide("")
                        Spacer()
                        guide(MetricFormatter.percentage(0))
                    }
                    ZStack {
                        HistoryTrace(
                            samples: samples, value: { $0.cpu.userUsage }, ceiling: ceiling,
                            color: InspectorTint.amber, filled: true)
                        HistoryTrace(
                            samples: samples, value: { $0.cpu.systemUsage }, ceiling: ceiling,
                            color: InspectorTint.lavender, filled: true)
                        if let focused, let end = visible.last?.timestamp {
                            cursor(focused, end: end, ceiling: ceiling, size: proxy.size)
                                .transition(.opacity)
                        }
                    }
                    .padding(.trailing, axisWidth)
                    .padding(.vertical, inset)
                    if visible.count < 2 {
                        Text("履歴を収集中").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .contentShape(Rectangle())
                .onContinuousHover { phase in
                    switch phase {
                    case .active(let location):
                        pointerFraction = min(max(location.x / max(1, proxy.size.width - axisWidth), 0), 1)
                    case .ended:
                        pointerFraction = nil
                    }
                }
            }

            HStack(spacing: 20) {
                legend(String(localized: "ユーザー"), value: current?.cpu.userUsage, color: InspectorTint.amber)
                legend(String(localized: "システム"), value: current?.cpu.systemUsage, color: InspectorTint.lavender)
            }
        }
    }

    private func guide(_ title: String) -> some View {
        HStack(spacing: 3) {
            Rectangle().fill(.white.opacity(0.11)).frame(height: pixelLength)
            Text(title).font(.system(size: 9)).foregroundStyle(.secondary)
                .frame(width: axisWidth - 3, height: 10, alignment: .trailing)
        }
        .accessibilityHidden(true)
    }

    private func cursor(_ sample: MetricsSnapshot, end: Date, ceiling: Double, size: CGSize) -> some View {
        let position = (1 - end.timeIntervalSince(sample.timestamp) / 60) * (size.width - axisWidth)
        return ZStack(alignment: .topLeading) {
            Rectangle().fill(.white.opacity(0.4)).frame(width: 1).offset(x: position - 0.5)
            point(sample.cpu.userUsage, ceiling: ceiling, color: InspectorTint.amber, height: size.height - inset * 2)
                .offset(x: position)
            point(
                sample.cpu.systemUsage, ceiling: ceiling, color: InspectorTint.lavender, height: size.height - inset * 2
            )
            .offset(x: position)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private func point(_ value: Double, ceiling: Double, color: Color, height: CGFloat) -> some View {
        Circle().fill(color)
            .overlay(Circle().strokeBorder(.white, lineWidth: 1.25))
            .frame(width: 7, height: 7)
            .offset(x: -3.5, y: 1 + (1 - value / ceiling) * (height - 2) - 3.5)
    }

    private func legend(_ title: String, value: Double?, color: Color) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title).foregroundStyle(.secondary)
            Text(value.map(MetricFormatter.percentage) ?? "—")
                .monospacedDigit()
                .fontWeight(.medium)
        }
        .font(.system(size: 11))
        .accessibilityElement(children: .combine)
    }
}
