import Foundation
import IOBluetooth
import SonyHeadphones

@MainActor
final class HeadphonesService: ObservableObject {
    static let shared = HeadphonesService()

    @Published var connectedDevice: HeadphonesDevice? = nil
    @Published var currentMode: AudioMode? = nil

    private var controller: SonyHeadphonesController?
    private let manager = SonyBluetoothManager()

    // Injected so HeadphonesService can update app state
    var appState: AppState?

    private init() {}

    func findAndConnect() {
        let devices = manager.findSonyHeadphones(connectedOnly: true)
        guard let device = devices.first else {
            connectedDevice = nil
            controller = nil
            appState?.isHeadphonesConnected = false
            return
        }
        connectedDevice = device
        SettingsStore.shared.headphonesUID = device.address

        let ctrl = SonyHeadphonesController(device: device)
        controller = ctrl
        try? ctrl.connect()
        appState?.isHeadphonesConnected = true
    }

    func setAudioMode(_ mode: AudioMode) {
        guard let ctrl = controller else { return }
        do {
            try ctrl.setAudioMode(mode)
            currentMode = mode
        } catch {
            controller = nil
            connectedDevice = nil
            appState?.isHeadphonesConnected = false
        }
    }

    func disconnect() {
        controller?.disconnect()
        controller = nil
        connectedDevice = nil
        appState?.isHeadphonesConnected = false
    }
}
