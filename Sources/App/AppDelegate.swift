import AppKit
import SwiftUI
@preconcurrency import UserNotifications

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let store = SettingsStore()
    private let updateChecker = UpdateChecker()
    private var settingsWindow: NSWindow?
    private var folderWatcher: FolderWatcher?
    private var statusItem: NSStatusItem?
    private var isOrganizing = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let optionPressed = NSEvent.modifierFlags.contains(.option)
        let forceOpenSettings = CommandLine.arguments.contains("--open-settings")

        if !store.settings.hasCompletedOnboarding || optionPressed || forceOpenSettings {
            if store.settings.autoOrganizeEnabled {
                startBackgroundWatcher()
            }
            openSettingsWindow()
            return
        }

        let summary = runOrganizeNow()
        sendNotification(body: summary)

        if store.settings.autoOrganizeEnabled {
            startBackgroundWatcher()
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
                NSApplication.shared.terminate(nil)
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsWindow()
        return true
    }

    func windowWillClose(_ notification: Notification) {
        settingsWindow = nil
        if !store.settings.autoOrganizeEnabled {
            NSApplication.shared.terminate(nil)
        }
    }

    private func openSettingsWindow() {
        NSApplication.shared.setActivationPolicy(.regular)
        if let image = AppIconManager.renderTransparentIcon(symbol: store.settings.selectedIcon, pixelSize: 512) {
            NSApplication.shared.applicationIconImage = image
        }
        if let existing = settingsWindow {
            existing.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let rootView = SettingsView(
            store: store,
            updateChecker: updateChecker,
            onOrganizeNow: { [weak self] in
                guard let self else { return "" }
                let msg = self.runOrganizeNow()
                self.sendNotification(body: msg)
                return msg
            },
            onUndoLast: { [weak self] in
                guard let self else { return "" }
                return self.undoLastBatch()
            },
            onAutoModeChanged: { [weak self] enabled in
                guard let self else { return }
                if enabled {
                    self.startBackgroundWatcher()
                } else {
                    self.stopBackgroundWatcher()
                }
            },
            onIconChanged: { [weak self] symbol in
                self?.statusItem?.button?.title = symbol
            }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 470),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Klasör Eylemim"
        window.center()
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: rootView)
        window.makeKeyAndOrderFront(nil)
        settingsWindow = window
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    private func runOrganizeNow() -> String {
        guard !isOrganizing else { return "Düzenleme zaten sürüyor." }
        isOrganizing = true
        defer { isOrganizing = false }

        folderWatcher?.suppressEvents(for: 3.0)
        let result = OrganizerEngine.organize(
            folderURL: store.settings.primaryTargetFolderURL,
            rules: store.settings.rules,
            appendTimestamp: store.settings.appendTimestamp
        )
        folderWatcher?.suppressEvents(for: 3.0)
        if let batch = result.batch {
            store.recordBatch(batch)
        }
        return result.summaryMessage
    }

    private func undoLastBatch() -> String {
        guard let latest = store.history.first else {
            return "Geri alınacak işlem yok."
        }
        let outcome = OrganizerEngine.undo(batch: latest)
        store.removeBatch(id: latest.id)
        if outcome.errors > 0 {
            return "\(outcome.restored) dosya geri alındı, \(outcome.errors) hata."
        }
        if outcome.skipped > 0 {
            return "\(outcome.restored) dosya geri alındı, \(outcome.skipped) atlandı."
        }
        return "\(outcome.restored) dosya geri alındı."
    }

    private func startBackgroundWatcher() {
        let watcher = FolderWatcher { [weak self] in
            Task { @MainActor in
                guard let self, self.store.settings.autoOrganizeEnabled, !self.isOrganizing else { return }
                self.isOrganizing = true
                defer { self.isOrganizing = false }

                self.folderWatcher?.suppressEvents(for: 3.0)
                let result = OrganizerEngine.organize(
                    folderURL: self.store.settings.primaryTargetFolderURL,
                    rules: self.store.settings.rules,
                    appendTimestamp: self.store.settings.appendTimestamp
                )
                self.folderWatcher?.suppressEvents(for: 3.0)
                if let batch = result.batch {
                    self.store.recordBatch(batch)
                    self.sendNotification(body: result.summaryMessage)
                }
            }
        }
        watcher.start(watching: store.settings.primaryTargetFolderURL)
        folderWatcher = watcher
        ensureStatusItem()
    }

    private func stopBackgroundWatcher() {
        folderWatcher?.stop()
        folderWatcher = nil
        if let item = statusItem {
            NSStatusBar.system.removeStatusItem(item)
            statusItem = nil
        }
    }

    private func ensureStatusItem() {
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.title = store.settings.selectedIcon
        let menu = NSMenu()
        menu.addItem(withTitle: "Şimdi Düzenle", action: #selector(menuOrganize), keyEquivalent: "")
        menu.addItem(withTitle: "Ayarlar…", action: #selector(menuOpenSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Çıkış", action: #selector(menuQuit), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
    }

    @objc private func menuOrganize() {
        sendNotification(body: runOrganizeNow())
    }

    @objc private func menuOpenSettings() {
        openSettingsWindow()
    }

    @objc private func menuQuit() {
        NSApplication.shared.terminate(nil)
    }

    private func sendNotification(body: String) {
        let folderName = store.settings.primaryTargetFolderURL.lastPathComponent
        let center = UNUserNotificationCenter.current()
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            let content = UNMutableNotificationContent()
            content.title = "Klasör Eylemim"
            content.subtitle = "\(folderName) düzenlendi"
            content.body = body
            content.sound = .default
            let request = UNNotificationRequest(
                identifier: UUID().uuidString,
                content: content,
                trigger: nil
            )
            UNUserNotificationCenter.current().add(request)
        }
    }
}
