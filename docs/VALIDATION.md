# Validation record

Reviewed December 27, 2026. The source alpha is **2.1.0 build 10**, with **AutoFill 0.4.0 build 5**. The live device tests below used the earlier **2.0.1 / 0.3.1** pair. The distinction matters because a rebuilt app can lose access to its old permissions and Keychain items.

The [tagged macOS run](https://github.com/numeono/mac-session-helper/actions/runs/52128386672) and [corresponding branch run](https://github.com/numeono/mac-session-helper/actions/runs/52128227626) passed. All 76 files from an anonymous download of the [prerelease source archive](https://github.com/numeono/mac-session-helper/releases/tag/v2.1.0-alpha.1) matched the reviewed Git tree. The release has no uploaded application binary.

## Current alpha

The local development checks ran on Apple silicon. The deployment target is macOS 14. The full hardware and OS matrix has not been tested.

| Check | Result | Scope |
| --- | --- | --- |
| `zsh test.sh` | Passed | Console parsing, clock, focus, wake policy, lease limits, pending lock, state files, protocol, modal run loop, real Apple loginwindow signature, restart gates, layout and type checking |
| `zsh test.sh --integration` | Passed, 35 PASS lines including the default suite | Synthetic Keychain, identity changes, prompt policy, nested apps and a disposable update chain |
| `Tests/AutoFill/entry.sh` | Passed in light and dark appearances | Temporary AppKit windows. Synthetic typing, first dot, composed characters, edits, overflow, focus, Return, Escape, Cancel, clearing, safe cancellation of removal |
| `TEST_FOREGROUND=1 python3 Tests/Companion/run.py` | Passed | A disposable signed companion returned to the foreground without launching a second instance |
| `scripts/make-icon.sh` | Passed | Rebuilding the 10-size ICNS and 1024-pixel PNG produced identical files on the test machine |
| `scripts/stage-local.sh` | Passed | Local nested signatures, hardened runtime, expected icons, no Sparkle in the local build, archive expansion, verification and checksum |
| `python3 scripts/rehearse-migration.py BACKUP_DIRECTORY` | Passed with a private backup of the combined predecessor | Temporary replacement and byte-for-byte comparison after rollback. No changes to active apps, permissions or passwords |
| `zsh install.sh --check` | Passed on an existing installation | Detected the installed app, client, LaunchAgent and loaded service. Left them in place |

The pass count describes log lines. Several lines cover groups of assertions. A green result does not establish production reliability.

### Keychain and AutoFill

- Fresh random test references and service suffixes kept fixtures away from real enrollments. Saving and replacing a synthetic unlock value, refusing invalid input or duplicate AutoFill enrollment, and removing the fixtures passed.
- A second ad hoc executable with the same path and identifier rejected the prior test enrollment. Restoring the original signature recovered access to its unchanged synthetic item. Cleanup confirmed removal.
- The field policy covered 81 combinations of focus, enabled state, placeholder and empty state. It rejected missing information, an incompatible placeholder, ambiguous accounts, duplicate attempts and stale observation intervals. The tests used synthetic inputs.
- Mock bundles verified background start, ownership, restart overlap, shutdown, altered contents, incorrect signing identifier and missing hardened runtime.

### Signed update rehearsal

Tests used the production startup controller, random temporary identities, a temporary signing key and a server bound to IPv4 loopback. The checks covered automatically checking once on startup, opting out, an up-to-date build, user cancellation, modified feed rejection and modified archive rejection. A correctly signed fixture updated in place, relaunched at the target version and passed signature verification.

macOS emitted sandbox-extension warnings concerning the temporary fixture apps. Assertions still passed, including installation and relaunch. No production feed, signing identity, live credential or notarized update was exercised. See [updates](UPDATES.md).

## Earlier live evidence

On one Apple silicon Mac, the 2.0.1 coordinator and embedded 0.3.1 companion ran together under one user LaunchAgent. The standalone login item was removed. Both features required separate local permission refreshes and password enrollment.

- A first screen test stopped **before locking** because an older Keychain item existed but could not be read by the rebuilt app. After local enrollment, an attended lock → unlock → relock cycle ended locked with zero leases and no failed-attempt marker.
- A rapid restart once reused a departing child. A clean restart started both apps successfully. The alpha includes a bounded wait and a regression test for the overlap.
- The owner saw masked dots appear automatically in one supported Apple LocalAuthentication device-owner panel after restart. The check cancelled itself without submitting a password or requesting a privileged change.
- Older unlock-only versions had intermittent display-wake failures. One earlier cleanup returned a missing lease with the desktop still unlocked. An explicit lock succeeded. That earlier incident is unresolved.

## Still unverified

1. The exact alpha on a newly enrolled Mac, with real unlock, cancellation and observed final lock.
2. The distinct SecurityAgent administrator panel used by some Xcode operations, localized variants and future OS layouts.
3. Full logout/login, repeated sleep and wake, multiple physical displays, fast user switching, expired or overlapping live leases, interrupted responses, setup open at expiry and crash recovery.
4. A distributed Developer ID build, notarization, live update feed, permission continuity and rollback across signing identities.
5. Independent security review. Use [the risk assessment](SECURITY-AUDIT.md) to decide whether the trust model fits your environment.

Keep real authentication screens, accounts and credentials out of published evidence. The two UI examples in this repository are synthetic views rendered by the test executable.
