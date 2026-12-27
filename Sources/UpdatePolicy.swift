import Foundation

struct UpdatePolicy {
    let activeTasks: Int
    let ownsUnlock: Bool
    let unlocking: Bool
    let configuring: Bool
    let eligible: Bool

    var canRestart: Bool {
        eligible && activeTasks == 0 && !ownsUnlock && !unlocking && !configuring
    }
}

// Keep retries in one place. Once Sparkle asks to restart we must stop
// accepting new leases before invoking its completion handler.
final class RestartGate {
    private var deferred: (() -> Void)?
    private(set) var restarting = false
    var waiting: Bool { deferred != nil }
    func markRelaunch() { restarting = true }

    func permits(_ command: String) -> Bool {
        // Preserve revocation and relocking throughout a deferred restart.
        if ["status", "end", "lock", "pause"].contains(command) { return true }
        if restarting { return false }
        return !waiting || command == "renew"
    }

    func postpone(ifUnsafe policy: UpdatePolicy, resume: @escaping () -> Void) -> Bool {
        if policy.canRestart {
            restarting = true
            return false
        }
        deferred = resume
        return true
    }
    func retry(_ policy: UpdatePolicy) {
        guard policy.canRestart, let handler = deferred else { return }
        deferred = nil
        restarting = true
        handler()
    }
    func reset() {
        deferred = nil
        restarting = false
    }
}
