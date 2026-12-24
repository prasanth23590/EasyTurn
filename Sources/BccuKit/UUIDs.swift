/// GATT UUIDs (uppercase strings, suitable for `CBUUID(string:)`).
public enum BccuUUIDs {
    public static func make(_ suffix: String) -> String {
        "71CED1AC-\(suffix.uppercased())-44F5-9454-806FF70B3E02"
    }

    public static let mainService = make("0700")
    public static let authRequest = make("0701")
    public static let authReply = make("0702")
    public static let navigationState = make("0703")
    public static let turnIcon = make("0704")
    public static let turnDistance = make("0705")
    public static let turnInfo = make("0706")
    public static let turnRoad = make("0707")
    public static let eta = make("0708")
    public static let remainingDistance = make("0709")
    public static let notification = make("070A")
    public static let tbtNavRequest = make("070B")
    public static let tbtNavResponse = make("070C")
    public static let lastDestination = make("070D")
    public static let favorite = make("070E")
    public static let activeWaypoint = make("0711")

    public static let baseService = make("0000")
    public static let baseGetVinRequest = make("0001")
    public static let baseVin = make("0002")

    public static let rcmService = make("0100")
    public static let rcmRemoteControl = make("0103")

    public static let prpcService = make("0600")
    public static let prpcRequest = make("0601")
    public static let prpcResponse = make("0602")
    public static let prpcNotification = make("0603")

    /// Bluetooth SIG Device Information service.
    public static let deviceInfoService = "180A"
}
