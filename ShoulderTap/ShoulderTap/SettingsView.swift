import SwiftUI
import CoreAudio

struct SettingsView: View {
    @ObservedObject var settings = SettingsStore.shared
    @EnvironmentObject var headphones: HeadphonesService
    @EnvironmentObject var micMonitor: MicMonitor

    var body: some View {
        TabView {
            GeneralSettingsTab()
                .tabItem { Label("General", systemImage: "gearshape") }
            MicSettingsTab()
                .tabItem { Label("Microphone", systemImage: "mic") }
            WakeWordSetupView()
                .tabItem { Label("Wake Word", systemImage: "waveform") }
        }
        .frame(width: 540, height: 520)
        .padding()
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @EnvironmentObject var headphones: HeadphonesService

    var body: some View {
        Form {
            Section("Headphones") {
                HStack {
                    if let device = headphones.connectedDevice {
                        Label(device.name, systemImage: "headphones")
                        Spacer()
                        Text("Connected")
                            .foregroundStyle(.green)
                            .font(.caption)
                    } else {
                        Label("No Sony headphones found", systemImage: "headphones")
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Scan") {
                            HeadphonesService.shared.findAndConnect()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                }
            }

            Section("Behavior") {
                Toggle("Auto-pause when microphone is in use by another app", isOn: $settings.autoPauseOnMicBusy)
                Toggle("Auto-pause when screen is locked", isOn: $settings.autoPauseOnScreenLock)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Microphone Tab

private struct MicSettingsTab: View {
    @ObservedObject var settings = SettingsStore.shared
    @EnvironmentObject var micMonitor: MicMonitor

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Microphone Priority")
                .font(.headline)

            Text("Shouldertap uses the first available mic in this list. Drag to reorder. The headphones mic is never used.")
                .font(.caption)
                .foregroundStyle(.secondary)

            List {
                ForEach(settings.micPriorityList) { mic in
                    HStack {
                        Image(systemName: "line.3.horizontal")
                            .foregroundStyle(.secondary)
                        VStack(alignment: .leading) {
                            Text(mic.name)
                            Text(mic.uid)
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if settings.micPriorityList.first?.uid == mic.uid {
                            Text("Active")
                                .font(.caption)
                                .foregroundStyle(.green)
                        }
                    }
                }
                .onMove { from, to in
                    settings.micPriorityList.move(fromOffsets: from, toOffset: to)
                }
                .onDelete { offsets in
                    settings.micPriorityList.remove(atOffsets: offsets)
                }
            }
            .listStyle(.bordered)
            .frame(minHeight: 180)

            HStack {
                Spacer()
                Button("Refresh") {
                    micMonitor.refreshDevices()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
    }
}
