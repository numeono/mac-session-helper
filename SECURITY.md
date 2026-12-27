# Security policy

**The current release is a source alpha for evaluation on an isolated Mac.** Keep manual control of sign-in, system approvals and recovery. Treat both features as sensitive. Leave either one disabled if you do not need it.

## Before you enable it

- Use a dedicated account and a physically controlled Mac. A task unlocks the console for everyone who can see or control it. Untrusted processes running as your account are outside the security boundary.
- Keep FileVault and macOS screen locking enabled. Maintain a separate way to reach the console after a reboot. The helper requires a completed graphical login. See [Apple’s FileVault overview](https://support.apple.com/guide/security/volume-encryption-with-filevault-sec4c6dc1b6e/web).
- Check the app location and source before granting either Accessibility permission. macOS grants broad control to trusted accessibility apps. See [Apple’s permission guide](https://support.apple.com/guide/mac-help/allow-accessibility-apps-to-access-your-mac-mh43185/mac).
- Each feature saves a **usable copy** of your Mac password in a separate local Keychain item. Both processes run as you. Local builds have ad hoc signatures and no trusted distribution identity.
- Any process running as your account that can reach the control socket can request an unlock. The helper checks the user ID. It does not authenticate the requesting app. A lease controls time and leaves apps, files and desktop actions unrestricted.
- AutoFill checks the Apple panel displaying the field. It cannot establish the intent of the app that asked for authentication. Cancel unexpected prompts, including ones already filled. Pausing AutoFill does not erase a value already delivered to macOS.
- The screen unlock path uses focused keyboard events. A focus change between a check and delivery can still expose input. Timeouts and a restart marker reduce exposure, but a stuck process or OS failure can delay relocking.

Read the [defensive review](docs/SECURITY-AUDIT.md) and [validation evidence](docs/VALIDATION.md) for the exact guarantees and gaps.

## If something looks wrong

1. Cancel unexpected prompts. Stop the requesting task. Use the local AutoFill settings to pause that feature. On the Mac, choose **Pause unlocking and lock** when it is safe to interrupt all desktop work.
2. Verify the screen is locked independently. If necessary use macOS’s Lock Screen command. A command timeout or missing lease is inconclusive.
3. From a trusted session, review both app permissions, startup settings and saved items. Follow [removal and recovery](docs/TROUBLESHOOTING.md). If exposure is possible, change the login password using macOS and review the account before enrolling again.
4. Preserve only sanitized details. Never share passwords, lease tokens, Keychain exports, raw diagnostic folders, process dumps, account information or screenshots of authentication prompts.

## Report privately

Use [GitHub private vulnerability reporting](https://github.com/numeono/mac-session-helper/security/advisories/new). Include the app and OS versions, which feature was enabled, the expected behavior, what happened and whether the screen remained unlocked. Use sample values only. Keep sensitive details out of public issues.

The latest alpha is the review target. There is no production support or security certification. Source updates require review and an attended migration. There is no live binary update feed for this release.
