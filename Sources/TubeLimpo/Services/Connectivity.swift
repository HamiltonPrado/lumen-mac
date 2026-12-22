import Foundation
import Network

/// Diz quando o Mac fica sem rede e quando ela volta.
/// (Só vê a ligação do Mac: um Wi-Fi ligado mas sem Internet conta como ligado.)
@MainActor
final class Connectivity {
    private let monitor = NWPathMonitor()
    private var pending: Task<Void, Never>?
    private var offline = false
    private let onChange: (Bool) -> Void

    /// - Parameter onChange: recebe `true` sem rede e `false` quando ela volta
    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
        monitor.pathUpdateHandler = { [weak self] path in
            let lost = path.status != .satisfied
            Task { @MainActor in self?.update(lost: lost) }
        }
        monitor.start(queue: .global(qos: .utility))
    }

    func update(lost: Bool) {
        pending?.cancel(); pending = nil
        guard lost != offline else { return }
        // trocar de Wi-Fi ou acordar o Mac corta a rede por um instante: só avisa se durar
        pending = Task { [weak self] in
            try? await Task.sleep(for: .seconds(lost ? 1.5 : 0.5))
            guard let self, !Task.isCancelled else { return }
            self.offline = lost
            self.onChange(lost)
        }
    }
}
