import Foundation
import IOKit.ps
import Observation

@MainActor
protocol BatteryServicing: AnyObject, Observable {
    /// False on Macs without a battery: the ring is hidden.
    var hasBattery: Bool { get }
    /// 0 to 100.
    var level: Int { get }
    var isCharging: Bool { get }
    var isOnBattery: Bool { get }

    func beginObserving()
    func endObserving()
}

/// Battery state from IOKit power sources. Event driven: macOS calls back
/// when anything changes, so there is no polling.
@MainActor
@Observable
final class BatteryService: BatteryServicing {
    private(set) var hasBattery = false
    private(set) var level = 0
    private(set) var isCharging = false
    private(set) var isOnBattery = false

    @ObservationIgnored private var observerCount = 0
    @ObservationIgnored private var runLoopSource: CFRunLoopSource?

    init() {
        update()
    }

    func beginObserving() {
        observerCount += 1
        guard observerCount == 1 else { return }
        update()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource(powerSourceChanged, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
    }

    func endObserving() {
        observerCount = max(0, observerCount - 1)
        guard observerCount == 0, let runLoopSource else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)
        self.runLoopSource = nil
    }

    fileprivate func update() {
        isOnBattery = PowerSource.isOnBattery

        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else {
            hasBattery = false
            return
        }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType
            else { continue }

            let current = description[kIOPSCurrentCapacityKey] as? Int ?? 0
            let maximum = description[kIOPSMaxCapacityKey] as? Int ?? 100
            let newLevel = maximum > 0 ? Int((Double(current) / Double(maximum) * 100).rounded()) : 0
            let charging = description[kIOPSIsChargingKey] as? Bool ?? false

            if !hasBattery { hasBattery = true }
            if level != newLevel { level = newLevel }
            if isCharging != charging { isCharging = charging }
            return
        }
        hasBattery = false
    }
}

/// IOKit calls this on the main run loop.
private func powerSourceChanged(_ context: UnsafeMutableRawPointer?) {
    guard let context else { return }
    let service = Unmanaged<BatteryService>.fromOpaque(context).takeUnretainedValue()
    MainActor.assumeIsolated { service.update() }
}

#if DEBUG
@MainActor
@Observable
final class FakeBatteryService: BatteryServicing {
    var hasBattery = true
    var level = 76
    var isCharging = false
    var isOnBattery = true
    func beginObserving() {}
    func endObserving() {}
}
#endif
