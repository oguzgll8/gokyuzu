// Gökyüzü — battery / Low Power Mode detection for "Pil tasarrufu".

import Foundation
import IOKit.ps

final class PowerMonitor: ObservableObject {
    @Published private(set) var onBattery = false
    @Published private(set) var lowPowerMode = false

    var shouldSavePower: Bool { onBattery || lowPowerMode }

    private var runLoopSource: CFRunLoopSource?
    private var observer: NSObjectProtocol?

    init() {
        refresh()
        let context = Unmanaged.passUnretained(self).toOpaque()
        if let source = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            Unmanaged<PowerMonitor>.fromOpaque(ctx).takeUnretainedValue().refresh()
        }, context)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)
            runLoopSource = source
        }
        observer = NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange,
                                                          object: nil, queue: .main) { [weak self] _ in
            self?.refresh()
        }
    }

    deinit {
        if let runLoopSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .defaultMode) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func refresh() {
        let battery = PowerMonitor.isOnBattery()
        let lpm = ProcessInfo.processInfo.isLowPowerModeEnabled
        let apply = { [weak self] in
            guard let self else { return }
            if self.onBattery != battery { self.onBattery = battery }
            if self.lowPowerMode != lpm { self.lowPowerMode = lpm }
        }
        if Thread.isMainThread { apply() } else { DispatchQueue.main.async(execute: apply) }
    }

    static func isOnBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() else { return false }
        return (type as String) == kIOPSBatteryPowerValue
    }
}
