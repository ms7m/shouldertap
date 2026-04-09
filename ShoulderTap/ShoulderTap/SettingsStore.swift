import Foundation
import Combine
import CoreAudio

struct MicDevice: Identifiable, Codable, Equatable {
    let id: AudioDeviceID     // CoreAudio device ID (changes across restarts)
    let uid: String           // stable UID
    let name: String
}

@MainActor
final class SettingsStore: ObservableObject {
    static let shared = SettingsStore()

    // Mic priority list — ordered by preference, headphones mic excluded
    @Published var micPriorityList: [MicDevice] = [] {
        didSet { saveMicList() }
    }

    // Selected headphones UID (locked to detected Sony device)
    @Published var headphonesUID: String? = nil

    // Auto-pause when selected mic is in use by another app
    @Published var autoPauseOnMicBusy: Bool = true {
        didSet { UserDefaults.standard.set(autoPauseOnMicBusy, forKey: "autoPauseOnMicBusy") }
    }

    // Auto-pause when screen locks
    @Published var autoPauseOnScreenLock: Bool = true {
        didSet { UserDefaults.standard.set(autoPauseOnScreenLock, forKey: "autoPauseOnScreenLock") }
    }

    private init() {
        autoPauseOnMicBusy   = UserDefaults.standard.object(forKey: "autoPauseOnMicBusy")   as? Bool ?? true
        autoPauseOnScreenLock = UserDefaults.standard.object(forKey: "autoPauseOnScreenLock") as? Bool ?? true
        loadMicList()
    }

    private func saveMicList() {
        if let data = try? JSONEncoder().encode(micPriorityList) {
            UserDefaults.standard.set(data, forKey: "micPriorityList")
        }
    }

    private func loadMicList() {
        guard let data = UserDefaults.standard.data(forKey: "micPriorityList"),
              let list = try? JSONDecoder().decode([MicDevice].self, from: data) else { return }
        micPriorityList = list
    }

    // The active mic is the first in priority list that is currently available
    var activeMic: MicDevice? { micPriorityList.first }
}
