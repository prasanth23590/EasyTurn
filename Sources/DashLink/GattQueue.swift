#if canImport(CoreBluetooth)
import Foundation
import CoreBluetooth
import BccuKit

struct GattOp {
    enum Kind {
        case write(CBUUID, Data)
        case cccd(CBUUID, indication: Bool)
        case read(CBUUID)
    }

    var kind: Kind
    /// Display writes: a newer queued write to the same characteristic replaces an older one.
    var coalesce: Bool
    var label: String
    var detail: String
    var retried = false
    var timeout: TimeInterval = GattQueue.opTimeout
    /// Applied to the UI's picture of the dash once the write is acknowledged.
    var mirror: (@Sendable (inout DashMirror) -> Void)?

    var uuid: CBUUID {
        switch kind {
        case .write(let u, _): return u
        case .cccd(let u, _): return u
        case .read(let u): return u
        }
    }

    var isWrite: Bool {
        if case .write = kind { return true }
        return false
    }
}

enum GattQueueError: Error {
    case timeout
    case notIssued
}

/// Serial GATT operation queue. Exactly one op is in flight; the next one starts only from a
/// completion callback (or the 5 s timeout). NOT thread-safe: every call must be made on `queue`.
final class GattQueue {
    static let opTimeout: TimeInterval = 5
    static let retryDelay: TimeInterval = 1

    private let queue: DispatchQueue
    private var pending: [GattOp] = []
    private var inFlight: GattOp?
    private var timeout: DispatchWorkItem?
    private var generation = 0
    private var retryHold = false

    /// Issue the op to CoreBluetooth. Return false if it could not be issued (no characteristic...).
    var execute: ((GattOp) -> Bool)?
    var onLog: ((String) -> Void)?
    /// Called for every finished op (success, error, timeout, or never issued).
    var onComplete: ((GattOp, Error?) -> Void)?
    /// Called when an op failed with insufficientAuthentication/Encryption (before the retry).
    var onAuthIssue: ((GattOp) -> Void)?

    init(queue: DispatchQueue) {
        self.queue = queue
    }

    func enqueue(_ kind: GattOp.Kind, coalesce: Bool = false, label: String, detail: String = "",
                 timeout: TimeInterval = GattQueue.opTimeout,
                 mirror: (@Sendable (inout DashMirror) -> Void)? = nil) {
        let op = GattOp(kind: kind, coalesce: coalesce, label: label, detail: detail, timeout: timeout, mirror: mirror)
        if coalesce {
            let before = pending.count
            pending.removeAll { $0.coalesce && $0.isWrite && $0.uuid == op.uuid }
            if pending.count != before {
                onLog?("coalesced: dropped older queued write for \(label)")
            }
        }
        pending.append(op)
        pump()
    }

    func isReadInFlight(_ uuid: CBUUID) -> Bool {
        if let op = inFlight, case .read(let u) = op.kind { return u == uuid }
        return false
    }

    /// Drop everything (disconnect, power off, handshake recovery).
    func reset() {
        pending.removeAll()
        inFlight = nil
        timeout?.cancel()
        timeout = nil
        generation += 1
        retryHold = false
    }

    /// Completion callback from CoreBluetooth for the op in flight on `uuid`.
    func finish(uuid: CBUUID, error: Error?) {
        guard let op = inFlight, op.uuid == uuid else {
            onLog?("completion for \(uuid.uuidString) with no matching op in flight (ignored)")
            return
        }
        timeout?.cancel()
        timeout = nil
        inFlight = nil

        if let error = error {
            let ns = error as NSError
            let authError = ns.domain == CBATTErrorDomain &&
                (ns.code == CBATTError.Code.insufficientAuthentication.rawValue ||
                 ns.code == CBATTError.Code.insufficientEncryption.rawValue)
            if authError && !op.retried {
                onLog?("\(op.label) failed: \(ns.localizedDescription) (ATT \(ns.code)); retrying once after \(Int(Self.retryDelay)) s")
                onAuthIssue?(op)
                var again = op
                again.retried = true
                // If a newer value for this label is already waiting, the old one is not worth retrying.
                if !(op.coalesce && pending.contains { $0.coalesce && $0.uuid == op.uuid }) {
                    pending.insert(again, at: 0)
                }
                retryHold = true
                let gen = generation
                queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                    guard let self = self, self.generation == gen else { return }
                    self.retryHold = false
                    self.pump()
                }
                return
            }
            onLog?("\(op.label) failed: \(ns.domain) \(ns.code) \(ns.localizedDescription)")
            if retryDisplayWrite(op) { return pump() }
        }
        onComplete?(op, error)
        pump()
    }

    private func pump() {
        guard inFlight == nil, !retryHold else { return }
        while !pending.isEmpty {
            let op = pending.removeFirst()
            inFlight = op
            armTimeout(for: op)
            if execute?(op) == true { return }
            timeout?.cancel()
            timeout = nil
            inFlight = nil
            onLog?("\(op.label) could not be issued")
            onComplete?(op, GattQueueError.notIssued)
        }
    }

    /// A lost arrow must not leave the old one beside a new distance. One more try, unless a newer value is waiting anyway.
    private func retryDisplayWrite(_ op: GattOp) -> Bool {
        guard op.coalesce, op.isWrite else { return false }
        if pending.contains(where: { $0.coalesce && $0.isWrite && $0.uuid == op.uuid }) { return true }
        guard !op.retried else { return false }
        onLog?("\(op.label): sending once more")
        var again = op
        again.retried = true
        pending.insert(again, at: 0)
        return true
    }

    private func armTimeout(for op: GattOp) {
        timeout?.cancel()
        let gen = generation
        let item = DispatchWorkItem { [weak self] in
            guard let self = self, self.generation == gen, let current = self.inFlight else { return }
            self.onLog?("!! \(current.label) timed out after \(Int(current.timeout)) s - moving on")
            self.inFlight = nil
            self.timeout = nil
            if !self.retryDisplayWrite(current) { self.onComplete?(current, GattQueueError.timeout) }
            self.pump()
        }
        timeout = item
        queue.asyncAfter(deadline: .now() + op.timeout, execute: item)
    }
}
#endif
