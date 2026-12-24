#if canImport(CoreBluetooth)
import CoreBluetooth
import XCTest
@testable import DashLink

final class GattQueueTests: XCTestCase {
    private let a = CBUUID(string: "0704"), b = CBUUID(string: "0705"), auth = CBUUID(string: "0702")
    private let queue = DispatchQueue(label: "test.gatt")
    private var gatt: GattQueue!
    private var issued: [(CBUUID, UInt8)] = []
    private var completed: [(CBUUID, Bool)] = []

    override func setUp() {
        gatt = GattQueue(queue: queue)
        gatt.execute = { [unowned self] op in
            if case .write(let u, let d) = op.kind { issued.append((u, d.first ?? 0)) } else { issued.append((op.uuid, 0)) }
            return true
        }
        gatt.onComplete = { [unowned self] op, error in completed.append((op.uuid, error == nil)) }
    }

    private func write(_ u: CBUUID, _ v: UInt8, coalesce: Bool = true, timeout: TimeInterval = 5) {
        gatt.enqueue(.write(u, Data([v])), coalesce: coalesce, label: u.uuidString, timeout: timeout)
    }

    private let authError = NSError(domain: CBATTErrorDomain, code: CBATTError.Code.insufficientAuthentication.rawValue)

    func testOneOperationInFlight() {
        queue.sync {
            write(a, 1); write(b, 2)
            XCTAssertEqual(issued.map(\.1), [1])
            gatt.finish(uuid: b, error: nil) // not the one in flight
            XCTAssertEqual(issued.map(\.1), [1])
            gatt.finish(uuid: a, error: nil)
            XCTAssertEqual(issued.map(\.1), [1, 2])
        }
    }

    func testDisplayWritesCoalesceButAuthRepliesDoNot() {
        queue.sync {
            write(b, 0)
            write(a, 1); write(a, 2)
            write(auth, 8, coalesce: false); write(auth, 9, coalesce: false)
            for u in [b, a, auth, auth] { gatt.finish(uuid: u, error: nil) }
            XCTAssertEqual(issued.map(\.1), [0, 2, 8, 9])
        }
    }

    func testLostCallbackDoesNotStallTheQueue() {
        queue.sync { write(a, 1, timeout: 0.05); write(b, 2) }
        Thread.sleep(forTimeInterval: 0.4)
        queue.sync {
            XCTAssertEqual(issued.map(\.1), [1, 1, 2], "a display write gets a second try")
            XCTAssertEqual(completed.map(\.1), [false], "and is reported once")
        }
    }

    func testFailedDisplayWriteIsSentAgain() {
        let failure = NSError(domain: CBATTErrorDomain, code: CBATTError.Code.unlikelyError.rawValue)
        queue.sync {
            write(a, 1); write(b, 2)
            gatt.finish(uuid: a, error: failure)
            XCTAssertEqual(issued.map(\.1), [1, 1])
            gatt.finish(uuid: a, error: nil)
            gatt.finish(uuid: b, error: nil)
            XCTAssertEqual(completed.map(\.1), [true, true])
            // Not with a newer value waiting, and never for the handshake.
            write(a, 3); write(a, 4)
            gatt.finish(uuid: a, error: failure); gatt.finish(uuid: a, error: nil)
            write(auth, 9, coalesce: false); gatt.finish(uuid: auth, error: failure)
            XCTAssertEqual(issued.map(\.1), [1, 1, 2, 3, 4, 9])
        }
    }

    func testAuthErrorRetriesExactlyOnce() {
        queue.sync { write(a, 1); gatt.finish(uuid: a, error: authError) }
        Thread.sleep(forTimeInterval: GattQueue.retryDelay + 0.3)
        queue.sync {
            XCTAssertEqual(issued.map(\.1), [1, 1])
            gatt.finish(uuid: a, error: authError)
        }
        Thread.sleep(forTimeInterval: GattQueue.retryDelay + 0.3)
        queue.sync {
            XCTAssertEqual(issued.count, 2)
            XCTAssertEqual(completed.map(\.1), [false])
        }
    }

    func testRetryNeverOverwritesANewerValue() {
        queue.sync { write(a, 1); write(a, 2); gatt.finish(uuid: a, error: authError) }
        Thread.sleep(forTimeInterval: GattQueue.retryDelay + 0.3)
        queue.sync {
            gatt.finish(uuid: a, error: nil)
            XCTAssertEqual(issued.map(\.1), [1, 2])
        }
    }

    func testResetDropsEverything() {
        queue.sync {
            write(a, 1); write(b, 2)
            gatt.reset()
            gatt.finish(uuid: a, error: nil)
            XCTAssertEqual(issued.map(\.1), [1])
            write(b, 3)
            XCTAssertEqual(issued.map(\.1), [1, 3])
        }
    }
}
#endif
