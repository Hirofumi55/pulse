//
//  PopoverHostView.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import SwiftUI

/// ポップオーバー内の表示タブ。
enum PopoverTab: String, CaseIterable, Identifiable, Sendable {
    case overview
    case cpu
    case memory
    case storage
    case network

    var id: String {
        rawValue
    }

    var title: String {
        switch self {
        case .overview:
            String(localized: "概要")
        case .cpu:
            "CPU"
        case .memory:
            String(localized: "メモリ")
        case .storage:
            String(localized: "ストレージ")
        case .network:
            String(localized: "ネットワーク")
        }
    }
}

/// メニューバーポップオーバー全体をホストするビュー。
struct PopoverHostView: View {
    static let size = CGSize(width: 420, height: 524)

    let coordinator: MetricsCoordinator
    let togglePause: () -> Void
    let showSettings: () -> Void

    @Environment(PreferencesStore.self) private var preferences
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @State private var entryOffset: CGFloat = 14
    @State private var selectedTab: PopoverTab = .overview

    var body: some View {
        VStack(spacing: 0) {
            headerBar
                .padding(.horizontal, 14)
                .padding(.top, 10)
                .padding(.bottom, 10)

            tabPickerBar
                .padding(.horizontal, 14)
                .padding(.bottom, 10)

            ZStack(alignment: .top) { tabContent }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .background {
            PulseGlassBackdrop(
                opacity: preferences.popoverBackgroundOpacity,
                blurRadius: preferences.popoverBackgroundBlurRadius,
                tone: .clearBlack
            )
        }
        // 毎秒変わる数値の遷移を GPU で合成し、文字の再描画による CPU 負荷を抑える。
        .environment(\.contentTransitionAddsDrawingGroup, true)
        .preferredColorScheme(.dark)
    }

    private var pauseLabel: String {
        coordinator.isSampling ? String(localized: "計測を一時停止") : String(localized: "計測を再開")
    }

    private var headerBar: some View {
        HStack(spacing: 6) {
            PopoverStatus(coordinator: coordinator)

            Spacer()

            HStack(spacing: 0) {
                Button(action: togglePause) {
                    Image(systemName: coordinator.isSampling ? "pause.fill" : "play.fill")
                        .font(.system(size: 11, weight: .semibold))
                        .contentTransition(reduceMotion ? .identity : .symbolEffect(.replace))
                        .animation(
                            PulseMotion.resolve(PulseMotion.snappy, reduceMotion: reduceMotion),
                            value: coordinator.isSampling
                        )
                        .frame(width: 32, height: 28)
                        .contentShape(Capsule())
                }
                .help(pauseLabel)
                .accessibilityLabel(pauseLabel)

                Divider().frame(height: 12)
                Button(action: showSettings) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 14, weight: .medium))
                        .frame(width: 32, height: 28)
                        .contentShape(Capsule())
                }
                .help("設定を開く")
                .accessibilityLabel("設定を開く")
            }
            .buttonStyle(PulseControlStyle())
            .padding(2)
            .pulseGlassCapsule()
        }
    }

    private var tabPickerBar: some View {
        HStack(spacing: 0) {
            ForEach(PopoverTab.allCases) { tab in
                let isSelected = selectedTab == tab
                Button {
                    selectTab(tab)
                } label: {
                    Text(tab.title)
                        .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                        .foregroundStyle(.primary.opacity(isSelected ? 1 : 0.78))
                        .lineLimit(1)
                        .minimumScaleFactor(0.84)
                        .frame(maxWidth: .infinity, minHeight: 29)
                        .contentShape(Capsule())
                }
                .buttonStyle(PulseControlStyle(isTab: true))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { proxy in
                let width = proxy.size.width / CGFloat(PopoverTab.allCases.count)
                let index = PopoverTab.allCases.firstIndex(of: selectedTab) ?? 0
                Capsule()
                    .fill(.white.opacity(reduceTransparency ? 0.32 : 0.19))
                    .overlay {
                        Capsule().strokeBorder(
                            .linearGradient(
                                colors: [.white.opacity(0.35), .white.opacity(0.09)],
                                startPoint: .top, endPoint: .bottom),
                            lineWidth: 0.75)
                    }
                    .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
                    .frame(width: width)
                    .offset(x: width * CGFloat(index))
                    .animation(
                        PulseMotion.resolve(
                            .spring(duration: 0.30, bounce: 0.12),
                            reduceMotion: reduceMotion), value: index)
            }
            .allowsHitTesting(false)
        }
        .padding(3)
        .pulseGlassCapsule()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var tabContent: some View {
        Group {
            switch selectedTab {
            case .overview:
                OverviewTab(
                    coordinator: coordinator,
                    preferences: preferences,
                    onSelectTab: selectTab
                )
            case .cpu:
                CPUTab(coordinator: coordinator)
            case .memory:
                MemoryTab(coordinator: coordinator, preferences: preferences)
            case .storage:
                StorageTab(coordinator: coordinator, preferences: preferences)
            case .network:
                NetworkTab(coordinator: coordinator, preferences: preferences)
            }
        }
        .id(selectedTab)
        .transition(
            reduceMotion
                ? .identity
                : .asymmetric(
                    insertion: .offset(x: entryOffset).combined(with: .opacity),
                    removal: .opacity.combined(with: .scale(scale: 0.986, anchor: .top))
                )
        )
    }

    private func selectTab(_ tab: PopoverTab) {
        guard selectedTab != tab else {
            return
        }

        let order = PopoverTab.allCases
        entryOffset = order.prefix(while: { $0 != tab }).contains(selectedTab) ? 14 : -14
        withAnimation(PulseMotion.resolve(.smooth(duration: 0.23), reduceMotion: reduceMotion)) {
            selectedTab = tab
        }
    }
}

/// 毎秒の計測値は状態表示だけで購読し、タブや操作ボタンの再評価を避ける。
private struct PopoverStatus: View {
    let coordinator: MetricsCoordinator
    @Environment(PreferencesStore.self) private var preferences

    var body: some View {
        Group {
            PulseLiveIndicator(
                isActive: coordinator.isSampling && coordinator.latestSnapshot != nil,
                pulseDate: coordinator.latestSnapshot?.timestamp
            )
            .accessibilityHidden(true)

            Text("Pulse")
                .font(.system(size: 16, weight: .semibold))
            Text(coordinator.isSampling ? hardwareSummary : String(localized: "一時停止中"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .padding(.leading, 2)
        }
    }

    private var hardwareSummary: String {
        let coreCount = coordinator.latestSnapshot?.cpu.logicalCoreCount ?? ProcessInfo.processInfo.activeProcessorCount
        let bytes = coordinator.latestSnapshot?.memory.totalBytes ?? ProcessInfo.processInfo.physicalMemory
        let memory = MetricFormatter.bytes(bytes, dataUnit: preferences.dataUnit)
        return String(localized: "\(coreCount)コア · \(memory)")
    }
}

/// ポインタを載せたときと押し込んだときの反応を分ける。
private struct PulseControlStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    var isTab = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        configuration.label
            .background(Capsule().fill(.white.opacity(pressed ? 0.18 : hovered ? 0.09 : 0)))
            .scaleEffect(pressed && !reduceMotion ? (isTab ? 0.96 : 0.89) : 1)
            .onHover { hovered = $0 }
            .animation(PulseMotion.resolve(.easeOut(duration: 0.14), reduceMotion: reduceMotion), value: hovered)
            .animation(
                PulseMotion.resolve(
                    pressed ? .easeOut(duration: 0.08) : PulseMotion.snappy,
                    reduceMotion: reduceMotion), value: pressed)
    }
}
