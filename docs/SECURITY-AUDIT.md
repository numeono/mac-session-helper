# Security review of Mac Session Helper 2.1 alpha

Reviewed December 27, 2026. Source target `v2.1.0-alpha.1` includes the coordinator 2.1.0 build 10, embedded AutoFill 0.4.0 build 5, client, installer, update tooling, CI and local staging.

**Decision — suitable for controlled evaluation only.** Avoid a shared, high-value or unattended administrator desktop. A same-account process can request the whole desktop, and AutoFill can put a usable password into a genuine system prompt requested by software you would not approve. Code signing and separate Keychain entries reduce specific risks. Neither gives a desktop task a sandbox.

This is a defensive implementation review by the developer assistant that changed the code. Evidence includes source inspection, synthetic negative tests, local bundle verification and observed behavior on the preceding release. It does not establish the absence of vulnerabilities. No independent penetration test, privileged attack simulation, credential extraction or new live administrator approval was performed.

## What needs protection

The assets are the Mac login password, the signed-in desktop, the owner's choice to approve each privileged action, the pause and failure states, and trust in the installed software. The boundary includes macOS, the owner, the two local executables, the build and signing chain, and software able to act as that user.

| Actor or condition | What the design can enforce | What is still trusted |
| --- | --- | --- |
| Different local account | Private state, Unix socket permissions, peer UID, current console UID and session identity | The OS, access controls and administrator |
| Same-account app, agent, shell or remote session | Bounded individual leases and specific commands, no password-return command | Requester's intent and everything it can do with a visible desktop |
| App requesting a system panel | Apple process identity, path, supported structure, selected account where shown and an empty secure field | Why the prompt appeared and who might accept it |
| Physical observer, screen-sharing app or accessibility tool | Masked setup, no clipboard use and eventual lock requests | Control of the console, other granted software and display privacy |
| Updater, developer or dependency | Signature and packaging checks on the distribution path | The source reviewed, installed build, build host, signing keys and maintainer |
| Sleep, process failure or OS change | Expiry, failed-attempt marker, recovery relock and conservative rejection of unknown targets | Scheduler availability, private macOS behavior and a manual recovery path |

## Highest residual risks

Ratings describe potential impact within the stated model. They are not exploitability scores.

### High — desktop access is account-wide

[The local service](../Sources/main.swift) listens on a filesystem Unix socket. It checks `getpeereid` and the expected user ID. The directory must be private and owner-controlled. The socket is mode `0600`. The [client](../mac-session) checks the directory and socket before connecting. There is no TCP listener or credential export operation.

The service does not identify the calling application, require a fresh owner gesture or limit which desktop actions a task may perform. A lease is a random task identifier used for renewal and release. It is not a permission to call `begin`. Any eligible same-user caller can start another task or interrupt work with a lock. Local file permissions cannot isolate mutually untrusted programs under one UID. A remote tool with access to that account inherits this risk. Lease identifiers can also appear in client output, process arguments and shell history.

**Operational guidance.** Use a dedicated test account. Keep untrusted automation, downloaded code and unreviewed launch agents out of it. For a less trusted deployment, require an independently authorized task broker with a real client identity and a nonrenewable outer deadline. A caller-supplied app name or static token readable by the same account would be inadequate.

### High — a real Apple prompt is not approval of the underlying operation

[AutoFill](../AutoFill/Prompt.swift) verifies the process that owns the focused field against exact system paths, signing identifiers and Apple signature requirements. It accepts only the two recognized system hosts. It checks the secure role, enabled and focused states, English placeholder, empty value, writable attribute, a bounded window structure and an unchanged, unlocked console session. The SecurityAgent layout requires one displayed account matching the current user. The LocalAuthentication layout expects no account selector and relies on macOS for device-owner authentication.

These checks identify a destination. The requester, operation and authorization scope remain unknown. An untrusted caller can cause a real panel to appear. Another actor with desktop control might confirm an already filled request. A person might also approve by habit. Localized, changed or ambiguous panels are intentionally unsupported.

The app checks focus over multiple observations, checks again before the Keychain read and addresses the verified AX field directly after another check. It sends no Return key and clicks no approval button on this path. It remembers the last 32 attempted field identities in memory, including failed writes. A new field, process restart or eviction from this bounded history can make another fill possible. Pausing does not recall data delivered to macOS. **Do not leave AutoFill running around untrusted software.** A higher-assurance mode would require an owner gesture before delivering a password, or eliminate reusable password entry in favor of system authentication.

### High — lock-screen input and focus verification are separate operations

The [coordinator](../Sources/main.swift) checks a completed console login, account and session identity, display readiness, the [Apple loginwindow signature and path](../Sources/TrustedLoginwindow.swift), and stable focus on an enabled secure field. It revalidates the same field between input stages. It records ownership and a failed-attempt marker before password entry. Only this screen-unlock path sends keyboard events and Return.

Checking the focused object and delivering a keyboard event are separate OS operations. The destination may change between them. Stable observations and a fail-stop marker reduce the opportunity for mistakes without guaranteeing delivery. A failed attempt can leave partial input. Successful observation of an unlocked screen does not establish which actor unlocked it. A grace-period unlock or manual action can also change ownership assumptions. Prefer manual unlock when any uncertainty about input exposure is unacceptable.

### High — usable passwords and broad permissions

Each feature verifies enrollment locally through Open Directory, uses a distinct service and account reference in the user's default file Keychain, requests a nonsynchronizing item and checks the owning Keychain, creator ACL and signing requirement. [The shared storage code](../Shared/Vault.swift) is compiled for each role. It disables Keychain prompt interaction, rejects broad decrypt/read ACLs, refuses unexpected signatures and separates screen credential replacement from AutoFill enrollment. The coordinator never receives the AutoFill credential. The two programs still run with the same user's authority and powerful Accessibility permissions.

The default file Keychain is often the login Keychain. It can be unavailable, changed or locked. The app verifies metadata for status and lets Keychain enforce the actual read later. A readiness indication cannot prove the password remains correct. Older service entries may persist across rollback or uninstall. Audit them deliberately after retaining the recovery copy you need. An ad hoc build lacks a stable publisher identity. The app's creator ACL check does not protect a compromised process that already has legitimate access.

Setup uses an `NSSecureTextField` and draws a bounded dot count in the visible host. Dots disclose timing and approximate length. The editor clears on cancellation, app deactivation, sleep and session changes. Swift, AppKit, Open Directory, Keychain and OS event delivery can retain temporary copies beyond buffers the code clears. Avoid screen recording and crash dumps around credentials. Apple documents [window sharing exclusion](https://developer.apple.com/documentation/appkit/nswindow/sharingtype-swift.enum/none) as a legacy API. Masking must stand on its own.

See Apple's [Keychain implementations](https://developer.apple.com/documentation/technotes/tn3137-on-mac-keychains), [access control lists](https://developer.apple.com/documentation/security/access-control-lists), [code signing trust policies](https://developer.apple.com/library/archive/technotes/tn2206/_index.html) and [Accessibility guidance](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).

## Reliability, persistence and delivery

### High — the desktop can outlive a task

[Lease policy](../Sources/Policy.swift) accepts up to 16 simultaneous leases of 30–900 seconds each. Renewals can continue. Ending the last lease requests a lock only when the helper recorded ownership. A separate idle check uses task activity and system input activity. When a lock is observed, existing leases are cleared. A brief lock and unlock between observations can escape detection.

The alpha counts elapsed time across sleep using [ContinuousClock](https://developer.apple.com/documentation/swift/continuousclock). Elapsed time includes sleep, but a sleeping process cannot enforce a lock until it runs again. A two-second watchdog normally runs even during menu tracking and modal setup. It does not run independently of the main process. A blocked OS call, process exit, damaged recovery file or a nonfunctioning private locking API can leave the desktop unlocked. Previous versions had intermittent wake failures and one observed lost lease with the desktop still open. The cause of that incident was not established.

The helper now revokes leases before a lock attempt, rejects grants during an unconfirmed relock, and retries in its watchdog. It makes a best-effort exit lock and checks a same-session recovery marker on startup. A failed socket write revokes the undelivered lease. A successful write does not prove the client consumed the reply. Expiry covers that case when the scheduler is healthy. **Check the final lock state.** A separate enforcement boundary, live fault testing and a supported OS locking mechanism remain release goals.

### Medium — stale state, local interruption and privacy

The [parser](../Sources/Protocol.swift) expects one bounded JSON line with an allowlisted command, permitted fields, validated number types and UUID lease identifiers. The single worker checks peer UID, enforces a 4 KiB request limit, has a three-second input deadline and bounds its socket writes. A busy same-account process can still delay requests or exhaust the available task slots. The control channel is intended only for trusted clients.

[State file handling](../Sources/StateFiles.swift) checks file type, owner, link count, permissions and length for JSON reads. It refuses unexpected socket replacements and treats an unreadable or broken failure marker as blocked. Same-account code can still change preferences, untrusted paths, the login agent or application files. POSIX modes and checks of a mutable path are not a boundary against the owner. State on disk includes flags, session identity, diagnostic stages, timing and sometimes the focused application's identifier and role. Those details can reveal activity. Keep the directory private. Runtime logs, preferences and setup evidence do not belong in a public issue.

### High — application and update provenance

[Pair verification](../Shared/Companion.swift) checks canonical bundle paths, signing identifiers, hardened runtime, the nested seal, signing mode and matching teams for certificate-signed components. The running executable must match the installed code. A different standalone AutoFill location blocks launch. Startup waits a bounded time for a departing child and the companion exits after its owning parent terminates. These checks depend on LaunchServices and stable on-disk state. They cannot prevent replacement of an entire owner-writable ad hoc installation by someone controlling that account.

The local target ships without a network updater. The separate release configuration requires a matching signing team, a signed feed and a signed archive verified before extraction. Interactive approval and a [restart gate](../Sources/UpdatePolicy.swift) limit disruption to active work. The distribution keys, source repository, dependency provenance and review of each change are all sensitive. Compromised authorized signing infrastructure could distribute code that obtains legitimate access. There is no production feed in this alpha. See [update design](UPDATES.md), [Sparkle signing](https://sparkle-project.org/documentation/) and [Apple's notarization guidance](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).

The build scripts execute source with the developer's account permissions. The optional update dependency uses a pinned SHA-256 archive digest and framework signature check. CI has read-only repository permissions, pins checkout by commit and runs offline app checks without enrolling credentials. A clean checkout and a reviewed tag matter. CI does not establish publisher identity or authorize TCC access.

## Changes verified in this alpha

| Control | Evidence | Important remaining gap |
| --- | --- | --- |
| Separate verified enrollment and signing metadata | Synthetic add, read, replace, refusal, removal, changed-build refusal and restoration | Real password re-enrollment after a new signature |
| Prompt eligibility and duplicate suppression | 81 field-state combinations, host rejection, account rules, focus interruptions and repeat attempts | Live panel variations and requester intent |
| Session lifetime and interruption | Expiry boundaries, overlapping tasks, invalid requests, modal run loop and pending lock policy | Real sleep, process loss, session switching and interrupted delivery |
| Component integrity | Temporary pair launch, restart overlap, foreground reopening, bad seal, wrong ID and missing runtime protection | Distribution identities, team migration and OS permission refresh |
| Packaging and updates | Local archive verified twice, temporary rollback, signed loopback update acceptance and tamper rejection | Live notarized update, revocation, recovery and feed availability |

## Before considering broader use

1. Choose a narrower client authorization model or keep the product restricted to fully trusted accounts. Measure the effect of malicious or mistaken same-account requests through independent defensive review.
2. Require explicit consent before a password leaves storage in higher-risk environments. Evaluate designs that eliminate stored login credentials and focused keyboard delivery.
3. Validate the exact release on disposable hardware across lock, sleep, many leases, manual intervention, failed I/O, interrupted updates and account switching. Require a verified final lock in every owned-session case.
4. Replace or contain deprecated file-Keychain APIs and private session/lock dependencies. Design rollback and retirement of old items before changing Keychain backends.
5. Independently review signing, installer recovery and permission migration. Distribute binaries only after Developer ID signing, notarization and an end-to-end release test.

The [validation ledger](VALIDATION.md) lists the actual tests and their limits. See [SECURITY.md](../SECURITY.md) for private reporting and immediate containment.
