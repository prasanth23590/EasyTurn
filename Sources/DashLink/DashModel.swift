#if canImport(CoreBluetooth)
import Foundation
import CoreBluetooth
import Observation
import BccuKit

public enum DashState: Equatable, Sendable {
    case poweredOff
    case idle
    case scanning
    case connecting
    case discovering
    case handshaking
    case authenticated
    case unsupported(String)

    public var title: String {
        switch self {
        case .poweredOff: return "Bluetooth off"
        case .idle: return "Idle"
        case .scanning: return "Scanning"
        case .connecting: return "Connecting (waiting for the dash)"
        case .discovering: return "Discovering services"
        case .handshaking: return "Handshaking"
        case .authenticated: return "Authenticated"
        case .unsupported(let reason): return "Unsupported: \(reason)"
        }
    }
}

public enum BluetoothStatus: String, Sendable {
    case unknown, resetting, unsupported, unauthorized, poweredOff, poweredOn

    public var title: String {
        switch self {
        case .unknown: return "Unknown"
        case .resetting: return "Resetting"
        case .unsupported: return "Not supported"
        case .unauthorized: return "Permission denied (Settings > EasyTurn > Bluetooth)"
        case .poweredOff: return "Off"
        case .poweredOn: return "On"
        }
    }
}

public struct DiscoveredPeripheral: Identifiable, Hashable, Sendable {
    public let id: UUID
    public var name: String
    public var rssi: Int
}

/// What the discovered GATT table says about the dash.
public struct DashProfile: Equatable, Sendable {
    public var advertisedName: String?
    public var hasMain = false      // 0700 legacy ETBT (required)
    public var hasBase = false      // 0000
    public var hasRCM = false       // 0100
    public var hasPRPC = false      // 0600
    public var hasDeviceInfo = false // 180A

    public var describe: String {
        "name=\(advertisedName ?? "?") 0700=\(hasMain) 0100=\(hasRCM) 0000=\(hasBase) 0600=\(hasPRPC) 180A=\(hasDeviceInfo)"
    }
}

/// The phone's picture of the dash: only values the dash has acknowledged.
public struct DashMirror: Equatable, Sendable {
    public var guidanceOn = false
    public var icon: TurnIcon?
    public var distance: String?
    public var info: String?
    public var road: String?
    public var eta: String?
    public var remaining: String?

    public init() {}
}

/// Something the rider can act on. Bluetooth power and permission are in `DashModel.bluetooth`.
public enum DashIssue: Equatable, Sendable {
    case acceptSystemPairing
    case dashSilent
    case handshakeTimedOut(retrySeconds: Int)
    case authChannelFailed
    case discoveryFailed
    case unsupportedDash

    public var title: String {
        switch self {
        case .acceptSystemPairing: return "Accept the Pairing Request"
        case .dashSilent: return "Dash Isn\u{2019}t Responding"
        case .handshakeTimedOut: return "Pairing Didn\u{2019}t Finish"
        case .authChannelFailed, .discoveryFailed: return "Couldn\u{2019}t Talk to the Dash"
        case .unsupportedDash: return "This Dash Isn\u{2019}t Supported"
        }
    }

    public var message: String {
        switch self {
        case .acceptSystemPairing:
            return "Tap Pair when iOS asks to connect to your bike."
        case .dashSilent:
            return "It may be connected to another phone or app. Close KTM\u{2019}s KTMconnect app, turn Bluetooth off and on, then switch the ignition off and on."
        case .handshakeTimedOut(let seconds):
            return "Trying again in \(seconds) seconds. When the dash asks to add this device, confirm it with the handlebar buttons."
        case .authChannelFailed, .discoveryFailed:
            return "Turn Bluetooth off and on, then switch the ignition off and on."
        case .unsupportedDash:
            return "It doesn\u{2019}t offer the navigation service this app uses. The log in Settings shows what it does offer."
        }
    }
}

/// UI-facing state. Everything here is mutated on the main actor only; `DashConnection` hops
/// over from its BLE queue.
@MainActor @Observable
public final class DashModel {
    public internal(set) var state: DashState = .idle {
        didSet {
            if (oldValue == .authenticated) != (state == .authenticated) { onConnectionChange?(state == .authenticated) }
        }
    }
    public internal(set) var bluetooth: BluetoothStatus = .unknown
    public internal(set) var isScanning = false
    public internal(set) var discovered: [DiscoveredPeripheral] = []
    public internal(set) var issue: DashIssue?
    /// The current handshake may make the dash show its "add device" prompt.
    public internal(set) var isFirstPairing = false
    public internal(set) var hasKnownBike = false
    public internal(set) var knownBikeName: String?
    public internal(set) var profile: DashProfile?
    public internal(set) var maxWriteLength: Int?
    public internal(set) var deviceInfo: [String: String] = [:]
    public internal(set) var mirror = DashMirror()

    /// The rider must accept ADD DEVICE on the dash.
    public var awaitingAddDevice: Bool { state == .handshaking && isFirstPairing }
    public var isAuthenticated: Bool { isPractice || state == .authenticated }

    /// No bike: the app behaves as if a dash were connected, and shows on screen what it would send.
    public private(set) var isPractice = false

    /// The dash is in Remote Control Mode and passes its buttons on.
    public internal(set) var isRemoteOn = false
    public internal(set) var buttonsDown: Set<HandlebarButton> = []
    /// Since launch, for the handlebar check.
    public internal(set) var presses: [HandlebarButton: Int] = [:]
    /// The bike's frame number, once asked for. Kept in memory only.
    public internal(set) var frameNumber: String?

    /// Also called when the app runs in the background.
    @ObservationIgnored public var onConnectionChange: ((Bool) -> Void)?
    /// Something meant for the dash did not get there, even on the second try. What the dash shows is now unknown.
    @ObservationIgnored public var onDisplayWriteFailed: (() -> Void)?
    /// A handlebar button was pressed in Remote Control Mode.
    @ObservationIgnored public var onButtonPress: ((HandlebarButton) -> Void)?

    @ObservationIgnored private let connection = DashConnection()

    public init() {
        // Known synchronously, so the first frame already shows the right screen.
        if let id = KeyPoolStore.pairedPeripheralID {
            hasKnownBike = true
            knownBikeName = KeyPoolStore.load(id)?.deviceName
        }
        connection.attach(model: self)
    }

    /// True when Bluetooth should start at launch (reconnect and state restoration).
    public static var hasBikeToRestore: Bool { KeyPoolStore.pairedPeripheralID != nil }

    // MARK: Commands (thread-safe; they hop to the BLE queue)

    /// Brings up Bluetooth. The first call shows the iOS permission prompt.
    public func start() { connection.start() }
    /// Starts Bluetooth if needed; scanning begins as soon as it is on.
    public func startScan() { connection.start(); connection.startScan() }
    public func stopScan() { connection.stopScan() }
    public func connect(_ peripheral: DiscoveredPeripheral) { connection.connect(id: peripheral.id) }
    public func forgetBike() { connection.forgetBike() }

    public func startPractice() {
        guard !hasKnownBike else { return }
        isPractice = true
        mirror = DashMirror()
        note("Practice mode on")
    }

    public func endPractice() {
        guard isPractice else { return }
        isPractice = false
        mirror = DashMirror()
        note("Practice mode off")
    }

    public func send(icon: TurnIcon, visibility: Visibility = .full) {
        if isPractice { mirror.icon = visibility == .off ? nil : icon; return }
        connection.send(icon: icon, visibility: visibility)
    }

    /// nil = leave untouched, "" = blank (visibility OFF).
    public func sendDashText(distance: String? = nil, info: String? = nil, road: String? = nil,
                             eta: String? = nil, remaining: String? = nil) {
        if isPractice {
            func set(_ field: WritableKeyPath<DashMirror, String?>, _ text: String?, _ max: Int) {
                guard let text else { return }
                let clean = BccuPayload.asciiClean(text)
                mirror[keyPath: field] = clean.isEmpty ? nil : BccuPayload.elipse(clean, max: max)
            }
            set(\.distance, distance, BccuPayload.turnDistanceMax)
            set(\.info, info, BccuPayload.turnInfoMax)
            set(\.road, road, BccuPayload.turnRoadMax)
            set(\.eta, eta, BccuPayload.etaMax)
            set(\.remaining, remaining, BccuPayload.remainingDistanceMax)
            return
        }
        connection.sendDashText(distance: distance, info: info, road: road, eta: eta, remaining: remaining)
    }

    public func sendNotification(text: String, icon: NotificationIcon) {
        guard !isPractice else { return }
        connection.sendNotification(text: text, icon: icon)
    }

    public func sendNavigationState(on: Bool) {
        if isPractice { mirror.guidanceOn = on } else { connection.sendNavigationState(on: on) }
    }
    public func clearGuidance() {
        if isPractice { mirror = DashMirror() } else { connection.clearGuidance() }
    }

    public func readFrameNumber() { connection.readFrameNumber() }

    public func note(_ text: String) { DashLog.shared.log("UI", text) }
}
#endif
