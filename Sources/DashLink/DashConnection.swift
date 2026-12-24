#if canImport(CoreBluetooth)
import Foundation
import CoreBluetooth
import BccuKit

/// CoreBluetooth glue. Owns the central, the peripheral, the GATT queue and a `HandshakeMachine`.
/// All state is confined to `queue` (also the CoreBluetooth delegate queue); public methods hop
/// onto it, and UI updates hop to the main actor through `publish`.
public final class DashConnection: NSObject, @unchecked Sendable {

    // MARK: Constants

    // Named after the app's first name. Keep it: iOS uses it to wake the app for the paired bike.
    static let restoreIdentifier = "ktmeasyconnect.central"
    static let watchdogKnown: TimeInterval = 25
    static let watchdogFirstPair: TimeInterval = 75
    static let helloSilenceTimeout: TimeInterval = 10
    static let cooldownFirst: TimeInterval = 15
    static let cooldownLater: TimeInterval = 45
    static let notificationClearDelay: TimeInterval = 6

    enum U {
        static let main = CBUUID(string: BccuUUIDs.mainService)
        static let base = CBUUID(string: BccuUUIDs.baseService)
        static let rcmService = CBUUID(string: BccuUUIDs.rcmService)
        static let prpc = CBUUID(string: BccuUUIDs.prpcService)
        static let deviceInfo = CBUUID(string: BccuUUIDs.deviceInfoService)

        static let authRequest = CBUUID(string: BccuUUIDs.authRequest)
        static let authReply = CBUUID(string: BccuUUIDs.authReply)
        static let navigationState = CBUUID(string: BccuUUIDs.navigationState)
        static let turnIcon = CBUUID(string: BccuUUIDs.turnIcon)
        static let turnDistance = CBUUID(string: BccuUUIDs.turnDistance)
        static let turnInfo = CBUUID(string: BccuUUIDs.turnInfo)
        static let turnRoad = CBUUID(string: BccuUUIDs.turnRoad)
        static let eta = CBUUID(string: BccuUUIDs.eta)
        static let remainingDistance = CBUUID(string: BccuUUIDs.remainingDistance)
        static let notification = CBUUID(string: BccuUUIDs.notification)
        static let tbtNavRequest = CBUUID(string: BccuUUIDs.tbtNavRequest)
        static let rcm = CBUUID(string: BccuUUIDs.rcmRemoteControl)
        static let vinRequest = CBUUID(string: BccuUUIDs.baseGetVinRequest)
        static let vin = CBUUID(string: BccuUUIDs.baseVin)
    }

    /// Short names for logs, e.g. "0702 AUTH_REPLY".
    static let charNames: [String: String] = {
        let pairs: [(String, String)] = [
            (BccuUUIDs.authRequest, "0701 AUTH_REQUEST"),
            (BccuUUIDs.authReply, "0702 AUTH_REPLY"),
            (BccuUUIDs.navigationState, "0703 NAVIGATION_STATE"),
            (BccuUUIDs.turnIcon, "0704 TURN_ICON"),
            (BccuUUIDs.turnDistance, "0705 TURN_DISTANCE"),
            (BccuUUIDs.turnInfo, "0706 TURN_INFO"),
            (BccuUUIDs.turnRoad, "0707 TURN_ROAD"),
            (BccuUUIDs.eta, "0708 ETA"),
            (BccuUUIDs.remainingDistance, "0709 REMAINING_DISTANCE"),
            (BccuUUIDs.notification, "070A NOTIFICATION"),
            (BccuUUIDs.tbtNavRequest, "070B TBT_NAV_REQUEST"),
            (BccuUUIDs.tbtNavResponse, "070C TBT_NAV_RESPONSE"),
            (BccuUUIDs.lastDestination, "070D LAST_DESTINATION"),
            (BccuUUIDs.favorite, "070E FAVORITE"),
            (BccuUUIDs.activeWaypoint, "0711 ACTIVE_WAYPOINT"),
            (BccuUUIDs.baseGetVinRequest, "0001 GET_VIN_REQUEST"),
            (BccuUUIDs.baseVin, "0002 VIN"),
            (BccuUUIDs.rcmRemoteControl, "0103 REMOTE_CONTROL"),
            (BccuUUIDs.prpcRequest, "0601 PRPC_REQUEST"),
            (BccuUUIDs.prpcResponse, "0602 PRPC_RESPONSE"),
            (BccuUUIDs.prpcNotification, "0603 PRPC_NOTIFICATION"),
        ]
        var d: [String: String] = [:]
        for (u, n) in pairs { d[CBUUID(string: u).uuidString] = n }
        return d
    }()

    static func name(of uuid: CBUUID) -> String {
        charNames[uuid.uuidString] ?? uuid.uuidString
    }

    // MARK: Queue-confined state

    let queue: DispatchQueue
    private let gatt: GattQueue
    /// nil until `start()`.
    private var central: CBCentralManager!
    private weak var model: DashModel?
    private let rng = SystemRandomSource()

    private var peripheral: CBPeripheral?
    private var seen: [UUID: CBPeripheral] = [:]
    private var discovered: [UUID: DiscoveredPeripheral] = [:]
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private var deviceInfoChars: [CBUUID] = []
    private var pendingServiceCount = 0
    private var discoveryDone = false

    private var machine: HandshakeMachine?
    private var state: DashState = .idle
    private var scanning = false
    private var userForgot = false
    private var knownBike = false
    private var recoveries = 0
    private var pendingCooldown: TimeInterval?
    private var m1Received = false
    /// True when this handshake may make the dash ask the rider to accept the phone.
    private var expectsDashPrompt = false
    private var wantsScan = false
    private var remote = RemoteControl()

    private var handshakeWatchdog: DispatchWorkItem?
    private var helloWatchdog: DispatchWorkItem?
    private var reconnectTimer: DispatchWorkItem?
    private var notificationClear: DispatchWorkItem?

    // MARK: Init

    public override init() {
        let q = DispatchQueue(label: "easyturn.ble", qos: .userInitiated)
        queue = q
        gatt = GattQueue(queue: q)
        super.init()

        gatt.execute = { [weak self] op in self?.execute(op) ?? false }
        gatt.onLog = { [weak self] s in self?.log("BLE", s) }
        gatt.onComplete = { [weak self] op, err in self?.gattCompleted(op, error: err) }
        gatt.onAuthIssue = { [weak self] op in
            self?.log("BLE", "Auth/encryption required for \(op.label)")
            self?.setIssue(.acceptSystemPairing)
        }
    }

    func attach(model: DashModel) {
        queue.async { [weak self] in
            self?.model = model
            self?.refreshKnown()
            self?.publishSnapshot()
        }
    }

    /// Creates the central manager. This is what triggers the iOS Bluetooth permission prompt, so the app
    /// calls it when the rider starts setup, or at launch once a bike is known (required for state restoration).
    /// Runs on `queue`, so no delegate callback can arrive before `central` is assigned.
    public func start() {
        queue.async {
            guard self.central == nil else { return }
            self.central = CBCentralManager(
                delegate: self,
                queue: self.queue,
                options: [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier]
            )
        }
    }

    private var poweredOn: Bool { central?.state == .poweredOn }

    // MARK: Helpers

    private func log(_ tag: String, _ text: String) {
        DashLog.shared.log(tag, text)
    }

    private func publish(_ change: @escaping @MainActor (DashModel) -> Void) {
        guard let m = model else { return }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { change(m) }
        }
    }

    private func setState(_ new: DashState) {
        guard new != state else { return }
        state = new
        log("BLE", "state -> \(new.title)")
        publish { $0.state = new }
    }

    private func setIssue(_ issue: DashIssue?) {
        publish { $0.issue = issue }
        if let issue = issue { log("BLE", "issue: \(issue.title)") }
    }

    private func publishSnapshot() {
        let s = state
        publish { $0.state = s }
    }

    private func schedule(_ delay: TimeInterval, _ block: @escaping () -> Void) -> DispatchWorkItem {
        let item = DispatchWorkItem(block: block)
        queue.asyncAfter(deadline: .now() + delay, execute: item)
        return item
    }

    private func refreshKnown() {
        guard let id = peripheral?.identifier ?? KeyPoolStore.lastPeripheralID else {
            knownBike = false
            publish { $0.hasKnownBike = false; $0.knownBikeName = nil }
            return
        }
        let rec = KeyPoolStore.load(id)
        knownBike = rec?.pairedBefore == true
        let known = knownBike
        let name = rec?.deviceName ?? peripheral?.name
        publish { $0.hasKnownBike = known; $0.knownBikeName = known ? name : nil }
    }

    private static func bluetoothStatus(_ s: CBManagerState) -> BluetoothStatus {
        switch s {
        case .unknown: return .unknown
        case .resetting: return .resetting
        case .unsupported: return .unsupported
        case .unauthorized: return .unauthorized
        case .poweredOff: return .poweredOff
        case .poweredOn: return .poweredOn
        @unknown default: return .unknown
        }
    }

    // MARK: Public API (any thread)

    public func startScan() { queue.async { self.beginScan() } }
    public func stopScan() { queue.async { self.endScan() } }
    public func connect(id: UUID) { queue.async { self.beginConnect(id) } }
    public func forgetBike() { queue.async { self.doForgetBike() } }

    public func send(icon: TurnIcon, visibility: Visibility = .full) {
        queue.async {
            self.writeDisplay(U.turnIcon, BccuPayload.turnIcon(icon, visibility: visibility),
                              what: "TURN_ICON \(icon.wireName)(\(icon.rawValue)) vis=\(visibility)") {
                $0.icon = visibility == .off ? nil : icon
            }
        }
    }

    /// nil = leave untouched, "" = blank (visibility OFF), otherwise show the ASCII-cleaned text.
    public func sendDashText(distance: String?, info: String?, road: String?, eta: String?, remaining: String?) {
        queue.async {
            self.label(U.turnDistance, distance, "TURN_DISTANCE", max: BccuPayload.turnDistanceMax, \.distance) { BccuPayload.turnDistance($0, visibility: $1) }
            self.label(U.turnInfo, info, "TURN_INFO", max: BccuPayload.turnInfoMax, \.info) { BccuPayload.turnInfo($0, visibility: $1) }
            self.label(U.turnRoad, road, "TURN_ROAD", max: BccuPayload.turnRoadMax, \.road) { BccuPayload.turnRoad($0, visibility: $1) }
            self.label(U.eta, eta, "ETA", max: BccuPayload.etaMax, \.eta) { BccuPayload.eta($0, visibility: $1) }
            self.label(U.remainingDistance, remaining, "REMAINING_DISTANCE",
                       max: BccuPayload.remainingDistanceMax, \.remaining) {
                BccuPayload.remainingDistance($0, visibility: $1)
            }
        }
    }

    public func sendNotification(text: String, icon: NotificationIcon) {
        queue.async {
            let clean = BccuPayload.asciiClean(text)
            guard !clean.isEmpty else { return }
            self.notificationClear?.cancel()
            self.writeDisplay(U.notification, BccuPayload.notification(icon: icon, text: clean, visibility: .full),
                              what: "NOTIFICATION \(icon) \"\(clean)\"")
            self.notificationClear = self.schedule(Self.notificationClearDelay) { [weak self] in
                self?.writeDisplay(U.notification,
                                   // Keep the shown icon: the reference found that clearing with UNKNOWN (0)
                                   // leaves the banner stuck on screen.
                                   BccuPayload.notification(icon: icon, text: "", visibility: .off),
                                   what: "NOTIFICATION clear")
            }
        }
    }

    public func sendNavigationState(on: Bool) {
        queue.async { self.writeNavigationState(on: on) }
    }

    /// Blank the centre display: every label "" with visibility OFF, icon UNDEFINED with visibility OFF.
    public func clearGuidance() {
        queue.async {
            self.log("Dash", "Clearing centre guidance")
            self.writeDisplay(U.turnIcon, BccuPayload.turnIcon(.undefined, visibility: .off),
                              what: "TURN_ICON UNDEFINED vis=off") { $0.icon = nil }
        }
        sendDashText(distance: "", info: "", road: "", eta: "", remaining: "")
    }

    // MARK: Display writes (queue)

    private func label(_ uuid: CBUUID, _ raw: String?, _ name: String, max: Int,
                       _ field: WritableKeyPath<DashMirror, String?>,
                       build: (String, Visibility) -> [UInt8]) {
        guard let raw = raw else { return }
        if raw.isEmpty {
            writeDisplay(uuid, build("", .off), what: "\(name) \"\" off") { $0[keyPath: field] = nil }
        } else {
            let clean = BccuPayload.asciiClean(raw)
            let text = clean.isEmpty ? " " : clean
            let shown = BccuPayload.elipse(text, max: max)
            writeDisplay(uuid, build(text, .full), what: "\(name) \"\(text)\"") { $0[keyPath: field] = shown }
        }
    }

    private func writeNavigationState(on: Bool) {
        writeDisplay(U.navigationState, BccuPayload.navigationState(guidanceOn: on, gpsIconOn: on),
                     what: "NAV_STATE \(on ? "ON" : "OFF")") { $0.guidanceOn = on }
    }

    /// Encrypts with the session and queues a coalesced write-with-response. `mirror` is applied to
    /// `DashModel.mirror` only once the dash has acknowledged the write.
    private func writeDisplay(_ uuid: CBUUID, _ plain: [UInt8], what: String,
                              mirror: (@Sendable (inout DashMirror) -> Void)? = nil) {
        let name = Self.name(of: uuid)
        guard state == .authenticated, let session = machine?.session else {
            log("Dash", "!! Cannot send \(what) - not authenticated yet (state=\(state.title))")
            return
        }
        do {
            let encrypted = try session.encrypt(plain, rng: rng)
            gatt.enqueue(.write(uuid, Data(encrypted)), coalesce: true, label: name,
                         detail: "\(what) plain=\(Hex.string(plain))", mirror: mirror)
        } catch {
            log("Dash", "!! Encrypt failed for \(what): \(error)")
        }
    }

    // MARK: Scanning

    private func beginScan() {
        wantsScan = true
        guard poweredOn else { return } // starts from centralManagerDidUpdateState
        guard !scanning else { return }
        discovered.removeAll()
        scanning = true
        publish { $0.discovered = []; $0.isScanning = true }
        central.scanForPeripherals(withServices: nil,
                                   options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        log("BLE", "scan started (name prefix KTM or service 0700)")
        if state == .idle { setState(.scanning) }
    }

    private func endScan() {
        wantsScan = false
        if scanning {
            if poweredOn { central.stopScan() }
            scanning = false
            publish { $0.isScanning = false }
            log("BLE", "scan stopped")
        }
        if state == .scanning { setState(.idle) }
    }

    // MARK: Connecting

    private func beginConnect(_ id: UUID) {
        guard poweredOn else { return }
        let target = seen[id] ?? central.retrievePeripherals(withIdentifiers: [id]).first
        guard let p = target else {
            log("BLE", "!! Unknown peripheral \(id)")
            return
        }
        userForgot = false
        endScan()
        if let old = peripheral, old.identifier != p.identifier {
            central.cancelPeripheralConnection(old)
        }
        peripheral = p
        p.delegate = self
        KeyPoolStore.lastPeripheralID = id
        recoveries = 0
        pendingCooldown = nil
        reconnectTimer?.cancel()
        setIssue(nil)
        refreshKnown()
        log("BLE", "user chose \(p.name ?? "?") \(id.uuidString) (known bike: \(knownBike))")
        if p.state == .connected {
            // Force a fresh link so the dash restarts the handshake. The disconnect callback reconnects.
            central.cancelPeripheralConnection(p)
        } else {
            connectNow()
        }
    }

    /// `connect()` never times out on iOS: it stays pending until the dash is in range, which is
    /// exactly what we want for ignition-on reconnects.
    private func connectNow() {
        guard let p = peripheral, poweredOn, !userForgot else { return }
        p.delegate = self
        setState(.connecting)
        log("BLE", "central.connect(\(p.identifier.uuidString)) - pending until the dash appears")
        central.connect(p, options: nil)
    }

    private func resumeKnownBike() {
        if peripheral == nil, !userForgot, let id = KeyPoolStore.pairedPeripheralID {
            peripheral = central.retrievePeripherals(withIdentifiers: [id]).first
            peripheral?.delegate = self
            log("BLE", "retrievePeripherals(\(id.uuidString)) -> \(peripheral == nil ? "not found" : "found")")
        }
        refreshKnown()
        guard let p = peripheral else {
            setState(scanning ? .scanning : .idle)
            return
        }
        if p.state == .connected {
            log("BLE", "peripheral already connected at launch/restore - dropping to restart the handshake")
            central.cancelPeripheralConnection(p)
        } else {
            connectNow()
        }
    }

    private func doForgetBike() {
        log("BLE", "Forget bike")
        userForgot = true
        reconnectTimer?.cancel()
        tearDownSession()
        if let p = peripheral {
            KeyPoolStore.delete(p.identifier)
            central?.cancelPeripheralConnection(p)
        }
        if let id = KeyPoolStore.lastPeripheralID { KeyPoolStore.delete(id) }
        KeyPoolStore.lastPeripheralID = nil
        peripheral = nil
        knownBike = false
        recoveries = 0
        pendingCooldown = nil
        setState(poweredOn || central == nil ? .idle : .poweredOff)
        publish {
            $0.hasKnownBike = false
            $0.knownBikeName = nil
            $0.isFirstPairing = false
            $0.profile = nil
            $0.deviceInfo = [:]
            $0.maxWriteLength = nil
            $0.issue = nil
        }
    }

    /// Clears everything tied to the current link (not the peripheral, not the recovery counters).
    private func tearDownSession() {
        handshakeWatchdog?.cancel(); handshakeWatchdog = nil
        helloWatchdog?.cancel(); helloWatchdog = nil
        notificationClear?.cancel(); notificationClear = nil
        remote = RemoteControl()
        gatt.reset()
        machine = nil
        characteristics.removeAll()
        deviceInfoChars.removeAll()
        pendingServiceCount = 0
        discoveryDone = false
        m1Received = false
        publish { $0.mirror = DashMirror(); $0.isRemoteOn = false; $0.buttonsDown = [] }
    }

    // MARK: Handlebar

    /// Decrypted frame without its 16 random bytes, padding included: `[active][mask]...`
    private func handleRemote(_ bytes: [UInt8]) {
        // The value is all zeros between events; it is not a frame.
        guard bytes.contains(where: { $0 != 0 }) else { return }
        let whole = machine?.session.flatMap { try? BccuCrypto.aesCBC(bytes, key: $0.key, iv: $0.iv, encrypt: false) } ?? []
        guard whole.count > 17 else { return log("Dash", "!! 0103 REMOTE_CONTROL could not be read (\(bytes.count) B)") }
        let plain = Array(whole[16...])
        let press = remote.update(plain, at: Date().timeIntervalSinceReferenceDate)
        log("Dash", "<< 0103 REMOTE_CONTROL (\(bytes.count) B) \(Hex.string(bytes))  mode=\(remote.isOn ? "on" : "off") down=\(remote.pressed.map { "\($0)" }.sorted())\(press.map { " -> \($0) pressed" } ?? "")")
        let on = remote.isOn, down = remote.pressed
        publish {
            $0.isRemoteOn = on
            $0.buttonsDown = down
            if let press { $0.onButtonPress?(press); $0.presses[press, default: 0] += 1 }
        }
    }

    /// The same request the reference makes: subscribe to 0002, then write 0x01 to 0001.
    public func readFrameNumber() {
        queue.async {
            guard self.state == .authenticated, let session = self.machine?.session,
                  self.characteristics[U.vin] != nil, self.characteristics[U.vinRequest] != nil,
                  let request = try? session.encrypt([1], rng: self.rng) else { return }
            self.gatt.enqueue(.cccd(U.vin, indication: false), label: "0002 VIN CCCD")
            self.gatt.enqueue(.write(U.vinRequest, Data(request)), label: "0001 GET_VIN_REQUEST")
            _ = self.schedule(1.5) { [weak self] in self?.gatt.enqueue(.read(U.vin), label: "0002 VIN read") }
        }
    }

    /// The number identifies the bike and its owner, so the log says only that it arrived.
    private func handleVIN(_ bytes: [UInt8]) {
        let plain = (machine?.session.flatMap { try? $0.decrypt(bytes) }) ?? []
        let text = [plain, bytes].lazy.map { String(decoding: $0.filter { (48...90).contains($0) }, as: UTF8.self) }
            .first { $0.count == 17 }
        log("Probe", "<< 0002 VIN (\(bytes.count) B): \(text == nil ? "no readable frame number" : "frame number received")")
        if let text { publish { $0.frameNumber = text } }
    }

    // MARK: Watchdogs

    private func startHandshakeWatchdog() {
        handshakeWatchdog?.cancel()
        let budget = expectsDashPrompt ? Self.watchdogFirstPair : Self.watchdogKnown
        log("Auth", "handshake watchdog armed: \(Int(budget)) s (\(expectsDashPrompt ? "dash may ask to add device" : "silent reconnect"))")
        handshakeWatchdog = schedule(budget) { [weak self] in self?.handshakeTimedOut(budget) }
    }

    private func handshakeTimedOut(_ budget: TimeInterval) {
        guard state != .authenticated, let p = peripheral else { return }
        recoveries += 1
        let cooldown = recoveries <= 1 ? Self.cooldownFirst : Self.cooldownLater
        log("Auth", "!! Handshake did not complete in \(Int(budget)) s - dropping the link, retrying in \(Int(cooldown)) s (recovery #\(recoveries); pairing kept)")
        // A dash that never spoke is a different problem (another phone holds it) from one that stalled.
        setIssue(m1Received ? .handshakeTimedOut(retrySeconds: Int(cooldown)) : .dashSilent)
        pendingCooldown = cooldown
        tearDownSession()
        central.cancelPeripheralConnection(p)
    }

    private func armHelloWatchdog() {
        helloWatchdog?.cancel()
        helloWatchdog = schedule(Self.helloSilenceTimeout) { [weak self] in
            guard let self = self, !self.m1Received, self.state == .handshaking else { return }
            self.log("Auth", "!! Subscribed to 0701 but no m1 within \(Int(Self.helloSilenceTimeout)) s")
            self.setIssue(.dashSilent)
        }
    }

    // MARK: Executing GATT ops (queue)

    private func execute(_ op: GattOp) -> Bool {
        guard let p = peripheral, p.state == .connected else {
            log("BLE", "!! \(op.label): peripheral not connected")
            return false
        }
        guard let ch = characteristics[op.uuid] else {
            log("BLE", "!! \(op.label): characteristic not found")
            return false
        }
        switch op.kind {
        case .write(let uuid, let data):
            let bytes = [UInt8](data)
            let tag = uuid == U.authReply ? "Auth" : "Dash"
            log(tag, ">> \(op.label) (\(bytes.count) B, withResponse) \(Hex.string(bytes))\(op.detail.isEmpty ? "" : "  [\(op.detail)]")")
            p.writeValue(data, for: ch, type: .withResponse)
        case .cccd(_, let indication):
            log("BLE", ">> \(op.label): setNotifyValue(true) [\(indication ? "indicate" : "notify")]")
            p.setNotifyValue(true, for: ch)
        case .read:
            log("Probe", ">> \(op.label): readValue")
            p.readValue(for: ch)
        }
        return true
    }

    private func gattCompleted(_ op: GattOp, error: Error?) {
        if error == nil, let change = op.mirror { publish { change(&$0.mirror) } }
        if error != nil, op.mirror != nil { publish { $0.onDisplayWriteFailed?() } }
        if case .cccd(let uuid, _) = op.kind, uuid == U.authRequest {
            if error == nil {
                if !m1Received { armHelloWatchdog() }
            } else {
                setIssue(.authChannelFailed)
            }
        }
    }

    // MARK: Discovery

    private func finishDiscovery(_ p: CBPeripheral) {
        guard !discoveryDone else { return }
        discoveryDone = true
        var profile = DashProfile()
        profile.advertisedName = p.name
        for s in p.services ?? [] {
            switch s.uuid {
            case U.main: profile.hasMain = true
            case U.base: profile.hasBase = true
            case U.rcmService: profile.hasRCM = true
            case U.prpc: profile.hasPRPC = true
            case U.deviceInfo: profile.hasDeviceInfo = true
            default: break
            }
        }
        log("BLE", "Detected dash: \(profile.describe)")
        publish { $0.profile = profile }

        guard profile.hasMain else {
            log("BLE", "!! Service 0700 absent - not a legacy-ETBT BCCU dash. GATT table above is in the log.")
            handshakeWatchdog?.cancel(); handshakeWatchdog = nil
            setState(.unsupported("service 0700 not found"))
            setIssue(.unsupportedDash)
            return
        }

        let maxLen = p.maximumWriteValueLength(for: .withResponse)
        log("BLE", "maximumWriteValueLength(.withResponse) = \(maxLen)\(maxLen < 64 ? "  !! below 64, framed TURN_ROAD will not fit" : "")")
        publish { $0.maxWriteLength = maxLen }

        setState(.handshaking)
        let prompt = expectsDashPrompt
        publish { $0.isFirstPairing = prompt }
        // iOS may hold this callback while its own pairing sheet is up, so allow far longer than 5 s.
        // The handshake watchdog bounds the overall attempt.
        gatt.enqueue(.cccd(U.authRequest, indication: true), label: "0701 AUTH_REQUEST CCCD", timeout: 60)
    }

    private func dumpGatt(_ p: CBPeripheral) {
        for s in p.services ?? [] {
            log("BLE", "service \(s.uuid.uuidString)")
            for c in s.characteristics ?? [] {
                log("BLE", "  char \(Self.name(of: c.uuid)) props=\(Self.describe(c.properties))")
            }
        }
    }

    private static func describe(_ p: CBCharacteristicProperties) -> String {
        var out: [String] = []
        if p.contains(.read) { out.append("R") }
        if p.contains(.write) { out.append("W") }
        if p.contains(.writeWithoutResponse) { out.append("WNR") }
        if p.contains(.notify) { out.append("N") }
        if p.contains(.indicate) { out.append("I") }
        return "[" + out.joined(separator: " ") + "]"
    }

    // MARK: Incoming data (queue)

    private func handleIncoming(_ uuid: CBUUID, _ bytes: [UInt8]) {
        if uuid == U.vin { return handleVIN(bytes) }
        switch uuid {
        case U.authRequest:
            handleAuth(bytes)
        case U.rcm:
            handleRemote(bytes)
        case U.tbtNavRequest:
            var line = "<< 070B TBT_NAV_REQUEST (\(bytes.count) B) \(Hex.string(bytes))"
            if let s = machine?.session, let plain = try? s.decrypt(bytes) {
                line += "  decrypted=\(Hex.string(plain))"
            }
            log("Dash", line)
        default:
            log("Dash", "<< \(Self.name(of: uuid)) (\(bytes.count) B) \(Hex.string(bytes))")
        }
    }

    private func handleAuth(_ bytes: [UInt8]) {
        log("Auth", "<< 0701 AUTH_REQUEST (\(bytes.count) B) \(Hex.string(bytes))")
        if !m1Received {
            m1Received = true
            helloWatchdog?.cancel(); helloWatchdog = nil
            setIssue(nil)
        }
        guard machine != nil else {
            log("Auth", "!! indication with no handshake machine (ignored)")
            return
        }
        let actions = machine?.handleAuthIndication(bytes) ?? []

        // Replies and persistence first, then the "authenticated" side effects.
        var authenticatedIndex: Int?
        for action in actions {
            switch action {
            case .writeAuthReply(let reply):
                gatt.enqueue(.write(U.authReply, Data(reply)), coalesce: false, label: "0702 AUTH_REPLY")
            case .persistKeyPool(let pool):
                persistKeyPool(pool)
            case .authenticated(let idx):
                authenticatedIndex = idx
            case .log(let s):
                log("Auth", s)
            }
        }
        if let idx = authenticatedIndex { onAuthenticated(keyIndex: idx) }
    }

    private func persistKeyPool(_ pool: [[UInt8]]) {
        guard let p = peripheral else { return }
        let name = p.name
        let status = KeyPoolStore.update(p.identifier) {
            $0.keyPool = pool
            if let name = name { $0.deviceName = name }
        }
        log("Auth", "key pool persisted to Keychain (\(pool.count) keys) status=\(status)")
    }

    private func onAuthenticated(keyIndex: Int) {
        handshakeWatchdog?.cancel(); handshakeWatchdog = nil
        helloWatchdog?.cancel(); helloWatchdog = nil
        recoveries = 0
        pendingCooldown = nil
        setState(.authenticated)
        setIssue(nil)
        if let p = peripheral {
            let name = p.name
            let status = KeyPoolStore.update(p.identifier) {
                $0.pairedBefore = true
                if let name = name { $0.deviceName = name }
            }
            log("Auth", "markPairedBefore status=\(status) persisted=\(KeyPoolStore.load(p.identifier)?.pairedBefore == true)")
        }
        refreshKnown()
        publish { $0.isFirstPairing = false }

        if characteristics[U.rcm] != nil {
            gatt.enqueue(.cccd(U.rcm, indication: true), label: "0103 REMOTE_CONTROL CCCD")
        }
        if characteristics[U.tbtNavRequest] != nil {
            gatt.enqueue(.cccd(U.tbtNavRequest, indication: false), label: "070B TBT_NAV_REQUEST CCCD")
        }
        writeNavigationState(on: true)
        for uuid in deviceInfoChars {
            gatt.enqueue(.read(uuid), label: "180A \(uuid.uuidString) read")
        }
    }

    private static let deviceInfoNames: [String: String] = [
        "2A24": "Model", "2A25": "Serial", "2A26": "Firmware", "2A27": "Hardware",
        "2A28": "Software", "2A29": "Manufacturer",
    ]

    private func handleRead(_ uuid: CBUUID, _ bytes: [UInt8]) {
        if uuid == U.vin { return handleVIN(bytes) }
        let text = String(bytes: bytes, encoding: .utf8) ?? "?"
        log("Probe", "<< 180A \(uuid.uuidString) = \"\(text)\"  \(Hex.string(bytes))")
        let name = Self.deviceInfoNames[uuid.uuidString] ?? uuid.uuidString
        publish { $0.deviceInfo[name] = text }
    }
}

// MARK: - CBCentralManagerDelegate

extension DashConnection: CBCentralManagerDelegate {

    public func centralManagerDidUpdateState(_ central: CBCentralManager) {
        let status = Self.bluetoothStatus(central.state)
        log("BLE", "Bluetooth state: \(status.rawValue)")
        publish { $0.bluetooth = status }
        switch central.state {
        case .poweredOn:
            setIssue(nil)
            resumeKnownBike()
            if wantsScan { beginScan() }
        case .poweredOff, .resetting:
            reconnectTimer?.cancel()
            tearDownSession()
            wantsScan = wantsScan || scanning
            scanning = false
            publish { $0.isScanning = false }
            setState(.poweredOff)
        case .unauthorized:
            setState(.unsupported("Bluetooth permission denied"))
        case .unsupported:
            setState(.unsupported("Bluetooth LE not supported"))
        case .unknown:
            break
        @unknown default:
            break
        }
    }

    public func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        log("BLE", "willRestoreState: \(restored.count) peripheral(s)")
        // Never resume a setup that was abandoned: it would prompt on the dash with nothing on the phone.
        // If iOS still connects such a peripheral, didConnect drops it.
        if let id = KeyPoolStore.pairedPeripheralID, let p = restored.first(where: { $0.identifier == id }) {
            peripheral = p
            p.delegate = self
            log("BLE", "restored \(p.name ?? "?") \(p.identifier.uuidString) state=\(p.state.rawValue)")
        }
    }

    public func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                               advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let advName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
        let name = advName ?? peripheral.name ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        guard name.uppercased().hasPrefix("KTM") || services.contains(U.main) else { return }
        let rssi = RSSI.intValue
        guard rssi != 127 else { return }
        seen[peripheral.identifier] = peripheral
        let old = discovered[peripheral.identifier]
        if let old = old, abs(old.rssi - rssi) < 4, old.name == name { return }
        if old == nil { log("BLE", "discovered \(name.isEmpty ? "(no name)" : name) \(peripheral.identifier.uuidString) rssi=\(rssi)") }
        discovered[peripheral.identifier] = DiscoveredPeripheral(
            id: peripheral.identifier, name: name.isEmpty ? "KTM (unnamed)" : name, rssi: rssi)
        let list = discovered.values.sorted { $0.rssi > $1.rssi }
        publish { $0.discovered = list }
    }

    public func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard peripheral.identifier == self.peripheral?.identifier else {
            log("BLE", "didConnect for a peripheral we are not using - cancelling")
            central.cancelPeripheralConnection(peripheral)
            return
        }
        log("BLE", "didConnect \(peripheral.name ?? "?") \(peripheral.identifier.uuidString)")
        tearDownSession()
        refreshKnown()
        let allowSilent = recoveries == 0
        let pool = KeyPoolStore.load(peripheral.identifier)?.keyPool
        // Anything but the silent path echoes HELLO, and the dash may then show "add device". The rider
        // needs to be told, and needs time to reach the handlebar.
        expectsDashPrompt = !(knownBike && pool != nil && allowSilent)
        machine = HandshakeMachine(
            storedKeyPool: pool,
            isKnownBike: knownBike,
            allowSilentReconnect: allowSilent,
            rng: rng
        )
        log("Auth", "handshake machine created: known=\(knownBike) silentReconnect=\(allowSilent) recoveries=\(recoveries)")
        peripheral.delegate = self
        setState(.discovering)
        startHandshakeWatchdog()
        peripheral.discoverServices(nil)
    }

    public func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("BLE", "didFailToConnect: \(error?.localizedDescription ?? "no error")")
        guard peripheral.identifier == self.peripheral?.identifier, !userForgot else { return }
        reconnectTimer?.cancel()
        reconnectTimer = schedule(3) { [weak self] in self?.connectNow() }
    }

    public func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("BLE", "didDisconnect \(peripheral.identifier.uuidString): \(error?.localizedDescription ?? "clean")")
        guard peripheral.identifier == self.peripheral?.identifier else { return }
        let wasAuthenticated = state == .authenticated
        tearDownSession()
        if wasAuthenticated { recoveries = 0 }
        publish { $0.isFirstPairing = false }
        guard !userForgot, poweredOn else {
            setState(poweredOn ? .idle : .poweredOff)
            return
        }
        if let cooldown = pendingCooldown {
            pendingCooldown = nil
            setState(.connecting)
            log("BLE", "reconnect backoff \(Int(cooldown)) s")
            reconnectTimer?.cancel()
            reconnectTimer = schedule(cooldown) { [weak self] in self?.connectNow() }
        } else {
            // Pending connects never time out: this reconnects by itself at the next ignition-on.
            connectNow()
        }
    }
}

// MARK: - CBPeripheralDelegate

extension DashConnection: CBPeripheralDelegate {

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        if let error = error {
            log("BLE", "!! didDiscoverServices error: \(error.localizedDescription)")
            setIssue(.discoveryFailed)
            return
        }
        let services = peripheral.services ?? []
        log("BLE", "didDiscoverServices: \(services.map { $0.uuid.uuidString }.joined(separator: ", "))")
        pendingServiceCount = services.count
        if services.isEmpty {
            finishDiscovery(peripheral)
            return
        }
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    public func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        if let error = error {
            log("BLE", "!! didDiscoverCharacteristics(\(service.uuid.uuidString)) error: \(error.localizedDescription)")
        }
        for c in service.characteristics ?? [] {
            // Service 0300 repeats the standard serial number (2A25); do not let it replace the real one.
            if c.uuid.data.count == 2, service.uuid != U.deviceInfo { continue }
            characteristics[c.uuid] = c
            if service.uuid == U.deviceInfo, c.properties.contains(.read) {
                deviceInfoChars.append(c.uuid)
            }
        }
        pendingServiceCount -= 1
        if pendingServiceCount <= 0 {
            dumpGatt(peripheral)
            finishDiscovery(peripheral)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didModifyServices invalidatedServices: [CBService]) {
        log("BLE", "!! didModifyServices: \(invalidatedServices.map { $0.uuid.uuidString })")
        // Our cached characteristics are dead. Drop the link; the disconnect callback reconnects cleanly.
        if invalidatedServices.contains(where: { $0.uuid == U.main }), peripheral.identifier == self.peripheral?.identifier {
            central.cancelPeripheralConnection(peripheral)
        }
    }

    public func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        log("BLE", "didWriteValueFor \(Self.name(of: characteristic.uuid)) -> \(error == nil ? "SUCCESS" : "FAILED \(error!.localizedDescription)")")
        gatt.finish(uuid: characteristic.uuid, error: error)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        log("BLE", "didUpdateNotificationStateFor \(Self.name(of: characteristic.uuid)) isNotifying=\(characteristic.isNotifying) -> \(error == nil ? "SUCCESS" : "FAILED \(error!.localizedDescription)")")
        gatt.finish(uuid: characteristic.uuid, error: error)
    }

    public func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        let bytes = [UInt8](characteristic.value ?? Data())
        if gatt.isReadInFlight(characteristic.uuid) {
            if error == nil { handleRead(characteristic.uuid, bytes) }
            gatt.finish(uuid: characteristic.uuid, error: error)
            return
        }
        if let error = error {
            log("BLE", "!! didUpdateValueFor \(Self.name(of: characteristic.uuid)) error: \(error.localizedDescription)")
            return
        }
        handleIncoming(characteristic.uuid, bytes)
    }
}
#endif
