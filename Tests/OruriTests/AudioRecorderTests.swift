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

    func changeMicrophone(of recorder: AudioRecorder) async throws {
        NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: recorder.engine)
        try await Task.sleep(for: .milliseconds(200))
    }

    @Test func keepsRecordingInTheSameFile() async throws {
        let recorder = AudioRecorder()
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
        let recorder = AudioRecorder()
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
        let recorder = AudioRecorder()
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
        let recorder = AudioRecorder()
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
}
