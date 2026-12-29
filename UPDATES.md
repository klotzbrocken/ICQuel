# Updates (Sparkle via GitHub)

The app checks `https://github.com/<GITHUB_REPO>/releases/latest/download/appcast.xml` once a day and via
**app menu → Check for Updates…**. Updates are verified with an EdDSA signature (Sparkle 2.10.0, MIT licence).

## One-time setup
1. Create a GitHub repository for the releases and put `owner/repo` into `update.conf` (`GITHUB_REPO=`).
   While it is still `OWNER/REPO`, the menu item only shows "Updates are not set up yet" and no network request is made.
2. Use the signing account in `update.conf`. Compare the output of `Vendor/Sparkle/bin/generate_keys --account icquel-1.2 -p` with `SU_PUBLIC_KEY` before building. Keep a secure backup of the private key outside the repository.

Version 1.2 uses a new Sparkle key because the original signing account was unavailable. The app and disk image retain the Developer ID certificate used for version 1.1. See [Sparkle's key rotation requirements](https://sparkle-project.org/documentation/#rotating-signing-keys). Keep this Sparkle signing account for subsequent versions.

## Releasing
1. Raise `BUILD` (and `SHORT`) in `VERSION`: Sparkle only offers builds with a higher `BUILD`.
2. Update both release notes files. Run `./release.sh` in a clean checkout with the Developer ID certificate and the configured notary profile. The script replaces `release/` and `dmg-staging/`. It signs, notarizes and staples the app and disk image, then generates the Sparkle feed. Publication is a separate step.
3. Check both stapled tickets, the app version and the signed enclosure in `release/appcast.xml`. Attach `ICQuel-<SHORT>.dmg` and `appcast.xml` to the same GitHub release, tagged `v<SHORT>`. Include the HTML notes if the feed references a separate file.
4. Publish as the latest stable release and verify that the latest feed and its download URL serve the tested files.

## Notes
- Running `./build.sh` alone produces an ad hoc signed development build by default. Use the Developer ID and notarization workflow above for distribution.
- Personal data (contacts, bots, history) lives in `~/Library/Application Support/ICQuel/store.json` and survives updates.
