// Uses a unique test service and sample data. Never open a production service.
import Foundation

@main struct Enrollment {
    static func main() throws {
        guard Vault.disablePrompts(), CommandLine.arguments.count == 3,
              let ref = UUID(uuidString: CommandLine.arguments[2]) else { exit(2) }
        let v = Vault(service: "org.example.session-helper.test." + ref.uuidString)
        let fixture = "sample-" + ref.uuidString
        #if SECOND_BUILD
        // Same path and identifier as the first build, different signature.
        guard CommandLine.arguments[1] == "check" else { exit(2) }
        do {
            _ = try v.isEnrolled(ref)
            preconditionFailure("Changed build must not claim a prior enrollment")
        } catch VaultError.storageFailed {}
        print("PASS changed ad hoc signature refuses existing enrollment metadata")
        #else
        switch CommandLine.arguments[1] {
        case "create":
            let missing = try !v.isEnrolled(ref)
            precondition(missing)
            try v.saveUnlock("first", ref: ref)
            try v.saveUnlock(fixture, ref: ref)
            for invalid in ["", String(repeating: "a", count: 1025)] {
                do {
                    try v.saveUnlock(invalid, ref: ref)
                    preconditionFailure("Invalid replacement accepted")
                } catch VaultError.invalidRequest {}
            }
            let sample = try v.readData(ref)
            precondition(sample == Data(fixture.utf8))
            print("PASS creator-only screen unlock save, replacement and input limits")
        case "restore":
            let restored = try v.isEnrolled(ref)
            let sample = try v.readData(ref)
            precondition(restored && sample == Data(fixture.utf8))
            print("PASS restored original signature can read its unchanged test item")
        case "clean":
            try v.delete(ref)
            let removed = try !v.isEnrolled(ref)
            precondition(removed)
            print("PASS synthetic screen unlock item removed")
        default: exit(2)
        }
        #endif
    }
}
