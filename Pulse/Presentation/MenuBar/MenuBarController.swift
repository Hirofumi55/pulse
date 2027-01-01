//
//  MenuBarController.swift
//  Pulse
//
//  Created by Pulse Project. Licensed under MIT.
//

import AppKit
import Observation
import SwiftUI
import os

private let logger = Logger(category: .menuBar)

/// AppKitの終了通知が遅れても、閉じる途中のクリックを失わないようにする。
struct PopoverTransition {
    enum Action { case open, close, wait }

    static func shouldDismiss(at point: CGPoint, buttonFrame: CGRect?) -> Bool {
        buttonFrame?.contains(point) != true
    }

    private var closing = false
    private var reopen = false

    mutating func toggle(isShown: Bool) -> Action {
        if closing {
            reopen.toggle()
            return .wait
        }
        guard isShown else { return .open }
        closing = true
        return .close
    }

    mutating func willClose() {
        closing = true
    }

    mutating func cancelReopen() {
        reopen = false
    }

    mutating func didClose() -> Bool {
        let shouldReopen = reopen
        self = Self()
        return shouldReopen
    }
}

/// NSStatusItem を設定とメトリクスに応じて管理する。
@MainActor
final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private var statusItemContentIdentifier: String?
    private var displayedItems: [DisplayItem] = []
    private var popover: NSPopover?
    private var transition = PopoverTransition()
    private var popoverEventMonitors: [Any] = []
    private var popoverResignObserver: NSObjectProtocol?
    private var lastStatusItemRenderDate: Date?
    private var isPaused = false
    private var warnedSources: [String] = []

    private let coordinator: MetricsCoordinator
    private let preferences: PreferencesStore
    private let openSettingsHandler: @MainActor () -> Void

    init(
        coordinator: MetricsCoordinator,
        preferences: PreferencesStore,
        openSettingsHandler: @escaping @MainActor () -> Void = {}
    ) {
        self.coordinator = coordinator
        self.preferences = preferences
        self.openSettingsHandler = openSettingsHandler
    }

    /// メニューバー項目を構築し、設定とメトリクスの監視を開始する。
    func setup() {
        displayedItems = filteredDisplayedItems()
        rebuildStatusItems()
        observePreferences()
        observeMetrics()
        logger.debug("Menu bar controller setup completed")
    }

    /// アプリ終了時に NSStatusItem を破棄する。
    func cleanup() {
        logger.debug("Menu bar controller cleanup started")
        dismissPopover()
        removePopoverDismissObservers()
        removeStatusItems()
        coordinator.stop()
    }

    private func observePreferences() {
        withObservationTracking {
            _ = preferences.displayedItems
            _ = preferences.showMenuBarIcons
            _ = preferences.dataUnit
            _ = preferences.samplingIntervalSeconds
            _ = preferences.menuBarDisplayStyle
            _ = preferences.menuBarBarLayout
            _ = preferences.showMenuBarBarPercentage
            _ = preferences.popoverBackgroundOpacity
            _ = preferences.popoverBackgroundBlurRadius
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.handlePreferencesChanged()
                self?.observePreferences()
            }
        }
    }

    private func observeMetrics() {
        withObservationTracking {
            _ = coordinator.latestSnapshot
            _ = coordinator.unavailableSources
        } onChange: { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleMetricsChanged()
                self?.observeMetrics()
            }
        }
    }

    private func handleMetricsChanged() {
        if warnedSources != coordinator.unavailableSources {
            warnedSources = coordinator.unavailableSources
            updateStatusItemLength()
            updateStatusItemContent(force: true)
            return
        }
        guard shouldRenderStatusItemForLatestSnapshot() else {
            return
        }

        updateStatusItemContent()
    }

    private func handlePreferencesChanged() {
        displayedItems = filteredDisplayedItems()
        updateStatusItemLength()
        updateStatusItemContent(force: true)
        applyActiveSamplingInterval()
        refreshPopoverAppearance()
    }

    private func filteredDisplayedItems() -> [DisplayItem] {
        preferences.displayedItems.filter { item in
            item.isAvailableInPhase1
        }
    }

    private func rebuildStatusItems() {
        removeStatusItems()

        let statusItem = NSStatusBar.system.statusItem(
            withLength: MenuBarRenderer.preferredLength(
                for: displayedItems,
                style: preferences.menuBarDisplayStyle,
                options: renderOptions
            )
        )
        statusItem.button?.action = #selector(handleClick(_:))
        statusItem.button?.target = self
        statusItem.button?.font = NSFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        statusItem.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        statusItem.button?.toolTip = "Pulse"
        statusItem.button?.setAccessibilityLabel(String(localized: "Pulse システムモニター"))
        statusItem.button?.setAccessibilityHelp(String(localized: "クリックで詳細を開き、右クリックでメニューを開きます。"))
        self.statusItem = statusItem

        updateStatusItemContent(force: true)
    }

    private func removeStatusItems() {
        if let statusItem {
            NSStatusBar.system.removeStatusItem(statusItem)
        }
        statusItem = nil
        statusItemContentIdentifier = nil
    }

    private func updateStatusItemContent(force: Bool = false) {
        guard let statusItem else {
            return
        }

        let title = MenuBarRenderer.title(
            for: displayedItems,
            snapshot: coordinator.latestSnapshot,
            showIcon: preferences.showMenuBarIcons,
            dataUnit: preferences.dataUnit
        )
        let accessibilityValue = MenuBarRenderer.accessibilityValue(title: title, warnedSources: warnedSources)
        let timestamp = coordinator.latestSnapshot?.timestamp.timeIntervalSinceReferenceDate ?? 0
        let identifier = [
            preferences.menuBarDisplayStyle.rawValue,
            preferences.menuBarBarLayout.rawValue,
            String(preferences.showMenuBarBarPercentage),
            title,
            preferences.menuBarDisplayStyle == .text ? "" : String(timestamp),
        ].joined(separator: "|")
        lastStatusItemRenderDate = coordinator.latestSnapshot?.timestamp
        guard force || statusItemContentIdentifier != identifier else {
            return
        }

        statusItemContentIdentifier = identifier
        statusItem.button?.toolTip = "Pulse \(accessibilityValue)"
        statusItem.button?.setAccessibilityValue(accessibilityValue)
        switch preferences.menuBarDisplayStyle {
        case .text:
            statusItem.button?.image = nil
            statusItem.button?.imagePosition = .noImage
            statusItem.button?.title = warnedSources.isEmpty ? title : "! " + title
        case .bar, .graph:
            statusItem.button?.title = warnedSources.isEmpty ? "" : "!"
            statusItem.button?.imagePosition = warnedSources.isEmpty ? .imageOnly : .imageLeft
            statusItem.button?.imageScaling = .scaleNone
            statusItem.button?.image = MenuBarRenderer.image(
                for: displayedItems,
                snapshot: coordinator.latestSnapshot,
                history: coordinator.history,
                style: preferences.menuBarDisplayStyle,
                options: renderOptions
            )
        }
    }

    private func shouldRenderStatusItemForLatestSnapshot() -> Bool {
        guard statusItemContentIdentifier != nil else {
            return true
        }

        guard let snapshotDate = coordinator.latestSnapshot?.timestamp else {
            return true
        }

        guard let lastStatusItemRenderDate else {
            return true
        }

        let elapsedSeconds = snapshotDate.timeIntervalSince(lastStatusItemRenderDate)
        return elapsedSeconds < 0 || elapsedSeconds >= preferences.samplingIntervalSeconds - 0.05
    }

    private func updateStatusItemLength() {
        statusItem?.length =
            MenuBarRenderer.preferredLength(
                for: displayedItems,
                style: preferences.menuBarDisplayStyle,
                options: renderOptions
            ) + (warnedSources.isEmpty ? 0 : 18)
    }

    private var renderOptions: MenuBarRenderOptions {
        MenuBarRenderOptions(
            showIcon: preferences.showMenuBarIcons,
            barLayout: preferences.menuBarBarLayout,
            showBarPercentage: preferences.showMenuBarBarPercentage
        )
    }
}

// MARK: - メニューバー操作とポップオーバーの開閉

extension MenuBarController {
    @objc private func handleClick(_ sender: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu(for: sender)
            return
        }

        switch transition.toggle(isShown: popover?.isShown == true) {
        case .close:
            popover?.close()
        case .wait:
            break
        case .open:
            showPopover(for: sender)
        }
    }

    private func showPopover(for sender: NSStatusBarButton) {
        let popover = NSPopover()
        // ボタンの押下で自動的に閉じ、指を離した時に再び開く二重処理を防ぐ。
        popover.behavior = .applicationDefined
        popover.delegate = self
        popover.contentSize = PopoverHostView.size
        let hostingController = NSHostingController(
            rootView: PopoverHostView(
                coordinator: coordinator,
                togglePause: { [weak self] in self?.togglePause() },
                showSettings: { [weak self] in
                    self?.dismissPopover()
                    self?.openSettings()
                }
            )
            .environment(preferences)
        )
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        popover.contentViewController = hostingController
        self.popover = popover
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        configurePopoverWindow(for: popover)
        installPopoverDismissObservers(for: popover)
        applyActiveSamplingInterval()
        logger.debug("Popover opened")
    }

    private func installPopoverDismissObservers(for observed: NSPopover) {
        removePopoverDismissObservers()
        // 閉じた画面宛ての通知が、新たに開いた画面を閉じないようにする。
        let dismiss: @MainActor @Sendable () -> Void = { [weak self, weak observed] in
            guard let self, let observed, self.popover === observed else { return }
            self.dismissPopover()
        }
        // macOSはステータス項目のクリックもアプリ外の操作として通知する。
        let dismissOutside: @MainActor @Sendable () -> Void = { [weak self] in
            let frame = self?.statusItem?.button?.window?.frame
            if PopoverTransition.shouldDismiss(at: NSEvent.mouseLocation, buttonFrame: frame) { dismiss() }
        }
        let dismissEvents: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown]
        let monitor = NSEvent.addGlobalMonitorForEvents(matching: dismissEvents) { _ in
            Task { @MainActor in dismissOutside() }
        }
        if let monitor { popoverEventMonitors.append(monitor) }

        let local = NSEvent.addLocalMonitorForEvents(matching: [dismissEvents, .keyDown]) { [weak self] event in
            guard let self, let window = self.popover?.contentViewController?.view.window else { return event }
            if event.type == .keyDown {
                if event.window === window, event.charactersIgnoringModifiers == "\u{1B}" {
                    dismiss()
                    return nil
                }
            } else if event.window !== window, event.window !== self.statusItem?.button?.window {
                dismiss()
            }
            return event
        }
        if let local { popoverEventMonitors.append(local) }

        popoverResignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: NSApp,
            queue: .main
        ) { _ in Task { @MainActor in dismissOutside() } }
    }

    private func removePopoverDismissObservers() {
        for monitor in popoverEventMonitors {
            NSEvent.removeMonitor(monitor)
        }
        popoverEventMonitors.removeAll()

        if let popoverResignObserver {
            NotificationCenter.default.removeObserver(popoverResignObserver)
            self.popoverResignObserver = nil
        }
    }

    private func dismissPopover() {
        transition.cancelReopen()
        guard let popover, popover.isShown else {
            return
        }

        popover.close()
    }

    private func applyActiveSamplingInterval() {
        guard !isPaused else {
            return
        }

        coordinator.updateInterval(popover?.isShown == true ? .seconds(1) : preferences.samplingDuration)
    }

    private func showContextMenu(for sender: NSStatusBarButton) {
        dismissPopover()

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: String(localized: "設定..."), action: #selector(openSettings), keyEquivalent: ","))
        menu.addItem(
            NSMenuItem(
                title: isPaused ? String(localized: "再開") : String(localized: "一時停止"), action: #selector(togglePause),
                keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: String(localized: "終了"), action: #selector(quit), keyEquivalent: "q"))

        for item in menu.items {
            item.target = self
        }

        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height), in: sender)
    }

    @objc private func openSettings() {
        openSettingsHandler()
    }

    @objc private func togglePause() {
        isPaused.toggle()

        if isPaused {
            coordinator.stop()
            logger.debug("Sampling paused from menu bar")
        } else {
            lastStatusItemRenderDate = nil
            coordinator.start(interval: popover?.isShown == true ? .seconds(1) : preferences.samplingDuration)
            logger.debug("Sampling resumed from menu bar")
        }
    }

    @objc private func quit() {
        logger.debug("Quit requested from menu bar")
        NSApp.terminate(nil)
    }
}

@MainActor
extension MenuBarController {
    fileprivate func configurePopoverWindow(for popover: NSPopover) {
        guard let window = popover.contentViewController?.view.window else {
            return
        }

        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        let hostedContentView = popover.contentViewController?.view
        hostedContentView?.appearance = NSAppearance(named: .darkAqua)
        hostedContentView?.wantsLayer = true
        hostedContentView?.layer?.backgroundColor = NSColor.clear.cgColor
        stylePopoverViewTree(
            window.contentView?.superview ?? window.contentView,
            excluding: hostedContentView
        )
        window.makeKey()
    }

    fileprivate func refreshPopoverAppearance() {
        guard let popover, popover.isShown else {
            return
        }

        configurePopoverWindow(for: popover)
        popover.contentViewController?.view.needsLayout = true
        popover.contentViewController?.view.needsDisplay = true
    }

    fileprivate func stylePopoverViewTree(_ view: NSView?, excluding hostedContentView: NSView?) {
        guard let view, view !== hostedContentView else {
            return
        }

        view.appearance = NSAppearance(named: .darkAqua)

        if let visualEffectView = view as? NSVisualEffectView {
            visualEffectView.material = .hudWindow
            visualEffectView.blendingMode = .behindWindow
            visualEffectView.state = .active
            visualEffectView.isEmphasized = true
        }

        for subview in view.subviews {
            stylePopoverViewTree(subview, excluding: hostedContentView)
        }
    }
}

extension MenuBarController: NSPopoverDelegate {
    func popoverWillClose(_ notification: Notification) {
        guard let current = notification.object as? NSPopover, current === popover else { return }
        transition.willClose()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let closedPopover = notification.object as? NSPopover, closedPopover === popover else { return }

        closedPopover.delegate = nil
        popover = nil
        removePopoverDismissObservers()
        logger.debug("Popover closed")
        if transition.didClose(), let button = statusItem?.button {
            showPopover(for: button)
        } else {
            // 長い更新間隔へ戻す前に、詳細画面で取得した最後の値を反映する。
            if lastStatusItemRenderDate != coordinator.latestSnapshot?.timestamp {
                updateStatusItemContent()
            }
            applyActiveSamplingInterval()
        }
    }
}
