import AppKit
import ApplicationServices
import Security

// Match the system password UI itself. No requester name, dialog message,
// custom URL, HTML field or caller-provided PID can select the destination.
enum Host: String {
    case authorization = "com.apple.SecurityAgent"
    case local = "com.apple.LocalAuthentication.UIAgent"

    var path: String {
        switch self {
        case .authorization:
            return "/System/Library/Frameworks/Security.framework/Versions/A/MachServices/SecurityAgent.bundle/Contents/MacOS/SecurityAgent"
        case .local:
            return "/System/Library/Frameworks/LocalAuthentication.framework/Support/coreautha.bundle/Contents/MacOS/coreautha"
        }
    }

    static func verified(_ pid: pid_t) -> Host? {
        guard pid > 0, let app = NSRunningApplication(processIdentifier: pid),
              let id = app.bundleIdentifier, let host = Host(rawValue: id),
              app.executableURL?.path == host.path else { return nil }
        var code: SecCode?
        var requirement: SecRequirement?
        let attrs = [kSecGuestAttributePid as String: NSNumber(value: pid)] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString("identifier \"\(id)\" and anchor apple" as CFString,
                                             [], &requirement) == errSecSuccess, let requirement,
              SecCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate), requirement) == errSecSuccess
        else { return nil }
        return host
    }

    func accepts(accounts: [String], secureCount: Int, short: String, full: String) -> Bool {
        guard secureCount == 1, !short.isEmpty else { return false }
        // LocalAuthentication's device-owner panel has no account selector.
        if self == .local { return accounts.isEmpty }
        guard accounts.count == 1, !accounts[0].isEmpty else { return false }
        return accounts[0] == short || accounts[0] == full
    }
}

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
    return result
}

private func element(_ source: AXUIElement, _ name: String) -> AXUIElement? {
    guard let value = attribute(source, name), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
    return (value as! AXUIElement)
}

private func owner(_ node: AXUIElement) -> pid_t {
    var pid: pid_t = -1
    return AXUIElementGetPid(node, &pid) == .success ? pid : -1
}

func activeSession() -> String? {
    guard geteuid() == getuid(), AXIsProcessTrusted(), let state = session(),
          state.eligible(uid: getuid(), identity: state.identity), !state.locked else { return nil }
    return state.identity
}

// Keep the field decision testable without a real password dialog. Do not
// retain even a masked field value or the contents of another application.
struct PasswordFieldState {
    let focused: Bool?
    let enabled: Bool?
    let placeholder: String?
    func supported(empty: @autoclosure () -> Bool?) -> Bool {
        // Do not query a value on an unfocused, disabled or unrelated field.
        focused == true && enabled == true && placeholder == "Password" && empty() == true
    }
}

struct Prompt: Equatable {
    let session: String
    let host: Host
    let pid: pid_t
    let window: AXUIElement
    let field: AXUIElement

    static func == (a: Prompt, b: Prompt) -> Bool {
        a.session == b.session && a.host == b.host && a.pid == b.pid &&
            CFEqual(a.window, b.window) && CFEqual(a.field, b.field)
    }

    static func current() -> Prompt? {
        guard let session = activeSession(),
              let field = element(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute) else { return nil }
        let pid = owner(field)
        guard let host = Host.verified(pid),
              attribute(field, kAXRoleAttribute) as? String == kAXTextFieldRole,
              attribute(field, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole
        else { return nil }
        let state = PasswordFieldState(
            focused: attribute(field, kAXFocusedAttribute) as? Bool,
            enabled: attribute(field, kAXEnabledAttribute) as? Bool,
            placeholder: attribute(field, kAXPlaceholderValueAttribute) as? String)
        guard state.supported(empty: (attribute(field, kAXValueAttribute) as? String)?.isEmpty),
              let window = element(field, kAXWindowAttribute), owner(window) == pid,
              let children = attribute(window, kAXChildrenAttribute) as? [AXUIElement],
              children.count == 1, let group = children.first, owner(group) == pid,
              attribute(group, kAXRoleAttribute) as? String == kAXGroupRole,
              let controls = attribute(group, kAXChildrenAttribute) as? [AXUIElement],
              controls.count <= 24 else { return nil }
        var accounts = [String]()
        var secure = 0
        for control in controls {
            guard owner(control) == pid, let role = attribute(control, kAXRoleAttribute) as? String else { return nil }
            switch role {
            case kAXTextFieldRole:
                if attribute(control, kAXSubroleAttribute) as? String == kAXSecureTextFieldSubrole {
                    guard CFEqual(control, field) else { return nil }
                    secure += 1
                } else {
                    guard let name = attribute(control, kAXValueAttribute) as? String else { return nil }
                    accounts.append(name)
                }
            case kAXButtonRole, kAXStaticTextRole, kAXImageRole: continue
            default: return nil
            }
        }
        var writable = DarwinBoolean(false)
        guard host.accepts(accounts: accounts, secureCount: secure, short: NSUserName(), full: NSFullUserName()),
              AXUIElementIsAttributeSettable(field, kAXValueAttribute as CFString, &writable) == .success,
              writable.boolValue, activeSession() == session else { return nil }
        return Prompt(session: session, host: host, pid: pid, window: window, field: field)
    }

    func fill(_ value: String) -> Bool {
        // Address the verified AX object directly. Never post global events,
        // click buttons, submit, copy to the clipboard, or retry a failed write.
        guard !value.isEmpty, Prompt.current() == self else { return false }
        return AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, value as CFString) == .success
    }
}

struct OncePerPrompt<T: Equatable> {
    private var candidate: T?
    private var since = ContinuousClock.now
    private var lastObservation: ContinuousClock.Instant?
    private var used = [T]()

    // A pause, permission change, sleep or run-loop stall breaks continuity.
    // Keep the recently attempted fields even when resetting a candidate.
    mutating func resetFocus() {
        candidate = nil
        lastObservation = nil
    }

    mutating func ready(_ target: T?, now: ContinuousClock.Instant = .now) -> Bool {
        defer { lastObservation = now }
        if let lastObservation, now - lastObservation > .seconds(1) { resetFocus() }
        if target != candidate {
            candidate = target
            since = now
            return false
        }
        guard let target, now - since >= .milliseconds(500), !used.contains(target) else { return false }
        used.append(target)
        if used.count > 32 { used.removeFirst() }
        return true
    }
}
