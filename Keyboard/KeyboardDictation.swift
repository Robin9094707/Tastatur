import Combine
import UIKit

final class KeyboardDictation: ObservableObject {
    enum Phase: Equatable { case idle, starting, recording, processing }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var mode: DictationMode = .local
    private(set) var startedAt = Date()

    private struct Target: Equatable {
        let document: UUID
        let before: String?
        let after: String?
        let selected: String?

        init(_ proxy: UITextDocumentProxy) {
            document = proxy.documentIdentifier
            before = proxy.documentContextBeforeInput
            after = proxy.documentContextAfterInput
            selected = proxy.selectedText
        }
    }

    private struct Request {
        let session: UUID
        let id: UUID
        let mode: DictationMode
        let target: Target
    }

    private weak var state: KeyboardState?
    private var bridge: DictationBridge?
    private var request: Request?
    private var timer: Timer?
    private var deadline = Date.distantFuture

    deinit { timer?.invalidate() }

    func appear(in state: KeyboardState) {
        self.state = state
        mode = state.store.dictationMode
        bridge = state.hasFullAccess ? DictationBridge() : nil
    }

    func select(_ mode: DictationMode) {
        self.mode = mode
        state?.store.dictationMode = mode
    }

    func tap() {
        switch phase {
        case .idle: start()
        case .recording: stop()
        case .starting, .processing: break
        }
    }

    func cancel() {
        if let request { try? send(.cancel, for: request) }
        reset()
    }

    func fieldDidChange() {
        guard let request, let state, let proxy = state.proxy, Target(proxy) != request.target else { return }
        cancel()
        state.showToast("Textfeld oder Cursor geändert. Diktat abgebrochen.")
    }

    private func start() {
        guard let state, let proxy = state.proxy, !state.composeMode else { return }
        guard state.hasFullAccess else {
            state.showToast("Whisper benötigt „Vollen Zugriff“ für Tastatur KI.")
            return
        }
        guard let bridge else {
            state.showToast("Die App und Tastatur brauchen dieselbe App-Gruppe.")
            return
        }
        guard let status = bridge.status() else {
            state.showToast("Öffne Tastatur KI und aktiviere die Diktatsitzung.")
            return
        }
        let request = Request(session: status.session, id: UUID(), mode: mode, target: Target(proxy))
        do {
            try send(.start, for: request)
            self.request = request
            deadline = Date().addingTimeInterval(4)
            phase = .starting
            let timer = Timer(timeInterval: 0.18, repeats: true) { [weak self] _ in self?.poll() }
            RunLoop.main.add(timer, forMode: .common)
            self.timer = timer
        } catch {
            state.showToast("Diktatsitzung konnte nicht erreicht werden.")
        }
    }

    private func stop() {
        guard let request else { return }
        do {
            try send(.stop, for: request)
            phase = .processing
            deadline = Date().addingTimeInterval(120)
        } catch {
            cancel()
            state?.showToast("Diktatsitzung wurde getrennt.")
        }
    }

    private func poll() {
        guard let request, let state else { cancel(); return }
        guard let status = bridge?.status(), status.session == request.session, Date() < deadline else {
            cancel()
            state.showToast("Diktat unterbrochen. Prüfe die Sitzung in Tastatur KI.")
            return
        }
        guard status.request == request.id else { return }
        switch status.phase {
        case .recording:
            if phase == .starting {
                startedAt = Date()
                phase = .recording
                deadline = .distantFuture
            } else if phase == .recording, Date().timeIntervalSince(startedAt) >= 55 {
                stop()
            }
        case .processing, .ready:
            break
        case .finished:
            let proxy = state.proxy
            let targetMatches = proxy.map(Target.init) == request.target
            try? send(.acknowledge, for: request)
            reset()
            if let text = status.text, targetMatches, state.panel == .none, !state.composeMode {
                state.insertDictation(text, offline: request.mode == .local)
            } else {
                state.showToast("Textfeld oder Cursor geändert. Diktat abgebrochen.")
            }
        case .failed:
            try? send(.acknowledge, for: request)
            reset()
            state.showToast(status.text ?? "Diktat fehlgeschlagen.")
        }
    }

    private func send(_ action: DictationBridge.Command.Action, for request: Request) throws {
        try bridge?.send(.init(session: request.session, request: request.id, action: action, mode: request.mode))
    }

    private func reset() {
        timer?.invalidate()
        timer = nil
        request = nil
        phase = .idle
    }
}
