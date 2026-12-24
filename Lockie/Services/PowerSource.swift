import Foundation
import IOKit.ps

enum PowerSource {
    /// True when the Mac runs on its battery rather than mains power.
    static var isOnBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue()
        else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }

    /// Do less background work: on battery or in Low Power Mode.
    static var prefersSaving: Bool {
        isOnBattery || ProcessInfo.processInfo.isLowPowerModeEnabled
    }
}
