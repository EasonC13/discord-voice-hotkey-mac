import CoreAudio
import Foundation
import DiscordVoiceHotkeyCore

/// HAL notifications augment polling and catch away-and-back route changes.
/// No stream is opened and no property is written by this observer.
final class CoreAudioInputObservation {
    private struct Subscription {
        let object: AudioObjectID
        var address: AudioObjectPropertyAddress
        let block: AudioObjectPropertyListenerBlock
    }
    private var system: [Subscription] = []
    private var input: [Subscription] = []
    private let changed: (Bool) -> Void
    init(changed: @escaping (Bool) -> Void) {
        self.changed = changed
        for selector in [kAudioHardwarePropertyDefaultInputDevice, kAudioHardwarePropertyDevices] {
            subscribe(object: AudioObjectID(kAudioObjectSystemObject), selector: selector,
                scope: kAudioObjectPropertyScopeGlobal, systemProperty: true)
        }
        bindInput()
    }
    private func subscribe(object: AudioObjectID, selector: AudioObjectPropertySelector,
                           scope: AudioObjectPropertyScope, systemProperty: Bool) {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope,
            mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            guard let self else { return }
            if systemProperty { self.bindInput() }
            self.changed(systemProperty || selector == kAudioDevicePropertyDeviceIsAlive)
        }
        let status = AudioObjectAddPropertyListenerBlock(object, &address, .main, block)
        guard status == noErr else {
            Diagnostics.shared.record(.microphoneMute, .failed, code: Int(status))
            return
        }
        let subscription = Subscription(object: object, address: address, block: block)
        if systemProperty { system.append(subscription) } else { input.append(subscription) }
    }
    private func remove(_ subscriptions: [Subscription]) {
        for var subscription in subscriptions {
            AudioObjectRemovePropertyListenerBlock(subscription.object, &subscription.address, .main, subscription.block)
        }
    }
    private func bindInput() {
        remove(input); input.removeAll()
        guard let device = try? CoreAudioMicrophoneBackend().defaultInput() else { return }
        subscribe(object: device.id, selector: kAudioDevicePropertyMute,
            scope: kAudioDevicePropertyScopeInput, systemProperty: false)
        subscribe(object: device.id, selector: kAudioDevicePropertyDeviceIsAlive,
            scope: kAudioObjectPropertyScopeGlobal, systemProperty: false)
    }
    deinit { remove(input); remove(system) }
}
