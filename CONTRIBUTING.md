# Contributing

Read the [security model](SECURITY.md) and [review](docs/SECURITY-AUDIT.md) before changing credential, session, targeting or update behavior. Treat changes to either app, the build chain and the command client as security-sensitive.

## Development

Use a disposable macOS account and an isolated checkout. Build and run the offline checks without installing the app.

```sh
zsh test.sh
scripts/stage-local.sh
git diff --check
```

Run `zsh test.sh --integration` to include synthetic Keychain items, temporary app identities and a loopback update fixture. It can download a digest-pinned Sparkle dependency. Use `Tests/AutoFill/entry.sh` and `TEST_FOREGROUND=1 python3 Tests/Companion/run.py` on an unlocked, idle test desktop. Do not type anything into the fixtures. The [validation record](docs/VALIDATION.md) explains each check.

Use `zsh test.sh --live-display` only when sleeping the test display is safe. Real console testing requires an owner present and a way to recover the desktop. Do not run it during another user's work.

## Changes

- Add a regression test for each changed policy. Keep fixture services separate from real Keychain records. Never weaken a check to get a passing result.
- State what was tested, what failed and what remains unverified. Distinguish mock observations from a real installation.
- Keep machine paths, captured screens, personal diagnostics, runtime data, credentials, signing files and build outputs out of commits. Review `git diff --cached`. UI examples must use synthetic data.
- Open an issue for ordinary bugs with only sanitized version, setup and behavior information. Follow [private reporting](SECURITY.md) for sensitive findings.

This project uses the [MIT license](LICENSE).
