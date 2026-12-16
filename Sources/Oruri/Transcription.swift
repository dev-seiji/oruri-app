import Foundation
import Speech
import AVFoundation
import os

/// Motores de transcrição disponíveis.
enum TranscriptionProvider: String, CaseIterable, Identifiable {
    case apple = "Apple"
    case groq = "Groq"
    var id: String { rawValue }

    var title: String {
        switch self {
        case .apple: T("On-device")
        case .groq: "Groq"
        }
    }

    var subtitle: String {
        switch self {
        case .apple: T("Apple Speech · private, no key")
        case .groq: T("Cloud · very fast Whisper")
        }
    }

    var isCloud: Bool { self != .apple }

    var models: [(id: String, detail: String)] {
        switch self {
        case .apple: [("On-device", "Runs on this Mac. Uses the language picked in Output.")]
        case .groq: [("whisper-large-v3-turbo", "Fastest, multilingual"),
                     ("whisper-large-v3", "Most accurate Whisper, multilingual")]
        }
    }

    var defaultModel: String { models[0].id }

    /// Conta do Keychain onde fica a chave de API.
    var keychainAccount: String { "api-key.\(rawValue.lowercased())" }

    var keyURL: URL? {
        switch self {
        case .apple: nil
        case .groq: URL(string: "https://console.groq.com/keys")
        }
    }

    fileprivate var endpoint: URL? {
        switch self {
        case .apple: nil
        case .groq: URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")
        }
    }
}

enum TranscriptionError: LocalizedError {
    case missingAPIKey(TranscriptionProvider)
    case speechNotAuthorized
    case recognizerUnavailable(String)
    case server(Int, String)
    case emptyResult

    var errorDescription: String? {
        switch self {
        case .missingAPIKey(let p): T("Add your %@ API key in Settings › Models.", p.rawValue)
        case .speechNotAuthorized: T("Speech recognition permission was denied. Allow it in System Settings › Privacy & Security.")
        case .recognizerUnavailable(let lang): T("On-device recognition isn't available for %@.", lang)
        case .server(let code, let message): T("Transcription service error %ld: %@", code, message)
        case .emptyResult: T("No speech detected")
        }
    }
}

/// Idiomas oferecidos em Output › Transcription language.
enum Language {
    static let all: [(name: String, code: String?, locale: String)] = [
        ("Auto-detect", nil, Locale.current.identifier),
        ("Portuguese", "pt", "pt-BR"),
        ("English", "en", "en-US"),
        ("Spanish", "es", "es-ES"),
        ("French", "fr", "fr-FR"),
        ("German", "de", "de-DE"),
        ("Italian", "it", "it-IT"),
        ("Japanese", "ja", "ja-JP"),
    ]
    static var names: [String] { all.map(\.name) }
    static func code(for name: String) -> String? { all.first { $0.name == name }?.code }
    static func locale(for name: String) -> Locale { Locale(identifier: all.first { $0.name == name }?.locale ?? "en-US") }
}

struct TranscriptionRequest {
    var audioURL: URL
    var provider: TranscriptionProvider
    var model: String
    var languageName: String
    /// Termos do dicionário, usados como dica de vocabulário.
    var vocabulary: [String]
}

enum Transcriber {
    /// Avisado a cada áudio aceito pela Groq: duração, modelo e pedidos restantes/limite do dia.
    @MainActor static var onGroqUsage: ((Double, String, Int?, Int?) -> Void)?

    static func transcribe(_ request: TranscriptionRequest) async throws -> String {
        let text: String
        switch request.provider {
        case .apple: text = try await appleSpeech(request)
        case .groq: text = try await cloud(request)
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranscriptionError.emptyResult }
        return trimmed
    }

    // MARK: Apple Speech (no Mac)

    static func requestSpeechAuthorization() async -> Bool {
        if SFSpeechRecognizer.authorizationStatus() == .authorized { return true }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
    }

    private static func appleSpeech(_ request: TranscriptionRequest) async throws -> String {
        let locale = Language.locale(for: request.languageName)
        if #available(macOS 26.0, *) {
            return try await speechAnalyzer(url: request.audioURL, locale: locale)
        }
        return try await legacySpeech(request, locale: locale)
    }

    /// macOS 26+: SpeechAnalyzer + SpeechTranscriber, 100% no Mac e bom com áudios longos.
    /// Nos testes pontuou melhor que o DictationTranscriber e mantém "um/uh" para o pipeline remover.
    /// O modelo do idioma é baixado pelo sistema na primeira vez.
    @available(macOS 26.0, *)
    private static func speechAnalyzer(url: URL, locale: Locale) async throws -> String {
        guard let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) else {
            throw TranscriptionError.recognizerUnavailable(locale.identifier)
        }
        let transcriber = SpeechTranscriber(locale: supported, preset: .transcription)
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let collect = Task { () -> String in
            var text = ""
            for try await result in transcriber.results { text += String(result.text.characters) }
            return text
        }
        let file = try AVAudioFile(forReading: url)
        if let end = try await analyzer.analyzeSequence(from: file) {
            try await analyzer.finalizeAndFinish(through: end)
        } else {
            await analyzer.cancelAndFinishNow()
        }
        return try await collect.value
    }

    /// macOS 14–15: SFSpeechRecognizer (pode encerrar cedo em áudios com pausas).
    private static func legacySpeech(_ request: TranscriptionRequest, locale: Locale) async throws -> String {
        guard await requestSpeechAuthorization() else { throw TranscriptionError.speechNotAuthorized }
        guard let recognizer = SFSpeechRecognizer(locale: locale), recognizer.isAvailable else {
            throw TranscriptionError.recognizerUnavailable(locale.identifier)
        }
        let speech = SFSpeechURLRecognitionRequest(url: request.audioURL)
        speech.shouldReportPartialResults = false
        speech.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition { speech.requiresOnDeviceRecognition = true }
        speech.contextualStrings = Array(request.vocabulary.prefix(100))

        speech.taskHint = .dictation
        return try await withCheckedThrowingContinuation { cont in
            let collector = SpeechCollector(continuation: cont)
            collector.task = recognizer.recognitionTask(with: speech, delegate: collector)
        }
    }

    // MARK: Nuvem (Groq)

    private static func cloud(_ request: TranscriptionRequest) async throws -> String {
        let provider = request.provider
        guard let key = Keychain.get(provider.keychainAccount), !key.isEmpty else {
            throw TranscriptionError.missingAPIKey(provider)
        }
        guard let endpoint = provider.endpoint else { return "" }

        var form = MultipartForm()
        form.add("model", request.model)
        // A Groq devolve, por trecho, a chance de não haver fala (no_speech_prob); usamos para descartar invenções.
        form.add("response_format", "verbose_json")
        if let code = Language.code(for: request.languageName) { form.add("language", code) }
        if !request.vocabulary.isEmpty {
            // O "prompt" ajuda o modelo a grafar nomes e jargões do dicionário.
            form.add("prompt", request.vocabulary.prefix(60).joined(separator: ", "))
        }
        let upload = try compressedIfLarge(request.audioURL)
        defer { if upload != request.audioURL { try? FileManager.default.removeItem(at: upload) } }
        let audio = try Data(contentsOf: upload)
        form.addFile("file", filename: upload.lastPathComponent,
                     mimeType: mimeType(for: upload), data: audio)

        var http = URLRequest(url: endpoint)
        http.httpMethod = "POST"
        http.timeoutInterval = 120
        http.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        http.setValue(form.contentType, forHTTPHeaderField: "Content-Type")
        http.httpBody = form.finalize()

        let (data, response) = try await URLSession.shared.data(for: http)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            let message = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])
                .flatMap { ($0["error"] as? [String: Any])?["message"] as? String }
                ?? String(data: data, encoding: .utf8) ?? ""
            throw TranscriptionError.server(status, message)
        }
        if provider == .groq {
            let headers = response as? HTTPURLResponse
            let remaining = headers?.value(forHTTPHeaderField: "x-ratelimit-remaining-requests").flatMap { Int($0) }
            let limit = headers?.value(forHTTPHeaderField: "x-ratelimit-limit-requests").flatMap { Int($0) }
            let seconds = audioSeconds(request.audioURL)
            let model = request.model
            await MainActor.run { onGroqUsage?(seconds, model, remaining, limit) }
        }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let text = json?["text"] as? String ?? ""
        let segments = (json?["segments"] as? [[String: Any]] ?? []).map {
            Hallucination.Segment(
                text: $0["text"] as? String ?? "",
                noSpeech: ($0["no_speech_prob"] as? NSNumber)?.doubleValue ?? 0,
                confidence: ($0["avg_logprob"] as? NSNumber)?.doubleValue,
                start: ($0["start"] as? NSNumber)?.doubleValue,
                end: ($0["end"] as? NSNumber)?.doubleValue,
                compressionRatio: ($0["compression_ratio"] as? NSNumber)?.doubleValue
            )
        }
        return Hallucination.filter(text: text, segments: segments, audioURL: request.audioURL)
    }

    /// A Groq recusa arquivos acima de 25 MB (WAV ≈ 12 min). Acima disso, manda em AAC mono de 32 kbps (≈ 100 min em 24 MB).
    // shortcut: acima de ~100 min ainda passa do limite; dividir em partes quando alguém precisar.
    static func compressedIfLarge(_ url: URL, limit: Int = 24_000_000) throws -> URL {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        guard size > limit else { return url }
        let input = try AVAudioFile(forReading: url)
        let format = input.processingFormat
        let dest = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        do {
            let output = try AVAudioFile(forWriting: dest, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: format.sampleRate,
                AVNumberOfChannelsKey: format.channelCount,
                AVEncoderBitRateKey: 32_000,
            ], commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 65_536) else { return url }
            while input.framePosition < input.length {
                try input.read(into: buffer)
                if buffer.frameLength == 0 { break }
                try output.write(from: buffer)
            }
        } // o arquivo AAC é fechado aqui, antes de ser lido para o envio
        return dest
    }

    private static func audioSeconds(_ url: URL) -> Double {
        guard let file = try? AVAudioFile(forReading: url) else { return 0 }
        return Double(file.length) / file.processingFormat.sampleRate
    }

    private static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "wav": "audio/wav"
        case "m4a": "audio/mp4"
        case "mp3": "audio/mpeg"
        case "mp4": "video/mp4"
        case "ogg": "audio/ogg"
        case "flac": "audio/flac"
        case "webm": "audio/webm"
        default: "application/octet-stream"
        }
    }

    // MARK: Arquivos arrastados

    /// Converte qualquer áudio/vídeo (MP4, MOV, M4A, MP3…) para WAV 16 kHz mono, pronto para transcrever.
    static func prepareAudio(from source: URL) async throws -> (url: URL, duration: TimeInterval) {
        let asset = AVURLAsset(url: source)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw NSError(domain: "Oruri", code: 1, userInfo: [NSLocalizedDescriptionKey: "This file has no audio track."])
        }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ])
        reader.add(output)
        reader.startReading()

        let dest = Store.recordingsDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        let file = try AVAudioFile(forWriting: dest, settings: AudioRecorder.targetFormat.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        var totalFrames = 0
        while let sample = output.copyNextSampleBuffer() {
            guard let block = CMSampleBufferGetDataBuffer(sample) else { continue }
            let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sample))
            totalFrames += Int(frames)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: AudioRecorder.targetFormat, frameCapacity: frames) else { continue }
            buffer.frameLength = frames
            let length = CMBlockBufferGetDataLength(block)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: length,
                                       destination: buffer.int16ChannelData![0])
            try file.write(from: buffer)
        }
        if reader.status == .failed { throw reader.error ?? NSError(domain: "Oruri", code: 2) }
        // A duração vem do áudio que de fato saiu, não do cabeçalho do arquivo (que pode mentir: NaN ou gigante).
        return (dest, Double(totalFrames) / 16_000)
    }
}

/// Junta os trechos finais que o reconhecedor entrega (um por pausa) e termina quando o arquivo acaba.
private final class SpeechCollector: NSObject, SFSpeechRecognitionTaskDelegate {
    private var continuation: CheckedContinuation<String, Error>?
    private var segments: [String] = []
    var task: SFSpeechRecognitionTask?

    init(continuation: CheckedContinuation<String, Error>) {
        self.continuation = continuation
        super.init()
        // O delegate é referência fraca no SFSpeechRecognitionTask; mantém-se vivo até terminar.
        SpeechCollector.alive.insert(self)
    }

    private static var alive = Set<SpeechCollector>()

    func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishRecognition result: SFSpeechRecognitionResult) {
        let text = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespaces)
        if !text.isEmpty { segments.append(text) }
    }

    func speechRecognitionTask(_ task: SFSpeechRecognitionTask, didFinishSuccessfully successfully: Bool) {
        defer { continuation = nil; SpeechCollector.alive.remove(self) }
        let text = segments.joined(separator: " ")
        if !text.isEmpty {
            continuation?.resume(returning: text)
        } else if let error = task.error as NSError?, error.code != 1110 { // 1110 = no speech
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume(throwing: TranscriptionError.emptyResult)
        }
    }
}

/// O Whisper "ouve" frases prontas no silêncio ou no ruído ("E aí", "Obrigado.", "Legendas pela comunidade Amara.org"…).
/// Medido em 23 out 2026 com a Groq (whisper-large-v3): chiado, cliques de teclado, zumbido e respiração viraram todos
/// "E aí". A chance de "não haver fala" (no_speech_prob) não separa sozinha (o zumbido veio com 0,000), mas combinada
/// com a confiança média do texto (avg_logprob), a avaliação por trecho e o nível de voz no intervalo de áudio, separa
/// bem o ruído do "E aí" falado de verdade (confiança ~ −0,41, no_speech_prob ~ 0,09).
enum Hallucination {
    private static let log = Logger(subsystem: "com.seiji.oruri", category: "transcription")

    struct Segment {
        var text: String
        var noSpeech: Double
        /// avg_logprob do Whisper: perto de 0 é confiante; bem negativo é chute. Nil quando omitido pelo servidor.
        var confidence: Double?
        var start: Double?
        var end: Double?
        var compressionRatio: Double?

        init(text: String = "", noSpeech: Double, confidence: Double?,
             start: Double? = nil, end: Double? = nil, compressionRatio: Double? = nil) {
            self.text = text
            self.noSpeech = noSpeech
            self.confidence = confidence
            self.start = start
            self.end = end
            self.compressionRatio = compressionRatio
        }
    }

    static let phrases: Set<String> = [
        "eai", "obrigado", "obrigada", "tchau", "valeu", "legendaspelacomunidadeamaraorg",
        "thankyou", "thanksforwatching", "you", "bye", "gracias", "ご視聴ありがとうございました",
    ]

    /// Minúsculas, sem acento, sem pontuação e sem espaços ("E, aí!" e "Eaí.\n" viram "eai").
    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
        let ignored = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        return String(folded.unicodeScalars.filter { !ignored.contains($0) })
    }

    /// Uma frase pronta conhecida, ou apenas repetições dela num mesmo trecho ("E aí. E aí.").
    static func isPhrase(_ text: String) -> Bool {
        let cleaned = normalized(text)
        if phrases.contains(cleaned) { return true }
        let parts = text.split { ".!?\n".contains($0) }.map { normalized(String($0)) }.filter { !$0.isEmpty }
        return parts.count > 1 && parts.allSatisfy(phrases.contains)
    }

    /// `segments`: um por trecho (vazio quando o motor não informa, e aí só texto vazio é descartado).
    static func isLikely(_ text: String, segments: [Segment]) -> Bool {
        let cleaned = normalized(text)
        if cleaned.isEmpty { return true }
        guard !segments.isEmpty else { return false }
        let noSpeech = segments.map(\.noSpeech).reduce(0, +) / Double(segments.count)
        let confidences = segments.compactMap(\.confidence)
        let confidence: Double? = confidences.isEmpty ? nil : confidences.reduce(0, +) / Double(confidences.count)
        let maxCompression = segments.compactMap(\.compressionRatio).max()

        // Frase pronta dita sem confiança ou com alta chance de não haver fala: é ruído.
        // O corte fica entre o "E aí" falado de verdade (−0,41; no_speech 0,09) e o ruído (−0,72 ou no_speech alto no turbo).
        if isPhrase(text), (confidence.map { $0 < -0.55 } ?? false) || noSpeech > 0.5 { return true }
        // Loop repetitivo típico do Whisper.
        if let maxCompression, maxCompression > 2.4 { return true }
        // O turbo devolve no_speech alto em fala real após uma pausa: só descarta com confiança baixa (ausente não conta).
        if noSpeech > 0.85, isPhrase(text) || (confidence.map { $0 < -0.8 } ?? false) { return true }
        // Regra clássica do Whisper: provável silêncio e texto sem confiança.
        if let confidence, noSpeech > 0.6 && confidence < -1.0 { return true }
        // Texto muito sem confiança, com algum sinal de silêncio.
        if let confidence, confidence < -1.0 && noSpeech > 0.3 { return true }
        return false
    }

    /// Filtra trecho a trecho: remove "E aí" inventado em margens de ruído sem apagar a fala real nem um "E aí" de verdade.
    static func filter(text: String, segments: [Segment], audioURL: URL? = nil) -> String {
        if normalized(text).isEmpty { return "" }
        guard !segments.isEmpty else { return text }
        guard segments.contains(where: { !normalized($0.text).isEmpty }) else {
            return isLikely(text, segments: segments) ? "" : text
        }

        // Abre o arquivo só quando um trecho precisar da checagem de janela (e lê só a janela, não o áudio inteiro).
        var file: AVAudioFile?
        var opened = false
        var kept: [Segment] = []
        for seg in segments {
            if isLikely(seg.text, segments: [seg]) {
                log.notice("dropped hallucination segment: noSpeech=\(seg.noSpeech, format: .fixed(precision: 2)) conf=\(seg.confidence ?? 0, format: .fixed(precision: 2)) phrase=\(isPhrase(seg.text))")
                continue
            }
            if isPhrase(seg.text), audioURL != nil, let start = seg.start, let end = seg.end, end - start >= 0.25,
               // Tempos vindos da nuvem: fora do áudio ou inválidos, não dá para julgar (mantém o trecho).
               start.isFinite, end.isFinite, start >= 0 {
                if !opened { opened = true; file = audioURL.flatMap { try? AVAudioFile(forReading: $0) } }
                if let file, file.length > 0, start < Double(file.length) / file.processingFormat.sampleRate,
                   let window = SilenceDetector.load(file, from: max(0, start - 0.25), to: end + 0.25),
                   SilenceDetector.isSilent(window) {
                    log.notice("dropped phrase segment with silent audio window: start=\(start, format: .fixed(precision: 2)) end=\(end, format: .fixed(precision: 2))")
                    continue
                }
            }
            kept.append(seg)
        }
        if kept.count == segments.count { return text }
        return kept.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

enum SilenceDetector {
    struct AudioData {
        var samples: [Float]
        var sampleRate: Double
    }

    /// Carrega o áudio em memória já filtrado na faixa de voz (passa-alta de 220 Hz, 2ª ordem)
    /// para descartar DC, zumbido de 50/60/120 Hz e ronco grave de ventilador/ar-condicionado.
    static func load(_ url: URL) -> AudioData? {
        guard let file = try? AVAudioFile(forReading: url), file.length > 0 else { return nil }
        return load(file, from: 0, to: Double(file.length) / file.processingFormat.sampleRate)
    }

    /// Lê só o recorte `[start, end]` (segundos) do arquivo, sem carregar o resto. Os tempos do resultado
    /// são relativos ao início do recorte. Lê 0,1 s antes só para aquecer o filtro e o descarta depois.
    static func load(_ file: AVAudioFile, from start: Double, to end: Double) -> AudioData? {
        let rate = file.processingFormat.sampleRate
        guard start.isFinite, end.isFinite, rate > 0 else { return nil }
        let total = Double(file.length)
        let lo = Int64(max(0, min(total, (start * rate).rounded(.down))))
        let hi = Int64(max(Double(lo), min(total, (end * rate).rounded(.up))))
        guard hi > lo else { return nil }
        let pre = min(lo, Int64(0.1 * rate))
        file.framePosition = lo - pre
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat,
                                            frameCapacity: AVAudioFrameCount(hi - lo + pre)),
              (try? file.read(into: buffer, frameCount: AVAudioFrameCount(hi - lo + pre))) != nil,
              let raw = buffer.floatChannelData?[0] else { return nil }
        let count = Int(buffer.frameLength)
        guard count > Int(pre) else { return nil }
        let filtered = highPass(raw, count: count, sampleRate: rate, cutoff: 220)
        return AudioData(samples: Array(filtered[Int(pre)...]), sampleRate: rate)
    }

    /// Silencioso quando não há fala sustentada (≥ 150 ms) acima do ruído de fundo na faixa de voz.
    /// Medido em 17 out 2026: fala chega a 0,03–0,12; ruído de gravações "vazias" fica em 0,015–0,017.
    /// Também barra ruído estacionário mais alto (≥ 0,03, como ventilador/chiado constante): envelope plano
    /// e taxa de cruzamento por zero alta (ruído de banda larga), preservando vogais/fala real ("E aí").
    static func isSilent(_ url: URL) -> Bool {
        // Arquivo vazio ou ilegível é tratado como silêncio: mandar isso para a nuvem só gera texto inventado.
        guard let audio = load(url) else { return true }
        return isSilent(audio)
    }

    /// Avalia apenas o recorte `[start, end]` (em segundos) do áudio já carregado.
    static func isSilent(_ audio: AudioData, from start: Double, to end: Double) -> Bool {
        // Tempos vindos da nuvem podem ser NaN/infinito/enormes: não dá para julgar, então não é silêncio.
        guard start.isFinite, end.isFinite else { return false }
        let n = Double(audio.samples.count)
        let lo = Int(max(0, min(n, (start * audio.sampleRate).rounded(.down))))
        let hi = max(lo, Int(max(0, min(n, (end * audio.sampleRate).rounded(.up)))))
        guard hi > lo else { return false } // recorte vazio/fora do áudio: sem o que julgar
        return isSilent(samples: audio.samples[lo..<hi], sampleRate: audio.sampleRate)
    }

    static func isSilent(_ audio: AudioData) -> Bool {
        isSilent(samples: audio.samples[...], sampleRate: audio.sampleRate)
    }

    private static func isSilent(samples: ArraySlice<Float>, sampleRate: Double) -> Bool {
        let total = samples.count
        guard total > 0, sampleRate > 0 else { return true }
        let frameSize = max(1, Int(sampleRate * 0.05)) // janelas de 50 ms
        var frames: [(rms: Float, zcr: Float)] = []
        var pos = samples.startIndex
        let endIdx = samples.endIndex
        while pos < endIdx {
            let next = min(endIdx, pos + frameSize)
            let n = next - pos
            // Descarta rabo minúsculo no fim do arquivo para não derrubar o piso de ruído.
            if !frames.isEmpty && n < frameSize / 2 { break }
            var sum: Float = 0
            var crossings = 0
            var prev = samples[pos]
            sum += prev * prev
            if n > 1 {
                var i = samples.index(after: pos)
                while i < next {
                    let cur = samples[i]
                    sum += cur * cur
                    if (prev >= 0 && cur < 0) || (prev < 0 && cur >= 0) { crossings += 1 }
                    prev = cur
                    i = samples.index(after: i)
                }
            }
            let rms = sqrt(sum / Float(n))
            let zcr = n > 1 ? Float(crossings) / Float(n - 1) : 0
            frames.append((rms, zcr))
            pos = next
        }
        guard !frames.isEmpty else { return true }

        let byRMS = frames.sorted { $0.rms < $1.rms }
        // Piso robusto (percentil 20): imune a 1–2 buffers iniciais zerados do microfone.
        let floor = byRMS[byRMS.count / 5].rms
        // Nível sustentado (3ª janela mais alta = ≥ 150 ms): ignora cliques curtos de tecla e bipes.
        let sustainedIndex = byRMS.count >= 3 ? byRMS.count - 3 : byRMS.count - 1
        let sustained = byRMS[sustainedIndex].rms

        if sustained < 0.02 { return true }
        let aboveFloor = sustained >= floor * 1.8
        if sustained < 0.03 { return !aboveFloor }
        if aboveFloor { return false }

        // Áudio ≥ 0,03 porém plano (sem variação sobre o piso): separa chiado/ventilador constante
        // (ZCR alto) de fala curta que preenche toda a gravação (vogais têm ZCR baixo).
        let topCount = max(1, min(byRMS.count, max(3, byRMS.count / 3)))
        let topZCR = byRMS.suffix(topCount).map(\.zcr).sorted()
        let medianZCR = topZCR[topZCR.count / 2]
        return medianZCR > 0.20
    }

    /// Filtro passa-alta Butterworth de 2ª ordem (Direct Form II Transposed).
    private static func highPass(_ input: UnsafePointer<Float>, count: Int, sampleRate: Double, cutoff: Double) -> [Float] {
        guard sampleRate > cutoff * 2 else { return Array(UnsafeBufferPointer(start: input, count: count)) }
        let omega = 2.0 * Double.pi * cutoff / sampleRate
        let cosW = cos(omega)
        let alpha = sin(omega) / sqrt(2.0)
        let a0 = 1.0 + alpha
        let b0 = Float(((1.0 + cosW) / 2.0) / a0)
        let b1 = Float(-(1.0 + cosW) / a0)
        let b2 = b0
        let a1 = Float((-2.0 * cosW) / a0)
        let a2 = Float((1.0 - alpha) / a0)

        var out = [Float](repeating: 0, count: count)
        var z1: Float = 0
        var z2: Float = 0
        for i in 0..<count {
            let x = input[i]
            let y = b0 * x + z1
            z1 = b1 * x - a1 * y + z2
            z2 = b2 * x - a2 * y
            out[i] = y
        }
        return out
    }
}

/// Corpo multipart/form-data mínimo para upload de arquivos.
private struct MultipartForm {
    private let boundary = "oruri-\(UUID().uuidString)"
    private var body = Data()

    var contentType: String { "multipart/form-data; boundary=\(boundary)" }

    mutating func add(_ name: String, _ value: String) {
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".data(using: .utf8)!)
    }

    mutating func addFile(_ name: String, filename: String, mimeType: String, data: Data) {
        body.append("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\nContent-Type: \(mimeType)\r\n\r\n".data(using: .utf8)!)
        body.append(data)
        body.append("\r\n".data(using: .utf8)!)
    }

    func finalize() -> Data {
        var data = body
        data.append("--\(boundary)--\r\n".data(using: .utf8)!)
        return data
    }
}

