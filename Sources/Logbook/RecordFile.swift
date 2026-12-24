import Foundation

public enum RecordOutcome: Equatable, Sendable {
    case missing, loaded
    /// The file was damaged and the copy from an earlier launch took its place.
    case restored
    /// Damaged, and no usable copy. The damaged file is kept beside it.
    case damaged
    /// It exists but cannot be opened, for example before the first unlock after a restart. Do not write; try again later.
    case locked
}

/// A JSON file that must never be replaced by an empty one just because it could not be read.
public struct RecordFile<Value: Codable> {
    public let url: URL
    private var backup: URL { url.appendingPathExtension("bak") }

    public init(folder: URL, name: String) { url = folder.appendingPathComponent(name) }

    public func load() -> (value: Value?, outcome: RecordOutcome) {
        let files = FileManager.default
        guard files.fileExists(atPath: url.path) else { return (nil, .missing) }
        guard let data = try? Data(contentsOf: url) else { return (nil, .locked) }
        if let value = try? JSONDecoder().decode(Value.self, from: data) {
            try? data.write(to: backup, options: RecordWriting.options)
            return (value, .loaded)
        }
        let aside = url.appendingPathExtension("damaged")
        try? files.removeItem(at: aside)
        try? files.moveItem(at: url, to: aside)
        if let copy = try? Data(contentsOf: backup), let value = try? JSONDecoder().decode(Value.self, from: copy) {
            try? copy.write(to: url, options: RecordWriting.options)
            return (value, .restored)
        }
        return (nil, .damaged)
    }

    public func save(_ value: Value) { RecordWriting.save(value, to: url) }

    /// After the rider deletes something, no old copy may keep it.
    public func forgetCopies() {
        for ext in ["bak", "damaged"] { try? FileManager.default.removeItem(at: url.appendingPathExtension(ext)) }
    }
}

public enum RecordWriting {
    /// Readable after the first unlock, because trips are saved with the phone locked.
    public static var options: Data.WritingOptions {
        #if os(iOS)
        [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        .atomic
        #endif
    }

    public static func save<T: Encodable>(_ value: T, to url: URL) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: options)
    }
}
