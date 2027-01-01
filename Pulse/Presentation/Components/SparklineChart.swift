//
//  SparklineChart.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import Charts
import SwiftUI

/// 履歴スナップショットから Apple 純正調のエリア付き時系列チャートを描画する。
struct SparklineChart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let snapshots: [MetricsSnapshot]
    let tint: Color
    let yDomain: ClosedRange<Double>
    let value: (MetricsSnapshot) -> Double

    private struct Point {
        let timestamp: Date
        let amount: Double
        let baseline: Double
    }

    var body: some View {
        let gradient = LinearGradient(
            colors: [tint.opacity(0.28), tint.opacity(0.02)],
            startPoint: .top,
            endPoint: .bottom
        )
        let stroke = StrokeStyle(lineWidth: 1.75, lineCap: .round, lineJoin: .round)

        Chart {
            if #available(macOS 15, *) {
                // 履歴の更新ごとに各点のマークを生成せず、系列単位で描画する。
                let points = snapshots.map {
                    Point(timestamp: $0.timestamp, amount: value($0), baseline: yDomain.lowerBound)
                }
                AreaPlot(
                    points,
                    x: .value("時刻", \.timestamp),
                    yStart: .value("下限", \.baseline),
                    yEnd: .value("値", \.amount)
                )
                .foregroundStyle(gradient)
                .interpolationMethod(.monotone)

                LinePlot(points, x: .value("時刻", \.timestamp), y: .value("値", \.amount))
                    .foregroundStyle(tint)
                    .lineStyle(stroke)
                    .interpolationMethod(.monotone)
            } else {
                ForEach(snapshots, id: \.timestamp) { point in
                    let metricValue = value(point)
                    AreaMark(
                        x: .value("時刻", point.timestamp),
                        yStart: .value("下限", yDomain.lowerBound),
                        yEnd: .value("値", metricValue)
                    )
                    .foregroundStyle(gradient)
                    .interpolationMethod(.monotone)

                    LineMark(x: .value("時刻", point.timestamp), y: .value("値", metricValue))
                        .foregroundStyle(tint)
                        .lineStyle(stroke)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .animation(
            PulseMotion.resolve(.easeInOut(duration: 0.35), reduceMotion: reduceMotion),
            value: snapshots.last?.timestamp
        )
        .chartYScale(domain: yDomain)
        .frame(height: 64)
    }
}
