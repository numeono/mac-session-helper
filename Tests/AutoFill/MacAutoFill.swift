import AppKit

@main struct VerifyAutoFill {
    static func main() throws {
        precondition(Vault.disablePrompts())
        let vault = Vault(service: "com.madsfeiring.sensitivefields.mac-autofill.test")
        let ref = UUID()
        let marker = UUID().uuidString
        defer { try? vault.delete(ref) }
        for invalid in ["", String(repeating: "x", count: 1025)] {
            do {
                try vault.enroll(invalid, ref: ref)
                preconditionFailure("Invalid enrollment accepted")
            } catch VaultError.invalidRequest {}
        }
        let absent = try !vault.isEnrolled(ref)
        precondition(absent)
        try vault.enroll(marker, ref: ref)
        do {
            try vault.enroll(UUID().uuidString, ref: ref)
            preconditionFailure("Existing enrollment replaced")
        } catch VaultError.storageFailed {}
        let present = try vault.isEnrolled(ref)
        let result = try vault.read(ref)
        precondition(present && result == marker)
        try vault.delete(ref)
        let deleted = try !vault.isEnrolled(ref)
        precondition(deleted)
        do {
            _ = try vault.read(ref)
            preconditionFailure("Deleted item still readable")
        } catch VaultError.storageFailed {}
        print("PASS isolated Keychain enrollment, invalid input and overwrite rejection, ACL, retrieval and deletion")
        try checkPreviousEnrollments()
        for focus in [true, false, nil] as [Bool?] {
            for enabled in [true, false, nil] as [Bool?] {
                for placeholder in ["Password", "Passcode", nil] as [String?] {
                    for empty in [true, false, nil] as [Bool?] {
                        let state = PasswordFieldState(focused: focus, enabled: enabled,
                                                       placeholder: placeholder)
                        var inspected = false
                        func checkEmpty() -> Bool? { inspected = true; return empty }
                        let eligible = focus == true && enabled == true && placeholder == "Password"
                        precondition(state.supported(empty: checkEmpty()) == (eligible && empty == true))
                        precondition(inspected == eligible)
                    }
                }
            }
        }
        print("PASS missing or incompatible prompt metadata rejected across 81 combinations")
        let host = Host.authorization
        func accepts(_ names: [String], _ count: Int = 1) -> Bool {
            host.accepts(accounts: names, secureCount: count, short: "sample", full: "Sample User")
        }
        precondition(accepts(["sample"]) && accepts(["Sample User"]))
        precondition(!accepts(["other"]) && !accepts([]) && !accepts([""]))
        precondition(!accepts(["sample", "sample"]) && !accepts(["sample"], 2) && !accepts(["sample"], 0))
        precondition(!accepts(["sample "]) && !accepts(["SAMPLE"]))
        precondition(Host.verified(getpid()) == nil && Host.verified(-1) == nil)
        precondition(Host.local.accepts(accounts: [], secureCount: 1, short: "sample", full: "Sample"))
        precondition(!Host.local.accepts(accounts: [], secureCount: 2, short: "sample", full: "Sample"))
        precondition(!Host.local.accepts(accounts: ["sample"], secureCount: 1, short: "sample", full: "Sample"))
        precondition(!Host.local.accepts(accounts: ["other"], secureCount: 1, short: "sample", full: "Sample"))
        var gate = OncePerPrompt<Int>()
        let start = ContinuousClock.now
        precondition(!gate.ready(1, now: start))
        precondition(!gate.ready(nil, now: start + .milliseconds(450)))
        precondition(!gate.ready(1, now: start + .seconds(1)))
        precondition(!gate.ready(1, now: start + .milliseconds(1450)))
        precondition(gate.ready(1, now: start + .seconds(2)))
        precondition(!gate.ready(nil, now: start + .seconds(3)))
        precondition(!gate.ready(1, now: start + .seconds(4)))
        precondition(!gate.ready(1, now: start + .seconds(5)))
        precondition(!gate.ready(2, now: start + .seconds(6)))
        precondition(!gate.ready(2, now: start + .milliseconds(6499)))
        precondition(gate.ready(2, now: start + .milliseconds(6500)))
        precondition(!gate.ready(2, now: start + .seconds(7)))
        precondition(!gate.ready(3, now: start + .seconds(8)))
        precondition(!gate.ready(3, now: start + .seconds(18)))
        gate.resetFocus()
        precondition(!gate.ready(3, now: start + .milliseconds(18_600)))
        precondition(gate.ready(3, now: start + .milliseconds(19_100)))
        gate.resetFocus()
        precondition(!gate.ready(3, now: start + .seconds(20)))
        precondition(!gate.ready(3, now: start + .milliseconds(20_550)))
        print("PASS stale observations and interrupted prompt focus cannot authorize a fill")
        print("PASS process rejection, account selection, stable focus and duplicate prevention")
    }

    static func checkPreviousEnrollments() throws {
        // Use the real service naming scheme with a unique test suffix. No
        // test may query a real service or use the production account UUID.
        let suffix = ".test." + UUID().uuidString
        let old = Vault(service: "com.madsfeiring.sensitivefields.mac-autofill.v1" + suffix)
        let prior = Vault(service: "com.madsfeiring.sensitivefields.mac-autofill.embedded.v1" + suffix)
        let new = Vault(service: Vault.embeddedService + suffix)
        precondition(Set([old.service, prior.service, new.service]).count == 3)
        let sameAccount = UUID()
        let original = UUID().uuidString, previous = UUID().uuidString, replacement = UUID().uuidString
        defer {
            try? new.delete(sameAccount)
            try? prior.delete(sameAccount)
            try? old.delete(sameAccount)
        }
        try old.enroll(original, ref: sameAccount)
        try prior.enroll(previous, ref: sameAccount)
        let canEnroll = try !new.isEnrolled(sameAccount)
        precondition(canEnroll)
        try new.enroll(replacement, ref: sameAccount)
        let bundled = try new.read(sameAccount)
        precondition(bundled == replacement)
        try new.delete(sameAccount)
        let unaffected = try old.read(sameAccount)
        let previousAfterDelete = try prior.read(sameAccount)
        precondition(unaffected == original && previousAfterDelete == previous)
        try new.enroll(replacement, ref: sameAccount)
        try old.delete(sameAccount)
        try prior.delete(sameAccount)
        let afterRetiringStandalone = try new.read(sameAccount)
        precondition(afterRetiringStandalone == replacement)
        print("PASS standalone, 2.0.1 and new AutoFill enrollments stay independent")
    }
}
