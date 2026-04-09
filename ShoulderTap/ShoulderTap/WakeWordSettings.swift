import Foundation

final class WakeWordSettings: ObservableObject {
    static let shared = WakeWordSettings()

    /// Label used in the CoreML model — always "Mikka" (the positive class)
    let wakeWordLabel = "Mikka"

    @Published var sensitivity: Double {
        didSet { UserDefaults.standard.set(sensitivity, forKey: "createmlSensitivity") }
    }
    @Published var isConfigured: Bool {
        didSet { UserDefaults.standard.set(isConfigured, forKey: "wakeWordConfigured") }
    }

    /// URL of the compiled .mlmodelc in Application Support
    var modelURL: URL? {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shouldertap/Models")
        let url = dir.appendingPathComponent("WakeWord.mlmodelc")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// Directory where recorded training clips are stored
    var clipsDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shouldertap/Clips/\(wakeWordLabel)")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Directory for background / negative samples
    var backgroundClipsDirectory: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Shouldertap/Clips/background")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private init() {
        sensitivity  = UserDefaults.standard.object(forKey: "createmlSensitivity") as? Double ?? 0.7
        isConfigured = UserDefaults.standard.bool(forKey: "wakeWordConfigured")
    }
}
