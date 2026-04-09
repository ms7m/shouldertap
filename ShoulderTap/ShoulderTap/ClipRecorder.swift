import Foundation
import AVFoundation
import Combine

enum RecordTarget {
    case wakeWord
    case background
}

@MainActor
final class ClipRecorder: NSObject, ObservableObject {
    @Published var wakeWordClips: [URL] = []
    @Published var backgroundClips: [URL] = []
    @Published var activeTarget: RecordTarget? = nil

    private var audioRecorder: AVAudioRecorder?
    private var currentFile: URL?
    private var player: AVAudioPlayer?

    override init() {
        super.init()
        loadExistingClips()
    }

    // MARK: - Recording

    func startRecording(target: RecordTarget) {
        guard activeTarget == nil else { return }

        let dir = target == .wakeWord
            ? WakeWordSettings.shared.clipsDirectory
            : WakeWordSettings.shared.backgroundClipsDirectory
        let count = (target == .wakeWord ? wakeWordClips : backgroundClips).count
        let prefix = target == .wakeWord ? "clip" : "bg"
        let fileURL = dir.appendingPathComponent("\(prefix)\(count).caf")

        let settings: [String: Any] = [
            AVFormatIDKey: Int(kAudioFormatLinearPCM),
            AVSampleRateKey: 16000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
        ]

        do {
            audioRecorder = try AVAudioRecorder(url: fileURL, settings: settings)
            audioRecorder?.delegate = self
            audioRecorder?.record()
            currentFile = fileURL
            activeTarget = target
        } catch {
            print("Recorder error: \(error)")
        }
    }

    func stop() {
        guard let target = activeTarget, let file = currentFile else { return }
        audioRecorder?.stop()
        audioRecorder = nil
        activeTarget = nil
        currentFile = nil

        // Only add if recording has some duration (>0.3s)
        if let dur = audioDuration(file), dur > 0.3 {
            if target == .wakeWord {
                wakeWordClips.append(file)
            } else {
                backgroundClips.append(file)
            }
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: - Deletion

    func deleteClip(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
        wakeWordClips.removeAll { $0 == url }
        backgroundClips.removeAll { $0 == url }
    }

    func clearAll() {
        for url in wakeWordClips + backgroundClips {
            try? FileManager.default.removeItem(at: url)
        }
        wakeWordClips = []
        backgroundClips = []
    }

    // MARK: - Playback

    func play(_ url: URL) {
        player?.stop()
        player = try? AVAudioPlayer(contentsOf: url)
        player?.play()
    }

    // MARK: - Helpers

    private func loadExistingClips() {
        wakeWordClips  = sortedCAFs(in: WakeWordSettings.shared.clipsDirectory)
        backgroundClips = sortedCAFs(in: WakeWordSettings.shared.backgroundClipsDirectory)
    }

    private func sortedCAFs(in dir: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles
        )) ?? []
        return urls.filter { $0.pathExtension == "caf" }
            .sorted { ($0.creationDate ?? .distantPast) < ($1.creationDate ?? .distantPast) }
    }

    private func audioDuration(_ url: URL) -> TimeInterval? {
        try? AVAudioPlayer(contentsOf: url).duration
    }
}

extension ClipRecorder: AVAudioRecorderDelegate {
    nonisolated func audioRecorderDidFinishRecording(_ recorder: AVAudioRecorder, successfully flag: Bool) {}
}

private extension URL {
    var creationDate: Date? {
        (try? resourceValues(forKeys: [.creationDateKey]))?.creationDate
    }
}
