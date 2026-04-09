import Foundation
import CoreAudio
import Combine

/// Discovers all input audio devices, filtering out headphone mics.
/// Monitors the active mic for "in use by another app" state.
@MainActor
final class MicMonitor: ObservableObject {
    @Published var availableMics: [MicDevice] = []
    @Published var activeMicIsBusy: Bool = false

    private var listenerCookie: AudioObjectPropertyListenerBlock?
    private var monitoredDeviceID: AudioDeviceID = kAudioObjectUnknown
    private let settings = SettingsStore.shared

    init() {
        refreshDevices()
        startDeviceListListener()
    }

    deinit {
        // Listener cleanup happens via stopMicBusyListener() called before dealloc
        // Cannot call @MainActor methods from deinit directly
    }

    // MARK: - Device Discovery

    func refreshDevices() {
        availableMics = allInputDevices().filter { !isHeadphoneMic($0) }
        updateMicPriorityList()
        startMonitoringActiveMic()
    }

    private func allInputDevices() -> [MicDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )

        var dataSize: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize) == noErr else { return [] }

        let count = Int(dataSize) / MemoryLayout<AudioDeviceID>.size
        var deviceIDs = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &dataSize, &deviceIDs) == noErr else { return [] }

        return deviceIDs.compactMap { deviceID -> MicDevice? in
            // Must have input channels
            var inputAddr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyStreamConfiguration,
                mScope: kAudioDevicePropertyScopeInput,
                mElement: kAudioObjectPropertyElementMain
            )
            var inputSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(deviceID, &inputAddr, 0, nil, &inputSize) == noErr,
                  inputSize > 0 else { return nil }

            // Allocate buffer for AudioBufferList
            let bufferListSize = Int(inputSize)
            let bufferListPtr = UnsafeMutableRawPointer.allocate(byteCount: bufferListSize, alignment: MemoryLayout<AudioBufferList>.alignment)
            defer { bufferListPtr.deallocate() }
            var actualSize = inputSize
            guard AudioObjectGetPropertyData(deviceID, &inputAddr, 0, nil, &actualSize, bufferListPtr) == noErr else { return nil }
            let bufferList = bufferListPtr.assumingMemoryBound(to: AudioBufferList.self).pointee
            let totalChannels = (0..<Int(bufferList.mNumberBuffers)).reduce(0) { sum, i in
                withUnsafeBytes(of: bufferList.mBuffers) { ptr in
                    let buf = ptr.load(as: AudioBuffer.self)
                    return sum + Int(buf.mNumberChannels)
                }
            }
            guard totalChannels > 0 else { return nil }

            let name = deviceName(deviceID)
            let uid  = deviceUID(deviceID)
            return MicDevice(id: deviceID, uid: uid, name: name)
        }
    }

    private func deviceName(_ id: AudioDeviceID) -> String {
        cfStringProperty(id, selector: kAudioDevicePropertyDeviceNameCFString)
    }

    private func deviceUID(_ id: AudioDeviceID) -> String {
        cfStringProperty(id, selector: kAudioDevicePropertyDeviceUID)
    }

    private func cfStringProperty(_ id: AudioDeviceID, selector: AudioObjectPropertySelector) -> String {
        var address = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var result: Unmanaged<CFString>? = nil
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(id, &address, 0, nil, &size, &result)
        guard status == noErr, let cfStr = result?.takeRetainedValue() else { return "" }
        return cfStr as String
    }

    private func isHeadphoneMic(_ mic: MicDevice) -> Bool {
        // Exclude the headphones mic by matching against the Sony headphones UID
        // Also exclude by name heuristic (wh-, wf-, sony, linkbuds)
        if let headUID = settings.headphonesUID, mic.uid.contains(headUID) { return true }
        let lower = mic.name.lowercased()
        return lower.contains("wh-") || lower.contains("wf-") ||
               lower.contains("sony") || lower.contains("linkbuds")
    }

    // MARK: - Priority List Sync

    private func updateMicPriorityList() {
        // Add new devices; remove devices no longer present; preserve user ordering
        let existing = settings.micPriorityList
        let existingUIDs = Set(existing.map { $0.uid })
        _ = Set(availableMics.map { $0.uid })

        // Keep existing order, update IDs (which can change), remove gone devices
        var updated = existing.compactMap { saved -> MicDevice? in
            guard let live = availableMics.first(where: { $0.uid == saved.uid }) else { return nil }
            return live
        }
        // Append new devices not in list
        for mic in availableMics where !existingUIDs.contains(mic.uid) {
            updated.append(mic)
        }
        settings.micPriorityList = updated
    }

    // MARK: - Mic Busy Monitoring

    func startMonitoringActiveMic() {
        stopMicBusyListener()
        guard let activeMic = settings.activeMic,
              activeMic.id != kAudioObjectUnknown else {
            activeMicIsBusy = false
            return
        }
        monitoredDeviceID = activeMic.id
        listenForMicBusy(deviceID: activeMic.id)
        activeMicIsBusy = queryIsBusy(deviceID: activeMic.id)
    }

    private func listenForMicBusy(deviceID: AudioDeviceID) {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let busy = self.queryIsBusy(deviceID: deviceID)
            Task { @MainActor in
                self.activeMicIsBusy = busy
            }
        }
        listenerCookie = block
        AudioObjectAddPropertyListenerBlock(deviceID, &address, DispatchQueue.main, block)
    }

    private func stopMicBusyListener() {
        guard let block = listenerCookie, monitoredDeviceID != kAudioObjectUnknown else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectRemovePropertyListenerBlock(monitoredDeviceID, &address, DispatchQueue.main, block)
        listenerCookie = nil
        monitoredDeviceID = kAudioObjectUnknown
    }

    private func queryIsBusy(deviceID: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var isRunning: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &isRunning)
        return isRunning != 0
    }

    // MARK: - System Device List Changes

    private func startDeviceListListener() {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &address, DispatchQueue.main) { [weak self] _, _ in
            Task { @MainActor in
                self?.refreshDevices()
            }
        }
    }
}
