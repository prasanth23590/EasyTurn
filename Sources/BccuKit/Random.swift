#if canImport(Security)
import Security
#endif

/// Source of random bytes. A class so that stateful test sources behave like one shared stream.
public protocol RandomSource: AnyObject {
    func nextBytes(_ count: Int) -> [UInt8]
}

/// Cryptographically secure randomness: `SecRandomCopyBytes` on Apple, `SystemRandomNumberGenerator` elsewhere.
public final class SystemRandomSource: RandomSource, @unchecked Sendable {
    public init() {}

    public func nextBytes(_ count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        #if canImport(Security)
        var bytes = [UInt8](repeating: 0, count: count)
        let status = bytes.withUnsafeMutableBytes { raw in
            SecRandomCopyBytes(kSecRandomDefault, count, raw.baseAddress!)
        }
        if status == errSecSuccess { return bytes }
        // SecRandomCopyBytes essentially never fails; fall through to the stdlib generator if it does.
        #endif
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: 0...255, using: &generator) }
    }
}

/// TEST-ONLY deterministic source: emits 0x00, 0x01, ... 0xFF, 0x00, ... The counter persists across calls.
/// Mirrors `CountingSecureRandom` in tools/golden-vectors. Never use in production.
public final class CountingRandomSource: RandomSource, @unchecked Sendable {
    /// The next byte that will be emitted.
    public private(set) var counter: UInt8

    public init(start: UInt8 = 0) { counter = start }

    public func reset(start: UInt8) { counter = start }

    public func nextBytes(_ count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        var out = [UInt8]()
        out.reserveCapacity(count)
        for _ in 0..<count {
            out.append(counter)
            counter = counter &+ 1
        }
        return out
    }
}
