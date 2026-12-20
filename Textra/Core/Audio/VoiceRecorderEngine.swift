//
//  VoiceRecorderEngine.swift
//  Textra
//
//  Native AVAudioEngine recorder + macOS 26+ on-device SpeechAnalyzer supporting both
//  Smart Transcription (SpeechTranscriber) and Standard Dictation (DictationTranscriber)
//  with Microphone permission only (zero legacy Speech Recognition TCC server dialog).
//

import Foundation
import Observation
#if canImport(AVFoundation) && canImport(Speech)
@preconcurrency import AVFoundation
import Speech
#endif

/// Recording workflow mode inside the Voice Capture sheet.
public nonisolated enum VoiceCaptureMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case audioAndTranscript
    case transcriptOnly

    public var id: String { rawValue }
}

/// On-device SpeechAnalyzer module backing a language choice on macOS 26+.
public nonisolated enum VoiceTranscriptionEngineKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case smart
    case standard

    public var id: String { rawValue }
}

/// Selectable language option pairing a BCP-47 locale with either Smart or Standard on-device transcription.
public nonisolated struct VoiceLanguageOption: Identifiable, Hashable, Sendable {
    public var id: String { "\(engineKind.rawValue)::\(localeIdentifier)" }
    public let engineKind: VoiceTranscriptionEngineKind
    public let localeIdentifier: String
    public let displayName: String

    public init(
        engineKind: VoiceTranscriptionEngineKind,
        localeIdentifier: String,
        displayName: String
    ) {
        self.engineKind = engineKind
        self.localeIdentifier = localeIdentifier
        self.displayName = displayName
    }

    public static func makeDisplayName(for locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }
}

/// Pure Markdown formatter & filename generator for captured voice notes and dictations.
public nonisolated enum VoiceNoteMarkdownFormatter {
    public static func makeAudioFilename(date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return "voice-\(formatter.string(from: date)).m4a"
    }

    public static func formatMarkdownInsertion(
        mode: VoiceCaptureMode,
        audioRelativePath: String?,
        transcript: String,
        recordedAt: Date = Date()
    ) -> String {
        let trimmedTranscript = transcript.trimmingCharacters(in: .whitespacesAndNewlines)

        switch mode {
        case .transcriptOnly:
            return trimmedTranscript
        case .audioAndTranscript:
            let timestampFormatter = DateFormatter()
            timestampFormatter.dateStyle = .medium
            timestampFormatter.timeStyle = .short
            let stamp = timestampFormatter.string(from: recordedAt)

            var lines: [String] = []
            lines.append("> [!note] Voice Note (\(stamp))")
            if let audioRelativePath, !audioRelativePath.isEmpty {
                lines.append("![[\(audioRelativePath)]]")
            }
            if !trimmedTranscript.isEmpty {
                lines.append("")
                lines.append(trimmedTranscript)
            }
            return lines.joined(separator: "\n")
        }
    }
}

#if canImport(AVFoundation) && canImport(Speech)
private final class AudioTapBridge: @unchecked Sendable {
    private let lock = NSLock()
    private var audioFile: AVAudioFile?
    private var yieldInput: (@Sendable (AVAudioPCMBuffer) -> Void)?

    func configure(
        audioFile: AVAudioFile?,
        yieldInput: (@Sendable (AVAudioPCMBuffer) -> Void)?
    ) {
        lock.lock()
        self.audioFile = audioFile
        self.yieldInput = yieldInput
        lock.unlock()
    }

    func process(buffer: AVAudioPCMBuffer) -> Double {
        lock.lock()
        let file = audioFile
        let yieldBlock = yieldInput
        lock.unlock()

        if let file {
            try? file.write(from: buffer)
        }
        yieldBlock?(buffer)

        guard let channelData = buffer.floatChannelData?[0] else { return 0.0 }
        let count = Int(buffer.frameLength)
        guard count > 0 else { return 0.0 }
        var sumSquares: Float = 0.0
        for i in 0..<count {
            let sample = channelData[i]
            sumSquares += sample * sample
        }
        let rms = sqrt(sumSquares / Float(count))
        return min(max(Double(rms) * 4.5, 0.0), 1.0)
    }

    func finish() {
        lock.lock()
        audioFile = nil
        yieldInput = nil
        lock.unlock()
    }
}

@available(macOS 26.0, iOS 26.0, *)
private nonisolated final class SpeechAnalyzerInputFeeder: @unchecked Sendable {
    private let continuation: AsyncStream<AnalyzerInput>.Continuation
    private let converter: AVAudioConverter?
    private let targetFormat: AVAudioFormat
    private let needsConversion: Bool

    init(
        continuation: AsyncStream<AnalyzerInput>.Continuation,
        inputFormat: AVAudioFormat,
        targetFormat: AVAudioFormat
    ) {
        self.continuation = continuation
        self.targetFormat = targetFormat
        let formatMatches = inputFormat.sampleRate == targetFormat.sampleRate
            && inputFormat.channelCount == targetFormat.channelCount
            && inputFormat.commonFormat == targetFormat.commonFormat
            && inputFormat.isInterleaved == targetFormat.isInterleaved
        self.needsConversion = !formatMatches
        self.converter = formatMatches ? nil : AVAudioConverter(from: inputFormat, to: targetFormat)
    }

    func yield(buffer: AVAudioPCMBuffer) {
        if !needsConversion {
            continuation.yield(AnalyzerInput(buffer: buffer))
            return
        }
        guard let converter else { return }
        let ratio = targetFormat.sampleRate / max(1.0, buffer.format.sampleRate)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let converted = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            return
        }
        var didProvide = false
        var conversionError: NSError?
        let status = converter.convert(to: converted, error: &conversionError) { _, outStatus in
            if !didProvide {
                didProvide = true
                outStatus.pointee = .haveData
                return buffer
            }
            outStatus.pointee = .noDataNow
            return nil
        }
        if conversionError == nil, status != .error, converted.frameLength > 0 {
            continuation.yield(AnalyzerInput(buffer: converted))
        }
    }

    func finish() {
        continuation.finish()
    }
}

@available(macOS 26.0, iOS 26.0, *)
@MainActor
private final class SpeechAnalyzerSessionHost {
    private let analyzer: SpeechAnalyzer
    private let feeder: SpeechAnalyzerInputFeeder
    private var resultsTask: Task<Void, Never>?

    init(
        transcriber: SpeechTranscriber,
        analyzer: SpeechAnalyzer,
        feeder: SpeechAnalyzerInputFeeder,
        basePrefix: String,
        onTranscriptUpdate: @escaping @MainActor (String) -> Void
    ) {
        self.analyzer = analyzer
        self.feeder = feeder
        self.resultsTask = Task { @MainActor [transcriber] in
            var finalizedText = basePrefix
            do {
                for try await result in transcriber.results {
                    Self.applyResult(
                        segment: String(result.text.characters),
                        isFinal: result.isFinal,
                        finalizedText: &finalizedText,
                        onTranscriptUpdate: onTranscriptUpdate
                    )
                }
            } catch {
                // Stream cancelled or finalized; keep accumulated transcript intact.
            }
        }
    }

    init(
        dictationTranscriber: DictationTranscriber,
        analyzer: SpeechAnalyzer,
        feeder: SpeechAnalyzerInputFeeder,
        basePrefix: String,
        onTranscriptUpdate: @escaping @MainActor (String) -> Void
    ) {
        self.analyzer = analyzer
        self.feeder = feeder
        self.resultsTask = Task { @MainActor [dictationTranscriber] in
            var finalizedText = basePrefix
            do {
                for try await result in dictationTranscriber.results {
                    Self.applyResult(
                        segment: String(result.text.characters),
                        isFinal: result.isFinal,
                        finalizedText: &finalizedText,
                        onTranscriptUpdate: onTranscriptUpdate
                    )
                }
            } catch {
                // Stream cancelled or finalized; keep accumulated transcript intact.
            }
        }
    }

    private static func applyResult(
        segment rawSegment: String,
        isFinal: Bool,
        finalizedText: inout String,
        onTranscriptUpdate: @MainActor (String) -> Void
    ) {
        let segment = rawSegment.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !segment.isEmpty else { return }
        if isFinal {
            if finalizedText.isEmpty {
                finalizedText = segment
            } else {
                finalizedText += " " + segment
            }
            onTranscriptUpdate(finalizedText)
        } else {
            let combined = finalizedText.isEmpty ? segment : (finalizedText + " " + segment)
            onTranscriptUpdate(combined)
        }
    }

    func makeTapYieldBlock() -> @Sendable (AVAudioPCMBuffer) -> Void {
        let feeder = self.feeder
        return { buffer in
            feeder.yield(buffer: buffer)
        }
    }

    func finish() async {
        feeder.finish()
        try? await analyzer.finalizeAndFinishThroughEndOfInput()
        resultsTask?.cancel()
        resultsTask = nil
    }

    func cancel() {
        feeder.finish()
        let activeAnalyzer = self.analyzer
        Task.detached {
            await activeAnalyzer.cancelAndFinishNow()
        }
        resultsTask?.cancel()
        resultsTask = nil
    }
}

/// Real-time microphone recorder and macOS 26+ on-device SpeechAnalyzer transcriber.
@Observable
@MainActor
public final class VoiceRecorderEngine {
    /// True only on macOS 26+ / iOS 26+ where SpeechTranscriber & DictationTranscriber run offline without server TCC prompts.
    public static var isLiveTranscriptionSupported: Bool {
        if #available(macOS 26.0, iOS 26.0, *) {
            return true
        }
        return false
    }

    public var isRecording = false
    public var elapsedSeconds: TimeInterval = 0
    public var audioLevel: Double = 0
    public var liveTranscript: String = ""
    public var statusMessage: String?
    public var errorMessage: String?
    public var permissionDenied = false
    public var stagedAudioURL: URL?

    public var smartLanguageOptions: [VoiceLanguageOption] = []
    public var standardLanguageOptions: [VoiceLanguageOption] = []

    public var allLanguageOptions: [VoiceLanguageOption] {
        smartLanguageOptions + standardLanguageOptions
    }

    private var audioEngine: AVAudioEngine?
    private var tapBridge: AudioTapBridge?
    private var elapsedTimer: Timer?
    private var recordingStartDate: Date?
    private var analyzerHost: AnyObject?

    public init() {
        let fallbackLocale = Locale(identifier: "en-US")
        let fallbackOption = VoiceLanguageOption(
            engineKind: .smart,
            localeIdentifier: fallbackLocale.identifier,
            displayName: VoiceLanguageOption.makeDisplayName(for: fallbackLocale)
        )
        self.smartLanguageOptions = [fallbackOption]
    }

    public func engineKind(for optionID: String) -> VoiceTranscriptionEngineKind {
        allLanguageOptions.first(where: { $0.id == optionID })?.engineKind ?? .smart
    }

    public func loadSupportedLocales(preferred: String) async -> String {
        if #available(macOS 26.0, iOS 26.0, *) {
            async let smartSupported = SpeechTranscriber.supportedLocales
            async let smartInstalled = SpeechTranscriber.installedLocales
            async let standardSupported = DictationTranscriber.supportedLocales
            async let standardInstalled = DictationTranscriber.installedLocales

            let resolvedSmart = await smartSupported
            let finalSmart = resolvedSmart.isEmpty ? await smartInstalled : resolvedSmart
            let resolvedStandard = await standardSupported
            let finalStandard = resolvedStandard.isEmpty ? await standardInstalled : resolvedStandard

            let smartBuilt = Self.buildOptions(from: finalSmart, kind: .smart)
            let standardBuilt = Self.buildOptions(from: finalStandard, kind: .standard)

            if !smartBuilt.isEmpty {
                smartLanguageOptions = smartBuilt
            }
            standardLanguageOptions = standardBuilt
        }
        return defaultOptionID(preferred: preferred)
    }

    private static func buildOptions(
        from locales: [Locale],
        kind: VoiceTranscriptionEngineKind
    ) -> [VoiceLanguageOption] {
        var seen = Set<String>()
        var options: [VoiceLanguageOption] = []
        for locale in locales {
            let id = locale.identifier
            guard !seen.contains(id) else { continue }
            seen.insert(id)
            options.append(VoiceLanguageOption(
                engineKind: kind,
                localeIdentifier: id,
                displayName: VoiceLanguageOption.makeDisplayName(for: locale)
            ))
        }
        return options.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    public func defaultOptionID(preferred: String) -> String {
        let all = allLanguageOptions
        if !preferred.isEmpty {
            if let exact = all.first(where: { $0.id == preferred }) {
                return exact.id
            }
            // Migrate legacy plain locale identifier (`en-US`, `ru-RU`, etc.) cleanly.
            if let match = all.first(where: { $0.localeIdentifier == preferred }) {
                return match.id
            }
        }

        let sysID = Locale.current.identifier
        if let exactSys = all.first(where: { $0.localeIdentifier == sysID }) {
            return exactSys.id
        }
        if let lang = Locale.current.language.languageCode?.identifier,
           let langMatch = all.first(where: {
               Locale(identifier: $0.localeIdentifier).language.languageCode?.identifier == lang
           }) {
            return langMatch.id
        }
        return smartLanguageOptions.first(where: { $0.localeIdentifier == "en-US" })?.id
            ?? all.first?.id
            ?? "smart::en-US"
    }

    public func startRecording(
        mode: VoiceCaptureMode,
        optionID: String
    ) async {
        guard !isRecording else { return }
        errorMessage = nil
        statusMessage = nil
        permissionDenied = false

        if mode == .transcriptOnly && !Self.isLiveTranscriptionSupported {
            #if os(iOS)
            errorMessage = "On-device live transcription is available on iOS 26 or newer."
            #else
            errorMessage = "On-device live transcription is available on macOS 26 or newer."
            #endif
            return
        }

        let micGranted = await requestMicrophonePermission()
        guard micGranted else {
            permissionDenied = true
            errorMessage = "Microphone access is required to record voice notes."
            return
        }

        do {
            #if os(iOS)
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(
                .playAndRecord,
                mode: .measurement,
                options: [.defaultToSpeaker, .allowBluetoothHFP]
            )
            try session.setActive(true)
            #endif

            let engine = AVAudioEngine()
            let inputNode = engine.inputNode
            let inputFormat = inputNode.outputFormat(forBus: 0)
            guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0 else {
                errorMessage = "No active audio input device detected."
                return
            }

            var newStagedURL: URL?
            var audioFile: AVAudioFile?
            if mode == .audioAndTranscript {
                let tempURL = FileManager.default.temporaryDirectory
                    .appendingPathComponent("textra-voice-\(UUID().uuidString).m4a")
                let settings: [String: Any] = [
                    AVFormatIDKey: Int(kAudioFormatMPEG4AAC),
                    AVSampleRateKey: inputFormat.sampleRate,
                    AVNumberOfChannelsKey: Int(inputFormat.channelCount),
                    AVEncoderBitRateKey: 128_000
                ]
                audioFile = try AVAudioFile(
                    forWriting: tempURL,
                    settings: settings,
                    commonFormat: inputFormat.commonFormat,
                    interleaved: inputFormat.isInterleaved
                )
                newStagedURL = tempURL
            }

            let selectedOption = allLanguageOptions.first(where: { $0.id == optionID })
                ?? allLanguageOptions.first
                ?? VoiceLanguageOption(engineKind: .smart, localeIdentifier: "en-US", displayName: "English")

            var tapYield: (@Sendable (AVAudioPCMBuffer) -> Void)? = nil
            if #available(macOS 26.0, iOS 26.0, *) {
                let requestedLocale = Locale(identifier: selectedOption.localeIdentifier)
                let basePrefix = liveTranscript.trimmingCharacters(in: .whitespacesAndNewlines)

                switch selectedOption.engineKind {
                case .smart:
                    let resolvedLocale = await SpeechTranscriber.supportedLocale(equivalentTo: requestedLocale)
                        ?? requestedLocale
                    let transcriber = SpeechTranscriber(
                        locale: resolvedLocale,
                        preset: .progressiveTranscription
                    )
                    guard try await prepareAssets(for: [transcriber], stagedURLToClean: newStagedURL) else {
                        return
                    }
                    let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
                        compatibleWith: [transcriber],
                        considering: inputFormat
                    ) ?? inputFormat

                    let (inputStream, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
                    let analyzer = SpeechAnalyzer(modules: [transcriber])
                    try await analyzer.start(inputSequence: inputStream)

                    let feeder = SpeechAnalyzerInputFeeder(
                        continuation: inputContinuation,
                        inputFormat: inputFormat,
                        targetFormat: targetFormat
                    )
                    let host = SpeechAnalyzerSessionHost(
                        transcriber: transcriber,
                        analyzer: analyzer,
                        feeder: feeder,
                        basePrefix: basePrefix,
                        onTranscriptUpdate: { [weak self] text in
                            self?.liveTranscript = text
                        }
                    )
                    self.analyzerHost = host
                    tapYield = host.makeTapYieldBlock()

                case .standard:
                    let resolvedLocale = await DictationTranscriber.supportedLocale(equivalentTo: requestedLocale)
                        ?? requestedLocale
                    let dictation = DictationTranscriber(
                        locale: resolvedLocale,
                        preset: .progressiveLongDictation
                    )
                    guard try await prepareAssets(for: [dictation], stagedURLToClean: newStagedURL) else {
                        return
                    }
                    let targetFormat = await SpeechAnalyzer.bestAvailableAudioFormat(
                        compatibleWith: [dictation],
                        considering: inputFormat
                    ) ?? inputFormat

                    let (inputStream, inputContinuation) = AsyncStream<AnalyzerInput>.makeStream()
                    let analyzer = SpeechAnalyzer(modules: [dictation])
                    try await analyzer.start(inputSequence: inputStream)

                    let feeder = SpeechAnalyzerInputFeeder(
                        continuation: inputContinuation,
                        inputFormat: inputFormat,
                        targetFormat: targetFormat
                    )
                    let host = SpeechAnalyzerSessionHost(
                        dictationTranscriber: dictation,
                        analyzer: analyzer,
                        feeder: feeder,
                        basePrefix: basePrefix,
                        onTranscriptUpdate: { [weak self] text in
                            self?.liveTranscript = text
                        }
                    )
                    self.analyzerHost = host
                    tapYield = host.makeTapYieldBlock()
                }
            } else {
                #if os(iOS)
                statusMessage = "Recording audio (on-device transcription requires iOS 26+)"
                #else
                statusMessage = "Recording audio (on-device transcription requires macOS 26+)"
                #endif
            }

            let bridge = AudioTapBridge()
            bridge.configure(audioFile: audioFile, yieldInput: tapYield)
            self.tapBridge = bridge

            discardStagingFileIfNeeded(keeping: newStagedURL)
            self.stagedAudioURL = newStagedURL

            inputNode.removeTap(onBus: 0)
            inputNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self, bridge] buffer, _ in
                let level = bridge.process(buffer: buffer)
                Task { @MainActor [weak self] in
                    self?.audioLevel = level
                }
            }

            engine.prepare()
            try engine.start()
            self.audioEngine = engine
            self.isRecording = true
            self.recordingStartDate = Date()
            self.elapsedSeconds = 0
            if Self.isLiveTranscriptionSupported {
                self.statusMessage = selectedOption.engineKind == .smart
                    ? "Smart Transcription active locally on-device"
                    : "Standard Dictation active locally on-device"
            }

            elapsedTimer?.invalidate()
            elapsedTimer = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let start = self.recordingStartDate else { return }
                    self.elapsedSeconds = Date().timeIntervalSince(start)
                }
            }
        } catch {
            await stopRecordingCleanup(keepStagedAudio: false, cancelAnalyzer: true)
            errorMessage = error.localizedDescription
        }
    }

    @available(macOS 26.0, iOS 26.0, *)
    private func prepareAssets(
        for modules: [any SpeechModule],
        stagedURLToClean: URL?
    ) async throws -> Bool {
        let assetStatus = await AssetInventory.status(forModules: modules)
        if assetStatus == .unsupported {
            errorMessage = "On-device speech model is not supported for this language."
            if let stagedURLToClean {
                try? FileManager.default.removeItem(at: stagedURLToClean)
            }
            return false
        }
        if assetStatus == .supported || assetStatus == .downloading {
            statusMessage = "Preparing on-device speech model…"
            if let installRequest = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                try await installRequest.downloadAndInstall()
            }
        }
        return true
    }

    @discardableResult
    public func stopRecording() async -> URL? {
        await stopRecordingCleanup(keepStagedAudio: true, cancelAnalyzer: false)
        return stagedAudioURL
    }

    public func discardAll() {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        tapBridge?.finish()
        tapBridge = nil
        if #available(macOS 26.0, iOS 26.0, *), let host = analyzerHost as? SpeechAnalyzerSessionHost {
            host.cancel()
        }
        analyzerHost = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
        isRecording = false
        audioLevel = 0
        discardStagingFileIfNeeded(keeping: nil)
        liveTranscript = ""
        elapsedSeconds = 0
        statusMessage = nil
        errorMessage = nil
    }

    private func stopRecordingCleanup(keepStagedAudio: Bool, cancelAnalyzer: Bool) async {
        elapsedTimer?.invalidate()
        elapsedTimer = nil
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        tapBridge?.finish()
        tapBridge = nil
        isRecording = false
        audioLevel = 0

        if #available(macOS 26.0, iOS 26.0, *), let host = analyzerHost as? SpeechAnalyzerSessionHost {
            if cancelAnalyzer {
                host.cancel()
            } else {
                await host.finish()
            }
        }
        analyzerHost = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif

        if !keepStagedAudio {
            discardStagingFileIfNeeded(keeping: nil)
        }
    }

    private func discardStagingFileIfNeeded(keeping keepURL: URL?) {
        if let existing = stagedAudioURL, existing != keepURL {
            try? FileManager.default.removeItem(at: existing)
            stagedAudioURL = nil
        }
    }

    private func requestMicrophonePermission() async -> Bool {
        if #available(macOS 14.0, iOS 17.0, *) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted:
                return true
            case .denied:
                return false
            case .undetermined:
                return await AVAudioApplication.requestRecordPermission()
            @unknown default:
                return false
            }
        } else {
            switch AVCaptureDevice.authorizationStatus(for: .audio) {
            case .authorized:
                return true
            case .denied, .restricted:
                return false
            case .notDetermined:
                return await withCheckedContinuation { continuation in
                    AVCaptureDevice.requestAccess(for: .audio) { granted in
                        continuation.resume(returning: granted)
                    }
                }
            @unknown default:
                return false
            }
        }
    }
}
#endif
