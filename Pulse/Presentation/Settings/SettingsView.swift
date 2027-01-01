//
//  SettingsView.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import SwiftUI

/// アプリ設定画面のルートビュー。
struct SettingsView: View {
    @Environment(PreferencesStore.self) private var preferences

    private static let general = String(localized: "一般")
    private static let display = String(localized: "表示")
    private static let updates = String(localized: "更新")
    private static let units = String(localized: "単位")
    private static let about = String(localized: "情報")

    // 最長のタブ名に幅を合わせても、ツールバー全体が省略メニューに隠れないようにする。
    static let minimumWidth: CGFloat = {
        let titles = [general, display, updates, units, about]
        let font = NSFont.systemFont(ofSize: 13, weight: .medium)
        let longest = titles.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let tabWidth = ceil(longest) + 24
        return max(560, 140 + tabWidth * CGFloat(titles.count))
    }()

    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem {
                    Label(Self.general, systemImage: "gearshape")
                }
            DisplaySettingsView()
                .tabItem {
                    Label(Self.display, systemImage: "menubar.rectangle")
                }
            UpdateSettingsView()
                .tabItem {
                    Label(Self.updates, systemImage: "arrow.triangle.2.circlepath")
                }
            UnitSettingsView()
                .tabItem {
                    Label(Self.units, systemImage: "ruler")
                }
            AboutView()
                .tabItem {
                    Label(Self.about, systemImage: "info.circle")
                }
        }
        .frame(minWidth: Self.minimumWidth, minHeight: 420)
        .background {
            PulseGlassBackdrop(opacity: 0.22)
        }
        .preferredColorScheme(preferences.appearance.colorScheme)
    }
}

#Preview {
    SettingsView()
        .environment(PreferencesStore())
}

extension AppearanceMode {
    var colorScheme: ColorScheme? {
        switch self {
        case .system:
            nil
        case .light:
            .light
        case .dark:
            .dark
        }
    }
}
