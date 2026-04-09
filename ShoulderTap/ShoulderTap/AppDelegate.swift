import AppKit
import SwiftUI
import Combine

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var menu: NSMenu!
    private var cancellables = Set<AnyCancellable>()

    let appState    = AppState()
    let micMonitor  = MicMonitor()
    let screenLock  = ScreenLockMonitor()

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        NotificationService.shared.requestPermission()

        // Wire headphones service → app state
        HeadphonesService.shared.appState = appState

        setupMenuBar()
        wireStateChanges()
        HeadphonesService.shared.findAndConnect()
        micMonitor.startMonitoringActiveMic()

        // Reflect wake word config state
        appState.isConfigured = WakeWordSettings.shared.isConfigured
    }

    // MARK: - Menu Bar

    private func setupMenuBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        // Use SF Symbol as fallback; the template image renders in menu bar tint
        if let button = statusItem.button {
            button.image = menubarImage()
            button.image?.isTemplate = true
            button.action = #selector(statusItemClicked)
            button.target = self
        }

        buildMenu()
        statusItem.menu = menu
    }

    private func menubarImage() -> NSImage? {
        if let img = NSImage(named: "MenubarIcon") {
            img.isTemplate = true
            // Scale to menu bar height (18pt)
            let aspect = img.size.width / img.size.height
            img.size = CGSize(width: 18 * aspect, height: 18)
            return img
        }
        return makeMenubarTemplateImage()
    }

    private func makeMenubarTemplateImage() -> NSImage {
        let size = CGSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            // Draw simplified shoulder path (the hourglass/X shape from the SVG)
            // Original SVG viewBox: 0 0 332 357, translated from (154,141)
            // We scale to 18x18
            let path = NSBezierPath()
            let sx = rect.width / 332.0
            let sy = rect.height / 357.0
            // Retraced path relative to (154,141) origin:
            // Points from SVG (subtract 154 from x, 141 from y):
            // M 0.75 357 L 45.75 357 C 55.75 298 ... (full path)
            // Simplified: draw two arcs top and bottom connected by center bar
            path.move(to: CGPoint(x: 0.75 * sx, y: (498-141) * sy))
            path.line(to: CGPoint(x: 45.75 * sx, y: (498-141) * sy))
            path.curve(to: CGPoint(x: 143.75 * sx, y: (392.5-141) * sy),
                       controlPoint1: CGPoint(x: 55.75 * sx, y: (439-141) * sy),
                       controlPoint2: CGPoint(x: 86.25 * sx, y: (400-141) * sy))
            path.line(to: CGPoint(x: 143.75 * sx, y: (498-141) * sy))
            path.line(to: CGPoint(x: 188.25 * sx, y: (498-141) * sy))
            path.line(to: CGPoint(x: 188.25 * sx, y: (392.5-141) * sy))
            path.curve(to: CGPoint(x: 286.25 * sx, y: (498-141) * sy),
                       controlPoint1: CGPoint(x: 245.25 * sx, y: (400.5-141) * sy),
                       controlPoint2: CGPoint(x: 276.25 * sx, y: (439.5-141) * sy))
            path.line(to: CGPoint(x: 331.25 * sx, y: (498-141) * sy))
            // top half (mirror)
            path.curve(to: CGPoint(x: 188.25 * sx, y: (286.5-141) * sy),
                       controlPoint1: CGPoint(x: 319.25 * sx, y: (416.5-141) * sy),
                       controlPoint2: CGPoint(x: 266.25 * sx, y: (361.5-141) * sy))
            path.line(to: CGPoint(x: 188.25 * sx, y: (141-141) * sy))
            path.line(to: CGPoint(x: 143.75 * sx, y: (141-141) * sy))
            path.line(to: CGPoint(x: 143.75 * sx, y: (286.5-141) * sy))
            path.curve(to: CGPoint(x: 0.75 * sx, y: (498-141) * sy),
                       controlPoint1: CGPoint(x: 65.25 * sx, y: (277.5-141) * sy),
                       controlPoint2: CGPoint(x: 12.75 * sx, y: (222.5-141) * sy))
            path.close()
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    private func buildMenu() {
        menu = NSMenu()

        let statusItem = NSMenuItem(title: appState.status.label, action: nil, keyEquivalent: "")
        statusItem.isEnabled = false
        menu.addItem(statusItem)

        menu.addItem(.separator())

        let pauseItem = NSMenuItem(title: pauseTitle(), action: #selector(togglePause), keyEquivalent: "p")
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let setupItem = NSMenuItem(title: "Set up wake word…", action: #selector(openSetupWindow), keyEquivalent: "")
        setupItem.target = self
        menu.addItem(setupItem)

        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let mainWindowItem = NSMenuItem(title: "Show Shouldertap", action: #selector(openMainWindow), keyEquivalent: "")
        mainWindowItem.target = self
        menu.addItem(mainWindowItem)

        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func updateMenu() {
        guard let menu else { return }
        if let statusMenuItem = menu.items.first {
            statusMenuItem.title = appState.status.label
        }
        if let pauseItem = menu.items.first(where: { $0.action == #selector(togglePause) }) {
            pauseItem.title  = pauseTitle()
            pauseItem.isEnabled = appState.canTogglePause
        }
        // Update menubar button badge/icon based on state
        if let button = self.statusItem?.button {
            button.appearsDisabled = !appState.isListening
        }
    }

    private func pauseTitle() -> String {
        appState.status == .paused ? "Resume" : "Pause"
    }

    // MARK: - State Wiring

    private func wireStateChanges() {
        // Mic busy
        micMonitor.$activeMicIsBusy
            .receive(on: DispatchQueue.main)
            .sink { [weak self] busy in
                guard let self else { return }
                let settings = SettingsStore.shared
                guard settings.autoPauseOnMicBusy else { return }
                if busy, let mic = settings.activeMic {
                    NotificationService.shared.sendMicBusyNotification(micName: mic.name)
                }
                self.appState.micBusyChanged(busy)
                self.updateMenu()
            }
            .store(in: &cancellables)

        // Screen lock
        screenLock.onChange = { [weak self] locked in
            guard let self else { return }
            guard SettingsStore.shared.autoPauseOnScreenLock else { return }
            Task { @MainActor in
                self.appState.screenLockChanged(locked)
                self.updateMenu()
            }
        }

        // App state changes → update menu + drive wake word engine
        appState.$status
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                self?.updateMenu()
                self?.syncWakeWordEngine(for: status)
            }
            .store(in: &cancellables)

        // Wake word configured → update app state
        WakeWordSettings.shared.$isConfigured
            .receive(on: DispatchQueue.main)
            .sink { [weak self] configured in
                self?.appState.isConfigured = configured
            }
            .store(in: &cancellables)
    }

    // MARK: - Wake Word Engine Lifecycle

    private func syncWakeWordEngine(for status: AppStatus) {
        let engine = WakeWordEngine.shared
        let wws = WakeWordSettings.shared

        if status == .active {
            // Only start if not already listening and model exists
            guard engine.state == .stopped, let modelURL = wws.modelURL else { return }
            engine.start(modelURL: modelURL, label: wws.wakeWordLabel, sensitivity: wws.sensitivity)
            engine.onDetection = { [weak self] in
                self?.handleWakeWordDetection()
            }
        } else {
            if engine.state == .listening { engine.stop() }
        }
    }

    private func handleWakeWordDetection() {
        HeadphonesService.shared.setAudioMode(.transparency(level: 15))
    }

    // MARK: - Actions

    @objc private func statusItemClicked() {
        openMainWindow()
    }

    @objc private func togglePause() {
        appState.userDidTogglePause()
    }

    @objc private func openSettings() {
        NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openSetupWindow() {
        if let existing = NSApp.windows.first(where: { $0.title == "Wake Word Setup" }) {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = WakeWordSetupView()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 600),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Wake Word Setup"
        window.contentView = NSHostingView(rootView: view)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func openMainWindow() {
        for window in NSApp.windows where window.title == "Shouldertap" {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        // Window managed by SwiftUI scene — open via environment
        NSApp.activate(ignoringOtherApps: true)
    }
}
