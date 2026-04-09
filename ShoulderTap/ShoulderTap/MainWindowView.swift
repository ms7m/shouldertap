import SwiftUI

struct MainWindowView: View {
    @EnvironmentObject var appState: AppState
    @EnvironmentObject var headphones: HeadphonesService

    var body: some View {
        VStack(spacing: 24) {
            // App icon — load from bundle so it works before NSApp icon is set,
            // and picks up the .icon adaptive variant on macOS 26+
            AppIconView(size: 96)

            // App name
            Text("Shouldertap")
                .font(.largeTitle.bold())

            // Status badge
            StatusBadgeView(status: appState.status)

            // Headphones info
            if let name = headphones.connectedDevice?.name {
                Label(name, systemImage: "headphones")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                Label("No headphones connected", systemImage: "headphones")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()

            if appState.status == .notConfigured {
                Button("Set up wake word…") {
                    openSetupWindow()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            } else {
                // Pause / Resume button
                Button(appState.status == .paused ? "Resume" : "Pause") {
                    appState.userDidTogglePause()
                }
                .buttonStyle(.borderedProminent)
                .tint(appState.status == .paused ? .blue : .orange)
                .disabled(!appState.canTogglePause)
                .controlSize(.large)
            }
        }
        .padding(40)
        .frame(width: 380)
    }

    private func openSetupWindow() {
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
}

struct AppIconView: View {
    let size: CGFloat
    @Environment(\.colorScheme) var colorScheme

    private var icon: NSImage {
        // On macOS 26+ the .icon bundle is compiled into the app and NSApp.applicationIconImage
        // returns the adaptive version (dark/light). On older OS it returns the .icns.
        if let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let img = NSImage(contentsOf: url) {
            return img
        }
        return NSApp.applicationIconImage
    }

    var body: some View {
        Image(nsImage: icon)
            .resizable()
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: size * 0.2, style: .continuous))
    }
}

struct StatusBadgeView: View {
    let status: AppStatus

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(dotColor)
                .frame(width: 10, height: 10)
            Text(status.label)
                .font(.headline)
                .foregroundStyle(textColor)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(backgroundColor, in: Capsule())
    }

    private var dotColor: Color {
        switch status {
        case .active:          return .green
        case .paused:          return .orange
        case .disabledMicBusy: return .red
        case .disabledLocked:  return .gray
        case .notConfigured:   return .purple
        case .disconnected:    return .yellow
        }
    }

    private var textColor: Color { dotColor }

    private var backgroundColor: Color {
        switch status {
        case .active:          return .green.opacity(0.12)
        case .paused:          return .orange.opacity(0.12)
        case .disabledMicBusy: return .red.opacity(0.12)
        case .disabledLocked:  return .gray.opacity(0.12)
        case .notConfigured:   return .purple.opacity(0.12)
        case .disconnected:    return .yellow.opacity(0.12)
        }
    }
}
