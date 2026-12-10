import AVFoundation
import CoreAudio

/// Grava o microfone em WAV mono 16 kHz (formato aceito por todos os motores de transcrição).
final class AudioRecorder {
    enum RecorderError: LocalizedError {
        case noInputDevice, cannotCreateFile(Error)
        var errorDescription: String? {
            switch self {
            case .noInputDevice: T("No audio input device")
            case .cannotCreateFile(let e): T("Couldn't create the recording file: %@", e.localizedDescription)
            }
        }
    }

    private(set) var engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var converter: AVAudioConverter?
    private(set) var url: URL?
    private var startedAt: Date?
    private var deviceUID: String?
    private var configObserver: NSObjectProtocol?
    /// Muda a cada gravação e a cada religação: uma tentativa agendada por uma anterior não faz mais nada.
    private var connection = 0
    /// Trocas de microfone nesta gravação. Um aparelho que cai sem parar não pode religar para sempre.
    private var changes = 0
    private static let maxChanges = 10
    /// Protege `file`/`converter`, usados pela thread de áudio: ao parar, o arquivo só fecha depois da última escrita,
    /// e o cabeçalho WAV fica completo antes de alguém ler (antes, às vezes ficava dizendo "0 s de áudio").
    private let lock = NSLock()

    /// Chamado (fora da main thread) com o nível RMS normalizado 0…1.
    var onLevel: ((Float) -> Void)?
    /// Chamado (na main thread) quando o microfone mudou e não deu para religar: o que já foi gravado continua no arquivo.
    var onInterrupted: (() -> Void)?

    /// Liga e desliga o microfone. Os testes trocam estas duas, porque não usam um microfone de verdade.
    lazy var connectInput: (String?) throws -> Void = { [unowned self] in try connectMicrophone($0) }
    lazy var disconnectInput: () -> Void = { [unowned self] in
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
    var reconnectDelay: TimeInterval = 0.5
    private static let reconnectAttempts = 4

    init() {
        // O macOS para o motor quando o microfone muda (AirPods entrando ou saindo, outra entrada padrão…).
        // Sem `queue`: trocar o motor dentro do próprio aviso pode travar, por isso o salto para a main.
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: nil, queue: nil) { [weak self] note in
            let changed = note.object as AnyObject
            DispatchQueue.main.async {
                guard let self, changed === self.engine, self.file != nil, !self.engine.isRunning else { return }
                self.changes += 1
                guard self.changes <= Self.maxChanges else { self.onInterrupted?(); return }
                self.reconnect(attempt: 1)
            }
        }
    }

    deinit {
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
    }

    static let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                            channels: 1, interleaved: true)!

    func start(deviceUID: String?) throws {
        let url = Store.recordingsDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        do {
            file = try AVAudioFile(forWriting: url, settings: Self.targetFormat.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        } catch {
            throw RecorderError.cannotCreateFile(error)
        }
        self.url = url
        self.deviceUID = deviceUID
        connection += 1
        changes = 0
        do {
            try connectInput(deviceUID)
        } catch {
            file = nil
            self.url = nil
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        startedAt = Date()
    }

    private func connectMicrophone(_ deviceUID: String?) throws {
        // Se o microfone escolhido sumiu, fica no padrão do sistema.
        if let deviceUID, let deviceID = Self.deviceID(forUID: deviceUID) {
            Self.setInputDevice(deviceID, on: engine)
        }
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else { throw RecorderError.noInputDevice }
        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 2048, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer)
        }
        engine.prepare()
        try engine.start()
    }

    /// Religa o microfone continuando no mesmo arquivo. Um microfone novo às vezes demora a ficar pronto,
    /// então tenta algumas vezes antes de desistir.
    private func reconnect(attempt: Int) {
        connection += 1
        let current = connection
        disconnectInput()
        engine = AVAudioEngine()
        lock.lock()
        converter = nil // o do microfone anterior guarda restos do áudio dele
        lock.unlock()
        do {
            try connectInput(deviceUID)
        } catch {
            guard attempt < Self.reconnectAttempts else { onInterrupted?(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + reconnectDelay) { [weak self] in
                // Se a pessoa já parou, ou outra religação passou na frente, não há o que fazer.
                guard let self, self.file != nil, self.connection == current else { return }
                self.reconnect(attempt: attempt + 1)
            }
        }
    }

    /// Para a gravação e devolve o arquivo e a duração.
    func stop() -> (url: URL, duration: TimeInterval)? {
        guard file != nil else { return nil }
        disconnectInput()
        lock.lock()
        file = nil // fecha o arquivo (e grava o tamanho no cabeçalho)
        converter = nil
        lock.unlock()
        defer { url = nil; startedAt = nil }
        guard let url, let startedAt else { return nil }
        return (url, Date().timeIntervalSince(startedAt))
    }

    /// Para e apaga o arquivo (Cancel / Esc).
    func cancel() {
        if let result = stop() { try? FileManager.default.removeItem(at: result.url) }
    }

    func process(_ buffer: AVAudioPCMBuffer) {
        // Nível para a forma de onda.
        if let data = buffer.floatChannelData?[0] {
            let n = Int(buffer.frameLength)
            var sum: Float = 0
            for i in 0..<n { sum += data[i] * data[i] }
            let rms = sqrt(sum / Float(max(n, 1)))
            onLevel?(min(1, rms * 12))
        }

        lock.lock()
        defer { lock.unlock() }
        guard let file else { return }
        // O formato muda junto com o microfone (48 kHz no do Mac, 24 kHz nos AirPods…).
        if converter?.inputFormat != buffer.format {
            converter = AVAudioConverter(from: buffer.format, to: Self.targetFormat)
        }
        guard let converter else { return }
        let ratio = Self.targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.targetFormat, frameCapacity: capacity) else { return }
        var consumed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if consumed { status.pointee = .noDataNow; return nil }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if error == nil, out.frameLength > 0 { try? file.write(from: out) }
    }

    // MARK: Dispositivos de entrada

    struct InputDevice: Identifiable, Hashable {
        let uid: String
        let name: String
        var id: String { uid }
    }

    static func inputDevices() -> [InputDevice] {
        let session = AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone], mediaType: .audio, position: .unspecified)
        return session.devices.map { InputDevice(uid: $0.uniqueID, name: $0.localizedName) }
    }

    static var defaultInputName: String? { AVCaptureDevice.default(for: .audio)?.localizedName }

    private static func deviceID(forUID uid: String) -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var cfUID = uid as CFString
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafeMutablePointer(to: &cfUID) { uidPtr in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                       UInt32(MemoryLayout<CFString>.size), uidPtr, &size, &deviceID)
        }
        return status == noErr && deviceID != 0 ? deviceID : nil
    }

    private static func setInputDevice(_ id: AudioDeviceID, on engine: AVAudioEngine) {
        guard let unit = engine.inputNode.audioUnit else { return }
        var device = id
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                             &device, UInt32(MemoryLayout<AudioDeviceID>.size))
    }
}
