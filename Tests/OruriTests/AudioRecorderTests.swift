import AVFoundation
import Testing
@testable import Oruri

/// Troca de microfone no meio da gravação, simulada com o aviso do sistema e áudio de mentira.
@MainActor @Suite struct AudioRecorderTests {
    /// Um segundo de áudio no formato de um microfone.
    func second(at rate: Double) throws -> AVAudioPCMBuffer {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(rate)))
        buffer.frameLength = buffer.frameCapacity
        return buffer
    }

    func makeRecorder() -> AudioRecorder {
        let recorder = AudioRecorder()
        recorder.recordingsDirectory = FileManager.default.temporaryDirectory
        return recorder
    }

    func changeMicrophone(of recorder: AudioRecorder) async throws {
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: recorder.engine)
        try await Task.sleep(for: .milliseconds(200))
    }

    @Test func keepsRecordingInTheSameFile() async throws {
        let recorder = makeRecorder()
        var connections = 0
        recorder.connectInput = { _ in connections += 1 }
        recorder.disconnectInput = {}
        try recorder.start(deviceUID: nil)
        let url = recorder.url
        recorder.process(try second(at: 48_000))
        try await changeMicrophone(of: recorder)
        recorder.process(try second(at: 24_000))

        let result = try #require(recorder.stop())
        defer { try? FileManager.default.removeItem(at: result.url) }
        #expect(connections == 2 && result.url == url)
        let file = try AVAudioFile(forReading: result.url)
        #expect(abs(Double(file.length) / 16_000 - 2) < 0.1)
    }

    /// Um segundo aviso enquanto uma tentativa está agendada não pode deixar duas religações correndo.
    @Test func olderRetryDoesNothingAfterANewerChange() async throws {
        let recorder = makeRecorder()
        var connections = 0
        recorder.connectInput = { _ in
            connections += 1
            if connections == 2 { throw AudioRecorder.RecorderError.noInputDevice }
        }
        recorder.disconnectInput = {}
        recorder.reconnectDelay = 3 // folga para o Mac lento do CI: a segunda troca tem que chegar antes
        try recorder.start(deviceUID: nil)
        try await changeMicrophone(of: recorder) // falha e agenda outra tentativa
        try await changeMicrophone(of: recorder) // esta dá certo
        try await Task.sleep(for: .seconds(3.5))
        #expect(connections == 3)
        let result = try #require(recorder.stop())
        try? FileManager.default.removeItem(at: result.url)
    }

    @Test func givesUpOnAMicrophoneThatKeepsChanging() async throws {
        let recorder = makeRecorder()
        var warned = false
        recorder.connectInput = { _ in }
        recorder.disconnectInput = {}
        recorder.onInterrupted = { warned = true }
        try recorder.start(deviceUID: nil)
        for _ in 1...10 { try await changeMicrophone(of: recorder) }
        #expect(!warned)
        try await changeMicrophone(of: recorder)
        #expect(warned)
        let result = try #require(recorder.stop())
        try? FileManager.default.removeItem(at: result.url)
    }

    @Test func warnsWhenItCannotReconnect() async throws {
        let recorder = makeRecorder()
        var connections = 0
        var warned = false
        recorder.connectInput = { _ in
            connections += 1
            if connections > 1 { throw AudioRecorder.RecorderError.noInputDevice }
        }
        recorder.disconnectInput = {}
        recorder.reconnectDelay = 0.01
        recorder.onInterrupted = { warned = true }
        try recorder.start(deviceUID: nil)
        recorder.process(try second(at: 48_000))
        try await changeMicrophone(of: recorder)
        // No Mac lento do CI as novas tentativas podem passar dos 200 ms: espera o aviso, até 5 s.
        for _ in 0..<500 where !warned { try await Task.sleep(for: .milliseconds(10)) }

        #expect(warned && connections == 5)
        // O começo não se perde.
        let result = try #require(recorder.stop())
        defer { try? FileManager.default.removeItem(at: result.url) }
        #expect(try AVAudioFile(forReading: result.url).length > 15_000)
    }

    /// Cada gravação precisa de um motor novo para não herdar formato/dispositivo velho de uma anterior.
    @Test func startsWithAFreshEngineEachTime() throws {
        let recorder = makeRecorder()
        recorder.connectInput = { _ in }
        recorder.disconnectInput = {}
        try recorder.start(deviceUID: nil)
        let firstEngine = recorder.engine
        if let first = recorder.stop() { try? FileManager.default.removeItem(at: first.url) }
        try recorder.start(deviceUID: nil)
        let secondEngine = recorder.engine
        if let second = recorder.stop() { try? FileManager.default.removeItem(at: second.url) }
        #expect(firstEngine !== secondEngine)
    }

    /// Aviso disparado pelo próprio `setInputDevice` durante a conexão não pode gerar loop de religação.
    @Test func ignoresConfigChangeFiredDuringConnect() async throws {
        let recorder = makeRecorder()
        var connections = 0
        recorder.connectInput = { [unowned recorder] _ in
            connections += 1
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: recorder.engine)
        }
        recorder.disconnectInput = {}
        try recorder.start(deviceUID: nil)
        try await Task.sleep(for: .milliseconds(150))
        #expect(connections == 1)
        if let result = recorder.stop() { try? FileManager.default.removeItem(at: result.url) }
    }

    /// No macOS o tap pode parar de entregar áudio sem disparar nenhum aviso: o vigia precisa religar no mesmo arquivo.
    @Test func stallWatchdogReconnectsWhenBuffersStop() async throws {
        let recorder = makeRecorder()
        var connections = 0
        recorder.connectInput = { _ in connections += 1 }
        recorder.disconnectInput = {}
        recorder.stallTimeout = 0.08
        try recorder.start(deviceUID: nil)
        let url = recorder.url
        recorder.process(try second(at: 48_000))
        // Simula o tap parando de entregar buffers sem nenhuma notificação do sistema.
        for _ in 0..<100 where connections < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(connections == 2)
        recorder.process(try second(at: 24_000))
        let result = try #require(recorder.stop())
        defer { try? FileManager.default.removeItem(at: result.url) }
        #expect(result.url == url)
        let file = try AVAudioFile(forReading: result.url)
        #expect(abs(Double(file.length) / 16_000 - 2) < 0.1)
    }

    /// AirPods demoram para entregar o 1º buffer: antes de `firstBufferTimeout` o vigia não pode religar.
    @Test func watchdogWaitsLongerBeforeFirstBuffer() async throws {
        let recorder = makeRecorder()
        var connections = 0
        recorder.connectInput = { _ in connections += 1 }
        recorder.disconnectInput = {}
        recorder.engineIsRunning = { true }
        recorder.stallTimeout = 0.05
        recorder.firstBufferTimeout = 1.0
        let startedAt = Date()
        try recorder.start(deviceUID: nil)
        try await Task.sleep(for: .milliseconds(250)) // já passou de stallTimeout, ainda não de firstBufferTimeout
        // Em CI lento o sleep pode passar do limite: só cobra "sem religar" se o limite ainda não venceu de fato.
        if Date().timeIntervalSince(startedAt) < recorder.firstBufferTimeout { #expect(connections == 1) }
        for _ in 0..<300 where connections < 2 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(connections == 2)
        if let result = recorder.stop() { try? FileManager.default.removeItem(at: result.url) }
    }

    /// Se um microfone específico desconectar no meio do ditado, cai para o padrão do sistema em vez de encerrar.
    @Test func fallsBackToSystemDefaultWhenSelectedMicFails() async throws {
        let recorder = makeRecorder()
        var requestedUIDs: [String?] = []
        var warned = false
        recorder.connectInput = { uid in
            requestedUIDs.append(uid)
            if requestedUIDs.count > 1, uid != nil { throw AudioRecorder.RecorderError.noInputDevice }
        }
        recorder.disconnectInput = {}
        recorder.reconnectDelay = 0.01
        recorder.onInterrupted = { warned = true }
        try recorder.start(deviceUID: "usb-mic-1")
        try await changeMicrophone(of: recorder)
        for _ in 0..<100 where requestedUIDs.last ?? "pending" != nil {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!warned)
        #expect(requestedUIDs == ["usb-mic-1", nil]) // UID que não existe no sistema: vai direto para o padrão, sem esperar
        #expect(recorder.deviceUID == nil) // depois da queda, o gravador passa a seguir o padrão do sistema
        if let result = recorder.stop() { try? FileManager.default.removeItem(at: result.url) }
    }

    /// Ao cair para o microfone do sistema, avisa exatamente uma vez, mesmo com várias trocas na mesma gravação.
    @Test func fallbackToDefaultIsReportedOnce() async throws {
        let recorder = makeRecorder()
        recorder.connectInput = { _ in }
        recorder.disconnectInput = {}
        recorder.reconnectDelay = 0.01
        var fallbacks = 0
        recorder.onFellBackToDefault = { fallbacks += 1 }
        try recorder.start(deviceUID: "usb-mic-1")
        try await changeMicrophone(of: recorder)
        try await changeMicrophone(of: recorder)
        #expect(fallbacks == 1)
        if let result = recorder.stop() { try? FileManager.default.removeItem(at: result.url) }
    }

    /// O aviso de "usando o microfone do sistema" só sai se o padrão realmente iniciou (UID inexistente força o caminho de queda).
    @Test func fallbackNoticeWaitsForTheDefaultMicToStart() async throws {
        let recorder = makeRecorder()
        recorder.disconnectInput = {}
        recorder.stallTimeout = 0
        var fallbacks = 0
        recorder.onFellBackToDefault = { fallbacks += 1 }
        recorder.startEngine = { throw AudioRecorder.RecorderError.noInputDevice }
        #expect(throws: (any Error).self) { try recorder.start(deviceUID: "oruri-test-missing-mic") }
        try await Task.sleep(for: .milliseconds(50))
        #expect(fallbacks == 0)

        recorder.startEngine = {}
        try recorder.start(deviceUID: "oruri-test-missing-mic")
        for _ in 0..<300 where fallbacks == 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(fallbacks == 1)
        if let result = recorder.stop() { try? FileManager.default.removeItem(at: result.url) }
    }
}
