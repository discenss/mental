import AVFoundation
import Foundation
import Speech

@MainActor
final class SpeechRecorder: NSObject, ObservableObject {
    @Published private(set) var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var isFinishing = false
    @Published private(set) var isPreparing = false
    @Published private(set) var level: Float = 0
    @Published private(set) var quiet = false
    @Published private(set) var seconds = 0

    private var recordingID = UUID()
    private var prefix = ""
    private var language = "ru"
    private var recognizer: SFSpeechRecognizer?
    private var audioEngine: AVAudioEngine?
    private var audio: DictationAudio?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var watch: Task<Void, Never>?
    private var decoding: Task<Void, Never>?
    private var receivedWords = false

    #if DEBUG && targetEnvironment(simulator) && canImport(VergeSpeech)
    static let simulatorDecoder = true
    #else
    static let simulatorDecoder = false
    #endif

    var busy: Bool { isPreparing || isRecording || isFinishing }

    func start(locale: Locale, existing: String) {
        guard !busy else { return }
        stop()
        let id = recordingID
        errorMessage = nil
        receivedWords = false
        prefix = existing
        transcript = existing
        language = locale.language.languageCode?.identifier ?? "ru"
        isPreparing = true
        Task { [weak self] in
            let micGranted = await AVAudioApplication.requestRecordPermission()
            guard let self, self.recordingID == id else { return }
            guard micGranted else {
                self.fail("Разреши Verge доступ к микрофону в настройках.")
                return
            }
            if !Self.simulatorDecoder {
                let status = await withCheckedContinuation { continuation in
                    SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
                }
                guard self.recordingID == id else { return }
                guard status == .authorized else {
                    self.fail("Разреши Verge распознавание речи в настройках.")
                    return
                }
                self.recognizer = SFSpeechRecognizer(locale: locale)
                guard self.recognizer?.isAvailable == true else {
                    self.fail(Self.unavailable)
                    return
                }
            }
            self.beginRecording()
        }
    }

    private func beginRecording() {
        let id = recordingID
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .measurement)
            try session.setActive(true)
            let engine = AVAudioEngine()
            audioEngine = engine
            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0, format.commonFormat == .pcmFormatFloat32 else {
                fail(Self.noInput)
                return
            }
            let capture = DictationAudio(sampleRate: format.sampleRate, keepAudio: Self.simulatorDecoder)
            audio = capture
            if let recognizer {
                let stream = SFSpeechAudioBufferRecognitionRequest()
                stream.taskHint = .dictation
                stream.shouldReportPartialResults = true
                stream.addsPunctuation = true
                request = stream
                task = recognizer.recognitionTask(with: stream) { [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let final = result?.isFinal == true
                    let failed = error != nil
                    Task { @MainActor in
                        guard let self, self.recordingID == id else { return }
                        if let text, !text.isEmpty { self.receive(text) }
                        if final || failed { self.finishResult(failed: failed) }
                    }
                }
            }
            let stream = request
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
                capture.append(buffer)
                stream?.append(buffer)
            }
            engine.prepare()
            try engine.start()
            isPreparing = false
            isRecording = true
            let started = Date()
            watch = Task { [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    guard let self, self.recordingID == id, !self.isFinishing else { return }
                    let meter = capture.meter()
                    let elapsed = Int(Date().timeIntervalSince(started))
                    self.seconds = elapsed
                    self.level = meter.volume
                    self.quiet = elapsed >= 3 && !meter.heard
                    if elapsed >= 180 && Self.simulatorDecoder { self.finishDictation() }
                }
            }
        } catch {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            fail(Self.noInput)
        }
    }

    func finishDictation() {
        guard isRecording, !isFinishing else { return }
        let id = recordingID
        isFinishing = true
        watch?.cancel()
        releaseInput()
        #if DEBUG && targetEnvironment(simulator) && canImport(VergeSpeech)
        guard let capture = audio else { fail(Self.noInput); return }
        let code = language
        decoding = Task { [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                try? capture.transcribe(language: code)
            }.value
            guard let self, id == self.recordingID else { return }
            if let result, !result.isEmpty { self.receive(result) }
            self.finishResult(failed: result == nil)
        }
        #else
        request?.endAudio()
        decoding = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            guard let self, self.recordingID == id else { return }
            self.finishResult(failed: true)
        }
        #endif
    }

    private func receive(_ text: String) {
        receivedWords = true
        transcript = Self.appending(text, to: prefix)
    }

    nonisolated static func appending(_ text: String, to prefix: String) -> String {
        guard !text.isEmpty else { return prefix }
        return prefix + (prefix.last?.isWhitespace == false ? " " : "") + text
    }

    private func finishResult(failed: Bool) {
        if !receivedWords {
            if audio?.meter().heard != true && (seconds >= 3 || !failed) { errorMessage = Self.noInput }
            else if failed { errorMessage = Self.unavailable }
            else { errorMessage = "Звук есть, но слова разобрать не удалось. Попробуй ещё раз." }
        }
        stop()
    }

    private func fail(_ text: String) {
        errorMessage = text
        stop()
    }

    private func releaseInput() {
        guard let engine = audioEngine else { return }
        engine.stop()
        if audio != nil { engine.inputNode.removeTap(onBus: 0) }
        audioEngine = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func stop() {
        recordingID = UUID()
        watch?.cancel()
        decoding?.cancel()
        watch = nil
        decoding = nil
        releaseInput()
        if !isFinishing { request?.endAudio() }
        task?.cancel()
        audio = nil
        request = nil
        recognizer = nil
        task = nil
        isPreparing = false
        isFinishing = false
        isRecording = false
        level = 0
        seconds = 0
        quiet = false
    }

    #if targetEnvironment(simulator)
    static let noInput = "Нет звука с микрофона. Проверь Audio Input в Simulator и доступ к микрофону на Mac."
    private static let unavailable = "В симуляторе не запустилось распознавание речи. Можно ввести текст вручную."
    #else
    static let noInput = "Микрофон не слышит звук. Проверь подключение гарнитуры и попробуй ещё раз."
    private static let unavailable = "Распознавание речи сейчас недоступно. Проверь подключение и попробуй ещё раз."
    #endif
}
