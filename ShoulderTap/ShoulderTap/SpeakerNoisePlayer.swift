import Foundation
import AVFoundation

/// Plays bundled ambient audio through the default system output (speakers).
@MainActor
final class SpeakerNoisePlayer: ObservableObject {
    private var player: AVAudioPlayer?
    private var files: [URL] = []
    private var currentIndex = 0

    init() {
        if let noiseDir = Bundle.main.resourceURL?.appendingPathComponent("NoiseAssets") {
            files = (try? FileManager.default.contentsOfDirectory(
                at: noiseDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
            ))?.filter { ["mp3", "m4a", "caf", "wav"].contains($0.pathExtension.lowercased()) }
            .sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) ?? []
        }
    }

    func start() {
        guard !files.isEmpty else { return }
        currentIndex = Int.random(in: 0..<files.count)
        playNext()
    }

    func stop() {
        player?.stop()
        player = nil
    }

    private func playNext() {
        let url = files[currentIndex % files.count]
        currentIndex += 1

        guard let p = try? AVAudioPlayer(contentsOf: url) else { return }
        p.volume = Float.random(in: 0.15...0.75)
        p.delegate = Delegate { [weak self] in self?.playNext() }
        p.play()
        player = p
    }
}

// Tiny delegate that fires a closure when playback finishes
private final class Delegate: NSObject, AVAudioPlayerDelegate {
    private let onFinish: () -> Void
    init(_ onFinish: @escaping () -> Void) { self.onFinish = onFinish }
    func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        onFinish()
    }
}
