import SwiftUI

@main
struct ShoulderTapApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        // Main window — hidden by default, opened from menu bar
        Window("Shouldertap", id: "main") {
            MainWindowView()
                .environmentObject(appDelegate.appState)
                .environmentObject(HeadphonesService.shared)
                .environmentObject(appDelegate.micMonitor)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentSize)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .environmentObject(HeadphonesService.shared)
                .environmentObject(appDelegate.micMonitor)
        }
    }
}
