#if canImport(CoreBluetooth)
import Foundation
import os
import BccuKit

/// One line of the log, as shown in the Debug screen and written to the log file.
public struct LogLine: Identifiable, Hashable, Sendable {
    public let id: Int
    public let time: String
    public let tag: String
    public let text: String

    public var formatted: String { "\(time) [\(tag)] \(text)" }
}

/// Timestamped, tagged log. Tags used: `BLE`, `Auth`, `Dash`, `Probe`, `UI`.
///
/// `log(_:_:)` is synchronous and thread-safe (it only stamps the time and yields into an ordered
/// stream), so call sites on the BLE queue never need `await` and line order is preserved.
/// The actor drains the stream into an in-memory ring (about 5,000 lines) and appends to
/// `Documents/Logs/dash-YYYYMMDD-HHmmss.log`.
public actor DashLog {
    public static let shared = DashLog()

    /// The log file of this launch. Pass it to `ShareLink` to export.
    public nonisolated let fileURL: URL

    /// UserDefaults key. Lines go to a file only while this is on; the in-app log view always works.
    public static let savingKey = "diagnostics.save"
    private let directory: URL

    private struct Pending: Sendable {
        let date: Date
        let tag: String
        let text: String
    }

    private nonisolated let input: AsyncStream<Pending>.Continuation
    private let maxLines = 5_000
    private var ring: [LogLine] = []
    private var nextID = 0
    private var fileHandle: FileHandle?
    private var observers: [UUID: AsyncStream<LogLine>.Continuation] = [:]
    private let timeFormatter: DateFormatter
    private let osLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "EasyTurn", category: "dash")

    private init() {
        let stamp = DateFormatter()
        stamp.locale = Locale(identifier: "en_US_POSIX")
        stamp.dateFormat = "yyyyMMdd-HHmmss"

        let time = DateFormatter()
        time.locale = Locale(identifier: "en_US_POSIX")
        time.dateFormat = "HH:mm:ss.SSS"
        timeFormatter = time

        let fm = FileManager.default
        let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first ?? fm.temporaryDirectory
        let dir = docs.appendingPathComponent("Logs", isDirectory: true)
        directory = dir
        Self.pruneOldLogs(in: dir, before: stamp.string(from: Date().addingTimeInterval(-7 * 86_400)))
        let url = dir.appendingPathComponent("dash-\(stamp.string(from: Date())).log")
        fileURL = url
        if UserDefaults.standard.bool(forKey: Self.savingKey) { fileHandle = Self.open(url) }

        let (stream, continuation) = AsyncStream.makeStream(of: Pending.self, bufferingPolicy: .unbounded)
        input = continuation
        Task { [self] in await self.drain(stream) }
    }

    private static func open(_ url: URL) -> FileHandle? {
        let fm = FileManager.default
        try? fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if !fm.fileExists(atPath: url.path) { fm.createFile(atPath: url.path, contents: nil) }
        let handle = try? FileHandle(forWritingTo: url)
        _ = try? handle?.seekToEnd()
        return handle
    }

    /// On: saves from the start of this launch. Off: stops and deletes every saved log.
    public func setSaving(_ on: Bool) {
        if on, fileHandle == nil {
            fileHandle = Self.open(fileURL)
            try? fileHandle?.write(contentsOf: Data(ring.map { $0.formatted + "\n" }.joined().utf8))
        } else if !on {
            try? fileHandle?.close()
            fileHandle = nil
            try? FileManager.default.removeItem(at: directory)
        }
    }

    /// Nothing older than 7 days, and at most 30 files (one per launch). Names sort by date.
    private static func pruneOldLogs(in dir: URL, before oldest: String) {
        let fm = FileManager.default
        let logs = ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.lastPathComponent.hasPrefix("dash-") }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        for (i, log) in logs.enumerated() where i >= 29 || log.lastPathComponent < "dash-\(oldest)" { try? fm.removeItem(at: log) }
    }

    /// Thread-safe, ordered, non-blocking.
    public nonisolated func log(_ tag: String, _ text: String) {
        input.yield(Pending(date: Date(), tag: tag, text: text))
    }

    /// Returns the current ring plus a stream of every later line.
    public func subscribe() -> (snapshot: [LogLine], updates: AsyncStream<LogLine>) {
        let id = UUID()
        let (stream, continuation) = AsyncStream.makeStream(of: LogLine.self, bufferingPolicy: .bufferingNewest(2_000))
        observers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.removeObserver(id) }
        }
        return (ring, stream)
    }

    public func snapshot() -> [LogLine] { ring }

    private func removeObserver(_ id: UUID) { observers[id] = nil }

    private func drain(_ stream: AsyncStream<Pending>) async {
        for await p in stream {
            let line = LogLine(id: nextID, time: timeFormatter.string(from: p.date), tag: p.tag, text: p.text)
            nextID += 1
            ring.append(line)
            if ring.count > maxLines + 250 { ring.removeFirst(ring.count - maxLines) }
            if let data = (line.formatted + "\n").data(using: .utf8) {
                try? fileHandle?.write(contentsOf: data)
            }
            osLog.debug("[\(line.tag, privacy: .public)] \(line.text, privacy: .private)")
            for (_, c) in observers { c.yield(line) }
        }
    }
}
#endif
