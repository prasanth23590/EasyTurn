/// Session key + IV for the data plane.
public struct SessionCrypto: Sendable {
    public let key: [UInt8]
    public let iv: [UInt8]

    public init(key: [UInt8], iv: [UInt8]) {
        self.key = key
        self.iv = iv
    }

    public func encrypt(_ payload: [UInt8], rng: RandomSource) throws -> [UInt8] {
        try BccuCrypto.encryptData(payload, key: key, iv: iv, rng: rng)
    }

    public func decrypt(_ message: [UInt8]) throws -> [UInt8] {
        try BccuCrypto.decryptData(message, key: key, iv: iv)
    }
}

/// Pure handshake state machine, a port of `BccuConnectionService.handleAuthMessage`. No I/O.
public struct HandshakeMachine: Sendable {
    public enum Command {
        public static let hello: UInt8 = 0
        public static let generateKeys: UInt8 = 1
        public static let keysGenerated: UInt8 = 2
        public static let keyAckBase: UInt8 = 16
    }

    public enum Phase: Equatable, Sendable {
        case awaitingM1
        case awaitingControl
        case authenticated(keyIndex: Int)
    }

    public enum Action: Equatable, Sendable {
        /// Write to AUTH_REPLY (0702), with response, never coalesced.
        case writeAuthReply([UInt8])
        /// Save to the Keychain for this peripheral.
        case persistKeyPool([[UInt8]])
        /// Emitted for the FIRST key-select only.
        case authenticated(keyIndex: Int)
        case log(String)
    }

    /// `RandomSource` is a class; this wrapper makes the machine `Sendable` under the caller's discipline
    /// (the machine is meant to be driven from a single serial queue).
    private struct RNGBox: @unchecked Sendable { let source: RandomSource }

    private let storedKeyPool: [[UInt8]]?
    private let isKnownBike: Bool
    private let allowSilentReconnect: Bool
    private let rng: RNGBox

    private var tempIv: [UInt8]?
    private var tempSecret: [UInt8]?
    private var sessionKeys: [[UInt8]]?
    private var activeSessionKey: [UInt8]?
    private var hasAuthenticated = false

    public private(set) var phase: Phase = .awaitingM1

    public init(storedKeyPool: [[UInt8]]?, isKnownBike: Bool, allowSilentReconnect: Bool, rng: RandomSource) {
        self.storedKeyPool = storedKeyPool
        self.isKnownBike = isKnownBike
        self.allowSilentReconnect = allowSilentReconnect
        self.rng = RNGBox(source: rng)
    }

    /// Non-nil once a key has been selected.
    public var session: SessionCrypto? {
        guard let key = activeSessionKey, let iv = tempIv else { return nil }
        return SessionCrypto(key: key, iv: iv)
    }

    /// Feed one indication received on AUTH_REQUEST (0701). Never crashes on malformed input.
    public mutating func handleAuthIndication(_ value: [UInt8]) -> [Action] {
        guard let iv = tempIv, let secret = tempSecret else {
            return handleM1(value)
        }

        let decrypted: [UInt8]
        do {
            decrypted = try BccuCrypto.decryptControl(value, key: secret, iv: iv)
        } catch {
            return [.log("!! Failed to decrypt control message: \(error)")]
        }
        if decrypted.count < 3 { return [] }
        let cmd = decrypted[2]

        switch cmd {
        case Command.hello:
            if isKnownBike, let pool = storedKeyPool, allowSilentReconnect {
                sessionKeys = pool
                return [.log("cmd=HELLO (known bike) - have persisted key pool, replying GENERATE_KEYS for silent reconnect"),
                        reply(Command.generateKeys, secret: secret, iv: iv)]
            }
            let why = !isKnownBike ? "new" : (storedKeyPool == nil ? "known, no stored pool" : "known, retrying after stall")
            return [.log("cmd=HELLO (\(why) bike) - echoing HELLO; dash decides whether to prompt"),
                    reply(Command.hello, secret: secret, iv: iv)]

        case Command.generateKeys:
            let challenge = Array(decrypted[0..<min(16, decrypted.count)])
            let mirrored = BccuCrypto.buildMirrored(challenge)
            let keys = BccuCrypto.deriveSessionKeys(decryptedChallenge: challenge, mirrored: mirrored,
                                                    tempIv: iv, tempSecret: secret)
            sessionKeys = keys
            return [.log("cmd=GENERATE_KEYS, deriving session keys"),
                    .persistKeyPool(keys),
                    reply(Command.keysGenerated, secret: secret, iv: iv)]

        case 16...31:
            let keyIndex = Int(cmd & 0x0F)
            guard let keys = sessionKeys, keyIndex < keys.count else {
                return [.log("!! Bike selected key index \(keyIndex) but no key pool yet")]
            }
            guard keys[keyIndex].count == 16 else {
                return [.log("!! Key \(keyIndex) has invalid length \(keys[keyIndex].count)")]
            }
            activeSessionKey = keys[keyIndex]
            var actions: [Action] = [reply(Command.keyAckBase | UInt8(keyIndex), secret: secret, iv: iv)]
            if !hasAuthenticated {
                hasAuthenticated = true
                actions.append(.log(">>> AUTHENTICATED <<< (key index \(keyIndex))"))
                actions.append(.authenticated(keyIndex: keyIndex))
            }
            phase = .authenticated(keyIndex: keyIndex)
            return actions

        default:
            return []
        }
    }

    private mutating func handleM1(_ value: [UInt8]) -> [Action] {
        if value.count < 16 { return [] }
        let m1 = Array(value[0..<16])
        let m2 = BccuCrypto.fixed(rng.source.nextBytes(16), 16)
        let (iv, secret) = BccuCrypto.computeTempIvAndSecret(m1: m1, m2: m2)
        tempIv = iv
        tempSecret = secret
        phase = .awaitingControl
        return [.log("Received m1 (bike nonce)"), .writeAuthReply(m2)]
    }

    private func reply(_ command: UInt8, secret: [UInt8], iv: [UInt8]) -> Action {
        let msg = BccuCrypto.buildControlMessage(command: command, rng: rng.source)
        // Key/IV are always 16 bytes here and msg is 16 bytes, so this cannot throw.
        let encrypted = (try? BccuCrypto.encryptControl(msg, key: secret, iv: iv)) ?? msg
        return .writeAuthReply(encrypted)
    }
}
