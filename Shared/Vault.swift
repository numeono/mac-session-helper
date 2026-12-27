import Foundation
import Security

enum VaultError: Error { case invalidRequest, storageFailed }

// Shared implementation, independent services, account references and ACLs.
// Keep earlier services untouched. A rollback must not require copying secrets.
struct Vault {
    #if MAC_AUTOFILL
    static let embeddedService = "com.madsfeiring.sensitivefields.mac-autofill.embedded.v2"
    private static let label = "Mac Session Helper — Password AutoFill"
    #else
    static let unlockService = "local.mads.MacSessionHelper.screen-unlock.v2"
    private static let label = "Mac Session Helper — Screen unlocking"
    #endif
    let service: String

    static func disablePrompts() -> Bool {
        guard SecKeychainSetUserInteractionAllowed(false) == errSecSuccess else { return false }
        return promptsDisabled
    }

    private static var promptsDisabled: Bool {
        var allowed = DarwinBoolean(true)
        return SecKeychainGetUserInteractionAllowed(&allowed) == errSecSuccess && !allowed.boolValue
    }

    private func localKeychain() throws -> SecKeychain {
        var chain: SecKeychain?
        guard Self.promptsDisabled, SecKeychainCopyDefault(&chain) == errSecSuccess,
              let chain else { throw VaultError.storageFailed }
        return chain
    }

    private func key(_ ref: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: ref.uuidString,
            kSecAttrSynchronizable as String: false,
            kSecUseDataProtectionKeychain as String: false
        ]
    }

    private func currentApp() throws -> SecTrustedApplication {
        var creator: SecTrustedApplication?
        guard SecTrustedApplicationCreateFromPath(nil, &creator) == errSecSuccess,
              let creator else { throw VaultError.storageFailed }
        return creator
    }

    // A legacy trusted-application path alone is insufficient to distinguish
    // two ad hoc builds. Record the signing requirement as public metadata.
    // This is a conservative readiness check. Keychain still enforces access.
    private func currentRequirement() throws -> Data {
        var running: SecCode?
        var executable: SecStaticCode?
        var rule: SecRequirement?
        var data: CFData?
        guard SecCodeCopySelf([], &running) == errSecSuccess, let running,
              SecCodeCopyStaticCode(running, [], &executable) == errSecSuccess, let executable,
              SecCodeCopyDesignatedRequirement(executable, [], &rule) == errSecSuccess, let rule,
              SecRequirementCopyData(rule, [], &data) == errSecSuccess, let data
        else { throw VaultError.storageFailed }
        return data as Data
    }

    // Inspect the stored ACL, not merely the options passed to SecItemAdd.
    // A nil application list on a decrypt ACL would permit every application.
    private func creatorOnly(_ item: SecKeychainItem) throws {
        var access: SecAccess?
        var entries: CFArray?
        var creator: CFData?
        guard SecKeychainItemCopyAccess(item, &access) == errSecSuccess, let access,
              SecAccessCopyACLList(access, &entries) == errSecSuccess, let entries,
              SecTrustedApplicationCopyData(try currentApp(), &creator) == errSecSuccess,
              let creator else { throw VaultError.storageFailed }
        var decrypt = false
        for entry in entries as NSArray {
            let acl = entry as! SecACL
            let rights = SecACLCopyAuthorizations(acl) as NSArray
            guard !rights.contains(kSecACLAuthorizationAny) else { throw VaultError.storageFailed }
            if rights.contains(kSecACLAuthorizationDecrypt) { decrypt = true }
            guard rights.contains(kSecACLAuthorizationDecrypt) ||
                    rights.contains(kSecACLAuthorizationExportClear) ||
                    rights.contains(kSecACLAuthorizationKeychainItemRead) else { continue }
            var apps: CFArray?
            var label: CFString?
            var prompt = SecKeychainPromptSelector()
            var trusted: CFData?
            guard SecACLCopyContents(acl, &apps, &label, &prompt) == errSecSuccess,
                  let apps, CFArrayGetCount(apps) == 1,
                  SecTrustedApplicationCopyData((apps as NSArray)[0] as! SecTrustedApplication, &trusted) == errSecSuccess,
                  let trusted, CFEqual(creator, trusted) else { throw VaultError.storageFailed }
        }
        guard decrypt else { throw VaultError.storageFailed }
    }

    // Legacy macOS omits the sync attribute entirely for local items. Verify
    // the owning file keychain as well, before accessing the data by reference.
    private func checkedItem(_ ref: UUID, in chain: SecKeychain) throws -> SecKeychainItem {
        var query = key(ref)
        query[kSecMatchSearchList as String] = [chain]
        query[kSecReturnRef as String] = true
        query[kSecReturnAttributes as String] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let attrs = result as? [String: Any],
              attrs[kSecAttrGeneric as String] as? Data == (try currentRequirement()),
              attrs[kSecAttrService as String] as? String == service,
              attrs[kSecAttrAccount as String] as? String == ref.uuidString,
              attrs[kSecAttrSynchronizable as String] == nil || attrs[kSecAttrSynchronizable as String] as? Bool == false,
              let pointer = attrs[kSecValueRef as String] as CFTypeRef?,
              CFGetTypeID(pointer) == SecKeychainItemGetTypeID() else { throw VaultError.storageFailed }
        let item = pointer as! SecKeychainItem
        var owner: SecKeychain?
        guard SecKeychainItemCopyKeychain(item, &owner) == errSecSuccess,
              let owner, CFEqual(owner, chain) else { throw VaultError.storageFailed }
        try creatorOnly(item)
        return item
    }

    func isEnrolled(_ ref: UUID) throws -> Bool {
        let chain = try localKeychain()
        var query = key(ref)
        query[kSecMatchSearchList as String] = [chain]
        query[kSecReturnAttributes as String] = true
        if SecItemCopyMatching(query as CFDictionary, nil) == errSecItemNotFound { return false }
        _ = try checkedItem(ref, in: chain)
        return true
    }

    private func validate(_ value: String) throws {
        guard !value.isEmpty, value.utf16.count <= 1024 else { throw VaultError.invalidRequest }
    }

    #if !MAC_AUTOFILL
    // Only the local screen-unlock setup can change an existing credential.
    // Update the already verified reference without resetting any ACL.
    func saveUnlock(_ value: String, ref: UUID) throws {
        try validate(value)
        guard try isEnrolled(ref) else { return try enroll(value, ref: ref) }
        let chain = try localKeychain()
        let item = try checkedItem(ref, in: chain)
        var bytes = Data(value.utf8)
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        let result = bytes.withUnsafeBytes {
            SecKeychainItemModifyAttributesAndData(item, nil, UInt32($0.count), $0.baseAddress)
        }
        guard result == errSecSuccess else { throw VaultError.storageFailed }
        _ = try checkedItem(ref, in: chain)
    }
    #endif

    func enroll(_ value: String, ref: UUID) throws {
        try validate(value)
        let label = Self.label
        let chain = try localKeychain()
        var access: SecAccess?
        guard SecAccessCreate(label as CFString,
                              [try currentApp()] as CFArray, &access) == errSecSuccess,
              let access else { throw VaultError.storageFailed }
        var query = key(ref)
        query[kSecUseKeychain as String] = chain
        query[kSecAttrAccess as String] = access
        var bytes = Data(value.utf8)
        defer { bytes.resetBytes(in: 0..<bytes.count) }
        query[kSecValueData as String] = bytes
        query[kSecAttrGeneric as String] = try currentRequirement()
        query[kSecAttrLabel as String] = label
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else { throw VaultError.storageFailed }
        do {
            _ = try checkedItem(ref, in: chain)
        } catch {
            try delete(ref, from: chain)
            throw error
        }
    }

    func readData(_ ref: UUID) throws -> Data {
        let item = try checkedItem(ref, in: localKeychain())
        var size: UInt32 = 0
        var bytes: UnsafeMutableRawPointer?
        guard SecKeychainItemCopyContent(item, nil, nil, &size, &bytes) == errSecSuccess else {
            throw VaultError.storageFailed
        }
        defer {
            if let bytes { memset_s(bytes, Int(size), 0, Int(size)) }
            SecKeychainItemFreeContent(nil, bytes)
        }
        guard let bytes, size > 0, size <= 4096 else { throw VaultError.storageFailed }
        return Data(bytes: bytes, count: Int(size))
    }

    #if MAC_AUTOFILL
    func read(_ ref: UUID) throws -> String {
        var data = try readData(ref)
        defer { data.resetBytes(in: 0..<data.count) }
        guard let value = String(data: data, encoding: .utf8), value.utf16.count <= 1024
        else { throw VaultError.storageFailed }
        return value
    }
    #endif

    func delete(_ ref: UUID) throws {
        guard try isEnrolled(ref) else { return }
        try delete(ref, from: localKeychain())
    }

    private func delete(_ ref: UUID, from chain: SecKeychain) throws {
        var query = key(ref)
        query[kSecMatchSearchList as String] = [chain]
        let result = SecItemDelete(query as CFDictionary)
        guard result == errSecSuccess || result == errSecItemNotFound else { throw VaultError.storageFailed }
        query[kSecReturnAttributes as String] = true
        var remaining: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &remaining) == errSecItemNotFound else {
            throw VaultError.storageFailed
        }
    }
}
