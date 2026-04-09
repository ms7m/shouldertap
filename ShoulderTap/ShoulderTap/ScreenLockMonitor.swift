import Foundation
import Combine

@MainActor
final class ScreenLockMonitor {
    private(set) var isLocked: Bool = false
    var onChange: ((Bool) -> Void)?

    init() {
        let nc = DistributedNotificationCenter.default()
        nc.addObserver(self, selector: #selector(screenDidLock), name: .init("com.apple.screenIsLocked"), object: nil)
        nc.addObserver(self, selector: #selector(screenDidUnlock), name: .init("com.apple.screenIsUnlocked"), object: nil)
    }

    deinit {
        DistributedNotificationCenter.default().removeObserver(self)
    }

    @objc private func screenDidLock() {
        isLocked = true
        onChange?(true)
    }

    @objc private func screenDidUnlock() {
        isLocked = false
        onChange?(false)
    }
}
