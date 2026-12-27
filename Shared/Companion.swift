import AppKit
import Security

// Only the paths and signing IDs are shared. No password, reference or
// prompt information is sent between the two processes.
struct Companion {
    static let installed = Companion(
        parent: FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Applications/Mac Session Helper.app", isDirectory: true),
        parentID: "local.mads.MacSessionHelper",
        childID: "com.madsfeiring.sensitivefields.mac-autofill")
    let parent: URL
    let parentID: String
    let childID: String
    var child: URL {
        parent.appendingPathComponent("Contents/Helpers/Sensitive Fields AutoFill.app", isDirectory: true)
    }

    private enum Signer: Equatable {
        case local
        case team(String)
    }

    // Ad hoc builds are explicitly a local-development trust model. A release
    // requires a team on both components and an Apple-issued signing identity.
    private func signer(_ url: URL, id: String) -> Signer? {
        var code: SecStaticCode?
        var info: CFDictionary?
        guard url.resolvingSymlinksInPath().path == url.path,
              Bundle(url: url)?.bundleIdentifier == id,
              SecStaticCodeCreateWithPath(url as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation),
                                            &info) == errSecSuccess,
              let values = info as? [String: Any],
              values[kSecCodeInfoIdentifier as String] as? String == id,
              let bits = values[kSecCodeInfoFlags as String] as? NSNumber else { return nil }
        let flags = SecCodeSignatureFlags(rawValue: bits.uint32Value)
        guard flags.contains(.runtime), !flags.contains(.linkerSigned) else { return nil }
        let team = values[kSecCodeInfoTeamIdentifier as String] as? String
        let validation = SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckNestedCode)
        if flags.contains(.adhoc) {
            #if SIGNED_UPDATES
            return nil
            #else
            guard team == nil, SecStaticCodeCheckValidity(code, validation, nil) == errSecSuccess else { return nil }
            return .local
            #endif
        }
        var apple: SecRequirement?
        guard let team, !team.isEmpty,
              SecRequirementCreateWithString("anchor apple generic" as CFString, [], &apple) == errSecSuccess,
              let apple, SecStaticCodeCheckValidity(code, validation, apple) == errSecSuccess else { return nil }
        return .team(team)
    }

    func matches(_ app: NSRunningApplication, url: URL, id: String) -> Bool {
        var disk: SecStaticCode?
        var running: SecCode?
        var rule: SecRequirement?
        let attrs = [kSecGuestAttributePid as String: NSNumber(value: app.processIdentifier)]
        guard app.bundleIdentifier == id, app.bundleURL?.path == url.path,
              !app.isTerminated, app.processIdentifier > 0,
              SecStaticCodeCreateWithPath(url as CFURL, [], &disk) == errSecSuccess, let disk,
              SecCodeCopyDesignatedRequirement(disk, [], &rule) == errSecSuccess, let rule,
              SecCodeCopyGuestWithAttributes(nil, attrs as CFDictionary, [], &running) == errSecSuccess,
              let running, SecCodeCheckValidity(running, [], rule) == errSecSuccess else { return false }
        // The same designated requirement can match an earlier signed build.
        // A still-running process must match this particular bundle as well.
        var activeCode: SecStaticCode?
        var activeInfo: CFDictionary?
        var diskInfo: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopyStaticCode(running, [], &activeCode) == errSecSuccess, let activeCode,
              SecCodeCopySigningInformation(activeCode, flags, &activeInfo) == errSecSuccess,
              SecCodeCopySigningInformation(disk, flags, &diskInfo) == errSecSuccess,
              let active = (activeInfo as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              let installed = (diskInfo as? [String: Any])?[kSecCodeInfoUnique as String] as? Data else { return false }
        return installed == active
    }

    var conflictingChild: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: childID).contains {
            !$0.isTerminated && $0.bundleURL?.path != child.path
        }
    }

    var isValid: Bool {
        guard let main = signer(parent, id: parentID), let nested = signer(child, id: childID) else { return false }
        return main == nested
    }

    func trustedParent() -> NSRunningApplication? {
        guard Bundle.main.bundleURL.path == child.path, isValid, !conflictingChild,
              matches(.current, url: child, id: childID) else { return nil }
        return NSRunningApplication.runningApplications(withBundleIdentifier: parentID).first {
            matches($0, url: parent, id: parentID)
        }
    }
}
