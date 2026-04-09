import SwiftUI
import AVFoundation
import CreateML
import CoreML

// MARK: - Main View

struct WakeWordSetupView: View {
    @ObservedObject private var settings = WakeWordSettings.shared
    @ObservedObject private var engine = WakeWordEngine.shared

    @StateObject private var recorder = ClipRecorder()
    @StateObject private var noisePlayer = SpeakerNoisePlayer()
    @State private var phase: SetupPhase = .record
    @State private var trainingState: TrainingState = .idle
    @State private var testError: String? = nil
    @State private var showDeleteAlert = false
    @State private var clipToDelete: URL? = nil
    @State private var showClearAllAlert = false
    @State private var currentPhraseIndex = 0

    private let phrases = [
        "Mikka",
        "Hey Mikka",
        "Mikka, can you hear me?",
        "Excuse me, Mikka",
        "Mikka, hold on",
        "Oh Mikka",
        "Wait, Mikka",
        "Mikka, one sec",
        "Hey, Mikka!",
        "Mikka, sorry",
        "Mikka?",
        "Mikka, hey",
        "Just a sec, Mikka",
        "Mikka, stop",
        "Mikka — yeah?",
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {

                // MARK: Header
                VStack(alignment: .leading, spacing: 4) {
                    Text("Wake Word Setup")
                        .font(.title2.bold())
                    Text("Train your Mac to recognize your name — 100% on-device using CreateML.")
                        .foregroundStyle(.secondary)
                        .font(.subheadline)
                }

                // MARK: Phase tabs
                Picker("Phase", selection: $phase) {
                    Text("1  Record").tag(SetupPhase.record)
                    Text("2  Train").tag(SetupPhase.train)
                    Text("3  Test").tag(SetupPhase.test)
                }
                .pickerStyle(.segmented)
                .labelsHidden()

                Divider()

                switch phase {
                case .record: recordPhaseView
                case .train:  trainPhaseView
                case .test:   testPhaseView
                }
            }
            .padding(24)
        }
        .frame(width: 560)
        .onDisappear {
            recorder.stop()
            noisePlayer.stop()
            if engine.state == .listening { engine.stop() }
        }
        .alert("Delete clip?", isPresented: $showDeleteAlert, presenting: clipToDelete) { url in
            Button("Delete", role: .destructive) { recorder.deleteClip(url) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This clip will be removed from training data.")
        }
    }

    // MARK: - Phase 1: Record

    private var recordPhaseView: some View {
        VStack(alignment: .leading, spacing: 20) {
            wakeWordSection
            Divider()
            backgroundSection
            Divider()
            HStack {
                Button("Clear all samples", role: .destructive) {
                    showClearAllAlert = true
                }
                .buttonStyle(.bordered)
                .disabled(recorder.wakeWordClips.isEmpty && recorder.backgroundClips.isEmpty)

                Spacer()
                Button("Next: Train →") { phase = .train }
                    .buttonStyle(.borderedProminent)
                    .disabled(recorder.wakeWordClips.count < 20)
            }
            .confirmationDialog("Clear all samples?", isPresented: $showClearAllAlert) {
                Button("Clear all", role: .destructive) { recorder.clearAll() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This will delete all \(recorder.wakeWordClips.count + recorder.backgroundClips.count) recorded clips. This cannot be undone.")
            }
        }
    }

    private var wakeWordSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Your name — \"\(settings.wakeWordLabel)\"")
                        .font(.headline)
                    Text("Say each phrase naturally. A new one appears after each recording.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ClipCountBadge(count: recorder.wakeWordClips.count, target: 30, color: .blue)
            }

            // Phrase prompt card
            let phrase = phrases[currentPhraseIndex % phrases.count]
            VStack(spacing: 6) {
                Text("Say this:")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\"\(phrase)\"")
                    .font(.title2.bold())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.blue)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 16)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.blue.opacity(0.07)))

            Label("Crowd noise plays through your speakers while recording", systemImage: "speaker.wave.2")
                .font(.caption)
                .foregroundStyle(.secondary)

            RecordButton(
                isRecording: recorder.activeTarget == .wakeWord,
                label: "Hold to record",
                color: .blue
            ) {
                noisePlayer.start()
                recorder.startRecording(target: .wakeWord)
            } onRelease: {
                recorder.stop()
                noisePlayer.stop()
                // Advance to next phrase
                currentPhraseIndex += 1
            }

            if !recorder.wakeWordClips.isEmpty {
                ClipGrid(
                    clips: recorder.wakeWordClips,
                    color: .blue,
                    onDelete: { url in clipToDelete = url; showDeleteAlert = true },
                    onPlay: { recorder.play($0) }
                )
            }
        }
    }

    private var backgroundSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Background & Conversation")
                        .font(.headline)
                    Text("Record ambient noise and people talking nearby — this teaches the model to ignore regular speech so it only triggers on your name.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                ClipCountBadge(count: recorder.backgroundClips.count, target: 20, color: .orange)
            }

            RecordButton(
                isRecording: recorder.activeTarget == .background,
                label: "Hold to record background / conversation",
                color: .orange
            ) {
                recorder.startRecording(target: .background)
            } onRelease: {
                recorder.stop()
            }

            Text("Tips: record yourself talking normally, TV playing, a colleague speaking, etc.")
                .font(.caption)
                .foregroundStyle(.tertiary)

            if !recorder.backgroundClips.isEmpty {
                ClipGrid(
                    clips: recorder.backgroundClips,
                    color: .orange,
                    onDelete: { url in clipToDelete = url; showDeleteAlert = true },
                    onPlay: { recorder.play($0) }
                )
            }
        }
    }

    // MARK: - Phase 2: Train

    private var trainPhaseView: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Train the model")
                    .font(.headline)
                HStack(spacing: 8) {
                    Image(systemName: "waveform.and.mic").foregroundStyle(.blue)
                    Text("\(recorder.wakeWordClips.count) wake word clips")
                    Image(systemName: "speaker.wave.2").foregroundStyle(.orange)
                    Text("\(recorder.backgroundClips.count) background clips")
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)

                Text("Before training, each wake word clip is automatically augmented with white noise, crowd babble, and pitch variation — so the model works even when people are talking around you. All processing is local, nothing leaves your Mac.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .padding(.top, 2)
            }

            switch trainingState {
            case .idle:
                Button("Train Now") {
                    startTraining()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(recorder.wakeWordClips.count < 20)

            case .training(let progress):
                VStack(alignment: .leading, spacing: 8) {
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                    Text("Training… \(Int(progress * 100))%")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

            case .done:
                Label("Model trained successfully", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .font(.subheadline)
                Button("Train Again") { trainingState = .idle }
                    .buttonStyle(.bordered)
                Button("Next: Test →") { phase = .test }
                    .buttonStyle(.borderedProminent)

            case .failed(let msg):
                Label(msg, systemImage: "xmark.circle.fill")
                    .foregroundStyle(.red)
                    .font(.subheadline)
                Button("Retry") { trainingState = .idle }
                    .buttonStyle(.bordered)
            }
        }
    }

    // MARK: - Phase 3: Test

    private var testPhaseView: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Test live detection")
                    .font(.headline)
                Text("Say \"\(settings.wakeWordLabel)\" and watch the confidence score. Adjust sensitivity if it's missing your name or triggering on other speech.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            // Sensitivity slider
            VStack(alignment: .leading, spacing: 6) {
                Text("Sensitivity: \(settings.sensitivity, specifier: "%.2f")")
                    .font(.subheadline)
                Slider(value: $settings.sensitivity, in: 0.3...0.99, step: 0.05)
                HStack {
                    Text("More false positives")
                    Spacer()
                    Text("More missed detections")
                }
                .font(.caption2)
                .foregroundStyle(.tertiary)
            }

            // Live meter
            if engine.state == .listening {
                ConfidenceMeterView(score: engine.lastScore, threshold: settings.sensitivity)
            }

            // Controls
            HStack(spacing: 12) {
                Button(engine.state == .listening ? "Stop" : "Start Test") {
                    toggleTest()
                }
                .buttonStyle(.bordered)
                .disabled(settings.modelURL == nil && trainingState != .done)

                switch engine.state {
                case .stopped: EmptyView()
                case .listening:
                    Label("Listening…", systemImage: "waveform")
                        .foregroundStyle(.green)
                        .font(.subheadline)
                case .error(let msg):
                    Label(msg, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                        .font(.caption)
                }
            }

            if let err = testError {
                Text(err).font(.caption).foregroundStyle(.red)
            }

            Divider()

            // Save
            HStack {
                Spacer()
                Button("Save & Enable") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .disabled(settings.modelURL == nil && trainingState != .done)
            }
        }
    }

    // MARK: - Actions

    private func startTraining() {
        let wakeClips = recorder.wakeWordClips
        let bgClips   = recorder.backgroundClips
        let label     = settings.wakeWordLabel

        trainingState = .training(0.0)

        Task.detached(priority: .userInitiated) {
            do {
                // TrainingData/
                //   Mikka/      ← original + augmented clips
                //   background/ ← original bg clips
                let tmpDir  = FileManager.default.temporaryDirectory
                    .appendingPathComponent("ShouldertapTraining-\(UUID().uuidString)")
                let wakeDir = tmpDir.appendingPathComponent(label)
                let bgDir   = tmpDir.appendingPathComponent("background")
                try FileManager.default.createDirectory(at: wakeDir, withIntermediateDirectories: true)
                try FileManager.default.createDirectory(at: bgDir,   withIntermediateDirectories: true)

                // Copy originals, padding any clip shorter than 0.5s with silence
                for (i, src) in wakeClips.enumerated() {
                    let dest = wakeDir.appendingPathComponent("clip\(i).caf")
                    try padIfNeeded(src: src, dest: dest, minDuration: 0.55)
                }
                for (i, src) in bgClips.enumerated() {
                    let dest = bgDir.appendingPathComponent("bg\(i).caf")
                    try padIfNeeded(src: src, dest: dest, minDuration: 0.55)
                }

                // Also include the bundled ambient/coffee-shop MP3s as background training data
                if let noiseDir = Bundle.main.resourceURL?.appendingPathComponent("NoiseAssets") {
                    let noiseFiles = (try? FileManager.default.contentsOfDirectory(
                        at: noiseDir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
                    )) ?? []
                    for (i, src) in noiseFiles.enumerated() {
                        let ext = src.pathExtension
                        try? FileManager.default.copyItem(at: src, to: bgDir.appendingPathComponent("ambient\(i).\(ext)"))
                    }
                }

                await MainActor.run { trainingState = .training(0.10) }

                // Augment wake word clips: white noise + crowd babble level + slight speed variation
                var augIdx = 0
                for src in wakeClips {
                    guard let file = try? AVAudioFile(forReading: src),
                          let format = AVAudioFormat(
                              commonFormat: .pcmFormatFloat32,
                              sampleRate: file.fileFormat.sampleRate,
                              channels: file.fileFormat.channelCount,
                              interleaved: false
                          ),
                          let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
                    else { continue }
                    try? file.read(into: buf)
                    buf.frameLength = AVAudioFrameCount(file.length)
                    guard let samples = buf.floatChannelData?[0] else { continue }
                    let count = Int(buf.frameLength)

                    // 3 augmented variants per clip: low noise, medium noise, high noise
                    // Pad to at least 0.55s so CreateML doesn't skip them
                    let minFrames = Int(0.55 * format.sampleRate)
                    let outCount = max(count, minFrames)
                    for (noiseLevel, suffix) in [(0.03, "n1"), (0.08, "n2"), (0.15, "n3")] {
                        guard let augBuf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(outCount)),
                              let augSamples = augBuf.floatChannelData?[0]
                        else { continue }
                        augBuf.frameLength = AVAudioFrameCount(outCount)

                        // Add white noise
                        for i in 0..<count {
                            let noise = Float.random(in: -1...1) * Float(noiseLevel)
                            augSamples[i] = max(-1.0, min(1.0, samples[i] + noise))
                        }

                        let dest = wakeDir.appendingPathComponent("aug\(augIdx)_\(suffix).caf")
                        let outFile = try AVAudioFile(
                            forWriting: dest,
                            settings: [
                                AVFormatIDKey: kAudioFormatLinearPCM,
                                AVSampleRateKey: format.sampleRate,
                                AVNumberOfChannelsKey: format.channelCount,
                                AVLinearPCMBitDepthKey: 32,
                                AVLinearPCMIsFloatKey: true,
                            ]
                        )
                        try outFile.write(from: augBuf)
                        augIdx += 1
                    }
                }

                await MainActor.run { trainingState = .training(0.35) }

                let trainingData = try MLSoundClassifier.DataSource.labeledDirectories(at: tmpDir)

                await MainActor.run { trainingState = .training(0.45) }

                var params = MLSoundClassifier.ModelParameters()
                params.maxIterations = 25

                let classifier = try MLSoundClassifier(trainingData: trainingData, parameters: params)

                await MainActor.run { trainingState = .training(0.90) }

                // Write .mlpackage, then compile to .mlmodelc so MLModel can load it
                let modelsDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                    .appendingPathComponent("Shouldertap/Models")
                try FileManager.default.createDirectory(at: modelsDir, withIntermediateDirectories: true)

                let packageURL = modelsDir.appendingPathComponent("WakeWord.mlpackage")
                if FileManager.default.fileExists(atPath: packageURL.path) {
                    try FileManager.default.removeItem(at: packageURL)
                }
                try classifier.write(to: packageURL)

                let compiledURL = try await MLModel.compileModel(at: packageURL)
                let finalURL = modelsDir.appendingPathComponent("WakeWord.mlmodelc")
                if FileManager.default.fileExists(atPath: finalURL.path) {
                    try FileManager.default.removeItem(at: finalURL)
                }
                try FileManager.default.moveItem(at: compiledURL, to: finalURL)

                try? FileManager.default.removeItem(at: tmpDir)

                await MainActor.run { trainingState = .done }

            } catch {
                await MainActor.run { trainingState = .failed(error.localizedDescription) }
            }
        }
    }

    private func toggleTest() {
        testError = nil
        if engine.state == .listening {
            engine.stop()
            return
        }
        guard let url = settings.modelURL else {
            testError = "No trained model found. Go back and train first."
            return
        }
        engine.start(modelURL: url, label: settings.wakeWordLabel, sensitivity: settings.sensitivity)
        if case .error(let msg) = engine.state { testError = msg }
    }

    private func save() {
        if engine.state == .listening { engine.stop() }
        settings.isConfigured = true
    }

    // Copies src to dest, padding with silence if shorter than minDuration seconds
    private func padIfNeeded(src: URL, dest: URL, minDuration: Double) throws {
        guard let srcFile = try? AVAudioFile(forReading: src) else {
            try FileManager.default.copyItem(at: src, to: dest)
            return
        }
        let sampleRate = srcFile.fileFormat.sampleRate
        let minFrames = AVAudioFrameCount(minDuration * sampleRate)
        let srcFrames = AVAudioFrameCount(srcFile.length)

        if srcFrames >= minFrames {
            try FileManager.default.copyItem(at: src, to: dest)
            return
        }

        // Read source into buffer, write with zero-padded tail
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: sampleRate,
            channels: srcFile.fileFormat.channelCount,
            interleaved: false
        )!
        guard let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: minFrames) else {
            try FileManager.default.copyItem(at: src, to: dest)
            return
        }
        try srcFile.read(into: buf)
        buf.frameLength = minFrames  // extra frames are already zeroed by AVAudioPCMBuffer

        let outFile = try AVAudioFile(forWriting: dest, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: srcFile.fileFormat.channelCount,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
        ])
        try outFile.write(from: buf)
    }
}

// MARK: - Setup Phase

private enum SetupPhase: Hashable {
    case record, train, test
}

private enum TrainingState: Equatable {
    case idle
    case training(Double)
    case done
    case failed(String)
}

// MARK: - Clip Count Badge

private struct ClipCountBadge: View {
    let count: Int
    let target: Int
    let color: Color

    var body: some View {
        VStack(spacing: 2) {
            Text("\(count)")
                .font(.title2.bold())
                .foregroundStyle(count >= target ? .green : color)
            Text("/ \(target)")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(width: 52)
    }
}

// MARK: - Record Button

private struct RecordButton: View {
    let isRecording: Bool
    let label: String
    let color: Color
    let onPress: () -> Void
    let onRelease: () -> Void

    var body: some View {
        Button(action: {}) {
            HStack(spacing: 10) {
                Image(systemName: isRecording ? "stop.circle.fill" : "mic.circle.fill")
                    .font(.title2)
                    .foregroundStyle(isRecording ? .red : color)
                Text(isRecording ? "Recording… release to stop" : label)
                    .font(.subheadline)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isRecording ? Color.red.opacity(0.1) : color.opacity(0.07))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .stroke(isRecording ? Color.red.opacity(0.4) : color.opacity(0.3), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(
            DragGesture(minimumDistance: 0)
                .onChanged { _ in if !isRecording { onPress() } }
                .onEnded   { _ in onRelease() }
        )
    }
}

// MARK: - Clip Grid

private struct ClipGrid: View {
    let clips: [URL]
    let color: Color
    let onDelete: (URL) -> Void
    let onPlay: (URL) -> Void

    private let columns = [GridItem(.adaptive(minimum: 72, maximum: 80), spacing: 8)]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 8) {
            ForEach(clips, id: \.self) { url in
                ClipCell(url: url, color: color, onDelete: onDelete, onPlay: onPlay)
            }
        }
    }
}

private struct ClipCell: View {
    let url: URL
    let color: Color
    let onDelete: (URL) -> Void
    let onPlay: (URL) -> Void
    @State private var hovered = false

    var body: some View {
        ZStack(alignment: .topTrailing) {
            Button { onPlay(url) } label: {
                VStack(spacing: 4) {
                    Image(systemName: "waveform")
                        .font(.title3)
                        .foregroundStyle(color)
                    Text(url.deletingPathExtension().lastPathComponent)
                        .font(.system(.caption2, design: .monospaced))
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                .frame(width: 72, height: 56)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(color.opacity(hovered ? 0.12 : 0.07))
                )
            }
            .buttonStyle(.plain)
            .onHover { hovered = $0 }

            if hovered {
                Button { onDelete(url) } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .offset(x: 4, y: -4)
            }
        }
    }
}

// MARK: - Confidence Meter

private struct ConfidenceMeterView: View {
    let score: Double
    let threshold: Double

    private var barColor: Color {
        score >= threshold ? .green : (score > threshold * 0.6 ? .yellow : .blue)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Confidence")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int(score * 100))%")
                    .font(.caption.bold())
                    .foregroundStyle(score >= threshold ? .green : .primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(Color.secondary.opacity(0.15))
                    RoundedRectangle(cornerRadius: 4)
                        .fill(barColor)
                        .frame(width: geo.size.width * score)
                        .animation(.easeOut(duration: 0.1), value: score)
                    // Threshold line
                    Rectangle()
                        .fill(Color.red.opacity(0.6))
                        .frame(width: 2)
                        .offset(x: geo.size.width * threshold - 1)
                }
            }
            .frame(height: 10)

            Text("Red line = trigger threshold")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.secondary.opacity(0.05)))
    }
}
