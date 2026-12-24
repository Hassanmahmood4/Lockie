import AudioToolbox
import CoreAudio
import Observation

@MainActor
protocol VolumeServicing: AnyObject, Observable {
    /// The Mac's volume, 0 to 1, and 0 while muted. Nil when the output has
    /// no volume of its own, as with some HDMI displays.
    var volume: Double? { get }

    func setVolume(_ volume: Double)
    /// Follows the volume while a view is showing. Calls nest.
    func beginObserving()
    func endObserving()
}

/// The volume of the Mac's current sound output, the one the keyboard's
/// volume keys change. Core Audio reports changes, so nothing polls.
@MainActor
@Observable
final class VolumeService: VolumeServicing {
    private(set) var volume: Double?

    @ObservationIgnored private var observers = 0
    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)

    private static let system = AudioObjectID(kAudioObjectSystemObject)
    private static var outputAddress: AudioObjectPropertyAddress {
        address(kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioObjectPropertyScopeGlobal)
    }
    private static var volumeAddress: AudioObjectPropertyAddress {
        address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope: kAudioDevicePropertyScopeOutput)
    }
    private static var muteAddress: AudioObjectPropertyAddress {
        address(kAudioDevicePropertyMute, scope: kAudioDevicePropertyScopeOutput)
    }

    func beginObserving() {
        observers += 1
        guard observers == 1 else { return }
        listen(to: Self.outputAddress, on: Self.system)
        refresh()
    }

    func endObserving() {
        guard observers > 0 else { return }
        observers -= 1
        guard observers == 0 else { return }
        stopListening(to: Self.outputAddress, on: Self.system)
        follow(AudioObjectID(kAudioObjectUnknown))
    }

    func setVolume(_ volume: Double) {
        guard device != kAudioObjectUnknown else { return }
        let target = Float32(min(max(volume, 0), 1))
        // Turning the volume up also ends mute, as the volume keys do.
        if target > 0, read(UInt32.self, Self.muteAddress, on: device) == 1 {
            write(UInt32(0), to: Self.muteAddress, on: device)
        }
        write(target, to: Self.volumeAddress, on: device)
        refresh()
    }

    /// Reads the output and its volume again. Also called by Core Audio.
    fileprivate func refresh() {
        guard observers > 0 else { return }
        follow(read(AudioObjectID.self, Self.outputAddress, on: Self.system) ?? AudioObjectID(kAudioObjectUnknown))
        let muted = read(UInt32.self, Self.muteAddress, on: device) == 1
        let value = read(Float32.self, Self.volumeAddress, on: device).map { muted ? 0 : Double($0) }
        if volume != value { volume = value }
    }

    /// Moves to another output, such as headphones that were just connected.
    private func follow(_ newDevice: AudioObjectID) {
        guard newDevice != device else { return }
        if device != kAudioObjectUnknown {
            stopListening(to: Self.volumeAddress, on: device)
            stopListening(to: Self.muteAddress, on: device)
        }
        device = newDevice
        if device != kAudioObjectUnknown {
            listen(to: Self.volumeAddress, on: device)
            listen(to: Self.muteAddress, on: device)
        }
    }

    // MARK: Core Audio

    private static func address(_ selector: AudioObjectPropertySelector, scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T: BitwiseCopyable & ExpressibleByIntegerLiteral>(_ type: T.Type, _ address: AudioObjectPropertyAddress, on object: AudioObjectID) -> T? {
        var address = address
        guard object != kAudioObjectUnknown, AudioObjectHasProperty(object, &address) else { return nil }
        var value: T = 0
        var size = UInt32(MemoryLayout<T>.size)
        guard AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private func write<T: BitwiseCopyable>(_ value: T, to address: AudioObjectPropertyAddress, on object: AudioObjectID) {
        var address = address
        var value = value
        var settable = DarwinBoolean(false)
        guard AudioObjectHasProperty(object, &address),
              AudioObjectIsPropertySettable(object, &address, &settable) == noErr, settable.boolValue
        else { return }
        AudioObjectSetPropertyData(object, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }

    private func listen(to address: AudioObjectPropertyAddress, on object: AudioObjectID) {
        var address = address
        AudioObjectAddPropertyListener(object, &address, volumeChanged, Unmanaged.passUnretained(self).toOpaque())
    }

    private func stopListening(to address: AudioObjectPropertyAddress, on object: AudioObjectID) {
        var address = address
        AudioObjectRemovePropertyListener(object, &address, volumeChanged, Unmanaged.passUnretained(self).toOpaque())
    }
}

/// Called by Core Audio on its own thread. A plain function, because the same
/// one must be given again to stop listening.
private func volumeChanged(
    _ object: AudioObjectID,
    _ count: UInt32,
    _ addresses: UnsafePointer<AudioObjectPropertyAddress>,
    _ client: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let client else { return noErr }
    // Retained until the main thread has used it.
    let service = Unmanaged<VolumeService>.fromOpaque(client).takeUnretainedValue()
    Task { @MainActor in service.refresh() }
    return noErr
}

#if DEBUG
/// For previews and tests.
@MainActor
@Observable
final class FakeVolumeService: VolumeServicing {
    var volume: Double? = 0.65
    func setVolume(_ volume: Double) { self.volume = min(max(volume, 0), 1) }
    func beginObserving() {}
    func endObserving() {}
}
#endif
