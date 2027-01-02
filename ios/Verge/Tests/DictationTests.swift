import AVFoundation
import Foundation
import Testing
@testable import Verge

@Suite("Ввод голосом")
struct DictationTests {
    @Test("Диктовка дополняет текст, сохраняет абзац и не стирает черновик при тишине")
    func appending() {
        #expect(SpeechRecorder.appending("гуляли", to: "Мы") == "Мы гуляли")
        #expect(SpeechRecorder.appending("Парк", to: "Утро\n") == "Утро\nПарк")
        #expect(SpeechRecorder.appending("", to: "Черновик ") == "Черновик ")
    }

    @Test("Зеркало принимает только отредактированный ответ в пределах длины поля")
    func mirrorVoiceDraft() throws {
        #expect(MirrorVoiceDraft(field: "unknown", text: "") == nil)
        for (field, limit) in [("point", 300), ("topic", 2000), ("reply", 4000)] {
            let draft = try #require(MirrorVoiceDraft(field: field, text: "Начало"))
            #expect(!draft.canInsert("Начало"))
            #expect(!draft.canInsert(" \n"))
            #expect(draft.canInsert("Начало и продолжение"))
            let full = String(repeating: "я", count: limit - 2) + "🌿"
            #expect(draft.canInsert(full))
            #expect(!draft.canInsert(full + "а"))
            #expect(MirrorVoiceDraft(field: field, text: full + "а") == nil)
        }
    }

    @Test("Тишина и голос различаются до распознавания")
    func levels() throws {
        let f = try #require(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: f, frameCapacity: 1024))
        buffer.frameLength = buffer.frameCapacity
        let samples = try #require(buffer.floatChannelData?[0])
        let audio = DictationAudio(sampleRate: f.sampleRate, keepAudio: false)
        samples.update(repeating: 0, count: 1024)
        audio.append(buffer)
        #expect(!audio.meter().heard)
        samples[1023] = 0.2
        audio.append(buffer)
        #expect(audio.meter().volume > 0.9)
        #expect(audio.meter().heard)
        #expect(audio.meter().volume == 0)
    }

    #if DEBUG && targetEnvironment(simulator) && canImport(VergeSpeech)
    @Test("Локальное распознавание синтезированной фразы",
          .enabled(if: ProcessInfo.processInfo.environment["VERGE_SPEECH_SAMPLE"] != nil))
    func sample() throws {
        let path = try #require(ProcessInfo.processInfo.environment["VERGE_SPEECH_SAMPLE"])
        let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
        let audio = DictationAudio(sampleRate: file.processingFormat.sampleRate, keepAudio: true)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 1024))
        while file.framePosition < file.length {
            try file.read(into: buffer)
            audio.append(buffer)
        }
        #expect(audio.meter().heard)
        let words = try audio.transcribe(language: "ru").lowercased()
        #expect(words.contains("утром") && words.contains("парк") && words.contains("момент"))
    }
    #endif
}
