import AppKit
import Foundation
import Testing
@testable import Oruri

/// Regressões do atalho de ditado ("segurar para falar" não pode cortar enquanto o botão ainda está pressionado).
@MainActor @Suite struct HotkeyMonitorTests {
    final class Harness {
        let monitor = HotkeyMonitor()
        var currentTime = Date(timeIntervalSinceReferenceDate: 1_000)
        var recording = false
        var starts = 0
        var stops = 0
        var cancels = 0

        init(triggers: [String] = ["Fn"], releaseDebounce: TimeInterval = 0.04) {
            monitor.triggers = triggers
            monitor.releaseDebounce = releaseDebounce
            monitor.now = { [unowned self] in self.currentTime }
            monitor.isRecording = { [unowned self] in self.recording }
            monitor.onStart = { [unowned self] in self.starts += 1; self.recording = true }
            monitor.onStop = { [unowned self] in self.stops += 1; self.recording = false }
            monitor.onCancel = { [unowned self] in self.cancels += 1; self.recording = false }
        }

        func advance(_ seconds: TimeInterval) { currentTime = currentTime.addingTimeInterval(seconds) }
    }

    /// Queda momentânea da flag do Fn durante um hold longo não pode parar a gravação.
    @Test func transientFnDropDoesNotStopHoldRecording() async throws {
        let h = Harness(triggers: ["Fn"], releaseDebounce: 0.5)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.recording && h.starts == 1)

        h.advance(1.5)
        // Queda momentânea seguida da volta da tecla Fn dentro da janela de debounce.
        // Sem pausa entre as duas: handleFlags é síncrono, e uma pausa real poderia passar do debounce em CI lento.
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        // Espera passar o tempo do debounce para confirmar que o cancelamento do timer funcionou.
        try await Task.sleep(for: .milliseconds(600))
        #expect(h.recording && h.stops == 0 && h.cancels == 0)

        // Soltar de verdade encerra após o debounce.
        h.monitor.releaseDebounce = 0.03
        h.advance(0.5)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        for _ in 0..<200 where h.recording { try await Task.sleep(for: .milliseconds(10)) }
        #expect(!h.recording && h.stops == 1 && h.cancels == 0)
    }

    /// Atalho composto só de modificadoras (⌃⇧) não pode parar se outra modificadora entrar no meio.
    @Test func modifierOnlyComboSurvivesExtraModifier() async throws {
        let combo = ComboShortcut(modifiers: [.control, .shift], keyCode: nil, label: "⌃⇧")
        let h = Harness(triggers: [combo.encoded], releaseDebounce: 0.0)
        h.monitor.handleFlags(keyCode: 56, modifierFlags: [.control, .shift])
        #expect(h.recording && h.starts == 1)

        h.advance(1.0)
        // Outra modificadora (⌘ ou .function) aparece enquanto ⌃⇧ continuam seguradas.
        h.monitor.handleFlags(keyCode: 55, modifierFlags: [.control, .shift, .command])
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [.control, .shift, .function])
        #expect(h.recording && h.stops == 0)

        // Soltar uma das teclas do combo (⇧) encerra normalmente.
        h.monitor.handleFlags(keyCode: 56, modifierFlags: [.control])
        #expect(!h.recording && h.stops == 1)
    }

    /// Duplo toque rápido no Fn (mesmo com intervalo menor que o debounce) continua travando o modo mãos-livres.
    @Test func fastDoubleTapStillLocksHandsFree() async throws {
        let h = Harness(triggers: ["Fn"], releaseDebounce: 0.06)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(0.08)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        // Segundo toque 30 ms depois (< releaseDebounce).
        h.advance(0.03)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(0.08)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        try await Task.sleep(for: .milliseconds(100))
        #expect(h.recording && h.stops == 0 && h.cancels == 0)

        // Novo toque encerra o mãos-livres.
        h.advance(2.0)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(!h.recording && h.stops == 1)
    }

    /// Evento duplicado de `isDown == true` durante o hold não pode zerar `pressedAt` e cancelar o ditado ao soltar.
    @Test func duplicatePressedDoesNotCancelLongHold() {
        let h = Harness(triggers: ["Command"], releaseDebounce: 0.0)
        h.monitor.handleFlags(keyCode: 55, modifierFlags: .command)
        h.advance(1.2)
        // Outro lado do Command ou evento repetido com .command ainda ativo.
        h.monitor.handleFlags(keyCode: 54, modifierFlags: .command)
        h.advance(0.1)
        h.monitor.handleFlags(keyCode: 55, modifierFlags: [])
        #expect(!h.recording && h.stops == 1 && h.cancels == 0)
    }

    /// Em atalho com tecla (⌃⇧D), auto-repeat depois de relaxar a modificadora não pode cancelar o ditado.
    @Test func comboKeyRepeatAfterModifierRelaxDoesNotCancel() {
        let combo = ComboShortcut(modifiers: [.control, .shift], keyCode: 2, label: "⌃⇧D")
        let h = Harness(triggers: [combo.encoded], releaseDebounce: 0.0)
        h.monitor.handleKey(type: .keyDown, keyCode: 2, modifierFlags: [.control, .shift], isARepeat: false)
        #expect(h.recording && h.starts == 1)

        h.advance(0.8)
        // Modificadora relaxada, mas D continua pressionada e o macOS envia key-repeat.
        h.monitor.handleKey(type: .keyDown, keyCode: 2, modifierFlags: [], isARepeat: true)
        h.advance(0.2)
        h.monitor.handleKey(type: .keyUp, keyCode: 2, modifierFlags: [], isARepeat: false)
        #expect(!h.recording && h.stops == 1 && h.cancels == 0)
    }

    /// Timer de descarte de um toque curto não pode cancelar uma gravação nova iniciada logo depois.
    @Test func shortTapTimerIsCancelledByNewRecording() async throws {
        let caps = ComboShortcut(modifiers: [], keyCode: ComboShortcut.capsLockKeyCode, label: "⇪ Caps Lock")
        let h = Harness(triggers: ["Fn", caps.encoded], releaseDebounce: 0.0)
        // Toque curto em Fn agenda cancelamento em 0,45 s.
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(0.08)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        // Gravação anterior para e uma nova começa via Caps Lock dentro dos 0,45 s.
        h.recording = false
        h.monitor.handleFlags(keyCode: ComboShortcut.capsLockKeyCode, modifierFlags: [])
        #expect(h.recording)

        try await Task.sleep(for: .milliseconds(550))
        #expect(h.recording && h.cancels == 0)
    }

    /// Soltar perdido: o próximo aperto reinicia o estado e volta a iniciar o ditado.
    @Test func lostReleaseRecoversOnNextPress() {
        let h = Harness(triggers: ["Fn"])
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.starts == 1)
        h.recording = false // a gravação caiu e o evento de soltar nunca chegou
        h.advance(2)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.starts == 2)
    }

    /// Gravação ativa e soltar perdido: abaixo de `maxHold` o evento duplicado é ignorado, sem reiniciar nem cancelar.
    @Test func duplicatePressBelowMaxHoldWhileRecordingIsIgnored() {
        let h = Harness(triggers: ["Fn"], releaseDebounce: 0)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(301) // passou do antigo teto de 300 s, ainda abaixo do novo
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.starts == 1 && h.stops == 0 && h.cancels == 0 && h.recording)
        h.advance(0.1)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: []) // soltar tardio é um hold longo: encerra
        #expect(h.stops == 1 && h.cancels == 0)
    }

    /// Passou de `maxHold` com gravação ativa e soltar perdido: o próximo aperto encerra (nunca cancela) e o seguinte começa outro ditado.
    @Test func pressAfterMaxHoldWhileRecordingStopsInsteadOfCancelling() async throws {
        let h = Harness(triggers: ["Fn"], releaseDebounce: 0)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(h.monitor.maxHold + 1)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.stops == 1 && h.cancels == 0 && !h.recording)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: []) // soltar do aperto que encerrou: sem efeito
        h.advance(0.1)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        #expect(h.starts == 2 && h.recording)
        try await Task.sleep(for: .milliseconds(550)) // nenhum descarte pendente pode derrubar a gravação nova
        #expect(h.cancels == 0 && h.recording)
    }

    /// Evento duplicado durante um hold normal continua ignorado (pressedAt não muda).
    @Test func duplicatePressDuringHoldIsIgnored() {
        let h = Harness(triggers: ["Fn"], releaseDebounce: 0)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(1)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: .function)
        h.advance(0.5)
        h.monitor.handleFlags(keyCode: 63, modifierFlags: [])
        #expect(h.starts == 1 && h.stops == 1 && h.cancels == 0) // soltar após 1,5 s é hold, não toque
    }

    /// Combo só de modificadoras preso (soltar perdido) é reiniciado no próximo aperto.
    @Test func staleModifierComboRecovers() {
        let combo = ComboShortcut(modifiers: [.control, .shift], keyCode: nil, label: "⌃⇧")
        let h = Harness(triggers: [combo.encoded], releaseDebounce: 0.0)
        h.monitor.handleFlags(keyCode: 59, modifierFlags: [.control, .shift])
        #expect(h.starts == 1)
        h.recording = false
        h.advance(2)
        h.monitor.handleFlags(keyCode: 59, modifierFlags: [.control, .shift])
        #expect(h.starts == 2)
    }

    /// Soltar perdido sem gravação, e o aperto seguinte chega em dois eventos (⌃ e depois ⌃⇧) dentro do debounce: ainda começa.
    @Test func staleModifierComboRecoversWithTwoStepPress() {
        let combo = ComboShortcut(modifiers: [.control, .shift], keyCode: nil, label: "⌃⇧")
        let h = Harness(triggers: [combo.encoded], releaseDebounce: 0.06)
        h.monitor.handleFlags(keyCode: 59, modifierFlags: [.control, .shift])
        #expect(h.starts == 1)
        h.recording = false
        h.advance(2)
        h.monitor.handleFlags(keyCode: 59, modifierFlags: [.control])
        h.monitor.handleFlags(keyCode: 59, modifierFlags: [.control, .shift])
        #expect(h.starts == 2)
    }
}
