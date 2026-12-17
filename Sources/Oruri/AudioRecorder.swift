import AVFoundation
import CoreAudio
import os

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

    private static let log = Logger(subsystem: "com.seiji.oruri", category: "audio")

    private(set) var engine = AVAudioEngine()
    private var file: AVAudioFile?
    private var converter: AVAudioConverter?
    private(set) var url: URL?
    private var startedAt: Date?
    private var connectedAt: Date?
    private(set) var deviceUID: String?
    private var configObserver: NSObjectProtocol?
    private var defaultDeviceListener: AudioObjectPropertyListenerBlock?
    private var lastDefaultDeviceID: AudioDeviceID = 0
    /// Muda a cada gravação e a cada religação: uma tentativa agendada por uma anterior não faz mais nada.
    private var connection = 0
    /// Trocas de microfone nesta gravação. Um aparelho que cai sem parar não pode religar para sempre.
    private var changes = 0
    private static let maxChanges = 10
    private var reconnecting = false
    private var watchdog: DispatchSourceTimer?
    /// Protege `file`/`converter`/`connecting`/`lastBufferAt`, usados pela thread de áudio e pelo observer:
    /// ao parar, o arquivo só fecha depois da última escrita e o cabeçalho WAV fica completo.
    private let lock = NSLock()
    /// Verdadeiro enquanto `connectInput` está montando o motor, para ignorar avisos causados pelo próprio `setInputDevice`.
    private var connecting = false
    /// Último instante em que o microfone entregou áudio (detecta travamento silencioso do tap).
    private var lastBufferAt: Date?

    /// Chamado (fora da main thread) com o nível RMS normalizado 0…1.
    var onLevel: ((Float) -> Void)?
    /// Chamado (na main thread) quando o microfone mudou e não deu para religar: o que já foi gravado continua no arquivo.
    var onInterrupted: (() -> Void)?
    /// Chamado (na main thread), no máximo 1 vez por gravação, quando o microfone escolhido não serve e a gravação segue no padrão do sistema.
    var onFellBackToDefault: (() -> Void)?
    private var notifiedFallback = false

    /// Liga e desliga o microfone. Os testes trocam estas duas, porque não usam um microfone de verdade.
    lazy var connectInput: (String?) throws -> Void = { [unowned self] in try connectMicrophone($0) }
    /// Parte do `connectMicrophone` que depende do hardware (formato, tap, start); os testes trocam por um de mentira.
    lazy var startEngine: () throws -> Void = { [unowned self] in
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
    lazy var disconnectInput: () -> Void = { [unowned self] in
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }
    /// Onde salvar o WAV. Os testes apontam para a pasta temporária para não mexer nas gravações do usuário.
    var recordingsDirectory: URL = Store.recordingsDirectory
    var reconnectDelay: TimeInterval = 0.5
    /// Sem nenhum buffer por este tempo enquanto grava, religa o motor (no macOS o tap pode parar mesmo com `isRunning == true`).
    var stallTimeout: TimeInterval = 2.0
    /// Antes do 1º buffer espera mais: AirPods (Bluetooth HFP) levam 2–3 s para entregar áudio, e religar reinicia a negociação.
    var firstBufferTimeout: TimeInterval = 5.0
    lazy var engineIsRunning: () -> Bool = { [unowned self] in engine.isRunning }
    private static let reconnectAttempts = 4

    init() {
        // O macOS avisa quando o microfone/formato muda (AirPods A2DP↔HFP, outro dispositivo padrão…).
        // Sem `queue`: trocar o motor dentro do próprio aviso pode travar, por isso o salto para a main.
        // Não exige `!engine.isRunning`: no macOS o tap frequentemente morre enquanto `isRunning` continua true.
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange,
                                                                object: nil, queue: nil) { [weak self] note in
            guard let self else { return }
            self.lock.lock()
            let ignoring = self.connecting
            self.lock.unlock()
            guard !ignoring else { return }
            let changed = note.object as AnyObject
            DispatchQueue.main.async {
                guard changed === self.engine, self.file != nil else { return }
                Self.log.notice("AVAudioEngineConfigurationChange (isRunning=\(self.engine.isRunning))")
                self.handleRouteChange()
            }
        }
        // Quando está em "System Default", a troca do microfone padrão nem sempre dispara AVAudioEngineConfigurationChange.
        var defaultInputAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        let listener: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            let currentDefault = Self.defaultInputDeviceID()
            DispatchQueue.main.async {
                guard self.file != nil, self.deviceUID == nil, !self.reconnecting,
                      currentDefault != 0, currentDefault != self.lastDefaultDeviceID else { return }
                Self.log.notice("default input device changed: \(self.lastDefaultDeviceID) -> \(currentDefault)")
                self.handleRouteChange()
            }
        }
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, nil, listener) == noErr {
            defaultDeviceListener = listener
        }
    }

    deinit {
        watchdog?.cancel()
        if let configObserver { NotificationCenter.default.removeObserver(configObserver) }
        if let defaultDeviceListener {
            var defaultInputAddress = AudioObjectPropertyAddress(
                mSelector: kAudioHardwarePropertyDefaultInputDevice,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &defaultInputAddress, nil, defaultDeviceListener)
        }
    }

    static let targetFormat = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                            channels: 1, interleaved: true)!

    func start(deviceUID: String?) throws {
        let url = recordingsDirectory.appendingPathComponent("\(UUID().uuidString).wav")
        let newFile: AVAudioFile
        do {
            newFile = try AVAudioFile(forWriting: url, settings: Self.targetFormat.settings,
                                      commonFormat: .pcmFormatInt16, interleaved: true)
        } catch {
            throw RecorderError.cannotCreateFile(error)
        }
        // Motor novo a cada gravação: evita reaproveitar dispositivo/formato velho depois de trocas em repouso.
        engine = AVAudioEngine()
        lock.lock()
        file = newFile
        converter = nil
        lastBufferAt = nil
        connecting = true
        lock.unlock()
        self.url = url
        self.deviceUID = deviceUID
        connection += 1
        changes = 0
        notifiedFallback = false
        reconnecting = false
        lastDefaultDeviceID = Self.defaultInputDeviceID()
        do {
            try connectInput(deviceUID)
        } catch {
            lock.lock()
            connecting = false
            file = nil
            converter = nil
            lock.unlock()
            self.url = nil
            try? FileManager.default.removeItem(at: url)
            throw error
        }
        lock.lock()
        connecting = false
        lock.unlock()
        let now = Date()
        startedAt = now
        connectedAt = now
        startWatchdog()
    }

    private func connectMicrophone(_ deviceUID: String?) throws {
        // Se o microfone escolhido sumiu ou recusou a seleção, fica no padrão do sistema.
        // O aviso só sai depois que o padrão realmente iniciou; se ele também falhar, não há "usando o microfone do sistema".
        var fallbackReason: String?
        if let deviceUID {
            if let deviceID = Self.deviceID(forUID: deviceUID) {
                if !Self.setInputDevice(deviceID, on: engine) {
                    engine = AVAudioEngine()
                    fallbackReason = "selection refused"
                }
            } else {
                fallbackReason = "device not found"
            }
        }
        try startEngine()
        if let fallbackReason {
            noteFallback(fallbackReason)
            self.deviceUID = nil // já está no padrão: o ouvinte do microfone padrão volta a valer
        }
    }

    /// Avisa a pessoa (uma vez por gravação) que o microfone escolhido foi trocado pelo padrão. O log não leva nomes nem textos.
    private func noteFallback(_ reason: String) {
        Self.log.warning("chosen microphone unavailable (\(reason, privacy: .public)); using the system default")
        guard !notifiedFallback else { return }
        notifiedFallback = true
        DispatchQueue.main.async { [weak self] in self?.onFellBackToDefault?() }
    }

    private func handleRouteChange() {
        guard file != nil else { return }
        changes += 1
        guard changes <= Self.maxChanges else {
            Self.log.error("too many microphone changes (\(self.changes)); stopping early")
            stopWatchdog()
            onInterrupted?()
            return
        }
        reconnect(attempt: 1)
    }

    /// Religa o microfone continuando no mesmo arquivo. Um microfone novo (ex.: AirPods HFP)
    /// às vezes demora 2–3 s para ficar pronto, então tenta com pausas crescentes e cai no padrão se o escolhido sumir.
    private func reconnect(attempt: Int) {
        connection += 1
        let current = connection
        reconnecting = true
        disconnectInput()
        engine = AVAudioEngine()
        lock.lock()
        converter = nil // o do microfone anterior guarda restos do áudio dele
        lastBufferAt = nil
        connecting = true
        lock.unlock()
        onLevel?(0)
        // Regra: vai para o padrão se o microfone escolhido sumiu (esperar não adianta) ou se já falhou 2 vezes
        // (as 2 últimas das 4 tentativas); nos outros casos insiste nele, pois AirPods podem demorar a voltar.
        var targetUID = deviceUID
        if let uid = deviceUID, attempt >= 3 || Self.deviceID(forUID: uid) == nil { targetUID = nil }
        lastDefaultDeviceID = Self.defaultInputDeviceID()
        do {
            try connectInput(targetUID)
            lock.lock()
            connecting = false
            lock.unlock()
            reconnecting = false
            connectedAt = Date()
            if deviceUID != nil, targetUID == nil {
                noteFallback("reconnect attempt \(attempt)")
                deviceUID = nil // já está no padrão: o ouvinte do microfone padrão volta a valer
            }
            Self.log.notice("reconnected microphone on attempt \(attempt)")
        } catch {
            lock.lock()
            connecting = false
            lock.unlock()
            Self.log.warning("reconnect attempt \(attempt) failed: \(error.localizedDescription, privacy: .public)")
            guard attempt < Self.reconnectAttempts else {
                reconnecting = false
                stopWatchdog()
                onInterrupted?()
                return
            }
            let delay = reconnectDelay * Double(attempt)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                // Se a pessoa já parou, ou outra religação passou na frente, não há o que fazer.
                guard let self, self.file != nil, self.connection == current else { return }
                self.reconnect(attempt: attempt + 1)
            }
        }
    }

    private func startWatchdog() {
        stopWatchdog()
        guard stallTimeout > 0 else { return }
        let interval = max(0.02, min(0.5, stallTimeout / 2))
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now() + interval, repeating: interval)
        timer.setEventHandler { [weak self] in self?.checkStall() }
        watchdog = timer
        timer.resume()
    }

    private func stopWatchdog() {
        watchdog?.cancel()
        watchdog = nil
    }

    private func checkStall() {
        guard file != nil, !reconnecting else { return }
        lock.lock()
        let last = lastBufferAt
        lock.unlock()
        // Só dispara se o áudio já estava chegando (e travou) ou se o motor real está ligado sem entregar buffers.
        guard last != nil || engineIsRunning() else { return }
        guard let reference = last ?? connectedAt else { return }
        let elapsed = Date().timeIntervalSince(reference)
        let limit = last == nil ? max(stallTimeout, firstBufferTimeout) : stallTimeout
        guard elapsed >= limit else { return }
        if last == nil {
            Self.log.warning("no first audio buffer after \(elapsed, format: .fixed(precision: 2))s (limit \(limit, format: .fixed(precision: 2))s); reconnecting")
        }
        Self.log.warning("audio input stalled for \(elapsed, format: .fixed(precision: 2))s; reconnecting")
        handleRouteChange()
    }

    /// Para a gravação e devolve o arquivo e a duração.
    func stop() -> (url: URL, duration: TimeInterval)? {
        guard file != nil else { return nil }
        stopWatchdog()
        reconnecting = false
        connection += 1
        disconnectInput()
        lock.lock()
        file = nil // fecha o arquivo (e grava o tamanho no cabeçalho)
        converter = nil
        lastBufferAt = nil
        lock.unlock()
        defer { url = nil; startedAt = nil; connectedAt = nil }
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
        lastBufferAt = Date()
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

    private static func defaultInputDeviceID() -> AudioDeviceID {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultInputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address,
                                                0, nil, &size, &deviceID)
        return status == noErr ? deviceID : 0
    }

    @discardableResult
    private static func setInputDevice(_ id: AudioDeviceID, on engine: AVAudioEngine) -> Bool {
        guard let unit = engine.inputNode.audioUnit else { return false }
        var device = id
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        if status != noErr {
            log.warning("setInputDevice(\(id)) failed with OSStatus \(status)")
        }
        return status == noErr
    }
}
