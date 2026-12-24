#if canImport(CoreBluetooth) && DEBUG
import Foundation
import BccuKit

/// Sample state for simulator screenshots (the simulator has no Bluetooth). DEBUG builds only.
extension DashModel {
    public enum DemoScenario { case searching, found, confirming, silent, ready, guiding, waiting }

    public func applyDemo(_ scenario: DemoScenario) {
        bluetooth = .poweredOn
        let bike = DiscoveredPeripheral(id: UUID(), name: "KTM0000", rssi: -52)
        switch scenario {
        case .searching:
            state = .scanning
        case .found:
            state = .scanning
            discovered = [bike, DiscoveredPeripheral(id: UUID(), name: "KTM0001", rssi: -84)]
        case .confirming:
            state = .handshaking
            isFirstPairing = true
            knownBikeName = bike.name
        case .silent:
            state = .handshaking
            issue = .dashSilent
        case .waiting:
            state = .connecting
            knownBikeName = bike.name
        case .ready, .guiding:
            state = .authenticated
            knownBikeName = bike.name
            deviceInfo = ["Model": "Sample", "Firmware": "0.0.0"]
            mirror.guidanceOn = true
            if scenario == .guiding {
                mirror.icon = .quiteRight
                mirror.distance = "350 m"
                mirror.road = "100 Feet Rd"
                mirror.eta = "12:45"
                mirror.remaining = "12.3 km"
            }
        }
    }
}

extension LogLine {
    public static func sample(id: Int, time: String, tag: String, text: String) -> LogLine {
        LogLine(id: id, time: time, tag: tag, text: text)
    }
}
#endif
