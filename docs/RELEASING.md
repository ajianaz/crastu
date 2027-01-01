# Making a release

`scripts/release-mac.sh` makes the signed and notarised `.dmg`. **It was never run on a Mac**: there was no Apple certificate yet. Its checks and the order of its steps were tried on Linux with stand-ins for Apple's tools, so expect the first run to need a fix.

## Once

1. Join the Apple Developer Program, and make a **Developer ID Application** certificate in Xcode, Settings, Accounts, Manage Certificates. Keep a copy of it with its private key in a safe place.
2. Look up its name: `security find-identity -v -p codesigning`.
3. Make an app-specific password at account.apple.com, and save it for the notary service. The command asks for the password:

   ```sh
   xcrun notarytool store-credentials crastu-notary --apple-id <your Apple ID> --team-id <team id>
   ```

Neither the certificate nor the password belongs in the repository or in CI. The release is built on the owner's Mac.

## Each release

1. Everything in [MAC-TEST.md](MAC-TEST.md) was done with this code, and [KNOWN-ISSUES.md](KNOWN-ISSUES.md) is true.
2. In a pull request `release/<version>`: change `VERSION` in `apps/crastu/start.blood` (digits and dots only), and give the version its own part in `CHANGELOG.md`. Merge it when CI is green, and run CI for macOS by hand.
3. On a Mac, on that merged commit, with nothing uncommitted:

   ```sh
   export PATH="$HOME/blood:$PATH"        # the pinned compiler
   sh scripts/fetch-native.sh
   export CRASTU_SIGN_ID="Developer ID Application: <name> (<team id>)"
   export CRASTU_NOTARY_PROFILE=crastu-notary
   sh scripts/release-mac.sh
   ```

   The script stops before the build when the identity or the profile is missing or not accepted. Then it builds `build/Crastu.app`, signs it with the hardened runtime and the microphone entitlement, runs it once with `--smoke`, makes `build/Crastu-<version>.dmg`, sends that to Apple, waits for the answer, staples it, and asks macOS whether it would open both. It prints the SHA-256 and publishes nothing.
4. On another Mac, or as a new user: download the `.dmg` with a browser, so that macOS checks it like any download. Open it, and do the first ten steps of Dictation in [MAC-TEST.md](MAC-TEST.md). Watch that the microphone works and that the speech model loads: these two depend on the signature.
5. Tag the commit and make the release:

   ```sh
   git tag -a v<version> -m "Crastu <version>" && git push origin v<version>
   gh release create v<version> build/Crastu-<version>.dmg --verify-tag --title "Crastu <version>" --notes-file <notes>
   ```

   The notes come from `CHANGELOG.md`, with the SHA-256, what Crastu needs, and links to [QUICK-START.md](QUICK-START.md) and [KNOWN-ISSUES.md](KNOWN-ISSUES.md).
6. In the version before, press Check for updates in Settings, About: it names the new version and opens its page.

The update check reads the tag of GitHub's "latest" release, so the tag is `v` and the same number as `VERSION`. A release marked as a pre-release or a draft is not offered to anyone. The repository must be public for users to see releases at all.

## When something goes wrong

- Apple answers "Invalid": `xcrun notarytool log <id> --keychain-profile crastu-notary` names each file and the reason.
- The microphone stays silent in the signed app only: the entitlement is missing. `codesign -d --entitlements - build/Crastu.app` shows what is there.
- The speech model does not load in the signed app only: the libraries were signed with another team than the program.
- A bad release: mark it as a pre-release on GitHub, so that nobody else is told about it. **That does not reach the people who have it**: the newest release is then an older one, and Crastu tells them that they have the newest version. Only a new version with a higher number does, so make one at once, also when it only brings back the code before. Never put another file under the same number.
