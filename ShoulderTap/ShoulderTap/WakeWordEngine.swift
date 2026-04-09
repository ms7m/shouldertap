import Foundation
import AVFoundation
import SoundAnalysis
import CoreML

enum WakeWordEngineState: Equatable {
    case stopped
    case listening
    case error(String)
}

/// Runs a CoreML sound classifier trained with CreateML.
/// Uses SNAudioStreamAnalyzer to feed AVAudioEngine tap into SoundAnalysis.
@MainActor
final class WakeWordEngine: ObservableObject {
    static let shared = WakeWordEngine()

    @Published var state: WakeWordEngineState = .stopped
    @Published var lastScore: Double = 0

    var onDetection: (() -> Void)?

    private var audioEngine: AVAudioEngine?
    private var analyzer: SNAudioStreamAnalyzer?
    private var analysisQueue = DispatchQueue(label: "com.shouldertap.analysis", qos: .userInitiated)
    private var observer: ResultObserver?

    private init() {}

    // MARK: - Start / Stop

    func start(modelURL: URL, label: String, sensitivity: Double) {
        guard state == .stopped else { return }

        do {
            let mlModel = try MLModel(contentsOf: modelURL)
            let model = try SNClassifySoundRequest(mlModel: mlModel)
            model.windowDuration = CMTimeMakeWithSeconds(1.0, preferredTimescale: 44100)
            model.overlapFactor = 0.9

            let engine = AVAudioEngine()
            audioEngine = engine

            let inputFormat = engine.inputNode.outputFormat(forBus: 0)
            let streamAnalyzer = SNAudioStreamAnalyzer(format: inputFormat)
            analyzer = streamAnalyzer

            let obs = ResultObserver(label: label, sensitivity: sensitivity) { [weak self] score in
                Task { @MainActor in
                    self?.lastScore = score
                    self?.onDetection?()
                }
            }
            observer = obs
            try streamAnalyzer.add(model, withObserver: obs)

            let capturedAnalyzer = streamAnalyzer
            engine.inputNode.installTap(onBus: 0, bufferSize: 8192, format: inputFormat) { buffer, time in
                self.analysisQueue.async {
                    capturedAnalyzer.analyze(buffer, atAudioFramePosition: time.sampleTime)
                }
            }

            try engine.start()
            state = .listening

        } catch {
            state = .error(error.localizedDescription)
        }
    }

    func stop() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        analyzer = nil
        observer = nil
        lastScore = 0
        state = .stopped
    }
}

// MARK: - Result Observer

private final class ResultObserver: NSObject, SNResultsObserving {
    let label: String
    let sensitivity: Double
    let onDetection: (Double) -> Void

    init(label: String, sensitivity: Double, onDetection: @escaping (Double) -> Void) {
        self.label = label
        self.sensitivity = sensitivity
        self.onDetection = onDetection
    }

    func request(_ request: SNRequest, didProduce result: SNResult) {
        guard let result = result as? SNClassificationResult,
              let match = result.classification(forIdentifier: label) else { return }
        if match.confidence >= sensitivity {
            onDetection(match.confidence)
        }
    }
}
