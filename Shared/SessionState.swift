import Foundation
import CoreGraphics

struct SessionState {
    let uid: UInt32
    let loginDone: Bool
    let onConsole: Bool
    let identity: String
    let locked: Bool

    func eligible(uid expected: UInt32, identity expectedIdentity: String) -> Bool {
        expected != 0 && uid == expected && loginDone && onConsole &&
        !identity.isEmpty && identity == expectedIdentity
    }
}

extension SessionState {
    static func decode(_ fields: [String: Any]) -> SessionState? {
        guard let user = fields["kCGSSessionUserIDKey"] as? NSNumber,
              CFGetTypeID(user) != CFBooleanGetTypeID(),
              user.doubleValue == Double(user.uint32Value),
              let identity = fields["CGSSessionUniqueSessionUUID"] as? String, !identity.isEmpty,
              let done = fields["kCGSessionLoginDoneKey"] as? Bool,
              let console = fields["kCGSSessionOnConsoleKey"] as? Bool else { return nil }
        // WindowServer omits the lock flag on the observed unlocked desktop.
        // A present but unreadable flag must never stand for "unlocked".
        let locked: Bool
        if let flag = fields["CGSSessionScreenIsLocked"] {
            guard let known = flag as? Bool else { return nil }
            locked = known
        } else { locked = false }
        return SessionState(uid: user.uint32Value, loginDone: done, onConsole: console,
                            identity: identity, locked: locked)
    }
}

func session() -> SessionState? {
    guard let fields = CGSessionCopyCurrentDictionary() as? [String: Any] else { return nil }
    return SessionState.decode(fields)
}
