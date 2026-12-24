/// Buttons of the handlebar control, as bits in the RCM value (0103). From the reference's `HandlebarButton`; all four confirmed on a 2026 390.
public enum HandlebarButton: Int, CaseIterable, Codable, Sendable {
    case set = 0, back = 1, down = 2, up = 3
}

/// Turns decrypted RCM values into button presses. The dash sends one value when a button goes down and one when it comes up, and only in
/// its Remote Control Mode, where the buttons do nothing on the dash itself. So a plain press is free to use.
public struct RemoteControl: Sendable {
    /// Holding BACK switches the mode on and off, so only a short BACK is a press.
    public static let longPress = 0.8

    /// The dash is in Remote Control Mode.
    public private(set) var isOn = false
    public private(set) var pressed: Set<HandlebarButton> = []
    private var backSince: Double?

    public init() {}

    /// `[active][mask]`. The mask means nothing unless active is 0xFF (reference field note: garbage otherwise).
    public static func pressed(_ plain: [UInt8]) -> Set<HandlebarButton> {
        guard plain.count >= 2, plain[0] == 0xFF else { return [] }
        return Set(HandlebarButton.allCases.filter { plain[1] >> UInt8($0.rawValue) & 1 == 1 })
    }

    /// Returns the button that was just pressed. UP, DOWN and SET count when they go down, BACK when it comes up soon enough.
    public mutating func update(_ plain: [UInt8], at time: Double) -> HandlebarButton? {
        guard plain.count >= 2 else { return nil }
        let wasOn = isOn, before = pressed
        isOn = plain[0] == 0xFF
        pressed = Self.pressed(plain)
        guard isOn, wasOn else {
            // The mode has just changed. A BACK that is still down belongs to that, not to the rider's shortcuts.
            backSince = nil
            return nil
        }
        if pressed.contains(.back), !before.contains(.back) { backSince = time }
        if !pressed.contains(.back), let since = backSince {
            backSince = nil
            if time - since < Self.longPress { return .back }
        }
        return [.up, .down, .set].first { pressed.contains($0) && !before.contains($0) }
    }
}
