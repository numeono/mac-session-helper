# Move to the combined app

Back up first and perform this switch while the owner has independent control of the Mac. The clean installer refuses an existing installation. An ad hoc rebuild can require two permission refreshes and two new password saves.

**Mac Auto Unlock and the earlier Mac Session Helper share a coordinator identity.** Keep one copy. Standalone Sensitive Fields AutoFill and the nested companion also share an identity. Do not keep them running together. The separate Safari companion and Apple Passwords are outside this change.

## Before changing anything

1. Run `zsh install.sh --check` and `~/.local/bin/mac-session desktop-status`. Finish every desktop task. The owner should unlock the desktop independently. Require no outstanding tasks, no owned unlock, no pending relock and no setup in progress. Do not stop a helper you depend on for access.
2. Keep a private recovery directory outside the source tree. Save the **exact installed** coordinator ZIP, any standalone AutoFill ZIP, the `mac-session` client and the user LaunchAgent. Preserve signatures, record SHA-256 checksums and verify the archive contents. Leave existing Keychain entries untouched. Never export a password.
3. Build with `scripts/stage-local.sh`. The result is an ad hoc local archive in `build/staged/` for the build machine's architecture. Compare its version and checksum. Keep other builds compressed so Finder cannot register another app with the same identity.
4. If the original paths and client match this checkout, use `python3 scripts/rehearse-migration.py BACKUP_DIRECTORY`. It expects a private directory containing `Mac Session Helper.app.zip`, optional `Sensitive Fields AutoFill.app.zip`, `mac-session`, `local.mads.MacSessionHelper.plist` and `SHA256SUMS` in standard two-space format. Each ZIP has the named app at its root. The check compares live files, swaps copies in a temporary folder and verifies restoration. It never launches a helper.

## Attended switch

- If the original standalone AutoFill is present, disable only its entry in **Open at Login**, quit it and check that it has exited. Preserve the recovery copy. Stop the existing coordinator's user LaunchAgent and allow both processes to exit.
- Put the verified combined bundle at `~/Applications/Mac Session Helper.app`. Keep the original client and user LaunchAgent if the rehearsal verified them. Start the one LaunchAgent. Do not run a second installer over it.
- Confirm one main executable and at most one nested companion. The expected companion is `~/Applications/Mac Session Helper.app/Contents/Helpers/Sensitive Fields AutoFill.app`. Use **Go to Folder** in a system picker to select that exact URL. An old permission switch may appear enabled after a signature change. Check what each running app reports.
- Enroll each desired feature through its own settings. Version 2.1 uses separate new services for both features. It does not import the old passwords. If the new service itself belongs to another build, stop and follow [Keychain recovery](TROUBLESHOOTING.md).
- Verify the menu, startup preference and a supervised session cycle with a manual fallback. Recheck after a full login. Before accepting any system request, independently verify what it authorizes.

## Rollback

If verification fails, stop both new processes and restore the exact verified original bundle or bundles at their original locations, plus the original client and LaunchAgent. Restore the earlier startup arrangement only for apps you intend to run. Check permissions, enrollment and lock state again. A restored application signature does not guarantee that macOS preserved all grants. Keep automatic access disabled if you cannot verify the installation.

After the rollback period, use Keychain Access to review obsolete items individually. Deleting one can make the associated recovery build require another local save. Avoid broad searches followed by bulk deletion. Keep backups, diagnostics and local migration records out of version control.
