// 実際に起動した Pulse のウィンドウだけを撮影する。設定値は起動引数で上書きする。
import AppKit
import ApplicationServices
import Foundation

struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

func attribute<T>(_ element: AXUIElement, _ key: String) -> T? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
    return value as? T
}

func children(_ element: AXUIElement) -> [AXUIElement] {
    attribute(element, "AXChildren") ?? []
}

func find(_ element: AXUIElement, label: String, depth: Int = 0) -> AXUIElement? {
    guard depth < 16 else { return nil }
    for key in ["AXDescription", "AXTitle", "AXValue"] {
        if let text: String = attribute(element, key), text == label { return element }
    }
    for child in children(element) {
        if let match = find(child, label: label, depth: depth + 1) { return match }
    }
    return nil
}

func press(_ element: AXUIElement) throws {
    guard AXUIElementPerformAction(element, kAXPressAction as CFString) == .success else {
        throw Failure("ボタンを操作できませんでした。")
    }
    Thread.sleep(forTimeInterval: 0.8)
}

func snapshot(pid: pid_t, url: URL, settings: Bool) throws {
    let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]] ?? []
    for window in windows where window["kCGWindowOwnerPID"] as? pid_t == pid {
        guard let bounds = window["kCGWindowBounds"] as? [String: Any],
            let rect = CGRect(dictionaryRepresentation: bounds as CFDictionary),
            settings ? rect.width >= 550 && rect.height >= 410 : (419...460).contains(rect.width) && rect.height >= 520,
            let number = window["kCGWindowNumber"] as? UInt32
        else { continue }
        let capture = Process()
        capture.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        capture.arguments = ["-x", "-o", "-l", String(number), url.path]
        try capture.run()
        capture.waitUntilExit()
        guard capture.terminationStatus == 0, NSImage(contentsOf: url) != nil else {
            throw Failure("撮影に失敗しました。画面収録の許可とロック状態を確認してください。")
        }
        return
    }
    throw Failure("対象ウィンドウが見つかりません。撮影中はほかのウィンドウを操作しないでください。")
}

func run(_ bundle: Bundle, _ root: URL, _ language: String, _ region: String) throws {
    let locale = language == "en-US" ? "en" : language
    guard let resources = bundle.resourceURL,
        let table = try PropertyListSerialization.propertyList(
            from: Data(contentsOf: resources.appendingPathComponent("\(locale).lproj/Localizable.strings")),
            format: nil) as? [String: String]
    else { throw Failure("翻訳ファイルがありません。") }
    let dest = root.appendingPathComponent(language)
    try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    let process = Process()
    process.executableURL = bundle.executableURL
    process.arguments = [
        "-AppleLanguages", "(\(language))", "-AppleLocale", region, "-samplingIntervalSeconds", "1",
        "-menuBarDisplayStyle", "bar", "-SUEnableAutomaticChecks", "NO",
    ]
    // ほかの常駐項目が多い Mac では、撮影用プロセスのメニューバーだけを最小幅にする。
    if ProcessInfo.processInfo.environment["PULSE_COMPACT"] == "1" {
        process.arguments?.append(contentsOf: ["-displayedItems", "(cpuUsage)", "-menuBarBarLayout", "vertical"])
    }
    try process.run()
    defer {
        if process.isRunning { process.terminate() }
        process.waitUntilExit()
    }
    let app = AXUIElementCreateApplication(process.processIdentifier)
    let settingsOnly = ProcessInfo.processInfo.environment["PULSE_SETTINGS_ONLY"] == "1"
    let delay = settingsOnly ? 3 : Double(ProcessInfo.processInfo.environment["PULSE_WARMUP"] ?? "60") ?? 60
    Thread.sleep(forTimeInterval: min(180, max(3, delay)))
    // メニューバーの空き幅やディスプレイの切り替えで一時的に項目が取れない場合がある。
    func menuItem() throws -> AXUIElement {
        for _ in 0..<25 {
            if let menu: AXUIElement = attribute(app, "AXExtrasMenuBar"), let button = children(menu).first {
                return button
            }
            guard process.isRunning else { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw Failure("メニューバー項目がありません。PULSE_COMPACT=1 で撮り直してください。")
    }
    let item = try menuItem()
    func control(_ key: String) throws -> AXUIElement {
        let label = table[key] ?? key
        let windows: [AXUIElement] = attribute(app, "AXWindows") ?? []
        for parent in windows + [item, app] {
            if let element = find(parent, label: label) { return element }
        }
        throw Failure("\(language) 画面で「\(label)」が見つかりません。")
    }

    try press(item)
    let steps = [
        ("", "CPUの履歴", "01-overview"), ("CPU", "コア別使用率", "02-cpu"),
        ("メモリ", "メモリ内訳", "03-memory"), ("ストレージ", "ボリューム", "04-storage"),
        ("ネットワーク", "インターフェース", "05-network"), ("表示", "表示項目", "06-display"),
    ]
    // メニューバーが更新された直後を避け、数値のアニメーションが終わってから撮影する。
    func waitForReading() {
        let initial: String? = attribute(item, "AXValue")
        for _ in 0..<60 {
            Thread.sleep(forTimeInterval: 0.025)
            let current: String? = attribute(item, "AXValue")
            if current != initial { break }
        }
        Thread.sleep(forTimeInterval: 0.52)
    }
    for (tab, check, name) in steps where !settingsOnly || tab == "表示" {
        let settings = tab == "表示"
        for attempt in 1...3 {
            do {
                if settings {
                    if let gear = try? control("設定を開く") { try press(gear) }
                    Thread.sleep(forTimeInterval: 1.2)
                }
                if !tab.isEmpty { try press(control(tab)) }
                _ = try control(check)
                if !settings { waitForReading() }
                try snapshot(
                    pid: process.processIdentifier, url: dest.appendingPathComponent(name + ".png"), settings: settings)
                NSLog("%@ %@", language, name)
                break
            } catch {
                guard attempt < 3, process.isRunning else { throw error }
                Thread.sleep(forTimeInterval: 0.8)
                if (try? control("設定を開く")) == nil && (try? control("表示")) == nil {
                    try press(item)
                }
            }
        }
    }
}

do {
    let args = CommandLine.arguments
    guard args.count >= 3, let bundle = Bundle(path: args[1]), bundle.executableURL?.lastPathComponent == "Pulse" else {
        throw Failure("capture.swift /path/Pulse.app 出力先 [ja en-US zh-Hant ko es-MX pt-BR]")
    }
    guard AXIsProcessTrusted(), CGPreflightScreenCaptureAccess() else {
        throw Failure("実行元にアクセシビリティと画面収録の許可が必要です。")
    }
    let locales = [
        ("ja", "ja_JP"), ("en-US", "en_US"), ("zh-Hant", "zh_TW"),
        ("ko", "ko_KR"), ("es-MX", "es_MX"), ("pt-BR", "pt_BR"),
    ]
    let selected = args.dropFirst(3)
    guard selected.allSatisfy({ lang in locales.contains { $0.0 == lang } }) else { throw Failure("未対応の言語です。") }
    for (lang, region) in locales where selected.isEmpty || selected.contains(lang) {
        try run(bundle, URL(fileURLWithPath: args[2]), lang, region)
    }
} catch {
    NSLog("%@", error.localizedDescription)
    exit(1)
}
