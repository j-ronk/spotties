# Building Spotties

Needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`).

1. Create `Config/Signing.local.xcconfig` (it's gitignored) with your Team ID and a bundle prefix:
   ```
   DEVELOPMENT_TEAM = ABCDE12345
   SPOTTIES_BUNDLE_PREFIX = com.yourname
   ```
2. Run `scripts/test.sh` for the tests, `scripts/run.sh --build` to build, `scripts/run.sh` to build and launch from
   `build/`, or `scripts/run.sh --install` to install to /Applications. `scripts/run.sh --render` writes offscreen
   PNGs of the indicator, menu and icons to `build/render` without touching the display.

The app icon is `Design/icon/AppIcon.icon` (Icon Composer); `python3 Design/icon/glyphs.py` regenerates its layers.

## Releasing

`scripts/release.sh 0.1.0 --publish` builds the notarised DMG and publishes the GitHub release. Leave off
`--publish` to only build the DMG. Publishing pushes `main` only, and creates the repository named by
`SPOTTIES_GITHUB_REPO` in `Config/Signing.xcconfig` as a public repo if there's no `origin` remote yet.

It needs a Developer ID Application certificate and a `notarytool` keychain profile
(`xcrun notarytool store-credentials boostgauge-notary`, or set `SPOTTIES_NOTARY_PROFILE` to use another name).

Updates use Sparkle. The first release run creates the EdDSA signing key with Sparkle's
`generate_keys --account spotties`, which keeps the private key in your login Keychain, writes the public key into
`SPOTTIES_UPDATE_PUBLIC_KEY` in `Config/Signing.xcconfig`, and stops so you can commit it. Back the private key up
(`generate_keys --account spotties -x <file>`): without it no installed copy will accept another update. The release
script signs the DMG with it and uploads `appcast.xml` with the DMG. Builds with no key have updates turned off. An
xcconfig reads `//` as a comment, so a key containing `//` is written `/$()/`.

The app's name and GitHub repository live in `SPOTTIES_APP_NAME` and `SPOTTIES_GITHUB_REPO` in
`Config/Signing.xcconfig`; the scripts, the .app and DMG names and the update feed URL follow them.

`--publish` refuses if `main`'s history holds `NOTES.md` or `docs/superpowers/`, or a commit by an email other than a
GitHub `users.noreply.github.com` address, since the public repo shows both.
