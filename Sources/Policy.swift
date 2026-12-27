import Foundation

struct LeaseBook {
    static let maximumTTL: Double = 900
    var leases: [String: Double] = [:]
    var ownsUnlock = false
    private(set) var lockPending = false

    mutating func begin(token: String, ttl: Double, now: Double) throws {
        guard !lockPending else { throw SessionError.lockFailed }
        guard ttl.isFinite, ttl >= 30, ttl <= Self.maximumTTL else { throw SessionError.invalidTTL }
        guard leases.count < 16 else { throw SessionError.tooManyTasks }
        leases[token] = now + ttl
    }
    mutating func renew(token: String, ttl: Double, now: Double) throws {
        guard let expiry = leases[token], expiry > now else { throw SessionError.unknownLease }
        guard !lockPending else { throw SessionError.lockFailed }
        guard ttl.isFinite, ttl >= 30, ttl <= Self.maximumTTL else { throw SessionError.invalidTTL }
        leases[token] = now + ttl
    }
    mutating func end(token: String) throws {
        guard leases.removeValue(forKey: token) != nil else { throw SessionError.unknownLease }
    }
    mutating func expire(now: Double) {
        leases = leases.filter { $0.value > now }
    }
    // Revoke first. A failed lock must never leave valid access behind.
    mutating func requestLock() {
        leases.removeAll()
        lockPending = true
    }
    var shouldRelock: Bool { lockPending || (ownsUnlock && leases.isEmpty) }
    mutating func clear() {
        leases.removeAll()
        ownsUnlock = false
        lockPending = false
    }
}

// A sleeping Mac must not extend a task's access. ContinuousClock also
// avoids changing lease durations when the wall clock is adjusted.
struct TaskClock {
    let start: ContinuousClock.Instant
    init(start: ContinuousClock.Instant = .now) { self.start = start }
    func seconds(at instant: ContinuousClock.Instant = .now) -> TimeInterval {
        let delta = (instant - start).components
        return Double(delta.seconds) + Double(delta.attoseconds) / 1e18
    }
}

enum SessionError: String, Error {
    case settings = "Could not save local settings. Verify the helper before relying on it."
    case updating = "An update is waiting to restart. Try again after Mac Session Helper reopens."
    case invalidTTL = "Lease duration must be 30 to 900 seconds."
    case tooManyTasks = "Too many active desktop tasks."
    case unknownLease = "Lease is missing or expired. Start a new task explicitly."
    case unsafeSession = "No eligible, already logged-in console session."
    case notConfigured = "Complete Mac Session Helper setup locally first."
    case disabled = "Unlocking is paused. Resume it locally in Mac Session Helper."
    case accessibility = "Grant Accessibility access to Mac Session Helper in System Settings."
    case credential = "The local Keychain credential is unavailable. Open local setup."
    case inputTarget = "Could not verify the loginwindow password field. No password was typed."
    case displayWake = "The display did not become ready for input. No password was typed."
    case interruptedInput = "The unlock attempt was interrupted by a session or secure-field focus change. Input may have started. Further attempts are blocked until local setup."
    case unlockFailed = "Unlock was not verified. Further attempts are blocked until local setup."
    case lockFailed = "Lock was not verified."
    case invalidRequest = "Invalid request."
}

// Require continuous focus, restarting the stability window on any loss.
struct StableFocus {
    private var since: Double?
    private var lastObservation: Double?
    mutating func observe(_ focused: Bool, at now: Double) -> Bool {
        defer { lastObservation = now }
        if let lastObservation, now - lastObservation > 1 { since = nil }
        guard focused else { since = nil; return false }
        if since == nil { since = now }
        return now - since! >= 0.5
    }
}

// A stale secure AX field can remain available while the display is asleep.
// Require a continuous awake interval before even checking password focus.
struct DisplayReadiness {
    private var awakeSince: Double?
    mutating func observe(awake: Bool, at now: Double) -> Bool {
        guard awake else { awakeSince = nil; return false }
        if awakeSince == nil { awakeSince = now }
        return now - awakeSince! >= 2
    }
}
