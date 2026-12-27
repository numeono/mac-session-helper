# Update channels

**The 2.1 source alpha has no active update feed.** The local build has no Sparkle framework or update URL. It cannot silently switch to a release channel. Review a newer tag and follow [attended migration](MIGRATION.md) to replace an existing build.

## Signed release design

Only the distribution coordinator links Sparkle. When automatic checks are enabled, it checks in the background on first launch and Sparkle schedules later checks. Reopening the main app or choosing **Check for Updates…** requests a manual check. User approval is required for installation. Automatic installation and system profiling are off.

The release build expects `https://raw.githubusercontent.com/numeono/mac-session-helper/main/appcast.xml`. GitHub's source archives are not app updates. A future appcast must be separately signed and point to a signed, versioned application ZIP. The helper requires feed signatures and validation before extraction. AutoFill has no update framework or independent feed. The [restart gate](../Sources/UpdatePolicy.swift) defers replacement during leases, unlocking, a pending relock, either setup flow or an ineligible session.

## Development checks

- `scripts/stage-local.sh` builds, signs ad hoc with hardened runtime, verifies, archives, expands and verifies again. Only a private ZIP and its checksum remain in `build/staged/`.
- `python3 Tests/Updater/run.py` exercises the update path with an ephemeral signing key, temporary bundles and an IPv4 loopback feed. The first run can fetch Sparkle 2.10.1 over HTTPS. [The preparation script](../scripts/prepare-sparkle.sh) verifies the pinned archive digest and framework signature.
- [The validation record](VALIDATION.md) distinguishes those fixture results from a real distribution test. No live appcast is published with this alpha.

## Distribution checklist

1. Use a dedicated update key under the `mac-session-helper-updates` account, separate from the Developer ID signing identity. Restrict signing access. Publish only the public verification key. Protect the private key and maintain a recovery plan.
2. Increment both coordinator version fields and the nested app's version when its code changes. Set `UPDATE_REPOSITORY` to `numeono/mac-session-helper` and `SIGNING_IDENTITY` to the intended Developer ID Application certificate fingerprint.
3. Run `scripts/package-release.sh` to prepare local files. It checks the nested signatures, matching team IDs and hardening, then validates the feed, archive signature, download URL, version and file length. It does not notarize, install or publish.
4. Before distribution, complete notarization and stapling and reproduce the ZIP, archive signature and feed from the final app. Any payload changes invalidate the earlier signed artifacts. Validate Gatekeeper, an attended upgrade and rollback on clean hardware. Test one architecture per feed until a universal build or safe architecture selection has been verified.
5. Publish the verified archive at its exact URL before publishing its final signed feed. Check the installed app's startup behavior, permission continuity, Keychain access and relock state after the upgrade.

See [Sparkle documentation](https://sparkle-project.org/documentation/), [publishing updates](https://sparkle-project.org/documentation/publishing/) and [Apple's notarization requirements](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
