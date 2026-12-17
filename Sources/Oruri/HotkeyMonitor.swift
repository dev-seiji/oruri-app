import AppKit

/// Observa a tecla de ditado em qualquer app.
/// - Segurar: grava enquanto a tecla estiver pressionada (Hold to record).
/// - Dois toques rápidos: trava a gravação ligada; outro toque para (Hands-free).
/// Monitores globais de teclado exigem a permissão de Acessibilidade.
final class HotkeyMonitor {
    /// Teclas simples: nome mostrado em Settings → teclas físicas (esquerda/direita).
    /// "Command" sozinho vale para os dois lados; "Left Command"/"Right Command" para um lado só.
    static let simpleKeys: [(name: String, left: UInt16?, right: UInt16?)] = [
        ("Fn", nil, nil), ("Command", 55, 54), ("Option", 58, 61), ("Control", 59, 62), ("Shift", 56, 60),
    ]

    /// Nome salvo → códigos de tecla. Inclui os nomes antigos ("Right ⌘"…) para não quebrar atalhos salvos.
    static let keyCodesByName: [String: Set<UInt16>] = {
        var map: [String: Set<UInt16>] = ["Fn": [63]]
        for key in simpleKeys {
            guard let left = key.left, let right = key.right else { continue }
            map[key.name] = [left, right]
            map["Left \(key.name)"] = [left]
            map["Right \(key.name)"] = [right]
        }
        let legacy: [String: Set<UInt16>] = ["Right ⌘": [54], "Left ⌘": [55], "Right ⌥": [61], "Left ⌥": [58],
                                              "Right ⌃": [62], "Left ⌃": [59], "Right ⇧": [60]]
        return map.merging(legacy) { current, _ in current }
    }()

    var triggers: [String] = ["Fn"]
    var holdToRecord = true
    var handsFree = true

    var onStart: () -> Void = {}
    var onStop: () -> Void = {}
    var onCancel: () -> Void = {}
    var isRecording: () -> Bool = { false }

    private var monitors: [Any] = []
    private var pressedAt: Date?
    private var lastTapAt: Date?
    private var locked = false
    /// Uma tecla pressionada junto com o gatilho (ex.: fn+F5) cancela o gesto.
    private var otherKeyDuringPress = false
    private var pendingRelease: DispatchWorkItem?
    private var pendingTapCancel: DispatchWorkItem?

    /// Pequena tolerância para quedas momentâneas da flag (ex.: tecla Fn/Globe no macOS) durante "segurar para falar".
    var releaseDebounce: TimeInterval = 0.06
    /// Relógio injetável para testes determinísticos.
    var now: () -> Date = Date.init

    private static let tapThreshold: TimeInterval = 0.3   // abaixo disso é um "toque", não "segurar"
    private static let doubleTapWindow: TimeInterval = 0.45
    /// Sem gravação, um "pressionado" com mais que isso perdeu o evento de soltar; com gravação, o teto é `maxHold`.
    var staleAfterIdle: TimeInterval = 1.5
    /// Bem acima do limite de 5 min de gravação longa do DictationController, para um ditado longo nunca cair aqui.
    var maxHold: TimeInterval = 3600

    /// O soltar se perdeu (Secure Input, troca de app, suspensão)? Só vale se não há debounce de soltar em curso.
    private var pressIsStale: Bool {
        guard let pressedAt, pendingRelease == nil else { return false }
        let held = now().timeIntervalSince(pressedAt)
        return held > maxHold || (held > staleAfterIdle && !isRecording())
    }

    func start() {
        stop()
        let flags: NSEvent.EventTypeMask = [.flagsChanged]
        let keys: NSEvent.EventTypeMask = [.keyDown, .keyUp]
        if let m = NSEvent.addGlobalMonitorForEvents(matching: flags, handler: { [weak self] in self?.handleFlags($0) }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: keys, handler: { [weak self] in self?.handleKey($0) }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: flags, handler: { [weak self] in self?.handleFlags($0); return $0 }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: keys, handler: { [weak self] event in
            guard let self else { return event }
            return self.handleKey(event) ? nil : event
        }) { monitors.append(m) }
    }

    func stop() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors.removeAll()
        pendingRelease?.cancel()
        pendingRelease = nil
        pendingTapCancel?.cancel()
        pendingTapCancel = nil
        activeModifierCombo = nil
        activeComboKey = nil
        pressedAt = nil
    }

    private var triggerKeyCodes: Set<UInt16> {
        triggers.reduce(into: Set<UInt16>()) { $0.formUnion(Self.keyCodesByName[$1] ?? []) }
    }

    private func isDown(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) -> Bool {
        switch keyCode {
        case 63: modifierFlags.contains(.function)
        case 54, 55: modifierFlags.contains(.command)
        case 58, 61: modifierFlags.contains(.option)
        case 59, 62: modifierFlags.contains(.control)
        case 56, 60: modifierFlags.contains(.shift)
        default: false
        }
    }

    /// Atalhos compostos salvos em `triggers` ("combo|…").
    private var combos: [ComboShortcut] { triggers.compactMap(ComboShortcut.init(encoded:)) }
    /// Atalho composto em andamento: só modificadoras, ou o keyCode da tecla segurada.
    private var activeModifierCombo: ComboShortcut?
    private var activeComboKey: UInt16?
    /// Último toque no Caps Lock (para aceitar "Caps Lock e depois Shift").
    private var lastCapsAt: Date?

    private func toggleFromCaps() {
        lastCapsAt = nil
        pendingTapCancel?.cancel()
        pendingTapCancel = nil
        if isRecording() { onStop() } else { onStart() }
    }

    private func handleFlags(_ event: NSEvent) {
        handleFlags(keyCode: event.keyCode, modifierFlags: event.modifierFlags)
    }

    func handleFlags(keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags) {
        let flags = modifierFlags.intersection(ComboShortcut.relevantFlags)
        // Caps Lock (sozinho ou com modificadoras, em qualquer ordem): cada toque liga ou desliga a gravação.
        let capsCombos = combos.filter { $0.keyCode == ComboShortcut.capsLockKeyCode }
        if keyCode == ComboShortcut.capsLockKeyCode {
            lastCapsAt = now()
            if capsCombos.contains(where: { $0.modifiers == flags }) { toggleFromCaps() }
            return
        }
        if let last = lastCapsAt, now().timeIntervalSince(last) < 1.0,
           capsCombos.contains(where: { $0.modifiers == flags && !flags.isEmpty }) {
            toggleFromCaps()
            return
        }
        // Atalho composto só de modificadoras (ex.: ⌃⇧): começa quando todas estão juntas, só termina ao soltar uma delas
        // (uma modificadora extra durante o gesto não derruba a gravação).
        if activeModifierCombo != nil, flags.isSuperset(of: activeModifierCombo!.modifiers), pressIsStale {
            // Soltar perdido: com gravação ativa o aperto encerra o ditado; sem gravação, vira um novo aperto.
            if isRecording() { stopAfterLostRelease(); return }
            activeModifierCombo = nil
            pressedAt = nil
        }
        if let active = activeModifierCombo {
            if !flags.isSuperset(of: active.modifiers) {
                activeModifierCombo = nil
                scheduleModifierRelease()
            } else {
                pendingRelease?.cancel()
                pendingRelease = nil
            }
            return
        }
        if let combo = combos.first(where: { $0.keyCode == nil && flags == $0.modifiers }) {
            activeModifierCombo = combo
            pressed()
            return
        }
        guard triggerKeyCodes.contains(keyCode) else { return }
        if isDown(keyCode: keyCode, modifierFlags: modifierFlags) { pressed() } else { scheduleModifierRelease() }
    }

    /// Esc cancela; qualquer outra tecla durante o gesto o invalida. Devolve true se consumiu a tecla.
    @discardableResult
    private func handleKey(_ event: NSEvent) -> Bool {
        handleKey(type: event.type, keyCode: event.keyCode, modifierFlags: event.modifierFlags, isARepeat: event.isARepeat)
    }

    @discardableResult
    func handleKey(type: NSEvent.EventType, keyCode: UInt16, modifierFlags: NSEvent.ModifierFlags, isARepeat: Bool) -> Bool {
        // Atalho composto com tecla (ex.: ⌃⇧D): apertar começa, soltar a tecla termina.
        if type == .keyUp {
            if keyCode == activeComboKey {
                activeComboKey = nil
                released()
                return true
            }
            return false
        }
        // Auto-repeat da própria tecla segurada num combo (mesmo se a pessoa relaxar uma modificadora no meio).
        if keyCode == activeComboKey, isARepeat { return true }
        let flags = modifierFlags.intersection(ComboShortcut.relevantFlags)
        if combos.contains(where: { $0.keyCode == keyCode && $0.modifiers == flags }) {
            if !isARepeat {
                activeComboKey = keyCode
                pressed()
            }
            return true
        }
        if keyCode == 53, isRecording() { // Esc
            pendingRelease?.cancel()
            pendingRelease = nil
            pendingTapCancel?.cancel()
            pendingTapCancel = nil
            locked = false
            pressedAt = nil
            activeModifierCombo = nil
            activeComboKey = nil
            onCancel()
            return true
        }
        if pressedAt != nil { otherKeyDuringPress = true }
        return false
    }

    /// Durante "segurar para falar" (≥ tapThreshold), espera uma fração de segundo antes de encerrar:
    /// se a tecla voltar logo em seguida (queda momentânea do Fn no macOS), a gravação segue sem cortar.
    private func scheduleModifierRelease() {
        guard let pressedAt else { return }
        let held = now().timeIntervalSince(pressedAt)
        // O debounce só protege uma gravação em curso (queda momentânea do Fn); sem gravação, soltar é imediato.
        if held < Self.tapThreshold || releaseDebounce <= 0 || !isRecording() {
            released()
            return
        }
        pendingRelease?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.pendingRelease = nil
            self.released()
        }
        pendingRelease = item
        DispatchQueue.main.asyncAfter(deadline: .now() + releaseDebounce, execute: item)
    }

    /// O soltar se perdeu com gravação ativa: o aperto novo encerra (transcreve), nunca reinicia um hold que poderia cancelar.
    private func stopAfterLostRelease() {
        pendingRelease?.cancel()
        pendingRelease = nil
        pendingTapCancel?.cancel()
        pendingTapCancel = nil
        pressedAt = nil
        activeModifierCombo = nil
        activeComboKey = nil
        locked = false
        onStop()
    }

    private func pressed() {
        let stale = pressIsStale
        if stale && isRecording() { stopAfterLostRelease(); return }
        pendingRelease?.cancel()
        pendingRelease = nil
        pendingTapCancel?.cancel()
        pendingTapCancel = nil
        // Evento duplicado enquanto a tecla já está pressionada não pode sobrescrever `pressedAt`
        // (senão soltar logo depois pareceria um toque curto e cancelaria o ditado).
        // Se o soltar se perdeu (`stale`), o estado é descartado e este é um aperto novo.
        guard pressedAt == nil || stale else { return }
        otherKeyDuringPress = false
        pressedAt = now()
        // A gravação mãos-livres pode ter parado sozinha (microfone caiu): este toque já começa outra.
        if !isRecording() { locked = false }
        if locked {
            // Modo mãos-livres ligado: um toque encerra.
            locked = false
            onStop()
            pressedAt = nil
            return
        }
        if holdToRecord && !isRecording() { onStart() }
    }

    private func released() {
        pendingRelease?.cancel()
        pendingRelease = nil
        guard let pressedAt else { return }
        self.pressedAt = nil
        let held = now().timeIntervalSince(pressedAt)

        if otherKeyDuringPress {
            // Era um atalho do sistema (fn+tecla), não ditado.
            if isRecording() && !locked { onCancel() }
            return
        }

        if held < Self.tapThreshold {
            if handsFree, let last = lastTapAt, now().timeIntervalSince(last) < Self.doubleTapWindow {
                // Segundo toque: trava a gravação ligada.
                lastTapAt = nil
                locked = true
                if !isRecording() { onStart() }
                return
            }
            lastTapAt = now()
            // Toque curto e solto: descarta (provavelmente foi sem querer), a menos que vire duplo toque.
            if holdToRecord && isRecording() {
                pendingTapCancel?.cancel()
                let item = DispatchWorkItem { [weak self] in
                    guard let self else { return }
                    self.pendingTapCancel = nil
                    guard !self.locked, self.pressedAt == nil, self.isRecording() else { return }
                    self.onCancel()
                }
                pendingTapCancel = item
                DispatchQueue.main.asyncAfter(deadline: .now() + Self.doubleTapWindow, execute: item)
            }
            return
        }

        if holdToRecord && isRecording() { onStop() }
    }
}
