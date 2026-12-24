#if canImport(CoreBluetooth)
import Foundation
import Security
import BccuKit

/// What we remember about one bike.
public struct PairingRecord: Codable, Equatable, Sendable {
    /// 16 session keys of 16 bytes each, persisted when the dash sends GENERATE_KEYS.
    public var keyPool: [[UInt8]]?
    /// Set once a handshake reached AUTHENTICATED.
    public var pairedBefore: Bool
    public var deviceName: String?

    public init(keyPool: [[UInt8]]? = nil, pairedBefore: Bool = false, deviceName: String? = nil) {
        self.keyPool = keyPool
        self.pairedBefore = pairedBefore
        self.deviceName = deviceName
    }
}

/// Keychain storage keyed by `CBPeripheral.identifier.uuidString`.
/// `kSecClassGenericPassword`, service `ktmeasyconnect.keypool`, `AfterFirstUnlockThisDeviceOnly`
/// so background reconnects work while the phone is locked.
public enum KeyPoolStore {
    // Named after the app's first name. Changing either one loses the pairing.
    public static let service = "ktmeasyconnect.keypool"
    private static let lastPeripheralKey = "ktmeasyconnect.lastPeripheral"
    private static let lock = NSLock()

    private static func baseQuery(_ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public static func load(_ id: UUID) -> PairingRecord? {
        lock.lock(); defer { lock.unlock() }
        return loadUnlocked(id)
    }

    private static func loadUnlocked(_ id: UUID) -> PairingRecord? {
        var query = baseQuery(id.uuidString)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return try? JSONDecoder().decode(PairingRecord.self, from: data)
    }

    @discardableResult
    public static func save(_ record: PairingRecord, for id: UUID) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        return saveUnlocked(record, for: id)
    }

    private static func saveUnlocked(_ record: PairingRecord, for id: UUID) -> OSStatus {
        guard let data = try? JSONEncoder().encode(record) else { return errSecParam }
        let account = id.uuidString
        let status = SecItemUpdate(baseQuery(account) as CFDictionary,
                                   [kSecValueData as String: data] as CFDictionary)
        if status == errSecItemNotFound {
            var add = baseQuery(account)
            add[kSecValueData as String] = data
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            return SecItemAdd(add as CFDictionary, nil)
        }
        return status
    }

    /// Read-modify-write one record.
    @discardableResult
    public static func update(_ id: UUID, _ change: (inout PairingRecord) -> Void) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        var record = loadUnlocked(id) ?? PairingRecord()
        change(&record)
        return saveUnlocked(record, for: id)
    }

    @discardableResult
    public static func delete(_ id: UUID) -> OSStatus {
        lock.lock(); defer { lock.unlock() }
        return SecItemDelete(baseQuery(id.uuidString) as CFDictionary)
    }

    /// The last bike, but only if pairing with it was completed at least once.
    public static var pairedPeripheralID: UUID? {
        guard let id = lastPeripheralID, load(id)?.pairedBefore == true else { return nil }
        return id
    }

    /// The bike we reconnect to on launch.
    public static var lastPeripheralID: UUID? {
        get {
            guard let s = UserDefaults.standard.string(forKey: lastPeripheralKey) else { return nil }
            return UUID(uuidString: s)
        }
        set {
            if let v = newValue {
                UserDefaults.standard.set(v.uuidString, forKey: lastPeripheralKey)
            } else {
                UserDefaults.standard.removeObject(forKey: lastPeripheralKey)
            }
        }
    }
}
#endif
