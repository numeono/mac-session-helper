<img src="assets/AppIcon.png" width="96" alt="Open lock with three password dots">

# Mac Session Helper

**Source alpha · macOS 14+ · Apple silicon tested · MIT**

Mac Session Helper is a menu bar app for a Mac that already has a signed-in user. It can unlock the screen for a desktop task, lock it again afterward, and fill your Mac login password in supported macOS prompts. You can enable either feature independently.

> [!WARNING]
> This is experimental software for a dedicated Mac you control. Each enabled feature stores a usable copy of your login password. Any program running as you with access to the local control socket can request an unlock. A genuine macOS prompt can come from an app you don’t trust. **Cancel unexpected prompts, even when the password is already filled.** Read the [security review](docs/SECURITY-AUDIT.md) before enrolling.

[Get the source alpha](https://github.com/numeono/mac-session-helper/releases/tag/v2.1.0-alpha.1) · [Setup and recovery](docs/TROUBLESHOOTING.md) · [Migration](docs/MIGRATION.md) · [Test evidence](docs/VALIDATION.md)

## How it works

![The coordinator checks a timed desktop request and uses its own Keychain item. The companion checks an Apple password panel and uses a separate item.](docs/how-it-works.svg)

**Screen unlocking** gives a task a temporary claim on the desktop, called a lease. If the helper unlocked the screen, it relocks after the last lease ends or expires. A desktop you opened yourself stays open when a task ends. The separate 15-minute idle lock still applies. FileVault, account sign-in and the first login after startup stay with macOS.

**Password AutoFill** runs in a separate embedded app. It waits for an empty, focused password field in a recognized Apple system panel on an unlocked desktop. It fills the field directly and leaves the decision to you. It never clicks OK. Coverage depends on the macOS version, language and panel layout. The current matcher expects the English placeholder `Password`.

Use Apple Passwords for websites. This project includes no Safari extension, web form filler, generic password service or automatic administrator approval.

## Try the alpha

This release includes source code. It has no prebuilt installer or active update feed. Building the local version uses ad hoc signing. Rebuilding can invalidate both permissions and saved credentials. Keep a way to sign in locally and recover the Mac.

Use a current Xcode or Command Line Tools installation with Swift, Python 3.9+ and a graphical login. Run these commands inside the extracted source folder.

```sh
zsh install.sh --check
zsh test.sh
scripts/stage-local.sh
```

The check lists existing installations. Staging creates and checks an archive in `build/staged/` without starting either app. **Already using Mac Auto Unlock, Mac Session Helper or standalone Sensitive Fields AutoFill?** Follow the [attended migration guide](docs/MIGRATION.md). Avoid installing a second copy.

On a **clean test account**, run `zsh install.sh` as the signed-in user. It builds locally, installs the app in `~/Applications`, places the client in `~/.local/bin` and registers a per-user LaunchAgent. Open **Mac Session Helper** from Applications or its menu bar icon.

1. Choose **Screen unlocking…** or **Password AutoFill…**. Set up only the feature you intend to use.
2. Grant Accessibility access to the matching installed app if you accept the risk. Newer systems may call this **Device Control and Data Access**. The embedded app appears as **Sensitive Fields AutoFill**.
3. Enter your current Mac login password in the labeled field when it says **Ready to type**. Dots show typing progress. Choose **Save and enable** or press Return. Never put the password in a terminal, issue or chat.
4. Check each feature separately. The menu controls screen unlocking. **Password AutoFill…** controls its own pause, removal and startup settings. Pausing one leaves the other unchanged.

<p>
  <img src="docs/unlock-example.png" width="48%" alt="Light appearance of Screen unlocking with a masked example">
  <img src="docs/autofill-example.png" width="48%" alt="Dark appearance of Password AutoFill with a masked example">
</p>

*Setup examples use synthetic input. The screens showing a password field are part of the app. A macOS approval panel looks different.*

## Use a desktop lease

The client prints JSON. Check `ok` and retain the lease identifier from `begin`. If `~/.local/bin` isn’t on your path, use `~/.local/bin/mac-session`.

```sh
mac-session desktop-status
mac-session begin --seconds 300
# Do the authorized desktop work. Replace LEASE_ID with the returned identifier.
mac-session end LEASE_ID
mac-session desktop-status
```

- Check `desktop_state` before using desktop tools. Stop if it is `unknown` or `unavailable`. Shell-only work needs no lease.
- Request 30–900 seconds. Up to 16 tasks can overlap. Use `mac-session renew LEASE_ID --seconds 300` only while actively working. Repeated renewals can extend access beyond 15 minutes.
- Put `end` in your cleanup path, including on errors. If `begin` unlocked the desktop and no other task remains, verify `locked=true` and `active_tasks=0`. An expired or missing lease does not establish that the screen locked.
- `mac-session pause` disables future unlocking and requests an immediate lock. `mac-session lock` revokes current leases and requests a lock. Both can interrupt work. Resume from the menu. See [recovery steps](docs/TROUBLESHOOTING.md) for a blocked attempt.

## Development

The [validation record](docs/VALIDATION.md) separates automated checks from live observations on the preceding build. See [the security model](SECURITY.md), [signed update design](docs/UPDATES.md), [contributing guide](CONTRIBUTING.md), [icon source](assets/PROVENANCE.md) and [license](LICENSE).
