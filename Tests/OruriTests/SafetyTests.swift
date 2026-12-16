import Foundation
import AVFoundation
import Testing
@testable import Oruri

/// Travas contra texto inventado: limpeza por IA, invenções do Whisper e silêncio.
@Suite struct SafetyTests {
    @Test func aiCannotAddWords() {
        #expect(!LLMCleanup.isSafe(original: "eu gosto de café", cleaned: "eu gosto do youtube e de café", allowEdits: false))
        #expect(LLMCleanup.isSafe(original: "eu gosto de café", cleaned: "Eu gosto de café.", allowEdits: false))
    }

    @Test func aiCannotDropTooMuch() {
        #expect(!LLMCleanup.isSafe(original: "uma frase bem longa com muitas palavras aqui", cleaned: "frase", allowEdits: false))
    }

    typealias Seg = Hallucination.Segment

    /// Valores reais medidos na Groq em 23 out 2026 (ruído gerado e fala gerada pela voz Luciana).
    @Test func whisperHallucinationsOnNoiseAreDropped() {
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.000, confidence: -0.977)]))  // zumbido 120 Hz
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.167, confidence: -0.718)]))  // chiado 2 s
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.252, confidence: -1.013)]))  // cliques de teclado
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.644, confidence: -1.138)]))  // respiração
        #expect(Hallucination.isLikely("Eaí.", segments: [Seg(noSpeech: 0.3, confidence: -0.8)]))
        #expect(Hallucination.isLikely("Obrigado.", segments: [Seg(noSpeech: 0.5, confidence: -0.8)]))
        #expect(Hallucination.isLikely("qualquer coisa", segments: [Seg(noSpeech: 0.9, confidence: -0.9)]))
        #expect(Hallucination.isLikely("   ", segments: []))
        // Modelo turbo: no_speech_prob alto com avg_logprob moderado e pontuação/repetição interna.
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.72, confidence: -0.46)]))
        #expect(Hallucination.isLikely("E, aí?", segments: [Seg(noSpeech: 0.2, confidence: -0.75)]))
        #expect(Hallucination.isLikely("E aí. E aí.", segments: [Seg(noSpeech: 0.15, confidence: -0.80)]))
        #expect(Hallucination.isLikely(" E aí", segments: [Seg(noSpeech: 0.90, confidence: -0.30)]))
        #expect(Hallucination.isLikely("e aí e aí e aí", segments: [Seg(noSpeech: 0.10, confidence: -0.20, compressionRatio: 2.8)]))
    }

    @Test func perSegmentHallucinationFilteringKeepsRealSpeechAndDropsNoiseEai() throws {
        // Fala real seguida de "E aí" inventado no ruído final.
        let mixed = [
            Seg(text: " Manda o relatório.", noSpeech: 0.01, confidence: -0.05),
            Seg(text: " E aí", noSpeech: 0.40, confidence: -0.85),
        ]
        #expect(Hallucination.filter(text: " Manda o relatório. E aí", segments: mixed) == "Manda o relatório.")

        // Dois trechos de puro ruído virando "E aí. E aí."
        let repeated = [
            Seg(text: " E aí.", noSpeech: 0.15, confidence: -0.80),
            Seg(text: " E aí.", noSpeech: 0.15, confidence: -0.80),
        ]
        #expect(Hallucination.filter(text: " E aí. E aí.", segments: repeated).isEmpty)

        // Cruzamento com o áudio do trecho: mesmo com confiança moderada do turbo, "E aí" sobre ruído estacionário cai.
        let speechThenNoise = try wavSamples(seconds: 3.0) { i, rate in
            let t = Double(i) / rate
            if t < 1.5 { return (sin(2 * .pi * 450 * t) * 0.06 + sin(2 * .pi * 900 * t) * 0.03) }
            return Double.random(in: -1...1) * 0.04 * 1.73
        }
        defer { try? FileManager.default.removeItem(at: speechThenNoise) }
        let trailingOverconfident = [
            Seg(text: " Manda o relatório.", noSpeech: 0.01, confidence: -0.08, start: 0.0, end: 1.4),
            Seg(text: " E aí", noSpeech: 0.20, confidence: -0.45, start: 1.8, end: 2.9),
        ]
        #expect(Hallucination.filter(text: " Manda o relatório. E aí", segments: trailingOverconfident, audioURL: speechThenNoise) == "Manda o relatório.")

        // "E aí" falado de verdade (com energia de voz no intervalo e boa confiança) precisa ficar.
        let realEaiAudio = try wavSamples(seconds: 1.2) { i, rate in
            let t = Double(i) / rate
            let floor = Double.random(in: -1...1) * 0.015 * 1.73
            if t >= 0.25 && t <= 0.80 {
                return floor + sin(2 * .pi * 420 * t) * 0.07 + sin(2 * .pi * 840 * t) * 0.03
            }
            return floor
        }
        defer { try? FileManager.default.removeItem(at: realEaiAudio) }
        let realEaiSeg = [Seg(text: "E aí", noSpeech: 0.088, confidence: -0.407, start: 0.2, end: 0.85)]
        #expect(Hallucination.filter(text: "E aí", segments: realEaiSeg, audioURL: realEaiAudio) == "E aí")
    }

    /// no_speech alto sozinho não apaga frase real; só com confiança baixa (ou frase pronta).
    @Test func conservativeNoSpeechRules() {
        let frase = "Vou mandar o relatório amanhã"
        #expect(!Hallucination.isLikely(frase, segments: [Seg(noSpeech: 0.9, confidence: -0.3)]))
        #expect(!Hallucination.isLikely(frase, segments: [Seg(noSpeech: 0.9, confidence: nil)]))
        #expect(!Hallucination.isLikely(frase, segments: [Seg(noSpeech: 0.7, confidence: -0.7)]))
        #expect(Hallucination.isLikely(frase, segments: [Seg(noSpeech: 0.7, confidence: -1.2)]))
        #expect(Hallucination.isLikely(frase, segments: [Seg(noSpeech: 0.9, confidence: -0.9)]))
        #expect(Hallucination.isLikely("E aí", segments: [Seg(noSpeech: 0.9, confidence: -0.3)]))
    }

    @Test func realSpeechIsKept() {
        #expect(!Hallucination.isLikely(" E aí, tudo bem?", segments: [Seg(noSpeech: 0.061, confidence: -0.197)]))
        #expect(!Hallucination.isLikely(" Manda o relatório para o Paulo amanhã de manhã.", segments: [Seg(noSpeech: 0.003, confidence: -0.039)]))
        #expect(!Hallucination.isLikely("E aí", segments: [Seg(noSpeech: 0.088, confidence: -0.407)]))  // "E aí" falado sozinho
        #expect(!Hallucination.isLikely("Obrigado.", segments: [Seg(noSpeech: 0.040, confidence: -0.314)]))  // "Obrigado" falado
        #expect(!Hallucination.isLikely("E aí", segments: []))
    }

    /// Tempos inválidos da Groq (enormes, NaN, infinito, negativos, além do áudio) não derrubam o app nem apagam fala.
    @Test func invalidGroqTimestampsFailOpen() throws {
        let audio = try wav(seconds: 1, amplitude: 0, noise: false)
        defer { try? FileManager.default.removeItem(at: audio) }
        let cases: [(Double, Double)] = [(1e30, 2e30), (0.0, .nan), (0.0, .infinity), (-5.0, 1.0), (30.0, 32.0)]
        for (start, end) in cases {
            let seg = [Seg(text: " E aí", noSpeech: 0.1, confidence: -0.3, start: start, end: end)]
            #expect(Hallucination.filter(text: " E aí", segments: seg, audioURL: audio) == " E aí")
        }
        let data = try #require(SilenceDetector.load(audio))
        #expect(!SilenceDetector.isSilent(data, from: 1e30, to: 2e30))
        #expect(!SilenceDetector.isSilent(data, from: .nan, to: 1))
        #expect(!SilenceDetector.isSilent(data, from: 0, to: .infinity))
    }

    /// Memória: a janela lida do arquivo bate com a mesma fatia do carregamento completo.
    @Test func windowedLoadMatchesFullLoad() throws {
        let url = try wavSamples(seconds: 3) { i, rate in sin(2 * .pi * 440 * Double(i) / rate) * 0.1 + 0.05 }
        defer { try? FileManager.default.removeItem(at: url) }
        let full = try #require(SilenceDetector.load(url))
        let file = try AVAudioFile(forReading: url)
        let win = try #require(SilenceDetector.load(file, from: 1.0, to: 1.5))
        let lo = Int(1.0 * full.sampleRate)
        #expect(win.samples.count == Int(0.5 * full.sampleRate))
        // Com 0,1 s de pré-aquecimento o transiente do passa-alta (220 Hz) já decaiu: sobra só erro de float.
        for (i, v) in win.samples.enumerated() { #expect(abs(v - full.samples[lo + i]) < 1e-3) }
    }

    /// Sem frase pronta o arquivo nem é aberto: URL inexistente não atrapalha.
    @Test func filterDoesNotNeedAudioWithoutPhrase() {
        let segs = [Seg(text: " Manda o relatório.", noSpeech: 0.01, confidence: -0.05, start: 0, end: 1.4)]
        let missing = URL(fileURLWithPath: "/nonexistent/\(UUID().uuidString).wav")
        #expect(Hallucination.filter(text: " Manda o relatório.", segments: segs, audioURL: missing) == " Manda o relatório.")
    }

    @Test func phraseOverSilentWindowInLongFileIsDropped() throws {
        // 20 s: voz nos primeiros 5 s, silêncio depois; "E aí" inventado em 12–13 s.
        let url = try wavSamples(seconds: 20) { i, rate in
            let t = Double(i) / rate
            return t < 5 ? sin(2 * .pi * 450 * t) * 0.08 : 0
        }
        defer { try? FileManager.default.removeItem(at: url) }
        let segs = [
            Seg(text: " Manda o relatório.", noSpeech: 0.01, confidence: -0.05, start: 0, end: 4.5),
            Seg(text: " E aí", noSpeech: 0.2, confidence: -0.45, start: 12, end: 13),
        ]
        #expect(Hallucination.filter(text: " Manda o relatório. E aí", segments: segs, audioURL: url) == "Manda o relatório.")
    }

    // MARK: Silêncio, com áudios gerados na hora

    func wav(seconds: Double, amplitude: Double, noise: Bool) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qa-\(UUID().uuidString).wav")
        let format = AudioRecorder.targetFormat
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        if frames > 0 {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            buffer.frameLength = frames
            for i in 0..<Int(frames) {
                let v = noise ? Double.random(in: -1...1) * amplitude * 1.7 : sin(Double(i) * 0.12) * amplitude * 1.41
                buffer.int16ChannelData![0][i] = Int16(max(-32767, min(32767, v * 32767)))
            }
            try file.write(from: buffer)
        }
        return url
    }

    func wavSamples(seconds: Double, sample: (Int, Double) -> Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("qa-\(UUID().uuidString).wav")
        let format = AudioRecorder.targetFormat
        let rate = format.sampleRate
        let frames = AVAudioFrameCount(seconds * rate)
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatInt16, interleaved: true)
        if frames > 0 {
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
            buffer.frameLength = frames
            for i in 0..<Int(frames) {
                let v = sample(i, rate)
                buffer.int16ChannelData![0][i] = Int16(max(-32767, min(32767, v * 32767)))
            }
            try file.write(from: buffer)
        }
        return url
    }

    @Test func silenceAndBackgroundNoiseAreSilent() throws {
        #expect(SilenceDetector.isSilent(try wav(seconds: 1, amplitude: 0, noise: false)))
        #expect(SilenceDetector.isSilent(try wav(seconds: 0.4, amplitude: 0.016, noise: true)))
        // Ruído de fundo constante acima de 0,03 (ventilador/chiado alto) não pode passar como fala.
        #expect(SilenceDetector.isSilent(try wav(seconds: 1.5, amplitude: 0.05, noise: true)))
        // Zumbido elétrico de 120 Hz (antes virava "E aí" na Groq).
        let hum = try wavSamples(seconds: 1.5) { i, rate in sin(2 * .pi * 120 * Double(i) / rate) * 0.05 * 1.41 }
        defer { try? FileManager.default.removeItem(at: hum) }
        #expect(SilenceDetector.isSilent(hum))
        // Início zerado (ativação do microfone) + ruído constante 0,025 + rabo minúsculo no fim.
        let rampAndNoise = try wavSamples(seconds: 1.003) { i, rate in
            Double(i) / rate < 0.08 ? 0 : Double.random(in: -1...1) * 0.025 * 1.73
        }
        defer { try? FileManager.default.removeItem(at: rampAndNoise) }
        #expect(SilenceDetector.isSilent(rampAndNoise))
        // Clique curto de tecla (40 ms) em ambiente quieto.
        let keyClick = try wavSamples(seconds: 1.2) { i, rate in
            let t = Double(i) / rate
            let amp = (t >= 0.40 && t < 0.44) ? 0.18 : 0.01
            return Double.random(in: -1...1) * amp * 1.73
        }
        defer { try? FileManager.default.removeItem(at: keyClick) }
        #expect(SilenceDetector.isSilent(keyClick))
    }

    @Test func speechIsNotSilent() throws {
        #expect(!SilenceDetector.isSilent(try wav(seconds: 2, amplitude: 0.08, noise: false)))
        // "E aí" curto (0,5 s) preenchendo toda a gravação, sem pausa silenciosa nas pontas.
        let shortEai = try wavSamples(seconds: 0.5) { i, rate in
            let t = Double(i) / rate
            return sin(2 * .pi * 440 * t) * 0.055 + sin(2 * .pi * 880 * t) * 0.025
        }
        defer { try? FileManager.default.removeItem(at: shortEai) }
        #expect(!SilenceDetector.isSilent(shortEai))
    }

    @Test func emptyFileCountsAsSilent() throws {
        #expect(SilenceDetector.isSilent(try wav(seconds: 0, amplitude: 0, noise: false)))
        let broken = FileManager.default.temporaryDirectory.appendingPathComponent("qa-broken.wav")
        try Data([0, 1, 2, 3]).write(to: broken)
        #expect(SilenceDetector.isSilent(broken))
    }
}
