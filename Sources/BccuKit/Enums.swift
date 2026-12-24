/// Turn icon codes (TURN_ICON byte 1). Case names are lowerCamel versions of the Kotlin enum
/// `BccuProtocol.TurnIcon`; `wireName` returns the exact Kotlin enum name.
public enum TurnIcon: UInt8, CaseIterable, Sendable {
    case unknown = 0
    case undefined = 1
    case goStraight = 2
    case uturnRight = 3
    case uturnLeft = 4
    case keepRight = 5
    case lightRight = 6
    case quiteRight = 7
    case heavyRight = 8
    case keepMiddle = 9
    case keepLeft = 10
    case lightLeft = 11
    case quiteLeft = 12
    case heavyLeft = 13
    case enterHighwayRightLane = 14
    case enterHighwayLeftLane = 15
    case leaveHighwayRightLane = 16
    case leaveHighwayLeftLane = 17
    case highwayKeepRight = 18
    case highwayKeepLeft = 19
    case start = 20
    case end = 21
    case ferry = 22
    case passStation = 23
    case headTo = 24
    case changeLine = 25
    case rabSect1RH = 26
    case rabSect2RH = 27
    case rabSect3RH = 28
    case rabSect4RH = 29
    case rabSect5RH = 30
    case rabSect6RH = 31
    case rabSect7RH = 32
    case rabSect8RH = 33
    case rabSect9RH = 34
    case rabSect10RH = 35
    case rabSect11RH = 36
    case rabSect12RH = 37
    case rabSect13RH = 38
    case rabSect14RH = 39
    case rabSect15RH = 40
    case rabSect16RH = 41
    case rabSect1LH = 42
    case rabSect2LH = 43
    case rabSect3LH = 44
    case rabSect4LH = 45
    case rabSect5LH = 46
    case rabSect6LH = 47
    case rabSect7LH = 48
    case rabSect8LH = 49
    case rabSect9LH = 50
    case rabSect10LH = 51
    case rabSect11LH = 52
    case rabSect12LH = 53
    case rabSect13LH = 54
    case rabSect14LH = 55
    case rabSect15LH = 56
    case rabSect16LH = 57

    /// Exact Kotlin enum constant name, e.g. "GO_STRAIGHT", "RAB_SECT_3_LH".
    public var wireName: String { TurnIcon.wireNames[Int(rawValue)] }

    private static let wireNames: [String] = [
        "UNKNOWN",
        "UNDEFINED",
        "GO_STRAIGHT",
        "UTURN_RIGHT",
        "UTURN_LEFT",
        "KEEP_RIGHT",
        "LIGHT_RIGHT",
        "QUITE_RIGHT",
        "HEAVY_RIGHT",
        "KEEP_MIDDLE",
        "KEEP_LEFT",
        "LIGHT_LEFT",
        "QUITE_LEFT",
        "HEAVY_LEFT",
        "ENTER_HIGHWAY_RIGHT_LANE",
        "ENTER_HIGHWAY_LEFT_LANE",
        "LEAVE_HIGHWAY_RIGHT_LANE",
        "LEAVE_HIGHWAY_LEFT_LANE",
        "HIGHWAY_KEEP_RIGHT",
        "HIGHWAY_KEEP_LEFT",
        "START",
        "END",
        "FERRY",
        "PASS_STATION",
        "HEAD_TO",
        "CHANGE_LINE",
        "RAB_SECT_1_RH",
        "RAB_SECT_2_RH",
        "RAB_SECT_3_RH",
        "RAB_SECT_4_RH",
        "RAB_SECT_5_RH",
        "RAB_SECT_6_RH",
        "RAB_SECT_7_RH",
        "RAB_SECT_8_RH",
        "RAB_SECT_9_RH",
        "RAB_SECT_10_RH",
        "RAB_SECT_11_RH",
        "RAB_SECT_12_RH",
        "RAB_SECT_13_RH",
        "RAB_SECT_14_RH",
        "RAB_SECT_15_RH",
        "RAB_SECT_16_RH",
        "RAB_SECT_1_LH",
        "RAB_SECT_2_LH",
        "RAB_SECT_3_LH",
        "RAB_SECT_4_LH",
        "RAB_SECT_5_LH",
        "RAB_SECT_6_LH",
        "RAB_SECT_7_LH",
        "RAB_SECT_8_LH",
        "RAB_SECT_9_LH",
        "RAB_SECT_10_LH",
        "RAB_SECT_11_LH",
        "RAB_SECT_12_LH",
        "RAB_SECT_13_LH",
        "RAB_SECT_14_LH",
        "RAB_SECT_15_LH",
        "RAB_SECT_16_LH",
    ]
}

/// Notification banner icons (NOTIFICATION byte 1).
public enum NotificationIcon: UInt8, CaseIterable, Sendable {
    case unknown = 0
    case rerouting = 1
    case waypoint = 2
    case targetReached = 3
    case gpsLost = 4
    case warning = 5
    case information = 6
    case speed = 7

    /// Kotlin enum constant name (`NOTIFICATION_REROUTING`, `NOTIFICATION_WAYPOINT`, ...).
    public var wireName: String {
        switch self {
        case .unknown: return "UNKNOWN"
        case .rerouting: return "NOTIFICATION_REROUTING"
        case .waypoint: return "NOTIFICATION_WAYPOINT"
        case .targetReached: return "TARGET_REACHED"
        case .gpsLost: return "GPS_LOST"
        case .warning: return "WARNING"
        case .information: return "INFORMATION"
        case .speed: return "SPEED"
        }
    }
}

/// Visibility byte. NOT a boolean: FULL = 3, HALF = 2, OFF = 1.
public enum Visibility: UInt8, Sendable {
    case off = 1
    case half = 2
    case full = 3
}
