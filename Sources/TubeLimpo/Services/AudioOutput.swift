import CoreAudio
import Foundation

/// Avisa quando os auscultadores (ou uma coluna Bluetooth ou USB) se desligam e o som ia passar para as colunas do Mac.
/// Mudar a saída de som de propósito não conta: aí o aparelho antigo continua ligado.
@MainActor
final class AudioOutput {
    struct Device: Equatable {
        var id: AudioDeviceID
        var transport: UInt32
        /// Entrada de auscultadores: nos Macs Intel é o mesmo aparelho das colunas, só muda isto
        var source: UInt32

        static let jack: UInt32 = 0x6864_706E   // 'hdpn'
        var isPersonal: Bool {
            [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeUSB].contains(transport)
                || transport == kAudioDeviceTransportTypeBuiltIn && source == Self.jack
        }
    }

    /// O som saiu de um aparelho pessoal porque ele deixou de existir (ou porque se tirou o cabo)
    nonisolated static func unplugged(from old: Device, to new: Device?, oldAlive: Bool) -> Bool {
        guard old.isPersonal else { return false }
        if let new, new.id == old.id { return old.source == Device.jack && new.source != Device.jack }
        return !oldAlive
    }

    private let onUnplug: () -> Void
    private var last: Device?
    private var watched: AudioDeviceID?
    private lazy var changed: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
        MainActor.assumeIsolated { self?.check() }
    }

    init(onUnplug: @escaping () -> Void) {
        self.onUnplug = onUnplug
        last = Self.current()
        var a = Self.address(kAudioHardwarePropertyDefaultOutputDevice)
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &a, .main, changed)
        watchJack()
    }

    private func check() {
        let new = Self.current()
        guard let old = last, new != old else { return }
        last = new
        watchJack()
        if Self.unplugged(from: old, to: new, oldAlive: Self.alive(old.id)) { onUnplug(); return }
        guard old.isPersonal, new?.id != old.id else { return }
        // o macOS às vezes muda a saída um instante antes de dar o aparelho por desligado
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            guard let self, self.last?.id != old.id, !Self.alive(old.id) else { return }
            self.onUnplug()
        }
    }

    private func watchJack() {
        guard watched != last?.id else { return }
        var a = Self.address(kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput)
        if let watched { AudioObjectRemovePropertyListenerBlock(watched, &a, .main, changed) }
        watched = last?.id
        if let watched, AudioObjectHasProperty(watched, &a) { AudioObjectAddPropertyListenerBlock(watched, &a, .main, changed) }
    }

    // MARK: Ler do sistema

    static func current() -> Device? {
        guard let id = read(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice), id != kAudioObjectUnknown else { return nil }
        return Device(id: id, transport: read(id, kAudioDevicePropertyTransportType) ?? 0,
                      source: read(id, kAudioDevicePropertyDataSource, kAudioDevicePropertyScopeOutput) ?? 0)
    }

    private static func alive(_ id: AudioDeviceID) -> Bool { read(id, kAudioDevicePropertyDeviceIsAlive) == 1 }

    private static func address(_ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: s, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func read(_ id: AudioObjectID, _ s: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var a = address(s, scope), v: UInt32 = 0, size = UInt32(MemoryLayout<UInt32>.size)
        return AudioObjectGetPropertyData(id, &a, 0, nil, &size, &v) == noErr ? v : nil
    }
}
