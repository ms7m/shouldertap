import Foundation
import Combine

enum AppStatus: Equatable {
    case notConfigured      // no wake word set up yet
    case disconnected       // wake word configured but no headphones
    case active
    case paused
    case disabledMicBusy
    case disabledLocked

    var label: String {
        switch self {
        case .notConfigured:   return "Not configured"
        case .disconnected:    return "Headphones not connected"
        case .active:          return "Active"
        case .paused:          return "Paused"
        case .disabledMicBusy: return "Paused — mic in use"
        case .disabledLocked:  return "Paused — screen locked"
        }
    }

    var menubarSuffix: String? {
        switch self {
        case .active:          return nil
        case .paused:          return "paused"
        case .disabledMicBusy: return "mic busy"
        case .disabledLocked:  return "locked"
        case .notConfigured:   return "setup"
        case .disconnected:    return "disconnected"
        }
    }
}

@MainActor
final class AppState: ObservableObject {
    @Published var status: AppStatus = .notConfigured

    // Underlying flags
    var isConfigured: Bool = false       { didSet { recompute() } }
    var isHeadphonesConnected: Bool = false { didSet { recompute() } }
    private var userPaused: Bool = false
    private var micBusy: Bool = false
    private var screenLocked: Bool = false

    func userDidTogglePause() {
        userPaused.toggle()
        recompute()
    }

    func micBusyChanged(_ busy: Bool) {
        micBusy = busy
        recompute()
    }

    func screenLockChanged(_ locked: Bool) {
        screenLocked = locked
        recompute()
    }

    func recompute() {
        if !isConfigured {
            status = .notConfigured
        } else if !isHeadphonesConnected {
            status = .disconnected
        } else if screenLocked {
            status = .disabledLocked
        } else if micBusy {
            status = .disabledMicBusy
        } else if userPaused {
            status = .paused
        } else {
            status = .active
        }
    }

    var isListening: Bool { status == .active }

    var canTogglePause: Bool {
        switch status {
        case .active, .paused: return true
        default: return false
        }
    }
}
