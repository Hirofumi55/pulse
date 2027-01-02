//
//  NetworkTab.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import Charts
import SwiftUI

/// ネットワークインターフェースと通信速度を表示するタブ。
struct NetworkTab: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale

    private static let downloadLabel = String(localized: "受信")
    private static let uploadLabel = String(localized: "送信")

    let coordinator: MetricsCoordinator
    let preferences: PreferencesStore

    private struct SpeedPoint {
        let timestamp: Date
        let download: UInt64
        let upload: UInt64
        let baseline: UInt64 = 0
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                MetricCard(
                    title: String(localized: "通信速度"), value: downloadValue, subtitle: uploadSubtitle, tint: .cyan
                ) {
                    speedChart
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("インターフェース")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.primary.opacity(0.86))
                        .padding(.horizontal, 2)

                    let opacity = PulseGlassStyle.panelMaterialOpacity(
                        for: preferences.popoverBackgroundOpacity,
                        blurRadius: preferences.popoverBackgroundBlurRadius
                    )
                    ForEach(coordinator.latestSnapshot?.network.interfaces ?? []) { interface in
                        InterfaceRow(
                            interface: interface, dataUnit: preferences.dataUnit,
                            locale: locale, materialOpacity: opacity
                        )
                        .equatable()
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
        .scrollIndicators(.hidden)
    }

    private var downloadValue: String {
        guard let network = coordinator.latestSnapshot?.network else {
            return "--/s"
        }

        return MetricFormatter.bytesPerSecond(network.totalDownloadBytesPerSecond, dataUnit: preferences.dataUnit)
    }

    private var uploadSubtitle: String {
        guard let network = coordinator.latestSnapshot?.network else {
            return String(localized: "待機中")
        }

        let upload = MetricFormatter.bytesPerSecond(network.totalUploadBytesPerSecond, dataUnit: preferences.dataUnit)
        return String(localized: "送信 \(upload)")
    }

    private var speedChart: some View {
        let points = coordinator.history.suffix(120).map {
            SpeedPoint(
                timestamp: $0.timestamp,
                download: $0.network.totalDownloadBytesPerSecond,
                upload: $0.network.totalUploadBytesPerSecond
            )
        }
        let gradient = LinearGradient(
            colors: [Color.cyan.opacity(0.26), Color.cyan.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
        let stroke = StrokeStyle(lineWidth: 1.6, lineCap: .round)

        return Chart {
            if #available(macOS 15, *) {
                AreaPlot(
                    points,
                    x: .value("時刻", \.timestamp),
                    yStart: .value("下限", \.baseline),
                    yEnd: .value("受信", \.download)
                )
                .foregroundStyle(gradient)
                .interpolationMethod(.monotone)

                LinePlot(points, x: .value("時刻", \.timestamp), y: .value("受信", \.download))
                    .foregroundStyle(by: .value("方向", Self.downloadLabel))
                    .lineStyle(stroke)
                    .interpolationMethod(.monotone)

                LinePlot(points, x: .value("時刻", \.timestamp), y: .value("送信", \.upload))
                    .foregroundStyle(by: .value("方向", Self.uploadLabel))
                    .lineStyle(stroke)
                    .interpolationMethod(.monotone)
            } else {
                ForEach(points, id: \.timestamp) { point in
                    AreaMark(
                        x: .value("時刻", point.timestamp),
                        yStart: .value("下限", point.baseline),
                        yEnd: .value("受信", point.download)
                    )
                    .foregroundStyle(gradient)
                    .interpolationMethod(.monotone)

                    LineMark(x: .value("時刻", point.timestamp), y: .value("受信", point.download))
                        .foregroundStyle(by: .value("方向", Self.downloadLabel))
                        .lineStyle(stroke)
                        .interpolationMethod(.monotone)

                    LineMark(x: .value("時刻", point.timestamp), y: .value("送信", point.upload))
                        .foregroundStyle(by: .value("方向", Self.uploadLabel))
                        .lineStyle(stroke)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartForegroundStyleScale([Self.downloadLabel: Color.cyan, Self.uploadLabel: Color.indigo])
        .chartLegend(position: .bottom, alignment: .leading, spacing: 8)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .animation(
            PulseMotion.resolve(.easeInOut(duration: 0.35), reduceMotion: reduceMotion),
            value: points.last?.timestamp
        )
        .frame(height: 108)
    }
}

/// 速度や接続状態が変わらない行では、毎秒の文字列整形やビューの再構築を省く。
private struct InterfaceRow: View, Equatable {
    let interface: InterfaceInfo
    let dataUnit: DataUnit
    let locale: Locale
    let materialOpacity: Double

    var body: some View {
        HStack {
            HStack(spacing: 8) {
                Circle()
                    .fill(interface.isActive ? Color.green : Color.secondary.opacity(0.4))
                    .frame(width: 6, height: 6)

                VStack(alignment: .leading, spacing: 2) {
                    Text(interface.displayName)
                        .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    Text(interface.isActive ? String(localized: "接続中") : String(localized: "待機中"))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(interface.isActive ? .secondary : .tertiary)
                }
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("↓ \(downloadText)")
                    .foregroundStyle(.primary)
                Text("↑ \(uploadText)")
                    .foregroundStyle(.secondary)
            }
            .font(.system(size: 11, weight: .medium, design: .monospaced))
            .monospacedDigit()
            .contentTransition(.numericText())
        }
        .padding(12)
        .pulseGlassPanel(
            cornerRadius: 16,
            tint: interface.isActive ? .cyan : .secondary,
            materialOpacity: materialOpacity,
            tone: .clearBlack
        )
    }

    private var downloadText: String {
        ByteFormatter.rateString(from: interface.downloadBytesPerSecond, dataUnit: dataUnit, locale: locale)
    }

    private var uploadText: String {
        ByteFormatter.rateString(from: interface.uploadBytesPerSecond, dataUnit: dataUnit, locale: locale)
    }
}
