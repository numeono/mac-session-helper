# Setup and recovery

Start with `~/.local/bin/mac-session desktop-status`. Use the Mac's own screen lock and sign-in controls if you cannot verify the session. The helper requires an existing graphical login and access to the local Keychain. Keep a direct recovery path for a headless Mac.

| Symptom | What to do |
| --- | --- |
| No connection or no windows | Check that the account completed login, then check `launchctl print "gui/$(id -u)/local.mads.MacSessionHelper"`. SSH alone does not start a desktop. |
| `desktop_state` is `unknown` or `unavailable` | Do not start desktop work. Check the intended console user, helper, permissions and physical display. |
| `accessibility=false` or AutoFill says **Access needed** | Verify the installed path in System Settings under Privacy & Security. Refresh only the intended entry if it is stale after a rebuild. The coordinator and nested AutoFill app need independent grants. [Migration](MIGRATION.md) lists both paths. |
| No password input appears | Open the feature from the menu bar. Complete its permission step. Click the labeled field and wait for **Ready to type**. The field is hidden after AutoFill enrollment. Confirm you are looking at the correct app before typing. |
| No dots in a system panel | Check **Password AutoFill…**, **AutoFill on** and the startup checkbox. A different language, nonempty field, unexpected account, changed layout or unsupported host is a reason to skip. Never ask the helper to type into an arbitrary window. |
| `credential_saved=true` but an unlock failed | This flag reports an enrollment record. It cannot confirm that the stored password still matches the account or that Keychain will allow a read. Use local recovery below. |
| `attempt_blocked=true` | Stop automatic attempts. Unlock manually and complete local **Screen unlocking…** setup. Leave the failure marker intact. |
| Wake or secure focus failed | `mac-session wake-check` checks display wake without reading or entering the password. If a secure target cannot be verified, recover manually. |
| A lease expired or disappeared | Stop the task. Check final status. If the helper had unlocked the desktop, no other task or person is working and the screen is still open, use `mac-session lock` and verify. |
| `relock_pending=true` | A lock has not been confirmed. Stop work and check the Mac directly. If needed, lock in macOS and verify the result. |
| `setup_open=true` or an update is pending | Finish or cancel the local dialog and allow existing tasks to release their leases. Check the state again. |
| Two AutoFill apps or no background startup | Quit the standalone copy and disable its separate login item. Check the nested app's **Start AutoFill with Mac Session Helper** preference. Allow a previous companion to exit before reopening the main app. |

## Keychain recovery

For a password change, use **Screen unlocking…** to verify and replace the coordinator's item. Open **Password AutoFill…**, pause, select **Forget password…**, then enroll again. Neither process updates the other.

If a different ad hoc signature owns an existing entry, the alpha may decline to read, overwrite or remove it. Prefer restoring the exact original build and using its local removal action. Otherwise, review the relevant item in Keychain Access with the account owner. Distinguish **Mac Session Helper — Screen unlocking** from **Mac Session Helper — Password AutoFill** and from legacy items. Remove only the item you intend to retire. Avoid exporting credentials, weakening the access list or deleting an entire Keychain.

## Remove the helper

1. Finish tasks and confirm the owner can access the Mac independently. Quit any setup in progress. In AutoFill settings, turn off startup, pause and forget its password. From the main menu, choose **Forget unlock password…** if enrolled. Forgetting a current item leaves legacy items untouched.
2. Unload the user's LaunchAgent with `launchctl bootout "gui/$(id -u)/local.mads.MacSessionHelper"`. Confirm both processes have stopped. If the service is already absent, verify the installed paths before proceeding.
3. Remove only the matching Accessibility grants in System Settings. Move `~/Applications/Mac Session Helper.app`, `~/Library/LaunchAgents/local.mads.MacSessionHelper.plist` and `~/.local/bin/mac-session` to Trash if they belong to this installation.
4. Review the private `~/Library/Application Support/MacSessionHelper` directory, earlier Keychain items and backups separately. Preserve any rollback materials you still need. Removing application files alone does not remove saved Keychain items.

**For an attended check only**, `mac-session test-cycle` intentionally locks, unlocks and relocks the desktop. Ensure no other task is active and the owner is present with a way to unlock afterward. Never use a privileged action as an AutoFill test.
